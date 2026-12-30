// SPDX-License-Identifier: GPL-3.0-only
import AppKit

let primary: Object = ["windowDurationMins": 10080, "usedPercent": 75, "resetsAt": 1735000000]
let secondary: Object = ["windowDurationMins": 300, "usedPercent": 12.5, "resetsAt": 601]
let bucket: Object = ["secondary": secondary, "primary": primary]
let quota = Quota.parse(["rateLimitsByLimitId": ["other": Object(), "CoDeX": bucket]])
precondition(quota.five_hour.remaining == 87.5 && quota.weekly.remaining == 25)
precondition(quota.five_hour.countdown(now: 0) == "0:11")
precondition(quota.five_hour.countdown(now: 601) == "0:00")
precondition(quota.weekly.date().count == 5)
precondition(Quota.parse(["rateLimits": bucket]).weekly.remaining == 25)
let other = Quota.parse(["rateLimitsByLimitId": ["other": bucket], "rateLimits": bucket])
precondition(other.weekly.remaining == nil && other.five_hour.remaining == nil)
let bad = Quota.parse(["primary": ["windowDurationMins": 300, "usedPercent": false, "resetsAt": 1.5],
                       "secondary": ["windowDurationMins": 360, "usedPercent": 33]])
precondition(bad.five_hour.remaining == nil && bad.five_hour.countdown(now: 0) == "--:--")
precondition(bad.weekly.percentage == "—" && bad.weekly.date() == "--.--")
precondition(batteryColor(19) == 0xe05a55 && batteryColor(20) == 0xc28a22)
precondition(batteryColor(50) == 0xc28a22 && batteryColor(51) == 0x248566)
precondition(batteryColor(nil) == 0x98a2ad)
precondition((try? codexURL(environment: ["CODEX_BIN": "/missing/codex"])) == nil)
let small = NSRect(x: -1280, y: 60, width: 1280, height: 680)
let laptop = NSRect(x: 0, y: 93, width: 1470, height: 830)
let large = NSRect(x: 0, y: 0, width: 2560, height: 1380)
for (bounds, width) in [(small, 48), (laptop, 54), (large, 64)] {
    let frame = SizeChoice.automatic.frame(at: NSPoint(x: 5000, y: -800), in: bounds)
    precondition(bounds.contains(frame))
    precondition(frame.width == CGFloat(width) && frame.height == CGFloat(width * 2))
}
let prefs = Preferences(origin: small.origin, dark: true, size: 48)
let data = try JSONEncoder().encode(prefs)
let restored = try JSONDecoder().decode(Preferences.self, from: data)
precondition(restored.origin == prefs.origin && restored.dark && restored.size == 48)
print("Quota, sizing, screen bounds and preferences OK")

if CommandLine.arguments.contains("--ui") {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let demo = App(demo: true)
    application.delegate = demo
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        let panel = demo.panel
        let view = demo.widget
        precondition(panel.isVisible && panel.level == .floating && !panel.hidesOnDeactivate)
        precondition(panel.frame.size == view.bounds.size && view.quota?.weekly.remaining == 80)
        precondition(panel.screen!.visibleFrame.contains(panel.frame))
        print("Screen:", panel.screen!.visibleFrame, "Window:", panel.frame, "Retina:", panel.backingScaleFactor)
        let initial = panel.frame
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/window.png"))
        demo.toggleDark()
        precondition(view.dark)
        panel.setFrameOrigin(NSPoint(x: -100000, y: -100000))
        view.onDrop?()
        precondition(panel.screen!.visibleFrame.contains(panel.frame))
        for choice in SizeChoice.allCases {
            let menu = view.menu!.items[2].submenu!
            menu.performActionForItem(at: menu.indexOfItem(withTag: choice.rawValue))
            let width = choice.rawValue == 0 ? initial.width : CGFloat(choice.rawValue)
            precondition(panel.frame.width == width && view.bounds.height == width * 2)
        }
        print("Demo window, theme, drop and menu sizes OK")
        demo.quit()
    }
    application.run()
}
