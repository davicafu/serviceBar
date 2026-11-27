import Foundation

struct Service: Decodable {
    let name: String
    let label: String
    let url: String?
    let health: String?
    let log: String?
}

private struct Config: Decodable { let services: [Service] }

let configPath = ("~/.config/servicebar/services.json" as NSString).expandingTildeInPath

func loadServices() -> Result<[Service], Error> {
    Result { try JSONDecoder().decode(Config.self, from: Data(contentsOf: URL(fileURLWithPath: configPath))).services }
}

enum AgentState: Equatable {
    case notLoaded
    case stopped
    case running(pid: Int32?)
    case error(String)
}

struct ServiceStatus {
    let state: AgentState
    let healthy: Bool?  // nil: the service has no health URL

    var isUp: Bool {
        if case .running = state { return healthy != false }
        return false
    }

    var summary: String {
        var s: String
        switch state {
        case .notLoaded: s = "not loaded"
        case .stopped: s = "stopped"
        case .running(let pid): s = pid.map { "running, pid \($0)" } ?? "running"
        case .error: s = "launchctl error"
        }
        switch healthy {
        case true?: s += ", healthy"
        case false?: s += ", not answering"
        case nil: break
        }
        return s
    }
}

/// Reads `launchctl print gui/<uid>/<label>`. Only top-level keys (one leading tab) count:
/// nested sections such as endpoints have their own `state` lines.
func parseAgentState(status: Int32, output: String) -> AgentState {
    if status == 113 { return .notLoaded }
    guard status == 0 else { return .error(output.trimmingCharacters(in: .whitespacesAndNewlines)) }
    var running = false
    var pid: Int32?
    for line in output.split(separator: "\n") where line.hasPrefix("\t") && !line.hasPrefix("\t\t") {
        let parts = line.dropFirst().components(separatedBy: " = ")
        guard parts.count == 2 else { continue }
        if parts[0] == "state" { running = parts[1] == "running" }
        if parts[0] == "pid" { pid = Int32(parts[1]) }
    }
    return running ? .running(pid: pid) : .stopped
}

struct CommandResult {
    let status: Int32
    let output: String
}

func run(_ path: String, _ args: [String]) -> CommandResult {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do { try process.run() } catch { return CommandResult(status: -1, output: "\(error)") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()  // read before waiting, or a full pipe blocks the child
    process.waitUntilExit()
    return CommandResult(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
}

// MARK: - launchd

private let domain = "gui/\(getuid())"

private func launchctl(_ args: String...) -> CommandResult { run("/bin/launchctl", args) }

func agentState(_ label: String) -> AgentState {
    let r = launchctl("print", "\(domain)/\(label)")
    return parseAgentState(status: r.status, output: r.output)
}

private func bootstrap(_ label: String) -> CommandResult {
    launchctl("bootstrap", domain, ("~/Library/LaunchAgents/\(label).plist" as NSString).expandingTildeInPath)
}

func startAgent(_ label: String) -> CommandResult {
    agentState(label) == .notLoaded ? bootstrap(label) : launchctl("kickstart", "\(domain)/\(label)")
}

func restartAgent(_ label: String) -> CommandResult {
    agentState(label) == .notLoaded ? bootstrap(label) : launchctl("kickstart", "-k", "\(domain)/\(label)")
}

/// Every agent has KeepAlive, so a signal is not a stop; bootout unloads it until the next login or Start.
func stopAgent(_ label: String) -> CommandResult { launchctl("bootout", "\(domain)/\(label)") }

// MARK: - health

func isHealthy(_ urlString: String, timeout: TimeInterval = 2) -> Bool {
    guard let url = URL(string: urlString) else { return false }
    let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
    let done = DispatchSemaphore(value: 0)
    var ok = false
    URLSession.shared.dataTask(with: request) { _, response, _ in
        if let http = response as? HTTPURLResponse { ok = (200..<300).contains(http.statusCode) }
        done.signal()
    }.resume()
    done.wait()
    return ok
}

/// Checks every service in parallel, so the slowest health check bounds the wait.
func statuses(for services: [Service]) -> [ServiceStatus] {
    var out = [ServiceStatus?](repeating: nil, count: services.count)
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: services.count) { i in
        let s = ServiceStatus(state: agentState(services[i].label), healthy: services[i].health.map { isHealthy($0) })
        lock.lock()
        out[i] = s
        lock.unlock()
    }
    return out.map { $0! }
}
