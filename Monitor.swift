// Swift Quit KO — modified 2026-12-26. GPL-3.0.
import AppKit
import ApplicationServices

func systemWindowCount(_ pid: pid_t) -> Int? {
    // Include off-screen windows. Never read window titles or capture screen images.
    guard let rows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]],
          !rows.isEmpty else { return nil }
    var count = 0
    for row in rows {
        guard let owner = row[kCGWindowOwnerPID as String] as? Int32 else { return nil }
        if owner != pid { continue }
        guard let layer = row[kCGWindowLayer as String] as? Int else { return nil }
        if layer == 0 { count += 1 }
    }
    return count
}

private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
    return result
}

private func receive(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString,
                     _ context: UnsafeMutableRawPointer?) {
    // All observers run on the main run loop. No unmanaged object pointers survive removal.
    Monitor.shared.receive(observer, element, notification as String)
}

final class Monitor {
    static let shared = Monitor()
    private var watches: [pid_t: Watch] = [:]
    private var rules = Rules()
    private var active = false
    var report: (String) -> Void = { _ in }

    func configure(_ rules: Rules, trusted: Bool) {
        watches.removeAll()
        self.rules = rules
        active = trusted && rules.enabled
        if active { rescan() }
    }

    func rescan() {
        guard active else { return }
        watches = watches.filter { !$0.value.app.isTerminated }
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            if watches[pid] == nil { attach(app) }
        }
    }

    func attach(_ app: NSRunningApplication) {
        guard active, app.activationPolicy == .regular, app.isFinishedLaunching,
              !app.isTerminated, let id = app.bundleIdentifier, rules.allows(id),
              app != NSRunningApplication.current else { return }
        let pid = app.processIdentifier
        if let watch = watches[pid], watch.app == app {
            watch.syncWindows()
            return
        }
        if let watch = Watch(app, delay: rules.delay, report: report) {
            watches[pid] = watch
            watch.syncWindows()
        } else {
            report("\(app.localizedName ?? id) · 창 감지 연결 실패")
        }
    }

    func detach(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        if watches[pid]?.app == app { watches.removeValue(forKey: pid) }
    }

    fileprivate func receive(_ observer: AXObserver, _ element: AXUIElement, _ name: String) {
        watches.values.first { CFEqual($0.observer, observer) }?.handle(element, name)
    }
}

private final class Watch {
    let app: NSRunningApplication
    let observer: AXObserver
    private let root: AXUIElement
    private let delay: Int
    private let report: (String) -> Void
    private var tracked: [AXUIElement] = []
    private var attempt = CloseAttempt()
    private var name: String { app.localizedName ?? app.bundleIdentifier ?? "앱" }

    init?(_ app: NSRunningApplication, delay: Int, report: @escaping (String) -> Void) {
        let pid = app.processIdentifier
        var handle: AXObserver?
        guard AXObserverCreate(pid, receive, &handle) == .success, let handle else { return nil }
        self.app = app
        self.delay = delay
        self.report = report
        root = AXUIElementCreateApplication(pid)
        observer = handle
        AXUIElementSetMessagingTimeout(root, 0.35)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        for event in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification,
                      kAXMainWindowChangedNotification] {
            AXObserverAddNotification(observer, root, event as CFString, nil)
        }
    }

    deinit {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func windows() -> [AXUIElement]? {
        attribute(root, kAXWindowsAttribute) as? [AXUIElement]
    }

    func syncWindows() {
        guard !app.isTerminated, let windows = windows() else { return }
        if !windows.isEmpty { attempt.reset() }
        for window in windows where !tracked.contains(where: { CFEqual($0, window) }) {
            AXUIElementSetMessagingTimeout(window, 0.35)
            guard attribute(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { continue }
            let result = AXObserverAddNotification(observer, window, kAXUIElementDestroyedNotification as CFString, nil)
            if result == .success || result == .notificationAlreadyRegistered {
                tracked.append(window)
            } else {
                report("\(name) · 창 닫기 알림 미지원")
            }
        }
    }

    func handle(_ element: AXUIElement, _ notification: String) {
        if notification == kAXUIElementDestroyedNotification {
            guard let index = tracked.firstIndex(where: { CFEqual($0, element) }) else { return }
            tracked.remove(at: index)
            attempt.reset()
            let token = attempt.generation
            let deadline = DispatchTime.now() + .seconds(delay)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.verify(token, deadline: deadline, stage: .initial)
            }
        } else {
            if notification == kAXWindowCreatedNotification { attempt.reset() }
            syncWindows()
            if notification == kAXWindowCreatedNotification {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.syncWindows() }
            }
        }
    }

    private enum Stage { case initial, retry, final }

    private func verify(_ token: Int, deadline: DispatchTime, stage: Stage) {
        guard token == attempt.generation, !app.isTerminated, !app.isHidden,
              app.activationPolicy == .regular, AXIsProcessTrusted() else { return }
        let accessible = windows()?.count
        let state = WindowCheck.evaluate(accessible: accessible, system: systemWindowCount(app.processIdentifier))
        // WindowServer can retain a closing window for the duration of the animation.
        if stage == .initial && accessible == 0 && state == .remaining {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.verify(token, deadline: deadline, stage: .retry)
            }
            return
        }
        let ready = attempt.check(token, state)
        guard state == .empty else {
            report(name + (state == .unknown ? " · 창 조회 실패로 유지" : " · 남은 창이 있어 유지"))
            return
        }
        if stage != .final {
            DispatchQueue.main.asyncAfter(deadline: max(deadline, .now() + 0.2)) { [weak self] in
                self?.verify(token, deadline: deadline, stage: .final)
            }
        } else if ready && !app.isTerminated && !app.isHidden {
            report(name + (app.terminate() ? " · 종료 요청 전송" : " · 종료 요청 실패"))
        }
    }
}
