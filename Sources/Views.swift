import SwiftUI
import AppKit

private let mint = Color(red: 0.35, green: 0.91, blue: 0.76)
private let lilac = Color(red: 0.65, green: 0.66, blue: 1)
private let muted = Color(red: 0.67, green: 0.71, blue: 0.77)
private let surface = Color.white.opacity(0.052)
private let rule = Color.white.opacity(0.09)
private let ink = Color(red: 0.065, green: 0.078, blue: 0.099)

private struct IconButton: View {
    let icon: String
    let hint: String
    var active = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .foregroundStyle(active ? mint : hover ? .white : muted)
                .frame(width: 28, height: 28)
                .background(hover ? rule : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }.help(hint).accessibilityLabel(hint)
    }
}

private struct ActionStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16).frame(height: 34)
            .foregroundStyle(primary ? ink : .white)
            .background(primary ? mint : rule, in: RoundedRectangle(cornerRadius: 10))
            .opacity(!enabled ? 0.35 : configuration.isPressed ? 0.68 : 1)
    }
}

private struct HostRow: View {
    let name: String
    let chosen: Bool
    var choose: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: choose) {
            HStack(spacing: 11) {
                Image(systemName: "server.rack").foregroundStyle(chosen ? mint : muted)
                Text(name).font(.system(size: 13, weight: .medium, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(chosen ? mint : .white.opacity(hovering ? 0.55 : 0.2))
            }.padding(.horizontal, 12).frame(height: 35)
                .background(chosen ? mint.opacity(0.12) : hovering ? rule : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovering = $0 }.frame(height: 37).help(name)
    }
}

private struct Spark: View {
    let history: [Double]
    var body: some View {
        Canvas { ctx, size in
            let h = size.height, w = size.width
            var path = Path()
            for (i, value) in history.enumerated() {
                let x = w - CGFloat(history.count - 1 - i) * w / 29
                let p = CGPoint(x: x, y: 2 + (h - 4) * (1 - value / 100))
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                if i == history.count - 1 {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 2, y: p.y - 2, width: 4, height: 4)), with: .color(mint))
                }
            }
            ctx.stroke(path, with: .color(mint), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }.frame(width: 69, height: 26)
    }
}

private struct Card: View {
    let gpu: GPU
    @State private var showOwners = false

    var owners: some View {
        HStack(spacing: 6) {
            Image(systemName: "person.2").foregroundStyle(muted)
            if let first = gpu.owners.first {
                Button { showOwners.toggle() } label: {
                    HStack(spacing: 5) {
                        Text(first.label).foregroundStyle(first.name == nil ? Color.orange : mint)
                            .lineLimit(1).truncationMode(.middle)
                        if gpu.owners.count > 1 {
                            Text("+\(gpu.owners.count - 1)").foregroundStyle(mint)
                        }
                        Spacer(minLength: 3)
                        Text(first.usage).foregroundStyle(muted).fixedSize()
                        Image(systemName: "chevron.right").foregroundStyle(muted)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help("查看此卡的全部计算用户")
                    .popover(isPresented: $showOwners) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("GPU #\(gpu.id) · 计算用户").font(.headline)
                            Divider()
                            ScrollView {
                                VStack(spacing: 0) {
                                    ForEach(gpu.owners) { owner in
                                        HStack {
                                            Text(owner.label).lineLimit(1).truncationMode(.middle).help(owner.label)
                                            Spacer()
                                            Text(owner.usage).foregroundStyle(muted).fixedSize()
                                        }.frame(height: 27)
                                    }
                                }
                            }.frame(height: min(243, CGFloat(gpu.owners.count) * 27))
                        }.frame(width: 290).padding(16).preferredColorScheme(.dark)
                    }
            } else {
                Text(gpu.ownerStatus).foregroundStyle(muted)
                Spacer()
            }
        }.font(.system(size: 12, weight: .medium)).frame(height: 17)
    }

    private func bar(_ label: String, _ ratio: Double?, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 9) {
            Text(label).foregroundStyle(muted).frame(width: 32, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(rule)
                    if let ratio { Capsule().fill(color).frame(width: max(0, geo.size.width * ratio)) }
                }
            }.frame(height: 6)
            Text(value).monospacedDigit().frame(width: 121, alignment: .trailing).minimumScaleFactor(0.8)
        }.font(.system(size: 12, weight: .medium)).lineLimit(1)
    }

    var body: some View {
        VStack(spacing: 11) {
            HStack(spacing: 8) {
                Text("#\(gpu.id)").font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(mint).padding(.horizontal, 6).frame(height: 20).background(mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                Text(gpu.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle).help(gpu.name)
                Spacer(minLength: 0)
                if let temp = gpu.temperature {
                    Text(String(format: "%.0f°C", temp)).foregroundStyle(temp >= 85 ? .orange : muted)
                }
                if let power = gpu.power { Text(String(format: "%.0f W", power)).foregroundStyle(muted) }
            }.font(.system(size: 11, weight: .medium)).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            bar("GPU", gpu.load.map { $0 / 100 }, Sample.percent(gpu.load), mint)
            bar("显存", gpu.memoryRatio, gpu.memoryText, lilac)
            owners
        }.padding(.horizontal, 14).frame(height: Monitor.cardHeight - 9)
            .background(surface, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.white.opacity(0.05)))
            .frame(height: Monitor.cardHeight)
    }
}

struct Dashboard: View {
    @ObservedObject var model: Monitor
    static let dragWidth: CGFloat = 190
    var newWindow: () -> Void
    var closeWindow: () -> Void
    var hide: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            switch model.phase {
            case .picker: picker
            case .connecting: connecting
            case .failed: failed
            case .live: live
            }
        }.frame(width: 390, height: model.height)
            .background(LinearGradient(colors: [Color(red: 0.094, green: 0.117, blue: 0.144), ink], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.white.opacity(0.14)))
            .foregroundStyle(.white).tint(mint).environment(\.colorScheme, .dark)
    }

    var header: some View {
        HStack(spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: "cpu").font(.system(size: 19, weight: .semibold)).foregroundStyle(mint)
                Text("GPU Watch").font(.system(size: 16, weight: .bold, design: .rounded))
                Image(systemName: "line.3.horizontal").font(.caption).foregroundStyle(muted)
                Spacer(minLength: 0)
            }.frame(width: Self.dragWidth - 19, height: 55).contentShape(Rectangle()).help("按住标题拖动窗口")
            Spacer(minLength: 0)
            Button(action: newWindow) {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                    Text("新连接")
                }.font(.system(size: 12, weight: .semibold)).foregroundStyle(mint)
                    .frame(width: 72, height: 28).background(mint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain).help("另开一个 SSH 监控窗口 (⌘N)")
            IconButton(icon: model.pinned ? "pin.fill" : "pin", hint: model.pinned ? "取消置顶" : "窗口置顶", active: model.pinned) { model.pinned.toggle() }
            Menu {
                if model.phase == .live { Button("断开 SSH") { model.disconnect() } }
                Button("断开并关闭此窗口", action: closeWindow)
                Divider()
                Button("退出 GPU Watch") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis").frame(width: 26, height: 28).contentShape(Rectangle()).foregroundStyle(muted)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多")
            IconButton(icon: "xmark", hint: model.phase == .picker ? "关闭选机窗口" : "收起到菜单栏") { hide() }
        }.padding(.leading, 19).padding(.trailing, 12).frame(height: 55)
            .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 1) }
    }

    var picker: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.manual ? "手动连接 SSH" : "选择 SSH 主机").font(.system(size: 14, weight: .semibold))
                Spacer()
                if !model.manual { Text("\(model.aliases.count) 台").font(.caption).foregroundStyle(muted) }
                IconButton(icon: "arrow.clockwise", hint: "重新读取 ~/.ssh/config") { model.reload() }
            }.frame(height: 48)
            if model.manual {
                VStack(alignment: .leading, spacing: 8) {
                    Text("SSH 别名或地址").foregroundStyle(muted)
                    field("user@host", text: $model.address)
                    Text("端口（可选）").foregroundStyle(muted).padding(.top, 3)
                    field("使用 SSH 配置或默认端口 22", text: $model.port)
                }.font(.system(size: 12))
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.aliases, id: \.self) { name in
                            HostRow(name: name, chosen: model.selected == name) { model.selected = name }
                        }
                    }
                }.frame(height: 37 * CGFloat(min(7, model.aliases.count))).background(surface, in: RoundedRectangle(cornerRadius: 10))
            }
            Spacer(minLength: 0)
            HStack {
                if !model.aliases.isEmpty {
                    Button { model.manual.toggle(); model.onChange?() } label: {
                        Label(model.manual ? "主机列表" : "手动输入", systemImage: model.manual ? "list.bullet" : "plus")
                            .foregroundStyle(muted)
                    }.buttonStyle(.plain)
                }
                Spacer()
                Button { model.connect() } label: {
                    HStack { Text("连接"); Image(systemName: "arrow.right") }
                }.buttonStyle(ActionStyle(primary: true)).disabled(model.target == nil).keyboardShortcut(.defaultAction)
            }.frame(height: 71)
        }.padding(.horizontal, 18)
    }

    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text).font(.system(size: 13, design: .monospaced)).textFieldStyle(.plain)
            .padding(.horizontal, 12).frame(height: 37).background(rule, in: RoundedRectangle(cornerRadius: 8))
    }

    var connecting: some View {
        VStack(spacing: 17) {
            ProgressView().controlSize(.small)
            Text("正在连接 " + (model.target?.label ?? "")).lineLimit(1).truncationMode(.middle)
            Button("取消连接") { model.disconnect() }.buttonStyle(ActionStyle()).keyboardShortcut(.cancelAction)
        }.padding(.horizontal, 18).frame(maxHeight: .infinity)
    }

    var failed: some View {
        VStack(spacing: 13) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 24)).foregroundStyle(.orange)
            Text("无法读取 GPU · " + (model.target?.label ?? "")).font(.headline).lineLimit(1).truncationMode(.middle)
            ScrollView { Text(model.problem).foregroundStyle(muted).textSelection(.enabled).lineSpacing(3).frame(maxWidth: .infinity) }.frame(height: 81)
            HStack {
                Button("返回选机") { model.disconnect() }.buttonStyle(ActionStyle())
                Button("重试") { model.connect() }.buttonStyle(ActionStyle(primary: true))
            }
        }.padding(.horizontal, 24).frame(maxHeight: .infinity)
    }

    var live: some View {
        VStack(spacing: 0) {
            HStack {
                Circle().fill(mint).frame(width: 7, height: 7)
                Text(model.target?.label ?? "").font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Text("\(model.sample.cards.count) 张卡").foregroundStyle(muted).font(.caption)
                IconButton(icon: "arrow.left.arrow.right", hint: "断开并切换主机") { model.disconnect() }
                IconButton(icon: "power", hint: "断开 SSH") { model.disconnect() }
            }.frame(height: 46)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("GPU 平均利用率").font(.caption).foregroundStyle(muted)
                    HStack(spacing: 9) {
                        Text(Sample.percent(model.sample.average)).font(.system(size: 24, weight: .semibold, design: .rounded)).foregroundStyle(mint)
                        if model.history.count > 1 { Spark(history: model.history) }
                    }.frame(height: 29)
                }.frame(width: 163, alignment: .leading)
                Rectangle().fill(rule).frame(width: 1, height: 42)
                VStack(alignment: .leading, spacing: 6) {
                    Text("显存总用量 · GiB").font(.caption).foregroundStyle(muted)
                    Text(model.sample.memory).font(.system(size: 20, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.65)
                        .foregroundStyle(lilac).frame(height: 29)
                }.padding(.leading, 20)
                Spacer(minLength: 0)
            }.monospacedDigit().frame(height: 73).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 0) { ForEach(model.sample.cards) { Card(gpu: $0) } }
            }.frame(height: model.cardAreaHeight)
            HStack(spacing: 9) {
                Text("更新于 " + model.updated.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second()))
                    .font(.caption).monospacedDigit().foregroundStyle(muted)
                Spacer()
                Menu {
                    ForEach([2, 5, 10, 30, 60], id: \.self) { n in
                        Button { model.interval = n } label: {
                            if model.interval == n { Label("每 \(n) 秒", systemImage: "checkmark") }
                            else { Text("每 \(n) 秒") }
                        }
                    }
                } label: { Text("每 \(model.interval) 秒") }.menuStyle(.borderlessButton).fixedSize()
                IconButton(icon: "arrow.clockwise", hint: "立即刷新", active: model.refreshing) { model.refresh() }.disabled(model.refreshing)
            }.frame(height: 55)
        }.padding(.horizontal, 18)
    }
}
