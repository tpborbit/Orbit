import Foundation
import Security

/*
 * What the widgets show and what is pressed on them. The app writes one snapshot (OrbitWidgets.swift) into the store
 * both share; the widget reads it. A tick or a timer button in a widget becomes a small piece of its own ("action"),
 * shown at once on top of the snapshot and carried out by Orbit when it next runs (nativeShell.ts "widgetActions").
 *
 * This folder is compiled twice: into the widget extension (ORBIT_WIDGETS is set) and into the app, whose
 * self-test draws every widget to a picture.
 */

struct OWTask: Codable, Equatable, Identifiable {
    var id = "", title = "", due = "", time = ""
    var done = false
    /// the day it was ticked off (yyyy-MM-dd here, not in UTC)
    var doneDay = ""
    /// the exam it is studying for
    var exam = ""
}

struct OWEvent: Codable, Equatable, Identifiable {
    var id = "", title = "", place = "", color = ""
    var start: Double = 0, end: Double = 0
    var allDay = false
    var from: Date { Date(timeIntervalSince1970: start / 1000) }
    var to: Date { Date(timeIntervalSince1970: end / 1000) }
}

struct OWExam: Codable, Equatable, Identifiable {
    var id = "", title = "", due = "", time = ""
    var studied = 0, planned = 0
}

struct OWDeck: Codable, Equatable, Identifiable {
    var name = ""
    var due = 0
    var id: String { name }
}

struct OWDoc: Codable, Equatable, Identifiable {
    var id = "", title = "", updated = "", thumb = ""
    var page = 1, pages = 1
}

struct OWSession: Codable, Equatable, Identifiable {
    var id = "", title = "", day = ""
    var minutes: Double = 0, start: Double = 0
}

struct OWSubject: Codable, Equatable, Identifiable {
    var name = ""
    var minutes: Double = 0
    var id: String { name }
}

struct OWFocus: Codable, Equatable {
    var status = "idle", mode = "focus", note = ""
    /// milliseconds: how long it is, what was done before the running part, when that part began
    var planned: Double = 1_500_000, before: Double = 0, since: Double = 0
    var minutes = 25
    var noLimit = false, notify = false, sound = false

    func elapsed(_ at: Double) -> Double { before + (status == "running" ? max(0, at - since) : 0) }
    func left(_ at: Double) -> Double { max(0, planned - elapsed(at)) }
    /// when a running one reaches zero
    var ends: Double { since + planned - before }
    var focusing: Bool { mode == "focus" && status != "idle" }
}

struct OWLook: Codable, Equatable {
    var paper = true
    /// always dark (Midnight)
    var night = false
    var accent = "#a85636", accentDark = "#d9805c"
    /// the folder tabs: Today, cards, tasks, exam, the rest
    var tabs = ["#b9c7cb", "#4a3b30", "#c9b08a", "#e7c9cb", "#e0d8cb"]
}

struct OWAct: Codable, Equatable {
    var id = UUID().uuidString.lowercased()
    /// milliseconds since 1970: when it was pressed
    var at: Double = (Date().timeIntervalSince1970 * 1000).rounded()
    /// "task" or "focus"
    var kind = ""
    var task = ""
    var done = false
    /// focus: start, pause, resume, finish
    var what = ""
    var minutes = 0
}

struct OWSnapshot: Codable, Equatable {
    var day = ""
    var look = OWLook()
    var tasks: [OWTask] = []
    var events: [OWEvent] = []
    var exams: [OWExam] = []
    var decks: [OWDeck] = []
    var hasCards = false
    /// only the small Today widget is open (Free)
    var small: Bool?
    var cardsDone = 0
    /// cards to study on each of 7 days, `day` first
    var week: [Int] = []
    var docs: [OWDoc] = []
    var focus = OWFocus()
    /// focused minutes a day
    var minutes: [String: Double] = [:]
    var sessions: [OWSession] = []
    var subjects: [OWSubject] = []
    /// the Monday the subjects are for
    var subjectsWeek = ""

    // MARK: worked out for a moment (a widget draws tomorrow's too, before Orbit runs again)

    /// today's plan, by the same rule as Orbit's Today page: due today or late, and what was ticked off today
    func plan(_ d: Date) -> [OWTask] {
        let k = OWDay.key(d)
        return tasks.filter { t in t.done ? t.doneDay == k || t.due == k : !t.due.isEmpty && t.due <= k }
            .sorted { ($0.done ? 1 : 0, $0.time.isEmpty ? "~" : $0.time, $0.due) < ($1.done ? 1 : 0, $1.time.isEmpty ? "~" : $1.time, $1.due) }
    }
    /// after today's plan: the next open task
    func later(_ d: Date) -> OWTask? {
        let k = OWDay.key(d)
        return tasks.filter { !$0.done && $0.due > k }.min { $0.due < $1.due }
    }
    /// what is still to come today (the one going on too)
    func next(_ d: Date) -> [OWEvent] {
        let k = OWDay.key(d)
        return events.filter { !$0.allDay && $0.to > d && OWDay.key($0.from) <= k }.sorted { $0.start < $1.start }
    }
    func allDay(_ d: Date) -> [OWEvent] {
        let from = Calendar.current.startOfDay(for: d), to = from.addingTimeInterval(86400)
        return events.filter { $0.allDay && $0.from < to && $0.to > from }
    }
    func firstTomorrow(_ d: Date) -> OWEvent? {
        let k = OWDay.key(OWDay.add(1, d))
        return events.filter { !$0.allDay && OWDay.key($0.from) == k }.min { $0.start < $1.start }
    }
    func exams(_ d: Date) -> [OWExam] {
        let k = OWDay.key(d)
        return exams.filter { $0.due >= k }.sorted { $0.due < $1.due }
    }
    /// study tasks for an exam: today's and late ones, else the next ones
    func study(_ e: OWExam, _ d: Date) -> [OWTask] {
        let k = OWDay.key(d)
        let mine = tasks.filter { $0.exam == e.id && ($0.done ? $0.doneDay == k : true) }.sorted { ($0.done ? 1 : 0, $0.due) < ($1.done ? 1 : 0, $1.due) }
        let now = mine.filter { $0.done || $0.due <= k }
        return now.isEmpty ? mine : now
    }
    /// cards to study: this day's, and what was left of the days since the snapshot
    func cardsDue(_ d: Date) -> Int {
        let n = max(0, OWDay.between(day, OWDay.key(d)))
        return week.prefix(n + 1).reduce(0, +)
    }
    func cardsAhead(_ d: Date) -> [Int] {
        let n = max(0, OWDay.between(day, OWDay.key(d)))
        guard n < week.count else { return [] }
        return [cardsDue(d)] + Array(week.dropFirst(n + 1))
    }
    func cardsDone(_ d: Date) -> Int { OWDay.key(d) == day ? cardsDone : 0 }
    func focused(_ d: Date) -> Double { minutes[OWDay.key(d)] ?? 0 }
    /// Monday to Sunday
    func weekMinutes(_ d: Date) -> [Double] {
        let m = OWDay.monday(d)
        return (0..<7).map { focused(OWDay.add($0, m)) }
    }
    /// this week against last week by the same day
    func moreThanLastWeek(_ d: Date) -> Double {
        let m = OWDay.monday(d)
        let n = OWDay.between(OWDay.key(m), OWDay.key(d))
        let now = (0...max(0, n)).reduce(0.0) { $0 + focused(OWDay.add($1, m)) }
        let before = (0...max(0, n)).reduce(0.0) { $0 + focused(OWDay.add($1 - 7, m)) }
        return now - before
    }
    func streak(_ d: Date) -> Int {
        var day = d, n = 0
        if focused(day) == 0 { day = OWDay.add(-1, day) }
        while focused(day) > 0 { n += 1; day = OWDay.add(-1, day) }
        return n
    }

    // MARK: pressed in a widget, before Orbit has seen it

    mutating func apply(_ a: OWAct) {
        if a.kind == "task" {
            guard let i = tasks.firstIndex(where: { $0.id == a.task }), tasks[i].done != a.done else { return }
            tasks[i].done = a.done
            tasks[i].doneDay = a.done ? OWDay.key(Date(timeIntervalSince1970: a.at / 1000)) : ""
            if let x = exams.firstIndex(where: { $0.id == tasks[i].exam }) { exams[x].studied = max(0, min(exams[x].planned, exams[x].studied + (a.done ? 1 : -1))) }
            return
        }
        guard a.kind == "focus" else { return }
        settle(a.at)
        switch a.what {
        case "start":
            if focus.focusing { return }
            focus.mode = "focus"
            focus.status = "running"
            focus.note = ""
            focus.noLimit = false
            focus.planned = Double(max(1, a.minutes)) * 60_000
            focus.before = 0
            focus.since = a.at
        case "pause":
            guard focus.status == "running" else { return }
            focus.before = focus.elapsed(a.at)
            focus.status = "paused"
        case "resume":
            guard focus.status == "paused" else { return }
            focus.since = a.at
            focus.status = "running"
        case "finish":
            guard focus.status != "idle" else { return }
            end(focus.elapsed(a.at), a.at)
        default: break
        }
    }

    /// a timer that has run out by then is over (and counts)
    mutating func settle(_ at: Double) {
        if focus.status == "running", focus.left(at) <= 0 { end(focus.planned, focus.ends) }
    }
    private mutating func end(_ ms: Double, _ at: Double) {
        if focus.mode == "focus", ms > 0 {
            let start = Date(timeIntervalSince1970: (at - ms) / 1000)
            let k = OWDay.key(start)
            minutes[k, default: 0] += ms / 60_000
            sessions.insert(OWSession(id: "w\(Int(at))", title: focus.note.isEmpty ? "Focus" : focus.note, day: k, minutes: ms / 60_000, start: at - ms), at: 0)
        }
        focus.status = "idle"
        focus.mode = "focus"
        focus.note = ""
        focus.noLimit = false
        focus.before = 0
        focus.planned = Double(focus.minutes) * 60_000
    }
}

enum OWDay {
    private static let fmt: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "yyyy-MM-dd"; return f }()
    static func key(_ d: Date) -> String { fmt.string(from: d) }
    static func date(_ k: String) -> Date? { k.isEmpty ? nil : fmt.date(from: k) }
    static func add(_ n: Int, _ d: Date) -> Date { Calendar.current.date(byAdding: .day, value: n, to: d) ?? d.addingTimeInterval(Double(n) * 86400) }
    static func between(_ a: String, _ b: String) -> Int {
        guard let x = date(a), let y = date(b) else { return 0 }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: x), to: Calendar.current.startOfDay(for: y)).day ?? 0
    }
    static func monday(_ d: Date) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        return c.dateInterval(of: .weekOfYear, for: d)?.start ?? Calendar.current.startOfDay(for: d)
    }
    static func text(_ d: Date, _ format: String) -> String { let f = DateFormatter(); f.dateFormat = format; return f.string(from: d) }
    static func time(_ d: Date) -> String { text(d, "HH:mm") }
    /// "6h 20m", "45m"
    static func minutes(_ m: Double) -> String { let n = Int(m.rounded()); return n >= 60 ? "\(n / 60)h \(n % 60)m" : "\(n)m" }
}

/// What the app and the widgets share: small named pieces in a keychain group of their own. (An App Group folder would
/// need setting up by hand on Apple's developer site; a keychain group comes with the app's signature.)
enum OWStore {
    static let pressed = "com.ponpaul.orbit.widget-pressed"
    private static let service = "orbit.widgets"
    /// "<team>.com.ponpaul.orbit.shared" (the team comes from the signature, through Info.plist)
    private static let group = ((Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String) ?? "") + "com.ponpaul.orbit.shared"
    /// false: this build isn't signed for it, so the widgets can't see anything (kept in the app's own folder then)
    static let isShared: Bool = {
        let probe = Data("orbit".utf8)
        guard keychainPut("probe", probe) else { return false }
        return keychainGet("probe") == probe
    }()
    private static let own: URL = {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("OrbitWidgets", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    private static func file(_ name: String) -> URL { own.appendingPathComponent(name.replacingOccurrences(of: "/", with: "~")) }

    private static func query(_ name: String?) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccessGroup as String: group]
        if let n = name { q[kSecAttrAccount as String] = n }
        return q
    }
    private static func keychainPut(_ name: String, _ d: Data) -> Bool {
        // (also while the iPad is locked: the Lock Screen shows it; never copied to another device)
        let set: [String: Any] = [kSecValueData as String: d, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let there = SecItemUpdate(query(name) as CFDictionary, set as CFDictionary)
        if there == errSecSuccess { return true }
        guard there == errSecItemNotFound else { return false }
        return SecItemAdd(query(name).merging(set) { $1 } as CFDictionary, nil) == errSecSuccess
    }
    private static func keychainGet(_ name: String) -> Data? {
        var q = query(name)
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    // MARK: named pieces

    @discardableResult static func put(_ name: String, _ d: Data) -> Bool {
        isShared ? keychainPut(name, d) : (try? d.write(to: file(name), options: .atomic)) != nil
    }
    static func get(_ name: String) -> Data? { isShared ? keychainGet(name) : try? Data(contentsOf: file(name)) }
    static func remove(_ name: String) {
        if isShared { SecItemDelete(query(name) as CFDictionary) } else { try? FileManager.default.removeItem(at: file(name)) }
    }
    static func names(_ prefix: String) -> [String] {
        let all: [String]
        if isShared {
            var q = query(nil)
            q[kSecReturnAttributes as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitAll
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let l = out as? [[String: Any]] else { return [] }
            all = l.compactMap { $0[kSecAttrAccount as String] as? String }
        } else {
            all = ((try? FileManager.default.contentsOfDirectory(atPath: own.path)) ?? []).map { $0.replacingOccurrences(of: "~", with: "/") }
        }
        return all.filter { $0.hasPrefix(prefix) }
    }

    // MARK: the snapshot

    /// true: it is another one than before
    static func write(_ s: OWSnapshot) -> Bool {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        guard let d = try? e.encode(s) else { return false }
        if get("snapshot") == d { return false }
        return put("snapshot", d)
    }
    /// as the app wrote it
    static func written() -> OWSnapshot? { get("snapshot").flatMap { try? JSONDecoder().decode(OWSnapshot.self, from: $0) } }
    /// with what was pressed since
    static func read() -> OWSnapshot? {
        guard var s = written() else { return nil }
        for a in actions() { s.apply(a) }
        return s
    }

    // MARK: what was pressed (each on its own, so the app and the widgets never write over each other)

    static func add(_ a: OWAct) {
        guard let d = try? JSONEncoder().encode(a) else { return }
        put("action/" + a.id, d)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(pressed as CFString), nil, nil, true)
    }
    /// oldest first
    static func actions() -> [OWAct] {
        names("action/").compactMap { get($0) }.compactMap { try? JSONDecoder().decode(OWAct.self, from: $0) }.sorted { $0.at < $1.at }
    }
    /// Orbit has carried it out
    static func finished(_ id: String) { remove("action/" + id) }

    /// the length picked on the focus widget
    static var picked: Int? {
        get { get("minutes").flatMap { String(data: $0, encoding: .utf8) }.flatMap { Int($0) } }
        set { put("minutes", Data("\(newValue ?? 25)".utf8)) }
    }
    /// three lengths: 25, 50 and 90, with your own in place of the nearest
    static func lengths(_ mine: Int) -> [Int] {
        var l = [25, 50, 90]
        if !l.contains(mine), mine > 0, let i = l.indices.min(by: { abs(l[$0] - mine) < abs(l[$1] - mine) }) { l[i] = mine }
        return l.sorted()
    }
}

/// an example day (the widget gallery before Orbit was opened, and the self-test's pictures)
enum OWSample {
    static func day(_ now: Date = Date()) -> OWSnapshot {
        let k = OWDay.key(now), d0 = Calendar.current.startOfDay(for: now)
        func at(_ day: Int, _ h: Double) -> Double { (OWDay.add(day, d0).timeIntervalSince1970 + h * 3600) * 1000 }
        func on(_ n: Int) -> String { OWDay.key(OWDay.add(n, now)) }
        var s = OWSnapshot()
        s.day = k
        s.tasks = [
            OWTask(id: "1", title: "Review Pharmacology L8", due: k, done: true, doneDay: k, exam: "e1"),
            OWTask(id: "2", title: "Beta blockers: 20 cards", due: k),
            OWTask(id: "3", title: "Read ยาต้านฮิสตามีน", due: k),
            OWTask(id: "4", title: "Finish lab report", due: k, time: "18:00"),
            OWTask(id: "5", title: "Upper limb nerves", due: k, exam: "e1"),
            OWTask(id: "6", title: "Email Dr Arun", due: k, done: true, doneDay: k),
            OWTask(id: "7", title: "Print anatomy slides", due: on(2)),
        ]
        let h = Double(Calendar.current.component(.hour, from: now))
        s.events = [
            OWEvent(id: "a", title: "Pharmacology lecture", place: "Room 402", color: "#5c7fa8", start: at(0, min(21, h + 1)), end: at(0, min(23, h + 3))),
            OWEvent(id: "b", title: "Anatomy lab", place: "Building B", color: "#8e9b6b", start: at(0, min(22, h + 3.5)), end: at(0, min(23.5, h + 5))),
            OWEvent(id: "c", title: "Biochemistry", place: "Room 210", color: "#c98a5a", start: at(1, 9), end: at(1, 10.5)),
        ]
        s.exams = [OWExam(id: "e1", title: "Anatomy practical", due: on(7), time: "09:00", studied: 3, planned: 5), OWExam(id: "e2", title: "Pharmacology final", due: on(18)), OWExam(id: "e3", title: "Biochemistry quiz", due: on(25))]
        s.hasCards = true
        s.cardsDone = 6
        s.week = [11, 6, 14, 4, 9, 3, 10]
        s.decks = [OWDeck(name: "Beta blockers", due: 6), OWDeck(name: "ANS drugs", due: 3), OWDeck(name: "Upper limb", due: 2)]
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        s.docs = ["Pharmacology L8", "Anatomy lab", "Biochemistry", "ANS drugs"].enumerated().map { i, n in OWDoc(id: "d\(i)", title: n, updated: iso.string(from: now.addingTimeInterval(Double(-i) * 90_000 - 1200)), page: [12, 3, 7, 1][i], pages: [48, 20, 30, 16][i]) }
        for (i, m) in [70.0, 95, 30, 80, 60, 0, 45, 50, 20].enumerated() { s.minutes[on(-i)] = m }
        s.sessions = [OWSession(id: "s1", title: "Beta blockers", day: k, minutes: 25, start: at(0, max(0, h - 2))), OWSession(id: "s2", title: "Anatomy lab prep", day: k, minutes: 45, start: at(0, max(0, h - 4)))]
        s.subjects = [OWSubject(name: "Pharmacology", minutes: 185), OWSubject(name: "Anatomy", minutes: 135)]
        s.subjectsWeek = OWDay.key(OWDay.monday(now))
        return s
    }
}
