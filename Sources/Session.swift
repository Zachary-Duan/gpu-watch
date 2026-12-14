import Foundation

// Only the fixed script goes to the remote shell. The destination is an argv element.
final class Session {
    static let query = #"""
    export LC_ALL=C
    while IFS= read -r request; do
      printf '%s\n' '__GW_BEGIN__'
      nvidia-smi --query-gpu=index,uuid,name,utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw --format=csv,noheader,nounits 2>&1
      rc=$?
      if [ "$rc" -eq 0 ] && apps=$(nvidia-smi --query-compute-apps=gpu_uuid,pid,used_gpu_memory --format=csv,noheader,nounits 2>/dev/null); then
        printf '\n__GW_APPS__\n%s\n__GW_USERS__\n' "$apps"
        if [ -n "$apps" ]; then
          pids=$(printf '%s\n' "$apps" | awk -F, '{gsub(/ /,"",$2); if ($2 ~ /^[0-9]+$/ && !seen[$2]++) {printf "%s%s", sep, $2; sep=","}}')
          if [ -n "$pids" ]; then
            ps -p "$pids" -o pid= -o user:64= 2>/dev/null
          fi
        fi
      fi
      printf '\n__GW_END__%s\n' "$rc"
    done
    """#

    static func arguments(_ target: Target) -> [String] {
        var argv = ["-T", "-S", "none", "-o", "ControlMaster=no", "-o", "ConnectTimeout=10",
                    "-o", "ServerAliveInterval=10", "-o", "ServerAliveCountMax=2",
                    "-o", "StrictHostKeyChecking=yes", "-o", "UpdateHostKeys=no",
                    "-o", "ClearAllForwardings=yes", "-o", "ForwardAgent=no", "-o", "ForwardX11=no",
                    "-o", "PermitLocalCommand=no", "-o", "NumberOfPasswordPrompts=1"]
        if let port = target.port { argv += ["-p", String(port)] }
        return argv + ["--", target.host, query]
    }

    private let executable: URL
    init(executable: URL = URL(fileURLWithPath: "/usr/bin/ssh")) {
        self.executable = executable
    }
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var buffer = Data()
    private var diagnostic = ""
    private var rows: [String]?
    private var deadline: Timer?
    private var pending = false
    private var closed = false
    var onSample: ((Sample) -> Void)?
    var onError: ((MonitorError) -> Void)?

    func start(_ target: Target) {
        process.executableURL = executable
        process.arguments = Self.arguments(target)
        var env = ProcessInfo.processInfo.environment
        if let binary = Bundle.main.executablePath {
            env["SSH_ASKPASS"] = binary
            env["SSH_ASKPASS_REQUIRE"] = "force"
            env["GPU_WATCH_PROMPT"] = target.label
            env["DISPLAY"] = env["DISPLAY"] ?? ":0"
        }
        process.environment = env
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        do { try process.run() } catch { fail(error.localizedDescription); return }
        let reader = output.fileHandleForReading
        DispatchQueue.global(qos: .utility).async { [weak self] in
            while true {
                let data = reader.availableData
                DispatchQueue.main.async { [weak self] in self?.receive(data) }
                if data.isEmpty { break }
            }
        }
        request(initial: true)
    }

    func request(initial: Bool = false) {
        guard !closed, !pending else { return }
        pending = true
        timeout(after: initial ? 100 : 18)
        do { try input.fileHandleForWriting.write(contentsOf: Data("poll\n".utf8)) }
        catch { fail("SSH 连接已断开。") }
    }

    private func timeout(after seconds: TimeInterval) {
        deadline?.invalidate()
        deadline = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.fail("等待服务器响应超时。请检查 SSH 连接及远端 GPU 驱动。")
        }
    }

    func receive(_ data: Data) {
        guard !closed else { return }
        if data.isEmpty {
            fail(diagnostic + String(decoding: buffer, as: UTF8.self))
            return
        }
        buffer.append(data)
        guard buffer.count < 1_048_576 else { fail("远端输出过长。"); return }
        while !closed, let end = buffer.firstIndex(of: 10) {
            let line = String(decoding: buffer[..<end], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            buffer.removeSubrange(...end)
            if line.isEmpty { continue }
            if line == "__GW_BEGIN__" {
                rows = []
                diagnostic = ""
                timeout(after: 18)
            } else if line.hasPrefix("__GW_END__"), let lines = rows {
                pending = false
                deadline?.invalidate()
                rows = nil
                let sample = Sample(lines: lines)
                let cards = sample.cards
                guard line == "__GW_END__0", !cards.isEmpty, Set(cards.map(\.id)).count == cards.count else {
                    fail(lines.isEmpty ? "远端未返回 GPU 数据。" : lines.joined(separator: "\n"))
                    return
                }
                onSample?(sample)
            } else if rows != nil {
                guard (rows?.count ?? 0) < 8192, line.utf8.count <= 8192 else { fail("远端返回的数据异常。"); return }
                rows?.append(line)
            } else {
                diagnostic = String((diagnostic + line + "\n").suffix(2048))
            }
        }
    }

    private func fail(_ message: String) {
        stop()
        onError?(MonitorError(message))
    }

    func stop() {
        guard !closed else { return }
        closed = true
        deadline?.invalidate()
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }

    deinit { stop() }
}
