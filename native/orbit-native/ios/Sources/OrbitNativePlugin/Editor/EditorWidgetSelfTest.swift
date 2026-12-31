#if targetEnvironment(macCatalyst)
extension EditorViewController { static func widgetShellSteps() -> [(String, () -> Void)] { [] } }
#else
import SwiftUI
import UIKit

/// The Home Screen widgets in the simulator's self-test: a picture of every widget in every size (sizes of the big
/// and the small iPads, light and dark, a full day, long names, nothing at all), and what a press on one does.
extension EditorViewController {
    static func widgetShellSteps() -> [(String, () -> Void)] {
        guard #available(iOS 17.0, *) else { return [] }
        return [
            ("native shell: widgets' pictures", {
                MainActor.assumeIsolated {
                    var bad: [String] = []
                    let day = OWSample.day()
                    let scenes: [(String, OWSnapshot?, Bool, Bool)] = [
                        ("light", day, false, false), ("dark", day, true, false), ("mini", WidgetPictures.long(day), false, true),
                        ("empty", OWSnapshot(), false, false), ("real", OWStore.read(), false, false),
                    ]
                    for (name, s, dark, mini) in scenes where !WidgetPictures.sheet(name, s, dark: dark, mini: mini) { bad.append(name) }
                    var run = day
                    let now = Date().timeIntervalSince1970 * 1000
                    run.apply(OWAct(at: now - 560_000, kind: "focus", what: "start", minutes: 25))
                    if !WidgetPictures.sheet("running", run, dark: false, mini: false) { bad.append("running") }
                    SelfTest.log(bad.isEmpty ? "widgets pictures PASS" : "widgets pictures FAIL (\(bad.joined(separator: ", ")))")
                }
            }),
            ("native shell: widgets show what Today shows", {
                let s = OrbitWidgets.snapshot(OrbitShell.state)
                let st = OrbitShell.state
                let today = ShellDates.key()
                let mine = st.tasks.filter { let d = $0.str("dueDate"); return !d.isEmpty && (d == today || (d < today && $0.str("status") != "done")) || ($0.str("status") == "done" && OrbitWidgets.doneToday($0.str("completedAt"))) }
                let due = ShellPage.cardDecks(st.cards).reduce(0) { $0 + $1.due }
                // (as Today counts it, from what Orbit has now: a hidden page may still hold an older state)
                let fresh = ShellPage(frame: .zero)
                fresh.st = st
                let streak = fresh.streak()
                let locked = Set(st.docs.filter { $0.locked }.map { $0.id })
                var bad: [String] = []
                if s.plan(Date()).count != min(120, mine.count) { bad.append("plan \(s.plan(Date()).count) not \(mine.count)") }
                if s.cardsDue(Date()) != due { bad.append("cards \(s.cardsDue(Date())) not \(due)") }
                if s.streak(Date()) != streak { bad.append("streak \(s.streak(Date())) not \(streak)") }
                if s.docs.contains(where: { locked.contains($0.id) }) { bad.append("a locked notebook") }
                SelfTest.log(bad.isEmpty ? "widgets same numbers PASS (\(mine.count) tasks, \(due) cards, \(s.events.count) events, \(s.docs.count) notebooks)" : "widgets same numbers FAIL (\(bad.joined(separator: "; ")))")
                SelfTest.log(OWStore.isShared ? "widgets shared store PASS" : "widgets shared store FAIL")
            }),
            ("native shell: a tick on a widget", {
                let title = "Widget tick \(Int(Date().timeIntervalSince1970))"
                OrbitShell.command("addToday", ["title": title])
                WidgetPictures.wait(12, { OrbitShell.state.tasks.contains { $0.str("title") == title } }) { there in
                    guard there, let id = OrbitShell.state.tasks.first(where: { $0.str("title") == title })?.str("id") else { SelfTest.log("widgets tick FAIL (no task)"); return }
                    // (pressed a moment after it was made)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        OWStore.add(OWAct(kind: "task", task: id, done: true))
                        let at = OWStore.read()?.tasks.first { $0.id == id }?.done == true
                        WidgetPictures.wait(12, { OrbitShell.state.tasks.first { $0.str("id") == id }?.str("status") == "done" && OWStore.actions().isEmpty }) { ok in
                            SelfTest.log(ok ? "widgets tick PASS (shown at once: \(at))" : "widgets tick FAIL (\(OWStore.actions().count) waiting)")
                            OrbitShell.command("deleteTask", ["id": id])
                        }
                    }
                }
            }),
            ("native shell: the focus widget's buttons", {
                OrbitShell.command("focusStop")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    let now = Date().timeIntervalSince1970 * 1000
                    OWStore.add(OWAct(at: now - 60_000, kind: "focus", what: "start", minutes: 50))
                    WidgetPictures.wait(8, { OrbitShell.state.focusStatus == "running" }) { ran in
                        let left = OrbitShell.state.focusLeft
                        OWStore.add(OWAct(kind: "focus", what: "pause"))
                        WidgetPictures.wait(8, { OrbitShell.state.focusStatus == "paused" }) { paused in
                            let ok = ran && paused && abs(left - 49 * 60) < 15
                            SelfTest.log(ok ? "widgets focus PASS" : "widgets focus FAIL (ran \(ran), paused \(paused), left \(Int(left)))")
                            OrbitShell.command("focusStop")
                        }
                    }
                }
            }),
            ("look up without internet: a word from a pack on the iPad", {
                let old = OfflineWiki.dir
                let med = OfflineWiki.find("Paracetamol").found?.text ?? ""
                SelfTest.log(med.hasPrefix("Paracetamol") && OfflineWiki.find("ACE inhibitors").found != nil ? "offline medicine PASS" : "offline medicine FAIL (\(med.prefix(60)))")
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("samut-wiki-\(UUID().uuidString)", isDirectory: true)
                try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
                OfflineWiki.dir = tmp
                try? Data(base64Encoded: OfflineTestPack.data)?.write(to: OfflineWiki.file("en-medicine"))
                let whole = OfflineWiki.isPack(OfflineWiki.file("en-medicine"))
                let a = OfflineWiki.find("Kidneys,").found?.text ?? ""
                let b = OfflineWiki.find("cafe-au lait").found?.text ?? ""
                let n = OfflineWiki.find("kidn").near
                let none = OfflineWiki.find("zebra").found == nil
                let ok = whole && a.hasPrefix("The kidneys are") && b.contains("☕") && n.contains("Kidney stone") && none
                SelfTest.log(ok ? "offline wiki PASS" : "offline wiki FAIL (\(whole) \(a) | \(b) | \(n) | \(none))")
                // the panel itself, as if there were no internet
                OrbitNet.pretendOffline = true
                SelfTest.busy += 1
                LookUpController.canShow("kidney") { ours in
                    SelfTest.log(ours ? "offline look up opens PASS" : "offline look up opens FAIL")
                    guard let h = OrbitShell.root?.host else { OrbitNet.pretendOffline = false; OfflineWiki.dir = old; SelfTest.busy -= 1; return }
                    let vc = LookUpController(term: "kidney", host: nil)
                    h.present(vc, animated: false)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        SelfTest.picture("look-up-offline")
                        vc.dismiss(animated: false)
                        OrbitNet.pretendOffline = false
                        OfflineWiki.dir = old
                        SelfTest.busy -= 1
                    }
                }
            }),
            ("sync folder: the folder itself picked on the second iPad", {
                let fm = FileManager.default
                let top = fm.temporaryDirectory.appendingPathComponent("samut-inside-\(UUID().uuidString)", isDirectory: true)
                let picked = top.appendingPathComponent("Orbit Sync", isDirectory: true)
                try? fm.createDirectory(at: picked, withIntermediateDirectories: true)
                let a = OrbitSyncFolder.inside(top).path == picked.path
                let b = OrbitSyncFolder.inside(picked).path == picked.path
                let nested = picked.appendingPathComponent("Orbit Sync", isDirectory: true)
                try? fm.createDirectory(at: nested, withIntermediateDirectories: true)
                try? Data("{}".utf8).write(to: nested.appendingPathComponent("library.json"))
                let c = OrbitSyncFolder.inside(picked).path == nested.path
                SelfTest.log(a && b && c ? "sync folder inside PASS" : "sync folder inside FAIL (\(a) \(b) \(c))")
            }),
            ("native shell: where your notes are kept", {
                // (the test folder is on since the sync checks: the page says how far it is)
                guard let r = OrbitShell.root else { return }
                r.go("/settings")
                r.settings.open("keep")
                OrbitShell.command("keepCheck")
                WidgetPictures.wait(20, { ((OrbitShell.state.raw["keep"] as? [String: Any])?.str("phase") ?? "") == "done" }) { ok in
                    let k = OrbitShell.state.raw["keep"] as? [String: Any] ?? [:]
                    SelfTest.log(ok ? "keep folder filled PASS" : "keep folder filled FAIL (\(k.str("phase")) \(k.str("problem")), \(Int(k.num("out"))) out, \(Int(k.num("in"))) in)")
                    SelfTest.log(r.settings.pageId == "keep" && r.settings.rowCount > 1 ? "keep page PASS" : "keep page FAIL")
                    SelfTest.picture("settings-keep")
                }
            }),
            ("native shell: your plan", {
                guard let r = OrbitShell.root else { SelfTest.log("plans FAIL (no shell)"); return }
                r.go("/settings")
                r.settings.open("about")
                SelfTest.busy += 1
                SamutPlans.show(from: r)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    var top: UIViewController? = r.host
                    while let p = top?.presentedViewController, !p.isBeingDismissed { top = p }
                    let shown = (top as? UINavigationController)?.viewControllers.first is ShellPlansController
                    SelfTest.log(shown ? "plans PASS" : "plans FAIL (not open)")
                    SelfTest.picture("plans")
                    guard shown else { SelfTest.busy -= 1; return }
                    // with room (an iPad on its side) the three stand next to each other
                    guard UIDevice.current.userInterfaceIdiom == .pad else { top?.dismiss(animated: false) { SelfTest.busy -= 1 }; return }
                    top?.preferredContentSize = CGSize(width: 940, height: 720)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        func cards(_ v: UIView) -> [UIView] { ["plans-yearly", "plans-monthly", "plans-lifetime"].contains(v.accessibilityIdentifier ?? "") ? [v] : v.subviews.flatMap(cards) }
                        let f = cards(top?.view ?? UIView()).map { $0.convert($0.bounds, to: nil) }
                        let side = f.count == 3 && abs(f[0].minY - f[2].minY) < 2 && f[2].minX > f[0].maxX && abs(f[0].height - f[2].height) < 2
                        SelfTest.log(side ? "plans in columns PASS" : "plans in columns FAIL \(f.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))×\(Int($0.height))" })")
                        SelfTest.picture("plans-wide")
                        top?.dismiss(animated: false) { SelfTest.busy -= 1 }
                    }
                }
            }),
            ("plan limits: nothing is locked, then as a Free user", {
                guard let r = OrbitShell.root else { SelfTest.log("limits FAIL (no shell)"); return }
                var bad: [String] = []
                func want(_ ok: Bool, _ what: String) { if !ok { bad.append(what) } }
                SamutPlan.tryFree = false
                want(SamutPlan.live || SamutPlan.full, "locked before launch")
                want(SamutPlan.allows("newBoard", [:]) && SamutPlan.ask(.tape), "asked before launch")
                SamutPlan.forgetTries()
                SamutPlan.tryFree = true
                want(!SamutPlan.full, "still open as Free")
                let real = OrbitShell.state.docs
                func have(_ n: Int, planner: Bool = false) {
                    OrbitShell.state.docs = (0..<n).map { ShellDoc(["id": "t\($0)", "title": "Test \($0)", "planner": planner]) }
                    OrbitShell.state.boards = []
                }
                let boards = OrbitShell.state.boards
                have(2)
                want(SamutPlan.allows("newNotebook", ["title": "A"]), "third notebook")
                want(SamutPlan.allows("importPaths", ["names": ["a.pdf"]]), "third by import")
                have(9, planner: true)
                want(SamutPlan.allows("newNotebook", ["title": "A"]), "planners counted")
                have(3)
                want(SamutPlan.allows("newNotebook", ["title": SamutWalk.practice]), "practice notebook")
                want(SamutPlan.allows("importPaths", ["names": ["a.pdf"], "as": "into"]), "pages into a notebook")
                want(SamutPlan.allows("importPaths", ["names": ["old.orbit"]]), "a copy coming back")
                want(SamutPlan.allows("restoreTrash", [:]) && SamutPlan.allows("syncNow", [:]) && SamutPlan.allows("backupNow", [:]), "restore, sync, backup")
                // three tries, then the plans
                want(SamutPlan.ask(.handout) && SamutPlan.ask(.handout) && SamutPlan.ask(.handout) && SamutPlan.left(.handout) == 0, "three tries")
                want(SamutPlan.ask(.oven), "the oven is a gift")
                want(SamutPlan.mostPages == 100, "import length")
                want(OrbitWidgets.snapshot(OrbitShell.state).small == true, "widgets")
                want(!SamutPlan.allows("newNotebook", ["title": "A"]), "fourth notebook")
                OrbitShell.state.docs = real
                OrbitShell.state.boards = boards
                SelfTest.busy += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                    var top: UIViewController? = r.host
                    while let p = top?.presentedViewController, !p.isBeingDismissed { top = p }
                    let shown = (top as? UINavigationController)?.viewControllers.first is ShellPlansController
                    if !shown { bad.append("the plans didn't come up") }
                    SelfTest.log(bad.isEmpty ? "plan limits PASS" : "plan limits FAIL (\(bad.joined(separator: ", ")))")
                    SelfTest.picture("plans-free")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        SamutPlan.tryFree = false
                        SamutPlan.forgetTries()
                        if shown { top?.dismiss(animated: false) { SelfTest.busy -= 1 } } else { SelfTest.busy -= 1 }
                    }
                }
            }),
            ("plan ended: choose three", {
                guard let r = OrbitShell.root else { SelfTest.log("plan end FAIL (no shell)"); return }
                var bad: [String] = []
                func want(_ ok: Bool, _ what: String) { if !ok { bad.append(what) } }
                let docs = OrbitShell.state.docs, boards = OrbitShell.state.boards
                let keys = ["samut-kept-notebooks", "samut-kept-chosen"]
                let before = keys.map { UserDefaults.standard.object(forKey: $0) }
                SamutPlan.forgetChoice()
                SamutPlan.tryFree = false
                // five notebooks (t4 written in last), a planner and the practice notebook
                var fake = (0..<5).map { ShellDoc(["id": "t\($0)", "title": "Test \($0)", "updatedAt": "2026-01-0\($0 + 1)T10:00:00.000Z"]) }
                fake.append(ShellDoc(["id": "p", "title": "Planner", "planner": true]))
                fake.append(ShellDoc(["id": "w", "title": SamutWalk.practice]))
                OrbitShell.state.docs = fake
                OrbitShell.state.boards = []
                want(SamutPlan.live || SamutPlan.mayWrite("t0"), "locked before launch")
                SamutPlan.tryFree = true
                want(SamutPlan.writingLimited, "not limited as Free")
                want(["t4", "t3", "t2"].allSatisfy { SamutPlan.mayWrite($0) }, "the latest three")
                want(!SamutPlan.mayWrite("t1") && !SamutPlan.mayWrite("t0"), "an older one open")
                want(SamutPlan.mayWrite("p") && SamutPlan.mayWrite("w") && SamutPlan.mayWrite("unknown"), "planner, practice, unknown")
                want(SamutPlan.allows("importPaths", ["names": ["a.pdf"], "as": "into", "docId": "t4"]), "pages into a chosen one")
                want(!SamutPlan.allows("importPaths", ["names": ["a.pdf"], "as": "into", "docId": "t0"]), "pages into a read one")
                want(SamutPlan.choose(["t0", "t1"]), "choosing")
                want(SamutPlan.mayWrite("t0") && SamutPlan.mayWrite("t1") && !SamutPlan.mayWrite("t4"), "the chosen two")
                want(SamutPlan.choose(["t0", "t1", "t2"]) && SamutPlan.mayWrite("t2"), "filling the free place")
                want(!SamutPlan.choose(["t0", "t1", "t3"]) && !SamutPlan.mayWrite("t3"), "swapped too soon")
                // the model takes nothing while it is only read
                let m = EditorModel(docId: "plan-end", objects: [])
                m.readOnly = true
                if let o = EdObject(["id": "x", "ownerId": "plan-end:1", "type": "text", "x": 1.0, "y": 1.0, "width": 10.0, "height": 10.0, "data": [String: Any]()]) { m.commit([(o.id, o)]) }
                want(m.objects.isEmpty && !m.canUndo, "written in a read notebook")
                SelfTest.busy += 1
                SamutChooseController.show(from: r)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    var top: UIViewController? = r.host
                    while let p = top?.presentedViewController, !p.isBeingDismissed { top = p }
                    let shown = (top as? UINavigationController)?.viewControllers.first is SamutChooseController
                    if !shown { bad.append("the sheet didn't come up") }
                    SelfTest.picture("plan-choose")
                    SamutPlan.tryFree = false
                    want(SamutPlan.live || SamutPlan.mayWrite("t4"), "still locked afterwards")
                    OrbitShell.state.docs = docs
                    OrbitShell.state.boards = boards
                    for (k, v) in zip(keys, before) { UserDefaults.standard.set(v, forKey: k) }
                    SelfTest.log(bad.isEmpty ? "plan end PASS" : "plan end FAIL (\(bad.joined(separator: ", ")))")
                    if shown { top?.dismiss(animated: false) { SelfTest.busy -= 1 } } else { SelfTest.busy -= 1 }
                }
            }),
            ("native shell: a tap on a widget opens its page", {
                OrbitShell.root?.go("/")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    OrbitShell.command("widgetOpen", ["place": "week", "id": ""])
                    WidgetPictures.wait(6, { OrbitShell.root?.section == "/analytics" }) { ok in
                        SelfTest.log(ok ? "widgets open PASS" : "widgets open FAIL (\(OrbitShell.root?.section ?? "nothing"))")
                        OrbitShell.root?.go("/")
                    }
                }
            }),
        ]
    }
}

@available(iOS 17.0, *)
enum WidgetPictures {
    static func wait(_ seconds: Double, _ test: @escaping () -> Bool, _ done: @escaping (Bool) -> Void) {
        if test() { done(true); return }
        if seconds <= 0 { done(false); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { wait(seconds - 0.25, test, done) }
    }

    /// long names, many of everything
    static func long(_ day: OWSnapshot) -> OWSnapshot {
        var s = day
        s.tasks = s.tasks.map { var t = $0; t.title += " and everything about the autonomic nervous system"; return t }
        for i in 0..<9 { s.tasks.append(OWTask(id: "x\(i)", title: "อ่านบทที่ \(i + 1) ยาที่ใช้รักษาโรคหัวใจและหลอดเลือด", due: s.day)) }
        s.exams = s.exams.map { var e = $0; e.title = "Integrated cardiovascular and respiratory " + e.title; return e }
        s.docs = s.docs.map { var d = $0; d.title = "Lecture 8 · " + d.title + " with notes from the review class"; d.pages = 1248; return d }
        s.decks = (0..<9).map { OWDeck(name: "Pharmacology of the autonomic nervous system \($0)", due: 120 - $0) }
        s.week = [1240, 88, 96, 104, 57, 61, 43]
        s.events = s.events.map { var e = $0; e.title += " with Professor Somchai"; e.place = "Lecture theatre 2, Building 14"; return e }
        s.subjects = [OWSubject(name: "Pharmacology of the autonomic nervous system", minutes: 1185)]
        return s
    }

    /// every widget in every size on one picture (Documents/tour/widgets-<name>.png)
    @MainActor static func sheet(_ name: String, _ s: OWSnapshot?, dark: Bool, mini: Bool) -> Bool {
        let m = OWMoment(date: Date(), snapshot: s)
        let t = OWTheme(look: m.s.look, dark: dark || m.s.look.night)
        let a: CGFloat = mini ? 141 : 170, b: CGFloat = mini ? 305.5 : 378.5, c: CGFloat = mini ? 634.5 : 795
        func box<V: View>(_ v: V, _ w: CGFloat, _ h: CGFloat) -> some View {
            v.frame(width: w, height: h).background(t.bg).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        func column<V: View>(@ViewBuilder _ make: @escaping (OWSize) -> V) -> some View {
            VStack(alignment: .leading, spacing: 18) { box(make(.small), a, a); box(make(.medium), b, a); box(make(.large), b, b) }
        }
        let all = VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top, spacing: 18) { column { OWToday(m: m, t: t, size: $0) }; column { OWPlan(m: m, t: t, size: $0) }; column { OWExamView(m: m, t: t, size: $0) }; column { OWCards(m: m, t: t, size: $0) } }
            HStack(alignment: .top, spacing: 18) {
                column { OWContinue(m: m, t: t, size: $0) }; column { OWFocusView(m: m, t: t, size: $0) }; column { OWWeek(m: m, t: t, size: $0) }
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) { OWExamLock(m: m, kind: .round).frame(width: 76, height: 76); OWCardsLock(m: m).frame(width: 76, height: 76); OWFocusLock(m: m).frame(width: 76, height: 76) }
                    OWTodayLock(m: m, line: false).frame(width: 172, height: 76)
                    OWExamLock(m: m, kind: .box).frame(width: 172, height: 76)
                    OWTodayLock(m: m, line: true).frame(width: 260, alignment: .leading)
                    OWExamLock(m: m, kind: .line).frame(width: 260, alignment: .leading)
                }.foregroundStyle(.white)
            }
            box(OWToday(m: m, t: t, size: .wide), c, b)
        }
        .padding(30)
        .background(Color(ow: dark ? "#33404a" : "#8b9a94"))
        .environment(\.colorScheme, dark ? .dark : .light)
        let r = ImageRenderer(content: all)
        r.scale = 1.5
        guard let img = r.uiImage, let d = img.pngData() else { return false }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tour", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try? d.write(to: dir.appendingPathComponent("widgets-\(name).png"))) != nil
    }
}
#endif
