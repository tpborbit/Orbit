import Foundation
import UIKit
import UserNotifications
import Capacitor

/// a task with a due date and time reminds you then (not exams): the next 40, planned again whenever the tasks
/// change (done, deleted or moved ones go). Permission is asked when you first set a time yourself.
enum ShellTaskReminder {
    static let prefix = "orbit-task-"
    static let limit = 40
    private static let key = "orbit-task-reminders"
    /// Settings › Reminders (on unless switched off; nothing comes until notifications are allowed)
    static var on: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    static var denied = false

    struct Item {
        let id: String
        let title: String
        let time: String
        let at: Date
    }

    private static var last: String?
    /// the timed tasks seen so far (nil before the first look)
    private static var known: Set<String>?
    /// when you last added or changed a task here
    private static var touched = Date.distantPast

    static func person(_ cmd: String) {
        if ["addTask", "addToday", "updateTask"].contains(cmd) { touched = Date() }
    }

    /// the open tasks still to come that have a date and a time, soonest first
    static func plan(_ tasks: [[String: Any]], now: Date) -> [Item] {
        let cal = Calendar.current
        var out: [Item] = []
        for t in tasks {
            let tags: [String] = t["tags"] as? [String] ?? []
            if t.str("status") == "done" || tags.contains("exam") { continue }
            let time: String = t.str("dueTime")
            let hm: [Int] = time.split(separator: ":").compactMap { Int($0) }
            guard hm.count >= 2, !t.str("dueDate").isEmpty, let day = ShellDates.date(t.str("dueDate")),
                  let at = cal.date(bySettingHour: hm[0], minute: hm[1], second: 0, of: day), at > now else { continue }
            out.append(Item(id: t.str("id"), title: t.str("title"), time: time, at: at))
        }
        return out.sorted { $0.at < $1.at }
    }

    /// `ask`: the switch was just turned on
    static func schedule(_ tasks: [[String: Any]], ask: Bool = false) {
        let all: [Item] = plan(tasks, now: Date())
        let seen = Set<String>(all.map { "\($0.id)|\($0.at.timeIntervalSince1970)" })
        let fresh: Bool = known.map { !seen.subtracting($0).isEmpty } ?? false
        known = seen
        let request: Bool = on && (ask || (fresh && Date().timeIntervalSince(touched) < 15))
        let items: [Item] = on ? Array(all.prefix(limit)) : []
        let sig: String = "\(on)|" + items.map { "\($0.id)|\($0.at.timeIntervalSince1970)|\($0.title)" }.joined(separator: "\n")
        if sig == last && !request { return }
        last = sig
        if request {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in apply(items) }
        } else {
            apply(items)
        }
    }

    private static func apply(_ items: [Item]) {
        let c = UNUserNotificationCenter.current()
        c.getNotificationSettings { settings in
            let status: UNAuthorizationStatus = settings.authorizationStatus
            let allowed: Bool = status == .authorized || status == .provisional
            DispatchQueue.main.async {
                ShellTaskReminder.denied = status == .denied
                // not allowed yet: looked at again with the next change
                if !allowed { ShellTaskReminder.last = nil }
            }
            c.getPendingNotificationRequests { requests in
                let wanted = Set<String>(items.map { ShellTaskReminder.prefix + $0.id })
                c.removePendingNotificationRequests(withIdentifiers: requests.map { $0.identifier }.filter { $0.hasPrefix(ShellTaskReminder.prefix) && !wanted.contains($0) })
                guard allowed else { return }
                for item in items {
                    let n = UNMutableNotificationContent()
                    n.title = item.title.isEmpty ? "Task" : item.title
                    n.body = "Due now · \(item.time)"
                    n.sound = .default
                    let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.at)
                    c.add(UNNotificationRequest(identifier: ShellTaskReminder.prefix + item.id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
                }
            }
        }
    }
}

/// a tapped task reminder opens Tasks (Capacitor hands local notifications to this)
final class ShellNotificationTap: NSObject, NotificationHandlerProtocol {
    static let shared = ShellNotificationTap()
    /// tapped before the pages were there (Orbit was closed): opened once they are
    private static var waiting = false

    func willPresent(notification: UNNotification) -> UNNotificationPresentationOptions {
        // task reminders (and the word about Samut cloud) also show while Orbit is open; the others stay as they were
        let id = notification.request.identifier
        return id.hasPrefix(ShellTaskReminder.prefix) || id.hasPrefix(SamutCloudEnd.prefix) ? [.banner, .list, .sound] : []
    }

    func didReceive(response: UNNotificationResponse) {
        guard response.notification.request.identifier.hasPrefix(ShellTaskReminder.prefix),
              response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        DispatchQueue.main.async {
            ShellNotificationTap.waiting = true
            ShellNotificationTap.openTasks()
        }
    }

    static func openTasks() {
        guard waiting, let root = OrbitShell.root else { return }
        waiting = false
        // over an open notebook: to Tasks first, then the notebook closes
        let editor = ShellNotebooks.openEditor()
        root.go("/tasks")
        editor?.close("back")
    }
}
