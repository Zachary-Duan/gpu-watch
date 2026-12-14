import SwiftUI
import AppKit

// Called by OpenSSH as a separate, short-lived SSH_ASKPASS process.
func authenticate(_ host: String) -> Never {
    let parent = getppid()
    guard parent > 1 else { exit(1) }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let alert = NSAlert()
    alert.messageText = "SSH 身份验证 · " + host
    alert.informativeText = String((CommandLine.arguments.dropFirst().first ?? "请输入 SSH 密码或密钥口令").prefix(300))
    let password = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    password.placeholderString = "密码或密钥口令"
    alert.accessoryView = password
    alert.addButton(withTitle: "确认")
    alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
    alert.window.initialFirstResponder = password
    alert.window.level = .modalPanel
    app.activate(ignoringOtherApps: true)
    let watchdog = Timer(timeInterval: 0.5, repeats: true) { _ in
        if getppid() != parent { exit(1) }
    }
    RunLoop.main.add(watchdog, forMode: .modalPanel)
    guard alert.runModal() == .alertFirstButtonReturn else { exit(1) }
    FileHandle.standardOutput.write(Data((password.stringValue + "\n").utf8))
    exit(0)
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Monitor()
    var item: NSStatusItem!
    var panel: Panel!

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "cpu", accessibilityDescription: "GPU Watch")
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.target = self
            button.action = #selector(toggle)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 390, height: model.height),
                      styleMask: [.borderless], backing: .buffered, defer: false)
        panel.title = "GPU Watch"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let view = NSHostingView(rootView: Dashboard(model: model) { [weak self] in self?.panel.orderOut(nil) })
        view.sizingOptions = []
        panel.contentView = view
        let menu = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 GPU Watch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "GPU Watch", action: nil, keyEquivalent: "").submenu = appMenu
        let edit = NSMenu(title: "编辑")
        for (name, action, key) in [("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: name, action: Selector(action), keyEquivalent: key)
        }
        menu.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = menu
        model.onChange = { [weak self] in self?.sync() }
        sync()
        show()
    }

    func sync() {
        let button = item.button
        switch model.phase {
        case .picker:
            button?.title = ""
            button?.toolTip = "GPU Watch · 选择主机"
        case .connecting:
            button?.title = " …"
            button?.toolTip = "正在连接 SSH"
        case .failed:
            button?.title = " !"
            button?.toolTip = model.problem
        case .live:
            button?.title = " " + Sample.percent(model.sample.average)
            let details = model.sample.cards.map { "#\($0.id)  \(Sample.percent($0.load))  ·  \($0.memoryText)" }
            button?.toolTip = ([model.target?.label ?? ""] + details).joined(separator: "\n")
        }
        panel.level = model.pinned ? .floating : .normal
        var frame = panel.frame
        if frame.height != model.height {
            frame.origin.y = frame.maxY - model.height
            frame.size.height = model.height
            position(frame)
        }
    }

    func position(_ proposed: NSRect) {
        var frame = proposed
        if let bounds = (panel.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.y = max(bounds.minY, min(frame.minY, bounds.maxY - frame.height))
            frame.origin.x = max(bounds.minX, min(frame.minX, bounds.maxX - frame.width))
        }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    @objc func show() {
        if !panel.isVisible, let window = item.button?.window, let screen = window.screen {
            let rect = screen.visibleFrame
            let x = min(rect.maxX - 402, max(rect.minX + 12, window.frame.midX - 195))
            panel.setFrameTopLeftPoint(NSPoint(x: x, y: rect.maxY - 9))
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    @objc func disconnect() { model.disconnect() }
    @objc func toggle() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "显示 GPU Watch", action: #selector(show), keyEquivalent: "").target = self
            if model.phase == .live || model.phase == .connecting {
                menu.addItem(withTitle: "断开 SSH", action: #selector(disconnect), keyEquivalent: "").target = self
            }
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else if panel.isVisible && (panel.isKeyWindow || model.pinned) {
            panel.orderOut(nil)
        } else { show() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel != nil { show() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.disconnect()
    }
}

if let host = ProcessInfo.processInfo.environment["GPU_WATCH_PROMPT"] { authenticate(host) }
signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
