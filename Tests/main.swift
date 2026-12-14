import Foundation

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ label: String) {
    guard condition() else { fatalError(label) }
    checks += 1
}

let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }
func file(_ name: String, _ content: String) throws {
    try content.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
}
try file("config", """
   Host lab-01 lab-02  # training
Host *.school * !other
INCLUDE *.conf
Host=lab-01
Host "compute"
""")
try file("cluster.conf", "Include config\nHost lab-03\n")
check(SSHConfig.hosts(at: dir.appendingPathComponent("config").path) == ["lab-01","lab-02","lab-03","compute"], "aliases, globs, include cycle")
for bad in ["", "-oProxyCommand=cmd", "a b", "user@-o", "a@b@c", "u@", "u;echo", "$(pwd)", "a\nb"] {
    check(Target(bad) == nil, "invalid destination")
}
for bad in ["0","65536","abc","-1"] { check(Target("lab", port: bad) == nil, "invalid port") }
let target = Target("u@lab.example", port: "2222")!
let args = Session.arguments(target)
check(args.suffix(5) == ["-p","2222","--",target.host, Session.query], "separate argv")
check(Target("user@2001:db8::1") != nil, "IPv6 address")
check(GPU("unexpected message") == nil, "ignore unrelated stdout")
let missing = GPU("0, NVIDIA GPU, [N/A], N/A, 0, 30, [Not Supported]")!
check(missing.load == nil && missing.power == nil && missing.memoryRatio == nil, "unsupported sensors")
check(Sample(cards: [missing]).average == nil, "unknown average")
check(Sample(cards: [missing]).memory == "—", "unknown aggregate")
check(GPU("1, NVIDIA GPU, inf, NaN, 0, -1, 11")?.load == nil, "nonfinite values")
let row = "1, GPU-b, NVIDIA Test B, 0, 2048, 8192, 39, 22.5"
let other = "0, GPU-a, NVIDIA Test A, 90, 4096, 8192, 65, 208.4"
try file("nvidia-smi", """
#!/bin/sh
if [ "$1" = "--query-compute-apps=gpu_uuid,pid,used_gpu_memory" ]; then
  echo "GPU-b, 201, 2048"
  echo "GPU-a, 201, 1024"
  echo "GPU-a, 202, 2048"
  echo "GPU-a, 203, 1024"
  exit 0
fi
[ "$1" = "--query-gpu=index,uuid,name,utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw" ] || exit 2
[ "$2" = "--format=csv,noheader,nounits" ] || exit 3
echo '\(row)'
echo '\(other)'
""")
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.appendingPathComponent("nvidia-smi").path)
try file("ps", """
#!/bin/sh
[ "$1" = "-p" ] && [ "$2" = "201,202,203" ] || exit 1
echo " 201 alice"
echo " 202 alice"
echo " 203 bob"
""")
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.appendingPathComponent("ps").path)
let shell = Process(), out = Pipe(), input = Pipe()
shell.executableURL = URL(fileURLWithPath: "/bin/sh")
shell.arguments = ["-c", Session.query]
shell.environment = ["PATH": dir.path + ":/usr/bin:/bin"]
shell.standardOutput = out
shell.standardInput = input
try shell.run()
try input.fileHandleForWriting.write(contentsOf: Data("poll\npoll\n".utf8))
try input.fileHandleForWriting.close()
let bytes = out.fileHandleForReading.readDataToEndOfFile()
shell.waitUntilExit()
check(shell.terminationStatus == 0, "shell loop")
let session = Session()
var samples = [Sample]()
session.onSample = { samples.append($0) }
var failure: MonitorError?
session.onError = { failure = $0 }
session.receive(Data("welcome\n".utf8))
for byte in bytes { session.receive(Data([byte])) }
check(samples.count == 2, "two polls over one session, split packets")
check(samples[0].cards.map(\.id) == [0,1], "stable ordering")
check(samples[0].average == 45, "average")
check(samples[0].cards[0].memoryRatio == 0.5, "VRAM ratio")
check(samples[0].cards[1].memoryText == "2.0 / 8.0 GiB", "MiB to GiB")
check(samples[0].cards[1].power == 22.5, "power")
check(samples[0].memory == "6.0 / 16.0", "combined memory")
session.receive(Data())
check(failure != nil, "disconnect on EOF")
session.receive(bytes)
check(samples.count == 2, "discard late packets")
let broken = Session()
broken.onError = { failure = $0 }
broken.receive(Data("__GW_BEGIN__\nsh: nvidia-smi: command not found\n__GW_END__127\n".utf8))
check(failure?.message.contains("找不到") == true, "missing driver")
check(MonitorError("Permission denied (publickey)").message.contains("身份验证"), "authentication")
check(MonitorError("Host key verification failed").message.contains("指纹"), "host verification")
let owners = samples[0].cards[0].owners
check(owners.map(\.name) == ["alice","bob"], "sort owners by total VRAM")
check(owners.first?.count == 2 && owners.first?.memory == 3072, "grouping processes per card")
check(samples[0].cards[1].owners.first?.memory == 2048, "same PID on two GPUs")
let hidden = Sample(lines: [row, "__GW_APPS__", "GPU-b, 200, [N/A]", "__GW_USERS__"])
check(hidden.cards[0].owners.first?.label == "用户不可见 · PID 200", "unknown owner")
check(hidden.cards[0].owners.first?.memory == nil, "unknown memory")
check(Sample(lines: [row]).cards[0].ownerStatus == "进程信息不可用", "unsupported process query")
check(Sample(lines: [row,"__GW_APPS__","__GW_USERS__"]).cards[0].ownerStatus == "未检测到计算进程", "empty response")

// Two simultaneous local subprocesses. No SSH or network access.
try file("mock-ssh", #"""
#!/bin/sh
while [ "$1" != "--" ]; do shift; done
case "$2" in
    demo-a) gpu=10 ;;
    demo-b) gpu=90 ;;
    *) exit 1 ;;
esac
while read -r line; do
    echo __GW_BEGIN__
    echo "0, GPU-demo, NVIDIA Test, $gpu, 1024, 4096, 50, 90"
    echo __GW_END__0
done
"""#)
let mock = dir.appendingPathComponent("mock-ssh")
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: mock.path)
func demo(_ name: String) -> Monitor {
    let monitor = Monitor { Session(executable: mock) }
    monitor.manual = true
    monitor.address = name
    monitor.connect()
    return monitor
}
func waitFor(_ done: () -> Bool) {
    let timeout = Date().addingTimeInterval(5)
    while !done(), Date() < timeout { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
}
let a = demo("demo-a"), b = demo("demo-b")
waitFor { a.phase == .live && b.phase == .live }
check(a.sample.average == 10 && b.sample.average == 90, "two independent connections")
a.interval = 30
check(b.interval == 5, "independent refresh rates")
a.disconnect()
b.refresh()
waitFor { b.history.count >= 2 }
check(a.phase == .picker && b.phase == .live && b.history == [90,90], "disconnecting one preserves the other")
b.disconnect()
print("Passed \(checks) checks (offline)")
