import UIKit
import WebKit

/// The self-test's last part (CI only): presses everything. Each page, sheet, panel and menu is walked through and every
/// button, switch, row and menu item that's showing is pressed once, as a tap would; what opens is looked through too,
/// then closed, and the page is put back. Each press is logged first ("press today › Add task"), so a crash names its
/// culprit, and each page ends with one line: "press today PASS (23 pressed, 4 skipped)".
///
/// Nothing leaves the app and nothing is really lost: what deletes, shares, signs in, or asks for the camera or a
/// permission is skipped by its words (`never`), and the same goes once more for the commands to the web app (`stopped`),
/// which are counted as sent but held back here.
///
/// This file: how it works, and the library's pages. The notebook's: Editor/EditorPressTest.swift.
@MainActor
final class PressTest {
    private static var running: PressTest?

    /// everything together takes this long at the most (seconds)
    static let longest: Double = 470
    /// the notebook gets at least this much of it
    static let forEditor: Double = 210

    nonisolated static func start(_ done: @escaping () -> Void) {
        Task { @MainActor in
            let t = PressTest()
            running = t
            await t.run()
            running = nil
            done()
        }
    }

    // MARK: what is never pressed

    /// by its words: leaves the app, takes something away for good, or needs hardware or a permission
    static let never = "\\b(delete|reset|sign (in|out|up)|restore|revert|start over|forgot|back ?up|backups|sync|share|print|e-?mail|camera|scan|microphone"
        + "|record|recording|photos?|from files?|icloud|google|onedrive|dropbox|giphy|new window|web|safari|remind|reminder|notif\\w*|ipad calendars"
        + "|allow in|empty|import from|from a link|remove page|remove them|from ipad)\\b|(^|› )export"

    /// and in one sheet only (an event's Add asks to send notifications)
    static let neverIn: [String: String] = ["ShellEventEditor": "^(add|save)\\b"]

    /// the library's commands that are held back: the ones above, and those that open a notebook or a page of the web app
    static let stopped: Set<String> = [
        "deleteAll", "deleteDoc", "deleteFolder", "deleteTask", "deleteProject", "deleteEvent", "deleteVideo", "deletePlaylist", "deckDelete", "deckReset", "cardDelete",
        "handwritingDelete", "purgeTrash", "emptyTrash", "restore", "restoreVersion", "restoreTrash", "backup", "backupNow", "exportFolder", "deckExport", "deckShare",
        "signOut", "signInNow", "syncNow", "syncSet", "calConnect", "connectCalendars", "calAccount", "accessReview", "importLink", "newWindow", "webSettings", "shellOff",
        "lockDoc", "openDoc", "newNotebook", "openBoard", "newBoard", "todayCanvas", "dayPage", "dayBoard", "cafe", "playVideo", "play", "nextVideo",
    ]

    /// what the app sends by itself all the time: says nothing about a press
    static let ownTalk: Set<String> = ["layout", "cover", "bigRoom", "cardFile", "events", "ensureFile", "remember-page", "page-words", "page-links", "pet-frames", "focus-state"]

    // MARK: state

    private(set) var end = Date()
    /// commands heard so far
    var sent = 0
    /// pressed already, by place
    private var done = Set<String>()
    /// sheets looked through already
    private var seen = Set<String>()
    private var total = 0, skippedAll = 0, quietAll = 0, badPages = 0, pageCount = 0, failShots = 0
    private var notActive = false
    /// the web app's own ear, behind ours
    var realSend: (([String: Any]) -> Void)?
    var editorAsked = Date.distantPast
    weak var heardEditor: EditorViewController?

    private func run() async {
        guard let inst = OrbitShell.current, let root = OrbitShell.root else { SelfTest.log("press all FAIL (no shell)"); return }
        let began = Date()
        end = began.addingTimeInterval(PressTest.longest)
        SelfTest.log("press begins, at most \(Int(PressTest.longest)) s")
        let real = inst.send
        realSend = real
        inst.send = { [weak self] (cmd: [String: Any]) in
            let name = cmd["cmd"] as? String ?? ""
            if let me = self, !me.hear(name) { return }
            real?(cmd)
        }
        // sheets come and go quicker: more gets pressed in the time
        let win = window()
        win?.layer.speed = 2.5
        notActive = UIApplication.shared.applicationState != .active
        if notActive { SelfTest.log("press: something of iPadOS is in front already") }
        OrbitTour.dismiss(in: root)
        let settings = OrbitShell.state.settings

        let library = shellPlaces()
        await walk(library, until: end.addingTimeInterval(-PressTest.forEditor))
        putBack(settings)
        await walk(editorPlaces(), until: end)

        // as it was, for the last picture
        await leaveEditor()
        putBack(settings)
        win?.layer.speed = 1
        inst.send = real
        OrbitShell.root?.go("/documents")
        await nap(1)
        let secs = Int(Date().timeIntervalSince(began))
        let words = "\(pageCount) pages, \(total) pressed, \(skippedAll) skipped, \(quietAll) quiet, \(secs) s"
        SelfTest.log(badPages == 0 ? "press all PASS (\(words))" : "press all FAIL (\(badPages) pages with something wrong; \(words))")
    }

    /// a command on its way to the web app; false: held back
    func hear(_ name: String) -> Bool {
        if PressTest.ownTalk.contains(name) { return true }
        sent += 1
        guard PressTest.stopped.contains(name) || PressTest.stoppedInEditor.contains(name) else { return true }
        SelfTest.log("press held back: \(name)")
        return false
    }

    /// the places one after the other; each gets its share of the time that's left (what one doesn't use goes to the rest)
    private func walk(_ places: [PressPlace], until: Date) async {
        for (i, p) in places.enumerated() {
            let left = until.timeIntervalSinceNow
            if left < 2 { SelfTest.log("press \(p.name) SKIP (out of time)"); continue }
            var rest = 0.0
            for q in places[i...] { rest += q.weight }
            let share = min(left, max(5, left * p.weight / rest * 1.3))
            await crawl(p, until: Date().addingTimeInterval(share), depth: 0)
            p.after()
        }
    }

    // MARK: one place

    private func crawl(_ p: PressPlace, until: Date, depth: Int) async {
        let r = PressTally()
        var last = ""
        var shot = false
        var scrolls = 0
        pageCount += 1
        while true {
            let there = await reach(p)
            if !there {
                if p.spent, !last.isEmpty { r.left = "it closed too often"; break }
                let up = front().map { PressTest.name($0) } ?? "nothing"
                r.wrong.append(last.isEmpty ? "didn't open (\(up) in front)" : "\(last): couldn't be closed or gone back from (\(up) in front)")
                failPicture(p.name)
                break
            }
            if !shot { shot = true; SelfTest.picture("press-\(PressTest.fileName(p.name))") }
            let find = PressFinder()
            find.read(p)
            r.note(find)
            let todo = find.items.filter { !done.contains(p.scope + "|" + $0.key) }
            if Date() >= until || r.pressed >= 90 {
                if !todo.isEmpty { r.left = "\(todo.count) more, no time: " + todo.prefix(6).map { $0.label }.joined(separator: " · ") }
                break
            }
            guard let it = todo.first(where: { !$0.last }) ?? todo.first else {
                if scrolls < 8, find.scrollOn() { scrolls += 1; await nap(0.12); continue }
                break
            }
            done.insert(p.scope + "|" + it.key)
            if it.skip || p.skips(it.label) { r.skipped.append(it.label); continue }
            last = it.label
            await press(it, p, r, until: until, depth: depth)
        }
        total += r.pressed
        skippedAll += r.skipped.count
        quietAll += r.quiet.count
        if !r.report(p.name) { badPages += 1 }
    }

    private func press(_ it: PressItem, _ p: PressPlace, _ r: PressTally, until: Date, depth: Int) async {
        let was = front()
        SelfTest.log("press \(p.name) › \(it.label)")
        let before = mark()
        let heard = sent
        let t0 = CACurrentMediaTime()
        it.run()
        let took = CACurrentMediaTime() - t0
        r.pressed += 1
        var nap1 = await nap(0.2)
        await still()
        var changed = it.expected || sent != heard || front() !== was || mark() != before
        if !changed {
            it.second?()
            let nap2 = await nap(0.4)
            if nap2.late > nap1.late { nap1 = nap2 }
            await still()
            changed = sent != heard || front() !== was || mark() != before
        }
        if !changed { r.quiet.append(it.label) }
        // the main thread held up: in the press itself, or right after it with the app busy (a slow Mac isn't the app's fault)
        if took > 2 || (nap1.late > 2 && nap1.cpu > 1) {
            let secs = String(format: "%.1f", max(took, nap1.late))
            r.wrong.append("\(it.label): held the app up for \(secs) s")
            failPicture(p.name)
        } else if nap1.late > 2 { r.slow.append(it.label) }
        let away = UIApplication.shared.applicationState != .active
        if away != notActive {
            notActive = away
            if away { r.wrong.append("\(it.label): iPadOS shows something over the app (a permission?)"); failPicture(p.name) }
        }
        if let now = front(), now !== was, isAbove(now, was) { await opened(now, by: it, p, until: until, depth: depth) }
        // a switch goes back to how it was
        if it.again {
            let there = await reach(p)
            if there {
                let find = PressFinder()
                find.read(p)
                if let same = find.items.first(where: { $0.key == it.key }) { same.run(); await nap(0.15) }
            }
        }
        OrbitZoom.clear()
        window()?.endEditing(true)
    }

    /// something came up over the page: iPadOS's own things and questions are only closed again, Orbit's sheets are looked through once
    private func opened(_ vc: UIViewController, by it: PressItem, _ p: PressPlace, until: Date, depth: Int) async {
        if let a = vc as? UIAlertController {
            let words = a.actions.map { $0.title ?? "-" }.joined(separator: " / ")
            SelfTest.log("press \(p.name) › \(it.label) asks “\(PressTest.short(a.title ?? a.message ?? ""))” [\(words)]")
            return
        }
        let kind = PressTest.name(vc)
        guard PressTest.isOrbits(vc) else { SelfTest.log("press \(p.name) › \(it.label) opened \(kind) (closed again)"); return }
        // plain panels share a class: what opened them tells them apart
        let id = PressTest.plain.contains(kind) ? "\(kind) \(vc.title ?? it.label)" : kind
        guard depth < 2, !seen.contains(id), until.timeIntervalSinceNow > 1 else { return }
        seen.insert(id)
        let child = PressPlace(p.name + "." + (PressTest.plain.contains(kind) ? PressTest.fileName(vc.title ?? it.label) : kind), weight: 1)
        child.scope = id
        child.sheet = vc
        child.isSheet = true
        child.parent = p
        let key = it.key
        child.open = { [weak p] in
            guard let p = p else { return }
            let find = PressFinder()
            find.read(p)
            find.items.first(where: { $0.key == key })?.run()
        }
        child.never = PressTest.neverIn[kind]
        // the sheet may run a little over its page's time
        let stop = min(end, max(until, Date().addingTimeInterval(6)), Date().addingTimeInterval(22))
        await crawl(child, until: stop, depth: depth + 1)
    }

    // MARK: getting there and back

    /// the place in front, with nothing over it
    private func reach(_ p: PressPlace) async -> Bool {
        await still()
        if p.isSheet { return await reachSheet(p) }
        for _ in 0..<(p.slow ? 48 : 16) {
            if p.isEditor {
                if let e = ShellNotebooks.openEditor() {
                    hearEditor(e)
                    if !closeAbove(e) {
                        if p.isHere() { return true }
                        p.bring()
                        e.view.layoutIfNeeded()
                        if p.isHere(), e.presentedViewController == nil { return true }
                    }
                } else { askEditor() }
            } else if let host = OrbitShell.root?.host {
                if !closeAbove(host) {
                    if p.isHere() { return true }
                    p.bring()
                }
            }
            await nap(0.25)
        }
        return false
    }

    private func reachSheet(_ p: PressPlace) async -> Bool {
        if let vc = p.sheet, onChain(vc) {
            for _ in 0..<14 {
                if front() === vc { return true }
                if !onChain(vc) { break }
                if let nav = vc.navigationController, nav.topViewController !== vc, nav.viewControllers.contains(vc), nav.presentedViewController == nil {
                    nav.popToViewController(vc, animated: false)
                } else {
                    let box: UIViewController = vc.navigationController ?? vc
                    if !closeAbove(box) { _ = closeAbove(vc) }
                }
                await nap(0.2)
            }
            if onChain(vc) { return front() === vc }
        }
        // it closed itself (Done, or a choice made): opened again, a few times
        p.reopened += 1
        guard p.reopened <= 5, let parent = p.parent, let open = p.open else { p.spent = true; return false }
        let there = await reach(parent)
        guard there else { return false }
        let was = front()
        open()
        for _ in 0..<16 {
            await nap(0.15)
            await still()
            if let now = front(), now !== was {
                // (a question or something else came up instead: this way in is used up)
                if now is UIAlertController { p.spent = true; return false }
                p.sheet = now
                return true
            }
        }
        p.spent = p.reopened > 1
        return false
    }

    /// closes what's over it; true: there was something (look again in a moment)
    private func closeAbove(_ base: UIViewController) -> Bool {
        guard let up = base.presentedViewController else { return false }
        if up.isBeingPresented || up.isBeingDismissed { return true }
        if let e = up as? EditorViewController { e.close("back") } else { base.dismiss(animated: false) }
        return true
    }

    /// everything on show, from the app's first screen to what's in front
    private func chain() -> [UIViewController] {
        guard let host = OrbitShell.root?.host else { return [] }
        var out: [UIViewController] = [host]
        var at: UIViewController = host
        while out.count < 12 {
            let inner = (at as? UINavigationController)?.topViewController
            guard let up = at.presentedViewController ?? inner?.presentedViewController else { break }
            out.append(up)
            at = up
        }
        return out
    }

    private func front() -> UIViewController? {
        guard let top = chain().last else { return nil }
        if let nav = top as? UINavigationController { return nav.topViewController ?? nav }
        return top
    }

    private func onChain(_ vc: UIViewController) -> Bool {
        let box = vc.navigationController
        return chain().contains { $0 === vc || (box != nil && $0 === box) }
    }

    private func isAbove(_ now: UIViewController, _ was: UIViewController?) -> Bool {
        guard let was = was else { return true }
        guard onChain(was) else { return false }
        // inside the same sheet: further in, not back
        if let nav = now.navigationController, nav === was.navigationController { return nav.viewControllers.contains(was) }
        return true
    }

    /// until nothing is on its way in or out
    private func still() async {
        for _ in 0..<20 {
            let moving = chain().contains { $0.isBeingPresented || $0.isBeingDismissed }
            if !moving { return }
            await nap(0.1)
        }
    }

    func window() -> UIWindow? {
        var all: [UIWindow] = []
        for s in UIApplication.shared.connectedScenes { if let ws = s as? UIWindowScene { all += ws.windows } }
        let host = OrbitShell.root?.host
        if let host = host, let w = all.first(where: { $0.rootViewController === host }) { return w }
        return all.first(where: { $0.isKeyWindow })
    }

    /// a moment; how much longer it took than asked, and how much of it the main thread was working
    @discardableResult
    func nap(_ s: Double) async -> (late: Double, cpu: Double) {
        let a = CACurrentMediaTime()
        let c = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000))
        let worked = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let cpu = worked > c ? Double(worked - c) / 1_000_000_000 : 0
        return (CACurrentMediaTime() - a - s, cpu)
    }

    private func failPicture(_ place: String) {
        failShots += 1
        if failShots <= 25 { SelfTest.picture("press-fail-\(failShots)-\(PressTest.fileName(place))") }
    }

    // MARK: what the screen looks like, as one number

    private func mark() -> Int {
        var h = Hasher()
        if let w = window() { stamp(w, &h) }
        return h.finalize()
    }

    private static func whole(_ v: CGFloat) -> Int { v.isFinite ? Int(max(-1_000_000, min(1_000_000, v))) : 0 }

    private func stamp(_ v: UIView, _ h: inout Hasher) {
        // (a clock ticks by itself)
        if v.isHidden || v is WKWebView || v.accessibilityTraits.contains(.updatesFrequently) { return }
        h.combine(ObjectIdentifier(type(of: v)))
        h.combine(PressTest.whole(v.center.x))
        h.combine(PressTest.whole(v.center.y))
        h.combine(PressTest.whole(v.bounds.origin.x))
        h.combine(PressTest.whole(v.bounds.origin.y))
        h.combine(PressTest.whole(v.bounds.width))
        h.combine(PressTest.whole(v.bounds.height))
        h.combine(PressTest.whole(v.alpha * 10))
        h.combine(PressTest.whole(v.layer.borderWidth * 10))
        h.combine(v.layer.sublayers?.count ?? 0)
        if let c = v.backgroundColor { h.combine(c) }
        if let l = v as? UILabel { h.combine(l.text ?? "") }
        if let i = v as? UIImageView, let img = i.image { h.combine(ObjectIdentifier(img)) }
        if let c = v as? UIControl { h.combine(c.isEnabled); h.combine(c.isSelected) }
        if let s = v as? UISwitch { h.combine(s.isOn) }
        if let s = v as? UISlider { h.combine(s.value) }
        if let s = v as? UISegmentedControl { h.combine(s.selectedSegmentIndex) }
        if let f = v as? UITextField { h.combine(f.text ?? "") }
        for s in v.subviews { stamp(s, &h) }
    }

    // MARK: names

    static let plain: Set<String> = ["UIViewController", "UITableViewController", "OptionPanel"]
    static func name(_ vc: UIViewController) -> String { String(describing: type(of: vc)) }

    /// made by Orbit (not iPadOS's pickers, share sheet, web pages)
    static func isOrbits(_ vc: UIViewController) -> Bool {
        if vc is UIAlertController || vc is UISearchController { return false }
        if type(of: vc) == UIViewController.self || type(of: vc) == UITableViewController.self { return true }
        return !(Bundle(for: type(of: vc)).bundleIdentifier ?? "").hasPrefix("com.apple")
    }

    static func short(_ s: String) -> String {
        let one = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return one.count > 70 ? String(one.prefix(70)) + "…" : one
    }

    static func fileName(_ s: String) -> String {
        let ok = s.lowercased().map { (c: Character) -> Character in c.isASCII && (c.isLetter || c.isNumber) ? c : "-" }
        return String(String(ok).prefix(50))
    }

    static func matches(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }

    /// the settings the presses changed, back to what they were
    func putBack(_ was: [String: Any]) {
        let keys = ["uiStyle", "cute", "paperPalette", "theme", "accent", "cuteAccent", "headingFont", "bodyFont", "pets", "reduceMotion", "reduceTransparency",
                    "inputMode", "pressure", "snapToGrid", "toolbarSide"]
        let now = OrbitShell.state.settings
        var patch: [String: Any] = [:]
        for k in keys {
            guard let old = was[k] else { continue }
            let new = now[k].map { String(describing: $0) } ?? ""
            if String(describing: old) != new { patch[k] = old }
        }
        // (the look and its colours go together)
        if !patch.isEmpty, let style = was["uiStyle"] { patch["uiStyle"] = style }
        if !patch.isEmpty { OrbitShell.command("settings", ["patch": patch]) }
        FocusRoomKind.chosen = .timer
        FocusBig.on = true
        ShellSidebar.hidden = []
        ShellSidebar.closed = []
        guard let r = OrbitShell.root else { return }
        if ShellRootView.chosenCollapsed { r.toggleCollapsed() }
        r.sidebar.reset()
        r.apply(OrbitShell.state)
    }
}

// MARK: a place, its controls, and what happened

/// a page, a panel or a sheet: how to get there, and which views hold its controls
@MainActor
final class PressPlace {
    let name: String
    /// its share of the time
    let weight: Double
    /// controls with the same words in the same scope are pressed once
    var scope: String
    var roots: () -> [UIView] = { [] }
    var without: () -> [UIView] = { [] }
    var isHere: () -> Bool = { true }
    var bring: () -> Void = {}
    var after: () -> Void = {}
    var isEditor = false
    /// opening it can take several seconds
    var slow = false
    /// not pressed here (words), and pressed here although the usual list says no
    var never: String?
    var fine: String?
    // a sheet
    var isSheet = false
    weak var sheet: UIViewController?
    var parent: PressPlace?
    var open: (() -> Void)?
    var reopened = 0
    var spent = false

    init(_ name: String, weight: Double) {
        self.name = name
        self.weight = weight
        scope = name
    }

    func skips(_ label: String) -> Bool {
        if let f = fine, PressTest.matches(label, f) { return false }
        if let n = never, PressTest.matches(label, n) { return true }
        return PressTest.matches(label, PressTest.never)
    }
}

struct PressItem {
    var label: String
    var key: String
    var run: () -> Void
    /// tried when the first one did nothing (a button that listens to both kinds of tap)
    var second: (() -> Void)?
    /// destructive (a menu item says so itself)
    var skip = false
    /// Close, Done, Cancel: after everything else
    var last = false
    /// a switch: pressed again to put it back
    var again = false
    /// nothing to see is fine (a text field takes the keyboard)
    var expected = false
}

final class PressTally {
    var pressed = 0
    var skipped: [String] = []
    var quiet: [String] = []
    var slow: [String] = []
    var wrong: [String] = []
    var small: [String] = []
    var unnamed: [String] = []
    /// things with a tap of their own that isn't a button's: they can't be pressed from here
    var taps: [String] = []
    var left = ""

    @MainActor func note(_ f: PressFinder) {
        for s in f.small where !small.contains(s) { small.append(s) }
        for s in f.unnamed where !unnamed.contains(s) { unnamed.append(s) }
        for s in f.taps where !taps.contains(s) { taps.append(s) }
    }

    /// the page's line, and the lists under it; false: something's wrong
    func report(_ name: String) -> Bool {
        var why = wrong
        if !small.isEmpty { why.append("small: " + few(small)) }
        if !unnamed.isEmpty { why.append("unnamed: " + few(unnamed)) }
        let count = "\(pressed) pressed, \(skipped.count) skipped"
        SelfTest.log(why.isEmpty ? "press \(name) PASS (\(count))" : "press \(name) FAIL (\(why.joined(separator: "; "))) \(count)")
        // (the whole list when the line above only had the start of it)
        let restSmall: [String] = small.count > 4 ? small : []
        let restUnnamed: [String] = unnamed.count > 4 ? unnamed : []
        let lists: [(String, [String])] = [("quiet", quiet), ("skipped", skipped), ("slow", slow), ("small", restSmall), ("unnamed", restUnnamed), ("own taps, not pressed", taps)]
        for (what, list) in lists {
            // (in short lines: a long one is cut off in the log)
            var at = 0
            while at < list.count {
                let part = list[at..<min(at + 8, list.count)]
                SelfTest.log("press \(name) \(what): " + part.joined(separator: " · "))
                at += 8
            }
        }
        if !left.isEmpty { SelfTest.log("press \(name) left: \(left)") }
        return why.isEmpty
    }

    private func few(_ l: [String]) -> String { l.prefix(4).joined(separator: ", ") + (l.count > 4 ? " and \(l.count - 4) more" : "") }
}

/// reads a place: every control that's showing, with its words, its size and how to press it
@MainActor
final class PressFinder {
    private(set) var items: [PressItem] = []
    private(set) var small: [String] = []
    private(set) var unnamed: [String] = []
    private(set) var taps: [String] = []
    private var lists: [UIScrollView] = []
    private var times: [String: Int] = [:]
    private var out = Set<ObjectIdentifier>()

    func read(_ p: PressPlace) {
        for v in p.without() { out.insert(ObjectIdentifier(v)) }
        var roots = p.roots()
        if p.isSheet, let vc = p.sheet {
            if let v = vc.viewIfLoaded { v.layoutIfNeeded(); roots = [v] }
            bars(vc)
        }
        for v in roots { look(v, cell: "") }
    }

    /// the next screenful of a list (its rows only exist while they show); false: at the end
    func scrollOn() -> Bool {
        for l in lists {
            let most = l.contentSize.height + l.adjustedContentInset.bottom - l.bounds.height
            guard l.bounds.height > 60, l.contentOffset.y < most - 4 else { continue }
            l.setContentOffset(CGPoint(x: l.contentOffset.x, y: min(most, l.contentOffset.y + l.bounds.height * 0.8)), animated: false)
            l.layoutIfNeeded()
            return true
        }
        return false
    }

    private func add(_ label: String, as key: String? = nil, last: Bool = false, _ run: @escaping () -> Void) -> Int? {
        let shown = PressTest.short(label)
        let words = key ?? shown
        let n = (times[words] ?? 0) + 1
        times[words] = n
        // the same words many times over are the same thing (Mark done on every task): three are enough
        guard n <= 3 else { return nil }
        var it = PressItem(label: shown, key: "\(words)#\(n)", run: run)
        it.last = last || PressTest.matches(shown, "^(close|cancel|done|back|leave|end presentation|skip tour)\\b")
        items.append(it)
        return items.count - 1
    }

    // MARK: views

    private func look(_ v: UIView, cell: String) {
        if v.isHidden || v.alpha < 0.02 || !v.isUserInteractionEnabled || out.contains(ObjectIdentifier(v)) { return }
        if v is WKWebView || v is UINavigationBar || v is UIToolbar || v is UITabBar { return }
        // (iPadOS's own parts)
        if String(describing: type(of: v)).hasPrefix("_") && !(v is UIScrollView) && v is UIControl { return }
        if let t = v as? UITableView { rows(t); return }
        if let c = v as? UICollectionView { tiles(c); return }
        if let s = v as? FocusSceneView {
            _ = add(PressFinder.words(s, "the room's picture")) { [weak s] in _ = s?.accessibilityActivate() }
            return
        }
        if let c = v as? UIControl {
            control(c, cell: cell)
            if c is UIButton || c is UISwitch || c is UISlider || c is UISegmentedControl || c is UIStepper || c is UIDatePicker || c is UITextField { return }
        } else if v.gestureRecognizers?.contains(where: { type(of: $0) == UITapGestureRecognizer.self && $0.isEnabled }) == true, !(v is UITextView), !(v is UIScrollView) {
            taps.append(PressTest.short(PressFinder.words(v, String(describing: type(of: v)))))
        }
        for s in v.subviews { look(s, cell: cell) }
    }

    private func rows(_ t: UITableView) {
        lists.append(t)
        let picks = t.delegate?.responds(to: #selector(UITableViewDelegate.tableView(_:didSelectRowAt:))) ?? false
        var perSection: [Int: Int] = [:]
        for c in t.visibleCells {
            let name = PressFinder.words(c, "a row")
            if picks, t.allowsSelection, c.selectionStyle != .none, let ip = t.indexPath(for: c) {
                let n = (perSection[ip.section] ?? 0) + 1
                perSection[ip.section] = n
                if n <= 8 {
                    _ = add(name) { [weak t] in
                        guard let t = t, ip.section < t.numberOfSections, ip.row < t.numberOfRows(inSection: ip.section) else { return }
                        t.selectRow(at: ip, animated: false, scrollPosition: .none)
                        t.delegate?.tableView?(t, didSelectRowAt: ip)
                    }
                }
            }
            look(c.contentView, cell: name)
            if let a = c.accessoryView { look(a, cell: name) }
        }
        if let h = t.tableHeaderView { look(h, cell: "") }
        if let f = t.tableFooterView { look(f, cell: "") }
    }

    private func tiles(_ g: UICollectionView) {
        lists.append(g)
        let picks = g.delegate?.responds(to: #selector(UICollectionViewDelegate.collectionView(_:didSelectItemAt:))) ?? false
        for ip in g.indexPathsForVisibleItems.sorted() {
            guard let c = g.cellForItem(at: ip) else { continue }
            // (a few of each: the tiles of a section are alike)
            if picks, ip.item < 4 {
                _ = add(PressFinder.words(c, "tile \(ip.section + 1).\(ip.item + 1)")) { [weak g] in
                    guard let g = g, ip.section < g.numberOfSections, ip.item < g.numberOfItems(inSection: ip.section) else { return }
                    g.delegate?.collectionView?(g, didSelectItemAt: ip)
                }
            }
            if ip.item < 4 { look(c.contentView, cell: "") }
        }
        for kind in [UICollectionView.elementKindSectionHeader, UICollectionView.elementKindSectionFooter] {
            for v in g.visibleSupplementaryViews(ofKind: kind) { look(v, cell: "") }
        }
    }

    // MARK: controls

    private func control(_ c: UIControl, cell: String) {
        guard c.isEnabled, c.bounds.width > 1, c.bounds.height > 1 else { return }
        if let s = c as? UISwitch {
            if let i = add(PressFinder.words(s, cell.isEmpty ? "a switch" : cell), { [weak s] in
                guard let s = s else { return }
                s.setOn(!s.isOn, animated: false)
                s.sendActions(for: .valueChanged)
            }) { items[i].again = true }
            return
        }
        if let s = c as? UISegmentedControl {
            let name = PressFinder.said(s) ?? cell
            for k in 0..<min(8, s.numberOfSegments) where k != s.selectedSegmentIndex && s.isEnabledForSegment(at: k) {
                let part = s.titleForSegment(at: k) ?? "\(k + 1)"
                _ = add(name.isEmpty ? part : "\(name) › \(part)") { [weak s] in
                    guard let s = s, k < s.numberOfSegments else { return }
                    s.selectedSegmentIndex = k
                    s.sendActions(for: .valueChanged)
                }
            }
            return
        }
        if let s = c as? UISlider {
            if PressFinder.said(s) == nil, cell.isEmpty { noName(s, "slider") }
            _ = add(PressFinder.words(s, cell.isEmpty ? "a slider" : cell)) { [weak s] in
                guard let s = s else { return }
                let middle = (s.minimumValue + s.maximumValue) / 2
                s.value = s.value > middle ? (s.minimumValue + middle) / 2 : (s.maximumValue + middle) / 2
                s.sendActions(for: .valueChanged)
                // (many apply it when you let go)
                s.sendActions(for: .touchUpInside)
            }
            return
        }
        if let s = c as? UIStepper {
            _ = add(PressFinder.words(s, cell.isEmpty ? "a stepper" : cell)) { [weak s] in
                guard let s = s else { return }
                s.value = s.value + s.stepValue <= s.maximumValue ? s.value + s.stepValue : s.value - s.stepValue
                s.sendActions(for: .valueChanged)
            }
            return
        }
        if let d = c as? UIDatePicker {
            _ = add(PressFinder.words(d, cell.isEmpty ? "a date" : cell)) { [weak d] in
                guard let d = d else { return }
                d.date = d.date.addingTimeInterval(3600)
                d.sendActions(for: .valueChanged)
            }
            return
        }
        if let f = c as? UITextField {
            let name = PressFinder.said(f) ?? f.placeholder ?? cell
            if let i = add("field " + (name.isEmpty ? "without a name" : name), { [weak f] in f?.becomeFirstResponder() }) { items[i].expected = true }
            return
        }
        if c is UIPageControl || c is UIColorWell || c is UIRefreshControl { return }
        if let b = c as? UIButton { button(b); return }
        // a control of Orbit's own (a sidebar row, a theme card)
        guard let tap = PressFinder.tap(c) else { return }
        check(c, PressFinder.anyWords(c))
        press(c, PressFinder.words(c, nameFor(c)), tap)
    }

    private func button(_ b: UIButton) {
        // colour dots in a long row: the first few
        if PressFinder.isDot(b), let row = b.superview {
            let dots = row.subviews.compactMap { $0 as? UIButton }.filter { PressFinder.isDot($0) }
            if dots.count > 8, let at = dots.firstIndex(of: b), at >= 6 { return }
        }
        let tap = PressFinder.tap(b)
        guard tap != nil || b.menu != nil else { return }
        let known = PressFinder.anyWords(b)
        check(b, known)
        let name = known ?? nameFor(b)
        if let m = b.menu {
            // the ⋯ of a notebook has everything in it, a list of fonts or colours the same thing many times
            let many = name == "More" ? 60 : 8
            leaves(m, name, key: name, many: many, holder: b)
        }
        if let t = tap, !(b.showsMenuAsPrimaryAction && b.menu != nil) { press(b, name, t) }
    }

    private func press(_ c: UIControl, _ name: String, _ e: UIControl.Event) {
        guard let i = add(name, { [weak c] in c?.sendActions(for: e) }) else { return }
        if e == .primaryActionTriggered, c.allControlEvents.contains(.touchUpInside) { items[i].second = { [weak c] in c?.sendActions(for: .touchUpInside) } }
    }

    /// (its own title isn't part of the key: the notebook's ⋯ says which page you're on there)
    private func leaves(_ m: UIMenu, _ path: String, key: String, many: Int, holder: UIControl?) {
        var n = 0
        let title = m.title.isEmpty || path.hasSuffix(m.title) ? path : "\(path) › \(m.title)"
        for e in m.children {
            if let sub = e as? UIMenu {
                let inline = sub.options.contains(.displayInline)
                leaves(sub, title, key: inline ? key : "\(key) › \(sub.title)", many: inline ? many : 4, holder: holder)
                continue
            }
            guard let a = e as? UIAction, !a.attributes.contains(.disabled), !a.attributes.contains(.hidden) else { continue }
            n += 1
            guard n <= many else { return }
            let i = add("\(title) › \(a.title)", as: "\(key) › \(a.title)") { [weak holder] in
                let c: UIControl = holder ?? UIButton(type: .system)
                c.sendAction(a)
            }
            if let i = i, a.attributes.contains(.destructive) { items[i].skip = true }
        }
    }

    // MARK: a sheet's bar

    private func bars(_ vc: UIViewController) {
        let n = vc.navigationItem
        var all: [UIBarButtonItem] = []
        all += n.leftBarButtonItems ?? []
        all += n.rightBarButtonItems ?? []
        all += vc.toolbarItems ?? []
        for (i, b) in all.enumerated() {
            if let v = b.customView { look(v, cell: ""); continue }
            guard b.isEnabled else { continue }
            let title = b.title ?? b.accessibilityLabel ?? b.primaryAction?.title ?? ""
            // (Done, Cancel and the like have iPadOS's own words)
            if title.isEmpty, b.image != nil { unnamed.append("bar button \(i + 1)") }
            let name = title.isEmpty ? "bar button \(i + 1)" : title
            if let m = b.menu { leaves(m, name, key: name, many: 12, holder: nil); if b.primaryAction == nil { continue } }
            if let a = b.primaryAction {
                _ = add(name, last: true) { UIButton(type: .system).sendAction(a) }
            } else if let act = b.action {
                _ = add(name, last: true) { [weak b] in
                    guard let b = b else { return }
                    _ = UIApplication.shared.sendAction(act, to: b.target, from: b, for: nil)
                }
            }
        }
    }

    // MARK: words and sizes

    private func check(_ c: UIControl, _ known: String?) {
        if known == nil { noName(c, nameFor(c)) }
        let mid = CGPoint(x: c.bounds.midX, y: c.bounds.midY)
        let around: [CGPoint] = [CGPoint(x: -19.5, y: 0), CGPoint(x: 19.5, y: 0), CGPoint(x: 0, y: -19.5), CGPoint(x: 0, y: 19.5)]
        // (asked of the control itself: some answer to taps a little outside their edges)
        let roomy = around.allSatisfy { (d: CGPoint) -> Bool in c.point(inside: CGPoint(x: mid.x + d.x, y: mid.y + d.y), with: nil) }
        if !roomy { small.append("\(PressTest.short(known ?? nameFor(c))) \(Int(c.bounds.width.rounded()))×\(Int(c.bounds.height.rounded()))") }
    }

    private func noName(_ v: UIView, _ what: String) { unnamed.append(what) }

    /// something to call a control that has no words: its identifier, or what it is and its place in its row
    private func nameFor(_ v: UIView) -> String {
        if let id = v.accessibilityIdentifier, !id.isEmpty { return id }
        let kind = String(describing: type(of: v))
        guard let up = v.superview else { return kind }
        // (its picture's name says which one, when there is one)
        let pic = (v as? UIButton)?.currentImage?.accessibilityIdentifier ?? ""
        return "\(kind) \(pic) number \((up.subviews.firstIndex(of: v) ?? 0) + 1) in \(String(describing: type(of: up)))"
    }

    private static func said(_ v: UIView) -> String? {
        guard let l = v.accessibilityLabel?.trimmingCharacters(in: .whitespaces), !l.isEmpty else { return nil }
        return l
    }

    private static func anyWords(_ v: UIView) -> String? {
        if let l = said(v) { return l }
        if let b = v as? UIButton {
            var title: String = b.currentTitle ?? b.currentAttributedTitle?.string ?? ""
            if title.isEmpty, let c = b.configuration {
                title = c.title ?? ""
                if title.isEmpty, let a = c.attributedTitle { title = String(a.characters) }
            }
            if !title.trimmingCharacters(in: .whitespaces).isEmpty { return title }
        }
        var found: [String] = []
        texts(v, &found)
        return found.isEmpty ? nil : found.prefix(2).joined(separator: ", ")
    }

    private static func words(_ v: UIView, _ other: String) -> String { anyWords(v) ?? other }

    private static func texts(_ v: UIView, _ list: inout [String]) {
        if v.isHidden || list.count > 1 { return }
        if let l = v as? UILabel, let t = l.text ?? l.attributedText?.string, !t.trimmingCharacters(in: .whitespaces).isEmpty { list.append(t) }
        for s in v.subviews { texts(s, &list) }
    }

    /// the touch it listens to
    private static func tap(_ c: UIControl) -> UIControl.Event? {
        let e = c.allControlEvents
        if e.contains(.primaryActionTriggered) { return .primaryActionTriggered }
        if e.contains(.touchUpInside) { return .touchUpInside }
        if e.contains(.touchDown) { return .touchDown }
        return nil
    }

    private static func isDot(_ b: UIButton) -> Bool {
        if b.currentTitle != nil || b.currentAttributedTitle != nil || b.currentImage != nil || b.menu != nil { return false }
        guard let c = b.configuration else { return true }
        return c.title == nil && c.attributedTitle == nil && c.image == nil
    }
}

// MARK: the library's pages

extension PressTest {
    /// a native page of the library, by its route
    private func page(_ route: String, _ name: String, _ weight: Double) -> PressPlace {
        let p = PressPlace(name, weight: weight)
        let section = route == "/documents" ? "notebooks" : route == "/settings" ? "settings" : route
        p.roots = {
            guard let r = OrbitShell.root else { return [] }
            if section == "notebooks" { return [r.notebooks] }
            if section == "settings" { return [r.settings] }
            guard let v = r.pages[route] else { return [] }
            return [v]
        }
        p.isHere = {
            guard let r = OrbitShell.root else { return false }
            return r.section == section && !r.isHidden && PressTest.tour() == nil
        }
        p.bring = {
            guard let r = OrbitShell.root else { return }
            OrbitTour.dismiss(in: r)
            r.go(route)
        }
        return p
    }

    private func sheet(_ name: String, _ weight: Double, over parent: PressPlace, kind: String, _ open: @escaping () -> Void) -> PressPlace {
        let p = PressPlace(name, weight: weight)
        p.scope = kind
        p.isSheet = true
        p.parent = parent
        p.open = open
        p.never = PressTest.neverIn[kind]
        return p
    }

    /// the first-run tips, when they're showing
    private static func tour() -> UIView? {
        let w = OrbitShell.root?.window
        return w?.subviews.first { $0 is TourView }
    }

    private static func find(_ v: UIView, _ id: String) -> UIView? {
        if v.accessibilityIdentifier == id { return v }
        for s in v.subviews { if let f = find(s, id) { return f } }
        return nil
    }

    private func shellPlaces() -> [PressPlace] {
        var out: [PressPlace] = []
        let was = OrbitShell.state.settings

        let today = page("/", "today", 7)
        let planner = page("/planner", "planner", 6)
        let tasks = page("/tasks", "tasks", 6)
        let books = page("/documents", "notebooks", 8)
        books.after = {
            guard let r = OrbitShell.root else { return }
            r.notebooks.setSelecting(false)
            r.notebooks.search("")
            r.notebooks.open(folder: "")
        }
        out += [today, planner, tasks, books, page("/projects", "projects", 3), page("/study", "study", 5), page("/analytics", "insights", 1.5),
                page("/trash", "bin", 1.5), page("/workspace", "workspace", 2.5)]

        // flash cards: studying, the quiz, a deck's cards, new ones, an import
        func deck() -> String { OrbitShell.state.cards.first?.str("deck") ?? "" }
        out.append(sheet("cards-study", 2.5, over: today, kind: "ShellCardStudy") { OrbitShell.root?.pages["/"]?.openCardStudy(deck: deck(), all: true) })
        out.append(sheet("cards-quiz", 2.5, over: today, kind: "ShellCardQuiz") { OrbitShell.root?.pages["/"]?.openCardQuiz(deck: "ANS drugs") })
        out.append(sheet("cards-deck", 2.5, over: today, kind: "ShellDeckCards") { OrbitShell.root?.pages["/"]?.openDeckCards(deck: deck()) })
        out.append(sheet("cards-new", 1.5, over: today, kind: "ShellCardsAdd") { OrbitShell.root?.pages["/"]?.openCardsAdd(deck: nil) })
        out.append(sheet("cards-import", 1.5, over: today, kind: "ShellCardsImport") { OrbitShell.root?.pages["/"]?.openCardsImport() })
        out.append(sheet("event", 2.5, over: planner, kind: "ShellEventEditor") { (OrbitShell.root?.pages["/planner"] as? ShellPlanner)?.openEvent(nil) })
        if (OrbitShell.root?.pages["/tasks"] as? ShellTasks)?.upcomingExams().first != nil {
            out.append(sheet("exam", 2.5, over: tasks, kind: "ShellExamDetail") {
                guard let t = OrbitShell.root?.pages["/tasks"] as? ShellTasks, let e = t.upcomingExams().first else { return }
                t.openExam(e)
            })
        }
        out.append(sheet("notebook-new", 2, over: books, kind: "ShellNewNotebook") { OrbitShell.root?.notebooks.newNotebook() })

        // the focus rooms
        for k in FocusRoomKind.allCases {
            let p = page("/focus", "focus-\(k.rawValue)", 3)
            let there = p.isHere
            p.isHere = { there() && FocusRoomKind.chosen == k }
            p.bring = {
                guard let r = OrbitShell.root else { return }
                OrbitTour.dismiss(in: r)
                FocusRoomKind.chosen = k
                r.go("/focus")
            }
            p.after = {
                OrbitShell.command("focusDo", ["action": "reset"])
                OrbitStudy.send("video-close", [:])
                FocusRoomKind.chosen = .timer
                FocusBig.on = true
            }
            out.append(p)
        }

        // Settings: the list on the left, then every page of it
        let index = page("/settings", "settings-list", 2)
        index.fine = "^(sign in|sync & backup)$"
        index.without = {
            guard let s = OrbitShell.root?.settings, let t = PressTest.find(s, "shell-settings-table") else { return [] }
            return [t]
        }
        out.append(index)
        let sections: [(String, Double)] = [("appearance", 5), ("bars", 6), ("menu", 4), ("pets", 2), ("pencil", 3), ("paper", 4), ("handwriting", 3),
                                            ("storage", 2.5), ("calendars", 1), ("data", 2), ("about", 2), ("account", 1)]
        for (id, w) in sections {
            let p = page("/settings", "settings-\(id)", w)
            let there = p.isHere
            p.roots = {
                guard let s = OrbitShell.root?.settings, let t = PressTest.find(s, "shell-settings-table") else { return [] }
                return [t]
            }
            p.isHere = { there() && OrbitShell.root?.settings.pageId == id }
            p.bring = {
                guard let r = OrbitShell.root else { return }
                OrbitTour.dismiss(in: r)
                if r.section != "settings" { r.go("/settings") }
                r.settings.open(id)
            }
            p.after = { [weak self] in self?.putBack(was) }
            out.append(p)
        }

        let tips = PressPlace("tour", weight: 1)
        tips.roots = {
            guard let v = PressTest.tour() else { return [] }
            return [v]
        }
        tips.isHere = { PressTest.tour() != nil }
        tips.bring = { if let r = OrbitShell.root { OrbitTour.show(in: r) } }
        tips.after = { if let r = OrbitShell.root { OrbitTour.dismiss(in: r) } }
        // (Skip and Done close it: the end of it)
        tips.never = "^skip"
        out.append(tips)

        // Paper's bar across the top, and the sidebar last (it goes everywhere)
        let bar = PressPlace("paper-bar", weight: 2)
        bar.roots = {
            guard let r = OrbitShell.root else { return [] }
            return [r.paperBar]
        }
        bar.isHere = {
            guard let r = OrbitShell.root else { return false }
            return !r.paperBar.isHidden && !r.isHidden
        }
        bar.slow = true
        bar.bring = {
            guard let r = OrbitShell.root else { return }
            if r.section == "/focus" { r.go("/") }
            if !OrbitShell.state.theme.paper { OrbitShell.command("settings", ["patch": ["uiStyle": "paper", "paperPalette": "pink"]]) }
        }
        bar.after = { [weak self] in self?.putBack(was) }
        out.append(bar)
        let side = PressPlace("sidebar", weight: 3)
        side.slow = true
        side.roots = {
            guard let r = OrbitShell.root else { return [] }
            return [r.sidebar]
        }
        side.isHere = {
            guard let r = OrbitShell.root else { return false }
            return !r.sidebar.isHidden && !r.isHidden
        }
        side.bring = {
            guard let r = OrbitShell.root else { return }
            // (still in Paper, or Focus fills the screen)
            if r.section != "/" { r.go("/") }
            if OrbitShell.state.theme.paper { OrbitShell.command("settings", ["patch": ["uiStyle": "original", "cute": true]]) }
        }
        out.append(side)
        return out
    }
}
