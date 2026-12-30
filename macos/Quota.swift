// SPDX-License-Identifier: GPL-3.0-only
import Foundation

let version = "1.2.0"
typealias Object = [String: Any]

struct Window: Codable {
    var remaining: Double?
    var resets_at: Int?

    var percentage: String {
        remaining.map { String(format: "%.0f%%", $0) } ?? "—"
    }

    func countdown(now: TimeInterval) -> String {
        guard let reset = resets_at else { return "--:--" }
        let minutes = Int(ceil(max(0, Double(reset) - now) / 60))
        return String(format: "%ld:%02ld", minutes / 60, minutes % 60)
    }

    func date(_ format: String = "MM.dd") -> String {
        guard let reset = resets_at, reset > 0 else { return "--.--" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: Date(timeIntervalSince1970: Double(reset)))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(remaining, forKey: .remaining)
        try container.encode(resets_at, forKey: .resets_at)
    }
}

private func number(_ value: Any?) -> Double? {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
          n.doubleValue.isFinite else { return nil }
    return n.doubleValue
}

struct Quota: Encodable {
    let fetched_at: TimeInterval
    let five_hour: Window
    let weekly: Window

    static func demo(now: TimeInterval) -> Quota {
        Quota(fetched_at: now, five_hour: Window(remaining: 68, resets_at: Int(now) + 207 * 60),
              weekly: Window(remaining: 80, resets_at: Int(now) + 5 * 86400))
    }

    // Match the original reader: never substitute a different named product.
    private static func bucket(_ raw: Object) -> Object {
        if let buckets = raw["rateLimitsByLimitId"] as? Object, !buckets.isEmpty {
            if let match = buckets.first(where: { $0.key.lowercased() == "codex" }) {
                return match.value as? Object ?? [:]
            }
            for case let item as Object in buckets.values {
                let id = (item["limitId"] ?? item["rateLimitId"]) as? String
                if id?.lowercased() == "codex" { return item }
            }
            return [:]
        }
        let legacy = raw["rateLimits"] as? Object ?? raw
        if let id = (legacy["limitId"] ?? legacy["rateLimitId"]) as? String,
           id.lowercased() != "codex" { return [:] }
        return legacy
    }

    static func parse(_ raw: Object) -> Quota {
        let bucket = bucket(raw)
        func window(_ duration: Double) -> Window {
            for key in ["primary", "secondary"] {
                guard let item = bucket[key] as? Object,
                      number(item["windowDurationMins"]) == duration else { continue }
                let used = number(item["usedPercent"])
                let reset = number(item["resetsAt"]).flatMap { Int(exactly: $0) }
                return Window(remaining: used.map { min(100, max(0, 100 - $0)) },
                              resets_at: reset.flatMap { $0 >= 0 ? $0 : nil })
            }
            return Window()
        }
        return Quota(fetched_at: Date().timeIntervalSince1970, five_hour: window(300), weekly: window(10080))
    }
}

enum QueryError: String, Error {
    case missing = "未找到 Codex，请安装 Codex 或指定 CODEX_BIN。"
    case start = "无法启动 Codex 额度服务。"
    case timeout = "读取 Codex 额度超时，请稍后重试。"
    case interrupted = "Codex 额度服务提前结束，请检查安装。"
    case invalid = "Codex 返回了无效的额度数据。"
    case login = "无法读取额度，请确认已通过 ChatGPT 账号登录并检查网络。"
}

func codexURL(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> URL {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let paths: [String]
    if let override = [environment["CODEX_BIN"], environment["CODEX_CLI_PATH"]]
        .compactMap({ $0 }).first(where: { !$0.isEmpty }) {
        paths = [(override as NSString).expandingTildeInPath]
    } else {
        let dirs = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let apps = ["/Applications", home + "/Applications"].flatMap { folder in
            [folder + "/Codex.app/Contents/Resources/codex",
             folder + "/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"]
        }
        paths = (dirs.filter { $0.hasPrefix("/") } + ["/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin"])
            .map { $0 + "/codex" } + apps
    }
    for path in paths {
        var directory: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &directory),
           !directory.boolValue, FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
    }
    throw QueryError.missing
}

// One short-lived app-server per refresh. Only return normalized data or fixed errors.
func readQuota(timeout: Double = 15, cancelled: () -> Bool = { false }) throws -> Quota {
    let child = Process()
    child.executableURL = try codexURL()
    child.arguments = ["app-server"]
    child.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = (environment["PATH"] ?? "/usr/bin:/bin") + ":/opt/homebrew/bin:/usr/local/bin"
    child.environment = environment
    let input = Pipe(), output = Pipe()
    child.standardInput = input
    child.standardOutput = output
    child.standardError = FileHandle.nullDevice
    do { try child.run() } catch { throw QueryError.start }
    defer {
        try? input.fileHandleForWriting.close()
        try? output.fileHandleForReading.close()
        if child.isRunning {
            child.terminate()
            for _ in 0..<20 {
                if !child.isRunning { break }
                usleep(20000)
            }
            if child.isRunning { kill(child.processIdentifier, SIGKILL) }
        }
        child.waitUntilExit()
    }
    func send(_ request: Object) throws {
        var message = request
        message["jsonrpc"] = "2.0"
        do {
            var bytes = try JSONSerialization.data(withJSONObject: message)
            bytes.append(10)
            try input.fileHandleForWriting.write(contentsOf: bytes)
        } catch { throw QueryError.interrupted }
    }

    let client = ["name": "codex-quota-float", "title": "Codex Quota Float", "version": version]
    try send(["id": 1, "method": "initialize", "params": ["clientInfo": client]])
    let deadline = ProcessInfo.processInfo.systemUptime + timeout
    let limit = 4 * 1024 * 1024
    var fd = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
    var buffer = Data(), bytes = [UInt8](repeating: 0, count: 65536)
    var expected = 1
    while ProcessInfo.processInfo.systemUptime < deadline {
        if cancelled() { throw QueryError.interrupted }
        let status = poll(&fd, 1, 100)
        if status == 0 || (status < 0 && errno == EINTR) { continue }
        guard status > 0 else { throw QueryError.interrupted }
        let count = read(fd.fd, &bytes, bytes.count)
        guard count > 0 else { throw QueryError.interrupted }
        buffer.append(contentsOf: bytes.prefix(count))
        while let end = buffer.firstIndex(of: 10) {
            let line = buffer[..<end]
            guard line.count <= limit else { throw QueryError.invalid }
            buffer.removeSubrange(...end)
            guard let message = try? JSONSerialization.jsonObject(with: line) as? Object,
                  number(message["id"]) == Double(expected) else { continue }
            guard message["error"] == nil else { throw QueryError.login }
            guard let result = message["result"] as? Object else { throw QueryError.invalid }
            if expected == 2 { return Quota.parse(result) }
            try send(["method": "initialized"])
            try send(["id": 2, "method": "account/rateLimits/read", "params": Object()])
            expected = 2
        }
        if buffer.count > limit { throw QueryError.invalid }
    }
    throw QueryError.timeout
}
