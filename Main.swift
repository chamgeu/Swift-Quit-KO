// Swift Quit KO — modified 2026-12-26. GPL-3.0.
import SwiftUI

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private let model = Settings()
    private var item: NSStatusItem?
    private var window: NSWindow?
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let id = Bundle.main.bundleIdentifier ?? "local.syk.SwiftQuitKO"
        if let prior = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first(where: { $0 != .current && $0.isFinishedLaunching }) {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name(id + ".settings"), object: nil, userInfo: nil, deliverImmediately: true)
            _ = prior.activate()
            NSApp.terminate(nil)
            return
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(reopen(_:)),
            name: Notification.Name(id + ".settings"), object: nil)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item?.button?.image = NSImage(systemSymbolName: "xmark.rectangle", accessibilityDescription: "Swift Quit KO")
        model.changed = { [weak self] in self?.buildMenu() }
        model.restart()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(updateApp(_:)), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(reset(_:)), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(resume(_:)), name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(spaceChanged(_:)), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.model.refresh()
            Monitor.shared.rescan()
        }
        timer?.tolerance = 0.6
        if !model.trusted || (model.rules.selectedOnly && model.rules.included.isEmpty) ||
            NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue != keyAELaunchedAsLogInItem {
            openSettings()
        }
    }

    @objc private func reopen(_ note: Notification) { openSettings() }
    @objc private func reset(_ note: Notification) { Monitor.shared.configure(model.rules, trusted: false) }
    @objc private func resume(_ note: Notification) { model.restart() }
    @objc private func spaceChanged(_ note: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            for app in NSWorkspace.shared.runningApplications { Monitor.shared.attach(app) }
        }
    }

    @objc private func updateApp(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        if note.name == NSWorkspace.didTerminateApplicationNotification { Monitor.shared.detach(app) }
        else { Monitor.shared.attach(app) }
    }

    private func buildMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(withTitle: model.state, action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())
        menu.addItem(withTitle: "설정…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: model.rules.enabled ? "자동 종료 일시 정지" : "자동 종료 재개",
                     action: #selector(toggle), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Swift Quit KO 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
        item?.menu = menu
        item?.button?.toolTip = "Swift Quit KO · " + model.state
    }

    @objc private func toggle() { model.rules.enabled.toggle() }

    @objc private func openSettings() {
        if window == nil {
            let controller = NSHostingController(rootView: SettingsView(model: model))
            let panel = NSWindow(contentViewController: controller)
            panel.title = "Swift Quit KO 설정"
            panel.styleMask = [.titled, .closable, .resizable, .miniaturizable]
            panel.isReleasedWhenClosed = false
            panel.setContentSize(NSSize(width: 560, height: 640))
            panel.center()
            window = panel
        }
        model.refresh()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }
}
