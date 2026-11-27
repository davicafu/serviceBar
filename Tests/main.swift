import Foundation

// Assert-based checks: the Command Line Tools ship without XCTest.
var failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if !ok { failures += 1; print("FAIL line \(line): \(what)") }
}

let running = """
gui/501/com.readvault.app = {
\tactive count = 1
\tstate = running
\tendpoints = {
\t\t"com.example" = {
\t\t\tstate = waiting
\t\t}
\t}
\tpid = 855
}
"""
check(parseAgentState(status: 0, output: running) == .running(pid: 855), "running agent with pid")

let stopped = """
gui/501/com.bgtracking.server = {
\tstate = not running
\tlast exit code = 1
}
"""
check(parseAgentState(status: 0, output: stopped) == .stopped, "loaded agent that is not running")
check(parseAgentState(status: 113, output: "Could not find service") == .notLoaded, "exit 113 means not loaded")
check(parseAgentState(status: 5, output: " boom \n") == .error("boom"), "other exit codes are errors")

check(ServiceStatus(state: .running(pid: 1), healthy: nil).isUp, "running without health check is up")
check(ServiceStatus(state: .running(pid: 1), healthy: true).isUp, "running and healthy is up")
check(!ServiceStatus(state: .running(pid: 1), healthy: false).isUp, "running but not answering is down")
check(!ServiceStatus(state: .stopped, healthy: true).isUp, "stopped is down even if the port answers")
check(ServiceStatus(state: .running(pid: 7), healthy: false).summary == "running, pid 7, not answering", "summary text")

let decoded = try JSONDecoder().decode([String: [Service]].self, from: Data(contentsOf: URL(fileURLWithPath: "services.example.json")))
check(decoded["services"]?.map(\.label) == ["com.readvault.app", "com.bgtracking.server"], "example config decodes")
check(decoded["services"]?[1].health == "http://127.0.0.1:8000/healthz", "bgtracking health URL")
let noHealth = try JSONDecoder().decode(Service.self, from: Data(#"{"name":"x","label":"y","health":null}"#.utf8))
check(noHealth.health == nil && noHealth.url == nil, "null and missing fields decode as nil")

print(failures == 0 ? "OK" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
