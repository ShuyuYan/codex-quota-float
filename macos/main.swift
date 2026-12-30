// SPDX-License-Identifier: GPL-3.0-only
import AppKit

signal(SIGPIPE, SIG_IGN)
let args = Array(CommandLine.arguments.dropFirst())
do {
    switch args.first {
    case "--version": print("Codex Quota Float " + version)
    case "--status": print(try acquireLock() ? #"{"running":false}"# : #"{"running":true}"#)
    case "--check":
        print(String(decoding: try JSONEncoder().encode(readQuota()), as: UTF8.self))
    case "--render" where args.count == 2:
        _ = NSApplication.shared
        try renderPreview(to: URL(fileURLWithPath: args[1]))
    case nil, "--demo":
        guard try acquireLock() else { exit(0) }
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = App(demo: args.first == "--demo")
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    default:
        print("CodexQuotaFloat [--demo | --check | --status | --render FILE | --version]")
        if args.first != "--help" { exit(2) }
    }
} catch {
    fputs(((error as? QueryError)?.rawValue ?? "无法读写本地文件。") + "\n", stderr)
    exit(1)
}
