// SPDX-License-Identifier: GPL-3.0-only
import AppKit

let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("codex-quota-float", isDirectory: true)

func acquireLock() throws -> Bool {
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    let fd = open(support.appendingPathComponent("instance.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
    if flock(fd, LOCK_EX | LOCK_NB) == 0 { return true } // Held for the lifetime of this process.
    let busy = errno == EWOULDBLOCK
    close(fd)
    if !busy { throw CocoaError(.fileWriteUnknown) }
    return false
}

struct Preferences: Codable {
    var origin: NSPoint?
    var dark = false
    var size = 0
}

final class App: NSObject, NSApplicationDelegate {
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    let widget = Widget()
    private let settingsURL = support.appendingPathComponent("settings.json")
    private var prefs = Preferences()
    private let demo: Bool
    private var worker: BlockOperation?
    private let queue = OperationQueue()
    private var timer: Timer?
    private var saveFailed = false

    init(demo: Bool) {
        self.demo = demo
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !demo, let data = try? Data(contentsOf: settingsURL),
           let saved = try? JSONDecoder().decode(Preferences.self, from: data) {
            prefs = saved
        }
        panel.title = "Codex 额度悬浮球"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = widget
        widget.dark = prefs.dark
        widget.onDrop = { [weak self] in
            self?.layout()
            self?.save()
        }
        layout(restoring: true)
        panel.orderFrontRegardless()
        if demo { widget.quota = .demo(now: Date().timeIntervalSince1970) }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh),
            name: NSWorkspace.didWakeNotification, object: nil)
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) { layout() }

    private func layout(restoring: Bool = false) {
        guard let main = NSScreen.main else { return }
        let point = restoring ? prefs.origin : panel.frame.origin
        let origin = point ?? NSPoint(x: main.visibleFrame.minX + 2, y: main.visibleFrame.minY + 66)
        let center = NSPoint(x: origin.x + 27, y: origin.y + 54)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? main
        let choice = SizeChoice(rawValue: prefs.size) ?? .automatic
        panel.setFrame(choice.frame(at: origin, in: screen.visibleFrame), display: true)
        widget.needsDisplay = true
    }

    private func save() {
        defer { update() }
        guard !demo else { return }
        prefs.origin = panel.frame.origin
        do {
            try JSONEncoder().encode(prefs).write(to: settingsURL, options: .atomic)
            saveFailed = false
        } catch { saveFailed = true }
    }

    @objc func refresh() {
        guard !demo, worker == nil else { update(); return }
        let operation = BlockOperation()
        worker = operation
        update()
        operation.addExecutionBlock { [weak operation, weak self] in
            guard let operation, !operation.isCancelled else { return }
            let result = Result { try readQuota(cancelled: { operation.isCancelled }) }
            DispatchQueue.main.async {
                guard let app = self, !operation.isCancelled else { return }
                app.worker = nil
                switch result {
                case .success(let quota):
                    app.widget.quota = quota
                    app.widget.problem = nil
                case .failure(let error):
                    app.widget.problem = (error as? QueryError) ?? .invalid
                }
                app.update()
            }
        }
        queue.addOperation(operation)
    }

    private func update() {
        var lines = [demo ? "Codex 额度余量（示例数据）" : "Codex 额度余量"]
        if let q = widget.quota {
            for (label, item) in [("5 小时", q.five_hour), ("每周", q.weekly)] {
                lines.append("\(label)：\(item.percentage)   重置：\(item.date("MM-dd HH:mm"))")
            }
            lines.append("更新：" + Window(resets_at: Int(q.fetched_at)).date("HH:mm:ss"))
        }
        if let problem = widget.problem {
            if widget.quota != nil { lines.append("刷新失败，灰色数字为上次读数。") }
            lines.append(problem.rawValue)
        }
        if worker != nil { lines.append("正在刷新…") }
        if saveFailed { lines.append("无法保存窗口设置。") }
        lines.append("拖动调整位置 · 右键打开菜单")
        widget.toolTip = lines.joined(separator: "\n")
        widget.needsDisplay = true

        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        add("立即刷新", #selector(refresh)).isEnabled = !demo && worker == nil
        add("深色外观", #selector(toggleDark)).state = widget.dark ? .on : .off
        let sizes = NSMenu()
        for choice in SizeChoice.allCases {
            let item = sizes.addItem(withTitle: choice.title, action: #selector(chooseSize(_:)), keyEquivalent: "")
            item.target = self
            item.tag = choice.rawValue
            item.state = choice.rawValue == prefs.size ? .on : .off
        }
        menu.addItem(withTitle: "悬浮球大小", action: nil, keyEquivalent: "").submenu = sizes
        menu.addItem(.separator())
        add("退出悬浮球", #selector(quit)).keyEquivalent = "q"
        widget.menu = menu
    }

    @objc func toggleDark() {
        prefs.dark.toggle()
        widget.dark = prefs.dark
        save()
    }

    @objc func chooseSize(_ sender: NSMenuItem) {
        prefs.size = sender.tag
        layout()
        save()
    }

    @objc func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        worker?.cancel()
        queue.waitUntilAllOperationsAreFinished()
    }
}
