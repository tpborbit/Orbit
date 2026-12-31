import UIKit
import UserNotifications

/// When a plan has ended (Apple's days of grace, then 30 days with everything open): three notebooks, chosen by you,
/// are written in. The others open to read and export. Nothing is deleted, here or in Samut's cloud.
/// Whenever something isn't known, writing is allowed.
extension SamutPlan {
    struct Notebook {
        let id: String, title: String, edited: String
        /// nil: a whiteboard
        let doc: ShellDoc?
    }

    /// the ones that count (as in `counted`), the latest written in first
    static var notebookList: [Notebook] {
        let st = OrbitShell.state
        var out = st.docs.filter { !$0.planner && !SamutWalk.practices.contains($0.title) }.map { Notebook(id: $0.id, title: $0.title, edited: $0.updatedAt, doc: $0) }
        out += st.boards.filter { $0.str("plannerDate").isEmpty }.map { Notebook(id: $0.str("id"), title: $0.str("name"), edited: $0.str("updatedAt"), doc: nil) }
        return out.sorted { $0.edited != $1.edited ? $0.edited > $1.edited : $0.id < $1.id }
    }

    /// the 30 days after a plan are over (or it's being tried): only the chosen notebooks are written in
    static var writingLimited: Bool {
        guard limitsOn, !full else { return false }
        if tryFree { return true }
        // (not heard yet who this is, or no plan was ever seen here: open)
        let account = OrbitShell.state.account
        guard !account.isEmpty, !account.bool("admin"), let last = SamutStore.lastPaid else { return false }
        return Date().timeIntervalSince(last) >= 30 * 86400
    }

    // MARK: the choice

    private static let keptKey = "samut-kept-notebooks", chosenKey = "samut-kept-chosen"
    static var keptIds: [String] { UserDefaults.standard.stringArray(forKey: keptKey) ?? [] }
    static var chosenAt: Date? { UserDefaults.standard.object(forKey: chosenKey) as? Date }
    static func forgetChoice() {
        UserDefaults.standard.removeObject(forKey: keptKey)
        UserDefaults.standard.removeObject(forKey: chosenKey)
    }

    /// the chosen ones that are still there
    static func kept(in list: [Notebook]) -> [String] {
        let there = Set(list.map { $0.id })
        return Array(keptIds.filter { there.contains($0) }.prefix(notebooks))
    }

    /// which of them can be written in: the chosen ones; before any choice (or with all of them gone) the 3 latest
    static func writable(_ list: [Notebook]) -> Set<String> {
        let chosen = kept(in: list)
        if chosenAt == nil || chosen.isEmpty { return Set(list.prefix(notebooks).map { $0.id }) }
        return Set(chosen)
    }

    /// when a chosen one may be swapped for another (nil: now). Filling a free place is always possible.
    static var nextChange: Date? {
        guard let at = chosenAt, let next = Calendar.current.date(byAdding: .day, value: 30, to: at), next > Date() else { return nil }
        return next
    }

    /// false: too soon to take one away, nothing changed
    @discardableResult
    static func choose(_ ids: [String]) -> Bool {
        let before = kept(in: notebookList)
        let pick = Array(ids.prefix(notebooks))
        guard !pick.isEmpty else { return false }
        let takesAway = !Set(before).isSubset(of: Set(pick))
        if takesAway && nextChange != nil { return false }
        if chosenAt == nil || takesAway { UserDefaults.standard.set(Date(), forKey: chosenKey) }
        UserDefaults.standard.set(pick, forKey: keptKey)
        NotificationCenter.default.post(name: SamutStore.changed, object: nil)
        return true
    }

    /// planners, day pages, the practice notebook and anything not in the list are always written in
    static func mayWrite(_ id: String) -> Bool {
        guard writingLimited else { return true }
        let list = notebookList
        guard list.count > notebooks, list.contains(where: { $0.id == id }) else { return true }
        return writable(list).contains(id)
    }

    // MARK: coming up by itself

    private static var sheetShown = false

    /// (as the app's state or the plan changes) the sheet once a start until something is chosen, and the cloud's reminders
    static func lookAtEnd() {
        guard limitsOn else { return }
        DispatchQueue.main.async {
            SamutCloudEnd.schedule()
            guard !SamutPlan.sheetShown, !SelfTest.on, SamutPlan.writingLimited, SamutPlan.chosenAt == nil,
                  SamutPlan.notebookList.count > SamutPlan.notebooks, !SamutWalk.running,
                  UIApplication.shared.applicationState == .active,
                  let root = OrbitShell.root, root.window != nil, root.host?.presentedViewController == nil else { return }
            SamutPlan.sheetShown = true
            SamutChooseController.show(from: root)
        }
    }
}

/// Samut's cloud after it ran out: the notebooks there are kept 90 days, with a word on day 1, 60 and 83. Only
/// notifications already allowed are used (nobody is asked for this), and the app never deletes anything there.
enum SamutCloudEnd {
    static let prefix = "samut-cloud-"
    static let days = [1, 60, 83], kept = 90
    private static var last: String?

    /// when it ran out (nil: it hasn't, it was never there, or it isn't known)
    static var endedAt: Date? {
        guard SamutPlan.live, !SamutPlan.tryFree else { return nil }
        let a = OrbitShell.state.account
        guard !a.isEmpty, !a.bool("tester"), !a.bool("admin"), !a.str("email").isEmpty,
              SamutStore.owned.isDisjoint(with: [.yearly, .monthly, .cloud]) else { return nil }
        return SamutStore.lastCloud
    }

    static var keptUntil: Date? { endedAt.flatMap { Calendar.current.date(byAdding: .day, value: kept, to: $0) } }

    static func words(day: Int, until: Date) -> String {
        let when = ShellDates.fmt(until, "d MMMM yyyy")
        if day == 1 { return "Your plan has ended. Your notebooks in Samut cloud are kept until \(when). The ones on this \(OrbitDevice.name) stay." }
        return "Your notebooks in Samut cloud are kept for \(kept - day) more days, until \(when). The ones on this \(OrbitDevice.name) stay."
    }

    static func schedule() {
        // (only in the real thing: nothing was ever planned before the launch)
        guard SamutPlan.live else { return }
        let ended = endedAt
        let sig = ended.map { "\($0.timeIntervalSince1970)" } ?? "none"
        guard sig != last else { return }
        last = sig
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: days.map { SamutCloudEnd.prefix + "\($0)" })
        guard let end = ended, let until = keptUntil else { return }
        c.getNotificationSettings { settings in
            let allowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            // not allowed: looked at again later, in case it is by then
            guard allowed else { DispatchQueue.main.async { SamutCloudEnd.last = nil }; return }
            let cal = Calendar.current
            for day in SamutCloudEnd.days {
                // (a day that has passed isn't said again)
                guard let d = cal.date(byAdding: .day, value: day, to: end),
                      let at = cal.date(bySettingHour: 10, minute: 0, second: 0, of: d), at > Date() else { continue }
                let n = UNMutableNotificationContent()
                n.title = "Samut cloud"
                n.body = SamutCloudEnd.words(day: day, until: until)
                n.sound = .default
                let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                c.add(UNNotificationRequest(identifier: SamutCloudEnd.prefix + "\(day)", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }
    }
}
