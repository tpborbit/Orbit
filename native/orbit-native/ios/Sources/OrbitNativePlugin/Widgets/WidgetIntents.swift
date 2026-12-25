#if !targetEnvironment(macCatalyst)
import SwiftUI
#if ORBIT_WIDGETS
import AppIntents
import UserNotifications
import WidgetKit

/// ticking a task in a widget
@available(iOS 17.0, *)
struct OrbitTickTask: AppIntent {
    static var title: LocalizedStringResource = "Tick a task"
    static var isDiscoverable = false
    @Parameter(title: "Task") var task: String
    @Parameter(title: "Done") var done: Bool
    init() {}
    init(task: String, done: Bool) { self.task = task; self.done = done }
    func perform() async throws -> some IntentResult {
        OWStore.add(OWAct(kind: "task", task: task, done: done))
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// the focus timer's buttons: start, pause, resume, finish
@available(iOS 17.0, *)
struct OrbitFocusButton: AppIntent {
    static var title: LocalizedStringResource = "Focus timer"
    static var isDiscoverable = false
    @Parameter(title: "Action") var what: String
    @Parameter(title: "Minutes") var minutes: Int
    init() {}
    init(what: String, minutes: Int) { self.what = what; self.minutes = minutes }
    func perform() async throws -> some IntentResult {
        OWStore.add(OWAct(kind: "focus", what: what, minutes: minutes))
        if let f = OWStore.read()?.focus { await OWNotice.follow(f) }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// 25, 50 or 90 minutes
@available(iOS 17.0, *)
struct OrbitFocusLength: AppIntent {
    static var title: LocalizedStringResource = "Focus length"
    static var isDiscoverable = false
    @Parameter(title: "Minutes") var minutes: Int
    init() {}
    init(minutes: Int) { self.minutes = minutes }
    func perform() async throws -> some IntentResult {
        OWStore.picked = minutes
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// "Notification when a session ends" for one started here (Orbit puts its own in its place when it runs: same name)
enum OWNotice {
    static func follow(_ f: OWFocus) async {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: ["orbit-focus-end"])
        let wait = f.ends / 1000 - Date().timeIntervalSince1970
        guard f.status == "running", f.mode == "focus", f.notify, !f.noLimit, wait > 1 else { return }
        let n = UNMutableNotificationContent()
        n.title = "Nicely done"
        n.body = "Your focus session is finished. Time for a break."
        if f.sound { n.sound = .default }
        try? await c.add(UNNotificationRequest(identifier: "orbit-focus-end", content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
    }
}
#endif

enum OWPress {
    case tick(String, Bool)
    case focus(String, Int)
    case length(Int)
}

/// a button that works in the widget itself (in the app's own pictures of the widgets it is only drawn)
@available(iOS 17.0, *)
struct OWPressable<Label: View>: View {
    let press: OWPress
    @ViewBuilder let label: () -> Label
    var body: some View {
        #if ORBIT_WIDGETS
        switch press {
        case .tick(let id, let done): Button(intent: OrbitTickTask(task: id, done: done), label: label).buttonStyle(.plain)
        case .focus(let what, let m): Button(intent: OrbitFocusButton(what: what, minutes: m), label: label).buttonStyle(.plain)
        case .length(let m): Button(intent: OrbitFocusLength(minutes: m), label: label).buttonStyle(.plain)
        }
        #else
        label()
        #endif
    }
}
#endif
