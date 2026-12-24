import AppKit
import ServiceManagement

@main @MainActor final class AstraApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = IslandController()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    static func main() {
        let app = NSApplication.shared
        if let id = Bundle.main.bundleIdentifier,
            NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
                $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
            })
        {
            return
        }
        let delegate = AstraApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.image = CodexMark.icon
        item.button?.toolTip = "Astra Island"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        controller.start()
        if CommandLine.arguments.contains("--demo") { controller.model.preview(0) }
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let m = controller.model
        let title =
            m.paused
            ? "Paused" : m.demo ? "Preview" : m.cards.isEmpty ? "Waiting for Codex" : "\(m.cards.count) visible"
        menu.addItem(withTitle: "Astra Island  ·  " + title, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        add(menu, m.demo ? "Return to live activity" : "Preview five states", #selector(preview))
        add(menu, m.paused ? "Resume" : "Pause", #selector(pause))
        let login = SMAppService.mainApp.status
        add(menu, login == .requiresApproval ? "Allow in Login Items…" : "Launch at login", #selector(loginToggle))
        menu.items.last?.state = login == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Quit Astra Island", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }
    @objc private func preview() {
        let m = controller.model
        if m.demo {
            m.live()
        } else {
            m.preview(0)
            m.toggle(true)
        }
    }
    @objc private func pause() { controller.model.live(paused: !controller.model.paused) }
    @objc private func loginToggle() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch { NSAlert(error: error).runModal() }
    }
}
