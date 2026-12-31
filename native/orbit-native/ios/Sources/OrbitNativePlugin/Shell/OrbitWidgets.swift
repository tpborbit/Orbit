import UIKit
import WidgetKit

/// The app's side of the Home Screen widgets (Widgets/): writes what they show, and carries out what was pressed on
/// them. Written a moment after a change, and once more when you leave Orbit.
enum OrbitWidgets {
    private static var waiting = false
    private static var ready = false
    /// handed to the web app, not yet confirmed
    private static var sent = Set<String>()
    /// covers asked for in this run ("<id>|<updatedAt>")
    private static var asked = Set<String>()
    private static let pictures = DispatchQueue(label: "orbit.widget-pictures", qos: .utility)

    /// the web app has started (or started again): it can be handed what was pressed meanwhile
    static func started() {
        sent = []
        if !ready {
            ready = true
            let c = NotificationCenter.default
            c.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in drain() }
            c.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in write() }
            // pressed while Orbit is running (beside the Home Screen, or not yet asleep)
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                DispatchQueue.main.async { OrbitWidgets.drain() }
            }, OWStore.pressed as CFString, nil, .deliverImmediately)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { drain() }
        changed()
    }

    static func drain() {
        guard ready, OrbitShell.current != nil else { return }
        let fresh = OWStore.actions().filter { !sent.contains($0.id) }
        // (none: said too, the web app waits for them before it works out what happened while you were away)
        for a in fresh { sent.insert(a.id) }
        let list: [[String: Any]] = fresh.map { a in
            ["id": a.id, "at": a.at, "kind": a.kind, "task": a.task, "done": a.done, "what": a.what, "minutes": a.minutes]
        }
        OrbitShell.command("widgetActions", ["list": list])
    }

    /// carried out and stored: they go
    static func done(_ ids: [String]) {
        for id in ids { OWStore.finished(id) }
        changed()
    }

    static func changed() {
        guard !waiting else { return }
        waiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { waiting = false; write() }
    }

    private static func write() {
        let st = OrbitShell.state
        guard #available(iOS 17.0, *), !st.raw.isEmpty else { return }
        let s = snapshot(st)
        covers(st, s.docs)
        if OWStore.write(s) { WidgetCenter.shared.reloadAllTimelines() }
    }

    // MARK: what they show

    static func snapshot(_ st: ShellState) -> OWSnapshot {
        let old = OWStore.written()
        let now = Date()
        let today = OWDay.key(now)
        var s = OWSnapshot()
        s.day = today
        s.small = SamutPlan.full ? nil : true
        s.look = look(st)
        let soon = OWDay.key(OWDay.add(7, now))
        let exams = (st.raw["cardsInfo"] as? [String: Any])?["exams"] as? [[String: Any]] ?? []
        let examIds = Set(exams.prefix(4).map { $0.str("id") })
        // open ones of the week (and an exam's study), and what was ticked off today
        let tasks: [OWTask] = st.tasks.compactMap { (x: [String: Any]) -> OWTask? in
            let done = x.str("status") == "done"
            let due = x.str("dueDate")
            let doneDay = done && doneToday(x.str("completedAt"), now) ? today : ""
            let study = examIds.contains(x.str("forExam"))
            guard done ? (doneDay == today || due == today) : (!due.isEmpty && (due <= soon || study)) else { return nil }
            // the exam itself counts down in its own widget
            return OWTask(id: x.str("id"), title: x.str("title"), due: due, time: x.str("dueTime"), done: done, doneDay: doneDay, exam: x.str("forExam"))
        }
        s.tasks = Array(tasks.sorted { ($0.due, $0.time, $0.id) < ($1.due, $1.time, $1.id) }.prefix(120))
        s.exams = exams.prefix(4).map { OWExam(id: $0.str("id"), title: $0.str("title"), due: $0.str("dueDate"), time: $0.str("dueTime"), studied: Int($0.num("studied")), planned: Int($0.num("planned"))) }
        // today and the two days after (Orbit may not be opened tomorrow morning)
        let d0 = ShellDates.startOfToday
        if let list = ShellEvents.get(from: d0, to: OWDay.add(3, d0)) {
            s.events = list.sorted { $0.num("start") < $1.num("start") }.prefix(60).map {
                OWEvent(id: "\($0.str("id"))|\(Int($0.num("start")))", title: $0.str("title"), place: $0.str("location"), color: hex(shellColor($0.str("color"), .systemGray)), start: $0.num("start"), end: $0.num("end"), allDay: $0.bool("allDay"))
            }
        } else { s.events = old?.events ?? [] }
        let info = st.raw["cardsInfo"] as? [String: Any] ?? [:]
        // what is offered today, as on Today: reviews, and the day's share of new ones
        s.decks = (info["decks"] as? [[String: Any]] ?? []).map { OWDeck(name: $0.str("deck"), due: max(0, Int($0.num("due") - $0.num("waiting") + $0.num("newToday")))) }.sorted { ($0.due, $1.name) > ($1.due, $0.name) }
        s.hasCards = !s.decks.isEmpty
        s.decks = Array(s.decks.prefix(8))
        s.cardsDone = Int(info.num("doneToday"))
        s.week = (info["week"] as? [[String: Any]] ?? []).map { Int($0.num("due")) }
        s.docs = st.docs.filter { !$0.planner && !$0.locked }.sorted { $0.updatedAt > $1.updatedAt }.prefix(4).map {
            OWDoc(id: $0.id, title: $0.title, updated: $0.updatedAt, thumb: thumb($0.id), page: max(1, $0.page), pages: max(1, $0.pages))
        }
        s.focus = focus(st)
        focused(st, now, &s)
        return s
    }

    /// the local day of a stored moment (they are kept in UTC: before 7 in the morning in Bangkok that is the day before)
    static func localDay(_ iso: String) -> String {
        guard let d = isoParser.date(from: iso) ?? isoParserPlain.date(from: iso) else { return String(iso.prefix(10)) }
        return OWDay.key(d)
    }
    /// ticked off today? (only what lies near today is worked out: there may be thousands of old ones)
    static func doneToday(_ iso: String, _ now: Date = Date()) -> Bool {
        guard !iso.isEmpty else { return false }
        let k = OWDay.key(now)
        guard iso.hasPrefix(k) || iso.hasPrefix(OWDay.key(OWDay.add(-1, now))) || iso.hasPrefix(OWDay.key(OWDay.add(1, now))) else { return false }
        return localDay(iso) == k
    }

    private static func focus(_ st: ShellState) -> OWFocus {
        var f = OWFocus()
        f.status = st.focusStatus
        f.mode = st.focusMode
        f.minutes = max(1, Int(st.focusPrefs.num("focusMin")))
        f.notify = st.focusPrefs.bool("notifications")
        f.sound = st.focusPrefs.bool("sound")
        f.planned = f.status == "idle" ? Double(f.minutes) * 60_000 : max(1000, st.focusLink.num("planned"))
        f.noLimit = FocusInfo(shell: st).noLimit
        // (the state says how much was left at a moment)
        f.before = f.status == "idle" ? 0 : max(0, f.planned - st.focusLeftMs).rounded()
        f.since = f.status == "running" ? st.focusAt : 0
        // the same running session is always written the same way
        if f.status == "running" { f.since = f.since - f.before; f.before = 0 }
        if f.status != "idle" {
            let task = st.tasks.first { $0.str("id") == st.focusLink.str("taskId") }?.str("title") ?? ""
            f.note = !task.isEmpty ? task : !st.focusLink.str("note").isEmpty ? st.focusLink.str("note") : st.focusLink.str("subject")
        }
        return f
    }

    private static func focused(_ st: ShellState, _ now: Date, _ s: inout OWSnapshot) {
        let today = OWDay.key(now), monday = OWDay.key(OWDay.monday(now))
        var titles: [String: String] = [:], subjects: [String: String] = [:]
        for x in st.tasks { titles[x.str("id")] = x.str("title"); subjects[x.str("id")] = x.str("subject") }
        var projects: [String: String] = [:]
        for p in st.projects { projects[p.str("id")] = p.str("name") }
        var by: [String: Double] = [:]
        for x in st.sessions where x.str("mode") == "focus" {
            let day = x.str("date"), m = x.num("elapsedMs") / 60_000
            s.minutes[day, default: 0] += m
            let words = [titles[x.str("taskId")] ?? "", x.str("note"), x.str("subject")].first { !$0.isEmpty } ?? "Focus"
            if day == today { s.sessions.append(OWSession(id: x.str("id"), title: words, day: day, minutes: m, start: x.num("startedAt"))) }
            if day >= monday {
                let name = [x.str("subject"), subjects[x.str("taskId")] ?? "", projects[x.str("projectId")] ?? ""].first { !$0.isEmpty } ?? ""
                if !name.isEmpty { by[name, default: 0] += m }
            }
        }
        s.sessions = Array(s.sessions.sorted { $0.start > $1.start }.prefix(8))
        s.subjects = by.map { OWSubject(name: $0.key, minutes: $0.value) }.sorted { ($0.minutes, $1.name) > ($1.minutes, $0.name) }
        s.subjects = Array(s.subjects.prefix(3))
        s.subjectsWeek = monday
    }

    private static func look(_ st: ShellState) -> OWLook {
        let t = st.theme
        var l = OWLook()
        l.paper = t.paper
        l.night = t.style == "midnight"
        let set = (st.raw["theme"] as? [String: Any])?["paperSet"] as? [String: Any]
        let palette = !((st.raw["theme"] as? [String: Any])?.str("paper") ?? "").isEmpty
        if t.paper, palette, let p = set {
            l.accent = hex(shellColor(p.str("dark"), t.accent))
            l.accentDark = hex(shellColor(p.str("inkDark"), t.accent))
        } else if t.paper {
            l.accent = "#a85636"
            l.accentDark = "#d9805c"
        } else {
            l.accent = hex(t.accent)
            l.accentDark = l.accent
            // Minimal is black on white, white on black
            if t.style == "minimal" { l.accent = "#111111"; l.accentDark = "#f2f2f2" }
        }
        l.tabs = [hex(t.pMid), hex(t.pDark), hex(t.pSand), hex(t.pLight), "#e0d8cb"]
        return l
    }

    static func hex(_ c: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).getRed(&r, green: &g, blue: &b, alpha: &a)
        let n = { (v: CGFloat) -> Int in Int((max(0, min(1, v)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", n(r), n(g), n(b))
    }

    // MARK: notebook covers, small

    private static func thumb(_ id: String) -> String { id.replacingOccurrences(of: "/", with: "_") + ".jpg" }

    private static func covers(_ st: ShellState, _ docs: [OWDoc]) {
        let keep = Set(docs.map { $0.thumb })
        asked = asked.filter { k in docs.contains { k == "\($0.id)|\($0.updated)" } }
        for d in docs {
            let key = "\(d.id)|\(d.updated)"
            // (while a notebook is open it changes all the time: its cover is made when you close it)
            guard !asked.contains(key), OrbitShell.root?.covered != true else { continue }
            asked.insert(key)
            SavedCovers.load(d.id, key: key) { (img: UIImage?, _: Bool) in
                if let i = img { save(i, d.thumb) } else {
                    // drawn by the web app; it comes back through coverReady
                    OrbitShell.command("cover", ["id": d.id, "key": key])
                }
            }
        }
        // a notebook that is locked now, gone or no longer recent: its picture goes
        pictures.async {
            for n in OWStore.names("thumb/") where !keep.contains(String(n.dropFirst(6))) { OWStore.remove(n) }
        }
    }

    static func coverReady(_ id: String, key: String) {
        let st = OrbitShell.state
        guard let d = st.doc(id), !d.locked, st.docs.filter({ !$0.planner && !$0.locked }).sorted(by: { $0.updatedAt > $1.updatedAt }).prefix(4).contains(where: { $0.id == id }),
              let i = ShellNotebooks.inkCovers.object(forKey: key as NSString) else { return }
        asked.insert(key)
        save(i, thumb(id))
    }

    private static func save(_ i: UIImage, _ name: String) {
        pictures.async {
            let w: CGFloat = 240
            let size = CGSize(width: w, height: (w * i.size.height / max(1, i.size.width)).rounded())
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                UIColor.white.setFill()
                UIRectFill(CGRect(origin: .zero, size: size))
                i.draw(in: CGRect(origin: .zero, size: size))
            }
            guard let d = small.jpegData(compressionQuality: 0.8) else { return }
            if OWStore.get("thumb/" + name) == d { return }
            OWStore.put("thumb/" + name, d)
            DispatchQueue.main.async { if #available(iOS 17.0, *) { WidgetCenter.shared.reloadTimelines(ofKind: "OrbitContinue"); WidgetCenter.shared.reloadTimelines(ofKind: "OrbitToday") } }
        }
    }

    // MARK: a widget was tapped: the parts that are the iPad's own screens

    static func open(_ place: String, _ id: String) {
        guard let root = OrbitShell.root else { return }
        let page = ["tasks": "/tasks", "exam": "/tasks", "addexam": "/tasks", "planexam": "/tasks", "focus": "/focus", "week": "/analytics", "notebooks": "/documents"][place] ?? "/"
        root.go(page)
        // (the page behind it first)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            switch place {
            case "cards": root.pages["/"]?.openCardStudyAll()
            case "addtask":
                root.pages["/"]?.ask("Add to today’s plan", placeholder: "Read chapter 4", button: "Add") { v in OrbitShell.command("addToday", ["title": v]) }
            case "addexam": root.pages["/tasks"]?.addExamAsk()
            case "exam", "planexam":
                guard let page = root.pages["/tasks"], let e = page.upcomingExams().first(where: { id.isEmpty || $0.str("id") == id }) else { return }
                if place == "planexam" { page.planExam(e) } else { page.openExam(e) }
            default: break
            }
        }
    }
}
