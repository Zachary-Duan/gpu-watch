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
    let model = Monitor()
    let number: Int
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    init(number: Int) {
        self.number = number
        super.init(contentRect: NSRect(x: 0, y: 0, width: 390, height: model.height),
                   styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = true
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    }

    // Handle the title region before the SwiftUI hosting view consumes the click.
    override func sendEvent(_ event: NSEvent) {
        let point = event.locationInWindow
        if event.type == .leftMouseDown, point.y >= frame.height - 55, point.x < Dashboard.dragWidth {
            makeKeyAndOrderFront(nil)
            performDrag(with: event)
            return
        }
        super.sendEvent(event)
    }

    func sync() {
        title = "GPU Watch · " + (model.phase == .picker ? "选择主机 #\(number)" : model.target?.label ?? "SSH")
        level = model.pinned ? .floating : .normal
        if frame.height != model.height {
            var rect = frame
            rect.origin.y = rect.maxY - model.height
            rect.size.height = model.height
            if let bounds = screen?.visibleFrame {
                rect.origin.y = max(bounds.minY, min(rect.minY, bounds.maxY - rect.height))
            }
            setFrame(rect, display: true)
            invalidateShadow()
        }
    }

    @objc func reveal() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }
    @objc func disconnect() { model.disconnect() }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var panels: [Panel] = []
    var nextNumber = 1
    var item: NSStatusItem!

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
        let windows = NSMenu(title: "窗口")
        windows.addItem(withTitle: "新建 SSH 窗口", action: #selector(newPanel), keyEquivalent: "n").target = self
        menu.addItem(withTitle: "窗口", action: nil, keyEquivalent: "").submenu = windows
        newPanel()
    }

    @objc func newPanel() {
        let panel = Panel(number: nextNumber)
        nextNumber += 1
        let view = NSHostingView(rootView: Dashboard(model: panel.model,
            newWindow: { [weak self] in self?.newPanel() },
            closeWindow: { [weak self, weak panel] in
                if let panel { self?.remove(panel) }
            },
            hide: { [weak self, weak panel] in
                guard let panel, let self else { return }
                if self.panels.count > 1 && panel.model.phase == .picker { self.remove(panel) }
                else { panel.orderOut(nil) }
            }))
        view.sizingOptions = []
        panel.contentView = view
        panel.model.onChange = { [weak self, weak panel] in
            panel?.sync()
            self?.syncStatus()
        }
        panel.sync()
        if let screen = NSApp.keyWindow?.screen ?? item.button?.window?.screen ?? NSScreen.main {
            let bounds = screen.visibleFrame.insetBy(dx: 10, dy: 10)
            let step = panel.frame.width + 12
            let columns = max(1, Int((bounds.width + 12) / step))
            let candidates = (0..<columns).map { i in
                NSRect(x: bounds.maxX - panel.frame.width - CGFloat(i) * step,
                       y: bounds.maxY - panel.frame.height, width: panel.frame.width, height: panel.frame.height)
            }
            let visible = panels.filter(\.isVisible)
            var frame = candidates.first { rect in !visible.contains { rect.intersects($0.frame) } }
                ?? candidates[visible.count % columns]
            if visible.contains(where: { frame.intersects($0.frame) }) {
                frame.origin.y = max(bounds.minY, frame.minY - CGFloat(visible.count / columns + 1) * 32)
            }
            panel.setFrame(frame, display: false)
        }
        panels.append(panel)
        syncStatus()
        panel.reveal()
    }

    func remove(_ panel: Panel) {
        panel.model.onChange = nil
        panel.model.disconnect()
        panels.removeAll { $0 === panel }
        panel.close()
        syncStatus()
    }

    func syncStatus() {
        let models = panels.map(\.model)
        let live = models.filter { $0.phase == .live }
        var text = ""
        if !live.isEmpty {
            let combined = Sample(cards: live.flatMap { $0.sample.cards })
            text = live.count > 1 ? " \(live.count)台 · " : " "
            text += Sample.percent(combined.average)
        }
        if models.contains(where: { $0.phase == .connecting }) { text += " …" }
        if models.contains(where: { $0.phase == .failed }) { text += " !" }
        item.button?.title = text
        let lines = live.map { model in
            let details = model.sample.cards.map { "#\($0.id)  \(Sample.percent($0.load))  ·  \($0.memoryText)" }
            return ([model.target?.label ?? "SSH"] + details).joined(separator: "\n")
        }
        item.button?.toolTip = lines.isEmpty ? "GPU Watch · 选择主机" : lines.joined(separator: "\n\n")
    }

    @objc func showAll() {
        if panels.isEmpty { newPanel() }
        else { for panel in panels { panel.reveal() } }
    }

    @objc func toggle() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "新建 SSH 窗口", action: #selector(newPanel), keyEquivalent: "n").target = self
            menu.addItem(withTitle: "显示全部", action: #selector(showAll), keyEquivalent: "").target = self
            for panel in panels {
                menu.addItem(.separator())
                let row = menu.addItem(withTitle: panel.title, action: #selector(Panel.reveal), keyEquivalent: "")
                row.target = panel
                row.state = panel.isVisible ? .on : .off
                if panel.model.phase == .live || panel.model.phase == .connecting {
                    menu.addItem(withTitle: "断开此 SSH", action: #selector(Panel.disconnect), keyEquivalent: "").target = panel
                }
            }
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else if !panels.isEmpty && panels.allSatisfy(\.isVisible) && panels.contains(where: { $0.isKeyWindow }) {
            panels.forEach { $0.orderOut(nil) }
        } else { showAll() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if item != nil { showAll() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        for panel in panels { panel.model.disconnect() }
    }
}

if let host = ProcessInfo.processInfo.environment["GPU_WATCH_PROMPT"] { authenticate(host) }
signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
