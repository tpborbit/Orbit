import UIKit

/// What is free and what comes with a plan. Every limit is asked here and nowhere else, only when someone starts
/// something: syncing, restoring and undoing never ask.
enum SamutPlan {
    /// The launch switch. Off: nothing is locked for anyone, and only the owner sees the plans (to try them).
    static let live = false
    /// the day it launched: the oven is a gift for two months from then (nil: not launched, still a gift)
    static let launchDay: Date? = nil

    static let notebooks = 3, pages = 100, spare = 10, minutes = 30, tries = 3

    enum Thing: String, CaseIterable {
        case notebooks, pages, handwriting, font, handout, practice, anki, transcript, recording, tape, oven, cafe, insights, pets, widgets, cloud, plan

        /// can be tried before paying
        var hasTries: Bool { [.handwriting, .handout, .practice, .oven, .cafe].contains(self) }
        var symbol: String {
            switch self {
            case .notebooks, .plan: return "books.vertical"
            case .pages: return "doc.on.doc"
            case .handwriting: return "signature"
            case .font: return "textformat"
            case .handout: return "text.below.photo"
            case .practice: return "eye.slash"
            case .anki: return "rectangle.on.rectangle.angled"
            case .transcript: return "text.quote"
            case .recording: return "mic"
            case .tape: return "bandage"
            case .oven: return "oven"
            case .cafe: return "cup.and.saucer"
            case .insights: return "chart.bar"
            case .pets: return "pawprint"
            case .widgets: return "square.grid.2x2"
            case .cloud: return "cloud"
            }
        }
        var title: String {
            switch self {
            case .notebooks: return "Room for every notebook"
            case .pages: return "Notebooks as long as you need"
            case .handwriting: return "Type in your own handwriting"
            case .font: return "Your handwriting as a font"
            case .handout: return "Handouts from your slides"
            case .practice: return "Practice sheets from your notes"
            case .anki: return "All your Anki decks"
            case .transcript: return "Your lecture, written out"
            case .recording: return "Record the whole lecture"
            case .tape: return "Tapes of your own"
            case .oven: return "The Cookie oven"
            case .cafe: return "The Café"
            case .insights: return "See how you really study"
            case .pets: return "13 more friends"
            case .widgets: return "Every widget, every size"
            case .cloud: return "20 GB in Samut’s cloud"
            case .plan: return "Everything in Samut"
            }
        }
        /// why this came up, in a sentence
        var why: String {
            switch self {
            case .notebooks: return "Free has \(SamutPlan.notebooks) notebooks, and you have them all. A plan has no limit."
            case .pages: return "Free notebooks have \(SamutPlan.pages) pages. With a plan they go on. What you wrote stays, and you can keep writing on it."
            case .handwriting: return "You’ve used your \(SamutPlan.tries) free tries. A plan turns everything you type into your own letters."
            case .font: return "A plan makes a font file of your letters, for Word, Pages, Canva and your other devices."
            case .handout: return "You’ve used your \(SamutPlan.tries) free tries. A plan makes handouts with lines for notes from any slides."
            case .practice: return "You’ve used your \(SamutPlan.tries) free tries. A plan makes sheets with every answer covered."
            case .anki: return "Free has one Anki deck, and as many cards of your own as you like. A plan has no limit."
            case .transcript: return "A plan writes out what was said, on your \(OrbitDevice.name). The recording itself stays free."
            case .recording: return "Free records \(SamutPlan.minutes) minutes at a time. What was recorded is saved. A plan has no limit."
            case .tape: return "All ready-made tapes are free. A plan saves your own, also from a photo."
            case .oven, .cafe: return "You’ve used your \(SamutPlan.tries) free visits. A plan keeps it open. The Timer and Study with me are always free."
            case .insights: return "Free shows the last 7 days. A plan shows months, by subject and task."
            case .pets: return "Ginger is free. A plan lets everyone else out too."
            case .widgets: return "The small Today widget is free. A plan opens the others, in every size."
            case .cloud: return "Your notebooks on every device, also on the web. iCloud sync is free."
            case .plan: return "Writing and planning are free. A plan opens the rest."
            }
        }
    }

    // MARK: who

    private static var account: [String: Any] { OrbitShell.state.account }
    /// had an account by 26 December 2026: Lifetime is a gift
    static var tester: Bool { account.bool("tester") }
    /// Settings › Your plan › Try as a Free user (the owner and testers, on this device)
    static var tryFree: Bool {
        get { UserDefaults.standard.bool(forKey: "samut-try-free") }
        set { UserDefaults.standard.set(newValue, forKey: "samut-try-free"); OrbitWidgets.changed(); NotificationCenter.default.post(name: SamutStore.changed, object: nil) }
    }
    static var limitsOn: Bool { live || tryFree }
    static var paying: Bool { !SamutStore.owned.isDisjoint(with: [.yearly, .monthly, .lifetime]) }
    /// 30 days after a plan ends, everything still works
    static var stillOpen: Bool { SamutStore.lastPaid.map { Date().timeIntervalSince($0) < 30 * 86400 } ?? false }
    /// nothing is locked
    static var full: Bool {
        if !limitsOn { return true }
        if paying { return true }
        return !tryFree && (tester || stillOpen)
    }
    /// the row in Settings
    static var visible: Bool { live || account.bool("admin") || tryFree }
    static var name: String {
        if SamutStore.owned.contains(.lifetime) { return "Lifetime" }
        if SamutStore.owned.contains(.yearly) { return "Yearly" }
        if SamutStore.owned.contains(.monthly) { return "Monthly" }
        if tryFree { return "Free (trying it)" }
        return tester ? "Lifetime, a gift" : !live ? "Everything is open" : "Free"
    }

    static var ovenGiftEnds: Date? { launchDay.flatMap { Calendar.current.date(byAdding: .month, value: 2, to: $0) } }
    static var ovenIsGift: Bool { ovenGiftEnds.map { Date() < $0 } ?? true }

    // MARK: tries

    private static func key(_ t: Thing) -> String { "samut-tries-" + t.rawValue }
    static func left(_ t: Thing) -> Int { max(0, tries - UserDefaults.standard.integer(forKey: key(t))) }
    static func forgetTries() { Thing.allCases.forEach { UserDefaults.standard.removeObject(forKey: key($0)) } }

    /// Can this go on? If not, the plans come up, about this thing. A try is used only when `use` is true.
    @discardableResult
    static func ask(_ t: Thing, use: Bool = true) -> Bool {
        if full { return true }
        if t == .oven && ovenIsGift { return true }
        if t.hasTries, left(t) > 0 {
            if use {
                UserDefaults.standard.set(UserDefaults.standard.integer(forKey: key(t)) + 1, forKey: key(t))
                let n = left(t)
                OrbitShell.root?.toast(n == 0 ? "That was your last free try" : "\(n) free \(n == 1 ? "try" : "tries") left")
            }
            return true
        }
        show(t)
        return false
    }

    static func show(_ t: Thing) { DispatchQueue.main.async { if let r = OrbitShell.root { SamutPlans.show(from: r, about: t) } } }

    // MARK: notebooks

    /// yours that count: not the planner, day pages or the practice notebook (the Recycle Bin isn't in the list)
    static var counted: Int {
        let st = OrbitShell.state
        return st.docs.filter { !$0.planner && !SamutWalk.practices.contains($0.title) }.count + st.boards.filter { $0.str("plannerDate").isEmpty }.count
    }

    /// (added to what the web app is asked) a Free import stops after this many pages; nil: all of them
    static var mostPages: Int? { full ? nil : pages }

    /// (OrbitShell.command) false: the plans are up instead
    static func allows(_ cmd: String, _ d: [String: Any]) -> Bool {
        guard !full else { return true }
        // pages for a notebook that is only read: not taken
        if cmd.hasPrefix("import"), d["as"] as? String == "into", let id = d["docId"] as? String, !mayWrite(id) {
            DispatchQueue.main.async { OrbitShell.root?.toast("That notebook is reading only. Choose it, or import as a new notebook.") }
            return false
        }
        switch cmd {
        case "newNotebook":
            if SamutWalk.practices.contains(d["title"] as? String ?? "") { return true }
            return room(for: 1)
        case "newBoard", "duplicateDoc": return room(for: 1)
        case "importPaths":
            // pages for a notebook that is there already, a deck, or one of Samut's own files (a copy coming back)
            if d["as"] as? String == "into" { return true }
            let names = d["names"] as? [String] ?? []
            return room(for: names.filter { counts($0) }.count)
        case "importIncoming": return d["as"] as? String == "into" || !counts(d["name"] as? String ?? "file.pdf") || room(for: 1)
        case "importLink": return d["as"] as? String == "into" || room(for: 1)
        case "focusStart": return roomIsOpen()
        case "focusDo": return !["start", "order"].contains(d["action"] as? String ?? "") || roomIsOpen()
        default: return true
        }
    }

    /// a command of the open notebook that would change it
    private static func changes(_ cmd: String, _ d: [String: Any]) -> Bool {
        if cmd == "incoming" { return d["action"] as? String == "here" }
        return ["page-add", "page-duplicate", "page-delete", "page-move", "page-rotate", "page-template", "page-flag", "pages-paste", "pages-delete",
                "pages-flag", "pages-restore", "pages-redelete", "scan-pages", "rename", "layers", "store-image", "store-file", "place-sticker",
                "record-start", "recording-delete", "transcribe-again", "handwrite"].contains(cmd)
    }

    private static func counts(_ name: String) -> Bool {
        !["apkg", "colpkg", "orbit", "samut", "json"].contains((name as NSString).pathExtension.lowercased())
    }
    private static func room(for n: Int) -> Bool {
        guard n > 0, counted + n > notebooks else { return true }
        show(.notebooks)
        return false
    }
    /// the oven and the café, as a session starts in them
    private static func roomIsOpen() -> Bool {
        switch FocusRoomKind.chosen {
        case .cookie: return ask(.oven)
        case .cafe: return ask(.cafe)
        default: return true
        }
    }

    // MARK: in a notebook

    /// (the notebook's commands) false: the plans are up instead. Undoing a deleted page never asks.
    static func allows(_ e: EditorViewController, _ d: [String: Any]) -> Bool {
        guard !full, let cmd = d["cmd"] as? String else { return true }
        // a notebook that is only read: nothing that changes it (copy, export, search, play and study go on)
        if e.readingOnly, changes(cmd, d) {
            e.showToast("Reading only. Choose notebooks to write in this one.")
            return false
        }
        switch cmd {
        case "page-add", "page-duplicate", "pages-paste", "scan-pages":
            // (the planner and day pages have no limit)
            guard let doc = OrbitShell.state.docs.first(where: { $0.id == e.config.docId }), !doc.planner else { return true }
            let more = cmd == "pages-paste" ? max(1, e.config.pageClip) : max(1, Int(num(d["count"], 1)))
            let after = e.config.pages.count + more
            if after > pages + spare { show(.pages); return false }
            if after >= pages { e.showToast("\(max(0, pages + spare - after)) spare pages left") }
            else if after >= pages - spare { e.showToast("\(pages - after) pages left in this notebook") }
            return true
        case "handout": return ask(.handout)
        case "export": return d["tapes"] as? String != "covered" || ask(.practice)
        case "transcript", "transcribe-again": show(.transcript); return false
        default: return true
        }
    }
}
