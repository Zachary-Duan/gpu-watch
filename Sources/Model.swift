import Foundation

struct Target: Equatable {
    let host: String
    let port: Int?

    init?(_ input: String, port portText: String = "") {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), value.utf8.count <= 512 else { return nil }
        for part in parts {
            guard !part.isEmpty, !part.hasPrefix("-"),
                  part.allSatisfy({ $0.isLetter || $0.isNumber || "._-+%:".contains($0) }) else { return nil }
        }
        let p = portText.trimmingCharacters(in: .whitespacesAndNewlines)
        if p.isEmpty { port = nil }
        else {
            guard p.allSatisfy(\.isNumber), let n = Int(p), (1...65535).contains(n) else { return nil }
            port = n
        }
        host = value
    }

    var label: String { port.map { "\(host) · \($0)" } ?? host }
}

enum SSHConfig {
    static func hosts(at path: String = NSHomeDirectory() + "/.ssh/config") -> [String] {
        var visited = Set<String>(), seen = Set<String>(), hosts = [String]()
        let base = (path as NSString).deletingLastPathComponent
        func scan(_ file: String, depth: Int) {
            guard depth < 16, visited.insert(file).inserted,
                  let source = try? String(contentsOfFile: file, encoding: .utf8) else { return }
            for line in source.split(whereSeparator: \.isNewline) {
                let text = line.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces)
                let key = text.prefix { !$0.isWhitespace && $0 != "=" }
                let fields = text.dropFirst(key.count).drop { $0.isWhitespace || $0 == "=" }
                    .split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) }
                switch key.lowercased() {
                case "host":
                    for name in fields where Target(name) != nil && seen.insert(name.lowercased()).inserted {
                        hosts.append(name)
                    }
                case "include":
                    for item in fields {
                        let expanded = (item as NSString).expandingTildeInPath
                        let pattern = expanded.hasPrefix("/") ? expanded : base + "/" + expanded
                        var paths = glob_t()
                        defer { globfree(&paths) }
                        if glob(pattern, 0, nil, &paths) == 0 {
                            for i in 0..<Int(paths.gl_pathc) {
                                if let p = paths.gl_pathv[i] { scan(String(cString: p), depth: depth + 1) }
                            }
                        }
                    }
                default: break
                }
            }
        }
        scan(path, depth: 0)
        return hosts
    }
}

struct GPUOwner: Identifiable {
    let name: String?
    let pid: Int
    var memory: Double?
    var count = 1
    var id: String { name.map { "user:" + $0 } ?? "pid:\(pid)" }
    var label: String { name ?? "用户不可见 · PID \(pid)" }
    var usage: String {
        let amount = memory.map { String(format: "%.1f GiB", $0 / 1024) } ?? "—"
        return "\(count) 进程 · " + amount
    }
}

struct GPU: Identifiable {
    var uuid = ""
    var owners: [GPUOwner] = []
    var ownerStatus = "进程信息不可用"
    let id: Int
    let name: String
    let load: Double?
    let used: Double?
    let total: Double?
    let temperature: Double?
    let power: Double?

    init?(_ row: String) {
        var f = row.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard f.count >= 7, let i = Int(f[0]), i >= 0 else { return nil }
        if f.count >= 8, f[1].hasPrefix("GPU-") {
            uuid = f.remove(at: 1)
        }
        let suffix = Array(f.suffix(5))
        func metric(_ index: Int) -> Double? {
            guard let n = Double(suffix[index]), n.isFinite, n >= 0 else { return nil }
            return n
        }
        id = i
        name = f[1..<(f.count - 5)].joined(separator: ", ").replacingOccurrences(of: "NVIDIA ", with: "")
        load = metric(0).map { min(100, $0) }
        used = metric(1)
        total = metric(2).flatMap { $0 > 0 ? $0 : nil }
        temperature = metric(3)
        power = metric(4)
    }

    var memoryRatio: Double? {
        guard let used, let total else { return nil }
        return min(1, used / total)
    }

    var memoryText: String {
        guard let used, let total else { return "—" }
        return String(format: "%.1f / %.1f GiB", used / 1024, total / 1024)
    }
}

struct Sample {
    let cards: [GPU]
    init(cards: [GPU]) { self.cards = cards }

    init(lines: [String]) {
        let metrics = lines.prefix { !$0.hasPrefix("__GW_") }
        var cards = metrics.compactMap(GPU.init).sorted { $0.id < $1.id }
        guard let start = lines.firstIndex(of: "__GW_APPS__"),
              let end = lines.firstIndex(of: "__GW_USERS__"), start < end else {
            self.cards = cards
            return
        }
        var names = [Int: String]()
        for row in lines.dropFirst(end + 1) {
            let f = row.split(whereSeparator: \.isWhitespace)
            if f.count == 2, let pid = Int(f[0]) { names[pid] = String(f[1]) }
        }
        var byID = [String: [String: GPUOwner]]()
        var incomplete = false
        for row in lines[(start + 1)..<end] {
            let f = row.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard f.count == 3, let pid = Int(f[1]), pid > 0,
                  cards.contains(where: { $0.uuid == f[0] }) else {
                incomplete = true
                continue
            }
            let memory = Double(f[2]).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            var owner = GPUOwner(name: names[pid], pid: pid, memory: memory)
            if let previous = byID[f[0]]?[owner.id] {
                owner.count += previous.count
                if let a = previous.memory, let b = memory { owner.memory = a + b }
                else { owner.memory = nil }
            }
            byID[f[0], default: [:]][owner.id] = owner
        }
        for index in cards.indices {
            let uuid = cards[index].uuid
            guard !uuid.isEmpty else { continue }
            cards[index].ownerStatus = incomplete ? "部分进程无法匹配" : "未检测到计算进程"
            if let owners = byID[uuid] {
                cards[index].owners = owners.values.sorted {
                    let a = $0.memory ?? -1, b = $1.memory ?? -1
                    return a == b ? $0.id < $1.id : a > b
                }
            }
        }
        self.cards = cards
    }

    var average: Double? {
        let values = cards.compactMap(\.load)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
    var memory: String {
        guard !cards.isEmpty, cards.allSatisfy({ $0.memoryRatio != nil }) else { return "—" }
        let used = cards.compactMap(\.used).reduce(0, +)
        let total = cards.compactMap(\.total).reduce(0, +)
        return String(format: "%.1f / %.1f", used / 1024, total / 1024)
    }
    static func percent(_ value: Double?) -> String {
        value.map { String(format: "%.0f%%", $0) } ?? "—"
    }
}

struct MonitorError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ detail: String) {
        let raw = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = raw.lowercased()
        switch lower {
        case _ where lower.contains("host key verification failed") || lower.contains("host key is known") || lower.contains("host identification has changed"):
            message = "主机密钥未通过验证。请先在终端用 ssh 连接，核对服务器指纹后再重试。"
        case _ where lower.contains("permission denied") || lower.contains("authentication failed"):
            message = "SSH 身份验证失败。请检查用户名、密码或密钥，确认可在终端登录。"
        case _ where lower.contains("not found") && lower.contains("nvidia-smi"):
            message = "远端找不到 nvidia-smi。请检查 NVIDIA 驱动及非交互式 SSH 的 PATH。"
        case _ where lower.contains("no devices were found"):
            message = "远端未检测到可用的 NVIDIA GPU。"
        case _ where lower.contains("could not resolve hostname"):
            message = "无法解析主机名。请检查 SSH 别名、地址及网络。"
        case _ where lower.contains("timed out") || lower.contains("timeout"):
            message = "连接超时。请检查网络、VPN 和 SSH 端口。"
        case _ where lower.contains("connection refused"):
            message = "远端拒绝连接。请检查 SSH 服务及端口。"
        case _ where raw.isEmpty:
            message = "SSH 连接已断开。"
        default: message = String(raw.suffix(360))
        }
    }
}
