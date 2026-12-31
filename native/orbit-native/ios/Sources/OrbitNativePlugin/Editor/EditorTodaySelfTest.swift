import UIKit
import WebKit

/// the simulator's checks for the Today / Tasks / Flashcards redesign (Orbit-today-tasks-flashcards-design.pdf),
/// each with a named picture ("snap <name>") to look at
extension EditorViewController {
    /// every page outside the notebook, one picture each, without the tour card: "design-today" … and the same in a
    /// narrow window (Split View); also checks that nothing on a page sticks out of it
    static func designPictureSteps() -> [(String, () -> Void)] {
        /// the first thing drawn past the page's right edge (what scrolls sideways may)
        func sticksOut(_ v: UIView, _ page: UIView) -> UIView? {
            if v.isHidden || v is UIScrollView { return nil }
            // (iPadOS's own parts inside a control reach past it)
            if String(describing: type(of: v)).hasPrefix("_UI") { return nil }
            if v.bounds.width > 0, v.convert(v.bounds, to: page).maxX > page.bounds.width + 1 { return v }
            for s in v.subviews { if let bad = sticksOut(s, page) { return bad } }
            return nil
        }
        func walk(_ routes: [(String, String)], width: CGFloat?, tag: String, dark: Bool = false) {
            guard let r = OrbitShell.root else { SelfTest.log("design \(tag) FAIL (no shell)"); return }
            OrbitTour.dismiss(in: r)
            let full = r.superview?.bounds ?? r.bounds
            if let w = width { r.frame = CGRect(x: 0, y: 0, width: w, height: full.height) }
            let light = OrbitShell.state.setting("theme", "system")
            if dark { OrbitShell.command("settings", ["patch": ["theme": "dark"]]) }
            var wide: [String] = []
            var i = 0
            func visit() {
                guard i < routes.count else {
                    r.frame = full
                    r.setNeedsLayout()
                    if dark { OrbitShell.command("settings", ["patch": ["theme": light]]) }
                    SelfTest.busy -= 1
                    SelfTest.log(wide.isEmpty ? "design \(tag) PASS" : "design \(tag) FAIL (wider than the page: \(wide.joined(separator: ", ")))")
                    return
                }
                let (route, name) = routes[i]
                i += 1
                r.go(route)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    if let p = r.pages[route] {
                        p.layoutIfNeeded()
                        if let v = sticksOut(p.stack, p) { wide.append("\(name): \(type(of: v))") }
                    }
                    SelfTest.picture("design-\(tag)-\(name)")
                    visit()
                }
            }
            SelfTest.busy += 1
            visit()
        }
        let first: [(String, String)] = [("/", "today"), ("/planner", "planner"), ("/tasks", "tasks"), ("/projects", "projects")]
        let second: [(String, String)] = [("/study", "study"), ("/analytics", "insights"), ("/trash", "bin"), ("/workspace", "workspace"), ("/documents", "notebooks")]
        return [
            ("native shell: design pictures 1", { walk(first, width: nil, tag: "wide") }),
            ("native shell: design pictures 2", { walk(second, width: nil, tag: "wide2") }),
            ("native shell: design pictures 1 (Split View)", { walk(first, width: 375, tag: "narrow") }),
            ("native shell: design pictures 2 (Split View)", { walk(second, width: 375, tag: "narrow2") }),
            ("native shell: design pictures (dark)", { walk([("/", "today"), ("/planner", "planner"), ("/tasks", "tasks"), ("/documents", "notebooks")], width: nil, tag: "dark", dark: true) }),
        ]
    }

    static func todayShellSteps() -> [(String, () -> Void)] {
        func find(_ v: UIView, _ id: String) -> UIView? { v.accessibilityIdentifier == id ? v : v.subviews.lazy.compactMap { find($0, id) }.first }
        func findLabel(_ v: UIView, _ text: String) -> UIView? {
            if let l = v as? UILabel, (l.text ?? l.attributedText?.string ?? "").lowercased() == text.lowercased() { return l }
            return v.subviews.lazy.compactMap { findLabel($0, text) }.first
        }
        func dismissTop() {
            var vc = OrbitShell.root?.window?.rootViewController
            while let next = vc?.presentedViewController { vc = next }
            if vc !== OrbitShell.root?.window?.rootViewController { vc?.dismiss(animated: false) }
        }
        return [
            ("native shell: Today redesign (exam pill, Flashcards at the bottom)", {
                guard let r = OrbitShell.root else { return }
                r.go("/")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    guard let page = r.pages["/"] else { SelfTest.log("today redesign FAIL (no page)"); return }
                    let pill = find(page, "shell-next-exam") != nil
                    let cards = find(page, "shell-deck-shelf") ?? find(page, "shell-cards-empty")
                    let exams = find(page, "shell-exam-add") != nil
                    var last = false
                    if let c = cards, let log = findLabel(page.stack, "Study log") ?? findLabel(page.stack, "STUDY LOG") {
                        last = c.convert(c.bounds, to: page.stack).minY > log.convert(log.bounds, to: page.stack).minY
                    }
                    SelfTest.log(pill ? "today next-exam pill PASS" : "today next-exam pill FAIL")
                    SelfTest.log(cards != nil && last ? "today flashcards at the bottom PASS" : "today flashcards at the bottom FAIL (cards \(cards != nil), after study log \(last))")
                    SelfTest.log(!exams ? "today exams card gone PASS" : "today exams card gone FAIL")
                    SelfTest.log("snap today-top")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        page.scroll.setContentOffset(CGPoint(x: 0, y: max(0, page.scroll.contentSize.height - page.scroll.bounds.height + page.scroll.adjustedContentInset.bottom)), animated: false)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                            SelfTest.log("snap today-redesign")
                            let study = find(page, "shell-cards-study-now") != nil
                            let stacks = find(page, "shell-deck-stack") != nil && find(page, "shell-deck-new") != nil
                            SelfTest.log(study && stacks ? "today study now + deck stacks PASS" : "today study now + deck stacks FAIL (study \(study), stacks \(stacks))")
                        }
                    }
                }
            }),
            ("native shell: Tasks exams row and exam page", {
                guard let r = OrbitShell.root else { return }
                r.go("/tasks")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    guard let page = r.pages["/tasks"] as? ShellTasks else { SelfTest.log("tasks exams FAIL (no page)"); return }
                    let row = find(page, "shell-exams-row") != nil
                    let add = find(page, "shell-exam-new") != nil
                    SelfTest.log(row && add ? "tasks exams row PASS" : "tasks exams row FAIL (row \(row), ＋ Exam \(add))")
                    SelfTest.log("snap tasks-exams")
                    guard let e = page.upcomingExams().first else { SelfTest.log("tasks exam page FAIL (no exam)"); return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        page.openExam(e)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            var vc = r.window?.rootViewController
                            while let next = vc?.presentedViewController { vc = next }
                            let ok = (vc as? UINavigationController)?.viewControllers.first is ShellExamDetail
                            SelfTest.log(ok ? "tasks exam page PASS" : "tasks exam page FAIL")
                            SelfTest.log("snap exam-detail")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { dismissTop() }
                        }
                    }
                }
            }),
            ("native shell: flashcards import sheet and Anki preview", {
                guard let r = OrbitShell.root else { return }
                r.go("/")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    r.pages["/"]?.openCardsImport()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        let shown = ShellCardsImport.shown?.view.window != nil
                        SelfTest.log(shown ? "cards import sheet PASS" : "cards import sheet FAIL")
                        SelfTest.log("snap cards-import")
                        // what the web app answers for an Anki file: the preview
                        ShellCardsImport.reply(["kind": "cardsPreview", "importId": "selftest", "name": "Biochem pathways.apkg", "total": 210,
                                                "decks": [["name": "Biochem · Glycolysis", "count": 120], ["name": "Biochem · Urea cycle", "count": 90]],
                                                "pictures": 34, "sounds": 0,
                                                "rows": [["Rate-limiting enzyme of glycolysis", "PFK-1"], ["Glucokinase is found in", "liver, pancreatic β cells"], ["Km of hexokinase", "low (high affinity)"], ["The urea cycle starts in […]", "mitochondria"]]])
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            let p = ShellCardsPreview.shown?.view.window != nil
                            SelfTest.log(p ? "cards anki preview PASS" : "cards anki preview FAIL")
                            SelfTest.log("snap cards-preview")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { dismissTop() }
                        }
                    }
                }
            }),
            ("native shell: an Anki deck chosen in Files, all the way to its first card", {
                guard let r = OrbitShell.root else { return }
                let deck = "Self test · Anki deck"
                let src = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("selftest-deck.apkg")
                guard FileManager.default.fileExists(atPath: src.path) else { SelfTest.log("anki file SKIP (no sample)"); return }
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("Lecture 14 ทดสอบ.apkg")
                try? FileManager.default.removeItem(at: tmp)
                try? FileManager.default.copyItem(at: src, to: tmp)
                func soon(_ what: String, _ tries: Int, _ ok: @escaping () -> Bool, _ then: @escaping () -> Void) {
                    if ok() { SelfTest.log("anki file \(what) PASS"); then(); return }
                    guard tries > 0 else { SelfTest.log("anki file \(what) FAIL"); SelfTest.busy -= 1; return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { soon(what, tries - 1, ok, then) }
                }
                SelfTest.busy += 1
                r.go("/")
                r.pages["/"]?.openCardsImport()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    guard let sheet = ShellCardsImport.shown else { SelfTest.log("anki file sheet FAIL"); SelfTest.busy -= 1; return }
                    // the real Files window, closing just as the choice arrives
                    sheet.tableView(sheet.tableView, didSelectRowAt: IndexPath(row: 0, section: 0))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        let files = sheet.presentedViewController
                        sheet.picked(tmp)
                        files?.dismiss(animated: true)
                        soon("preview", 40, { ShellCardsPreview.shown?.view.window != nil && ShellCardsPreview.shown?.go.isEnabled == true }) {
                            ShellCardsPreview.shown?.go.sendActions(for: .touchUpInside)
                            soon("imported", 40, { ShellCardsPreview.shown?.ready == [deck] }) {
                                SelfTest.log("snap cards-ready")
                                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                                    ShellCardsPreview.shown?.go.sendActions(for: .touchUpInside)
                                    soon("first card", 20, {
                                        var vc = r.window?.rootViewController
                                        while let next = vc?.presentedViewController { vc = next }
                                        return (vc as? ShellCardStudy)?.queue.count == 7
                                    }) {
                                        SelfTest.log("snap cards-anki-study")
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                                            OrbitShell.command("deckDelete", ["deck": deck])
                                            SelfTest.busy -= 1
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }),
            ("pets walk on their legs", {
                SelfTest.busy += 1
                OrbitShell.command("settings", ["patch": ["pets": ["dog-chihuahua", "penguin"]]])
                func done() {
                    OrbitShell.command("settings", ["patch": ["pets": [String]()]])
                    SelfTest.busy -= 1
                }
                func look(_ tries: Int) {
                    guard let all = OrbitPets.window?.petsView.pets, all.count == 2 else {
                        if tries == 0 { SelfTest.log("pets legs FAIL (no pets)"); done(); return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { look(tries - 1) }
                        return
                    }
                    all.forEach { $0.walkNow() }
                    let from: [Int] = all.map { $0.changes }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        let n: [Int] = zip(all, from).map { $0.0.changes - $0.1 }
                        let ok = n.allSatisfy { $0 >= 6 } || UIAccessibility.isReduceMotionEnabled
                        SelfTest.log(ok ? "pets legs PASS (\(n) pictures)" : "pets legs FAIL (\(n) pictures)")
                        SelfTest.log("snap pets-walk")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { done() }
                    }
                }
                look(60)
            }),
            ("walkthrough main", { SelfTest.walk("main", snaps: ["hello", "tab-notebooks", "create", "add-task", "rooms", "bye"]) }),
            ("walkthrough main in Thai", { SelfTest.walk("main", snaps: ["new-notebook", "write", "back"], thai: true) }),
            ("walkthrough notebooks", { SelfTest.walk("notebooks", snaps: ["nb-hold"]) }),
            ("walkthrough editor", { SelfTest.walk("editor", snaps: ["ed-pen", "ed-types", "ed-erase", "ed-list", "ed-move"]) }),
            ("walkthrough text to handwriting", { SelfTest.walk("handwrite", snaps: ["hw-type", "hw-turn", "hw-live"]) }),
            ("walkthrough focus in the notebook", { SelfTest.walk("notefocus", snaps: ["fc-round", "fc-present-end", "fc-pill"]) }),
            ("walkthrough calculator", { SelfTest.walk("calculator", snaps: ["cc-sum", "cc-modes", "cc-page"]) }),
            ("sign-in page: create, sign in, password", {
                guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }).first else { return }
                let once = UserDefaults.standard.bool(forKey: "samut-signed-in-once")
                func has(_ v: UIView, _ id: String) -> Bool { v.accessibilityIdentifier == id || v.subviews.contains { has($0, id) } }
                let both = ["apple", "google"]
                let pages: [(String, Bool, [String], [String], [String])] = [
                    ("signin-new", false, both, ["gate-agreement", "gate-google", "gate-apple"], ["gate-password-way"]),
                    ("signin-ways", true, both, ["gate-google", "gate-password-way"], ["gate-agreement"]),
                    ("signin-password", true, [], ["gate-email", "gate-password"], ["gate-agreement"]),
                ]
                SelfTest.busy += 1
                func next(_ n: Int) {
                    guard n < pages.count else { UserDefaults.standard.set(once, forKey: "samut-signed-in-once"); SelfTest.busy -= 1; return }
                    let p = pages[n]
                    UserDefaults.standard.set(p.1, forKey: "samut-signed-in-once")
                    let g = ShellGate()
                    g.frame = w.bounds
                    w.addSubview(g)
                    // (first without the buttons, as before the server has answered)
                    g.apply(["kind": "signin", "providers": [String](), "canSkip": true, "online": true])
                    g.apply(["kind": "signin", "providers": p.2, "canSkip": true, "online": true])
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        let ok = p.3.allSatisfy { has(g, $0) } && !p.4.contains { has(g, $0) }
                        SelfTest.log("\(p.0) \(ok ? "PASS" : "FAIL")")
                        SelfTest.picture(p.0)
                        g.removeFromSuperview()
                        next(n + 1)
                    }
                }
                next(0)
            }),
            ("sync page: notebooks and the account apart", {
                guard let r = OrbitShell.root else { SelfTest.log("sync page FAIL (no shell)"); return }
                r.go("/settings")
                var s = OrbitShell.state
                s.account = ["email": "you@example.com", "state": "idle", "cap": 0, "noCloud": true, "lastSync": Date().timeIntervalSince1970 * 1000] as [String: Any]
                s.raw["keep"] = ["on": ["icloud"], "phase": "done", "cloud": false, "at": Date().timeIntervalSince1970 * 1000] as [String: Any]
                r.settings.apply(s)
                r.settings.open("keep")
                SelfTest.busy += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    SelfTest.log(r.settings.rowCount >= 6 ? "sync page PASS" : "sync page FAIL (\(r.settings.rowCount) rows)")
                    // (a notebook may lie over it: the page draws itself)
                    let page: UIView = r.settings
                    page.layoutIfNeeded()
                    let img = UIGraphicsImageRenderer(size: page.bounds.size).image { c in OrbitShell.state.theme.bg.setFill(); c.fill(page.bounds); page.layer.render(in: c.cgContext) }
                    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tour", isDirectory: true)
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try? img.jpegData(compressionQuality: 0.8)?.write(to: dir.appendingPathComponent("sync-page.jpg"))
                    r.settings.apply(OrbitShell.state)
                    SelfTest.busy -= 1
                }
            }),
            ("small video: stays in sight", {
                let d: [String: Any] = ["id": "t", "yt": "M7lc1UVf-VE", "title": "Test video", "size": "m", "hasPrev": true, "hasNext": true, "autoplay": false, "origin": "https://orbit-app-pb-e2c0.vercel.app", "accent": "#C2542D", "dark": true]
                OrbitStudy.set(d.merging(["collapsed": true]) { $1 })
                SelfTest.busy += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                    defer { OrbitStudy.set(nil); SelfTest.busy -= 1 }
                    guard let dock = OrbitStudy.window?.dock, let web = dock.subviews.first(where: { $0 is WKWebView }) else { SelfTest.log("small video FAIL (no player)"); return }
                    dock.layoutIfNeeded()
                    let ok = !dock.isHidden && web.alpha == 1 && web.frame.width >= 200 && web.frame.height >= 110 && dock.bounds.contains(web.frame)
                    SelfTest.log(ok ? "small video PASS" : "small video FAIL (\(dock.frame) \(web.frame))")
                    let img = UIGraphicsImageRenderer(bounds: dock.bounds).image { _ in _ = dock.drawHierarchy(in: dock.bounds, afterScreenUpdates: true) }
                    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tour", isDirectory: true)
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try? img.jpegData(compressionQuality: 0.9)?.write(to: dir.appendingPathComponent("small-video.jpg"))
                }
            }),
            ("walkthrough pens", { SelfTest.walk("pens", snaps: ["pn-types", "pn-stab", "pn-palettes", "pn-thick"]) }),
            ("walkthrough tools", { SelfTest.walk("tools", snaps: ["ts-erase-how", "ts-laser-how", "ts-bar-how"]) }),
            ("walkthrough own tape", { SelfTest.walk("tape", snaps: ["tp-pattern", "tp-edge", "tp-save", "tp-lay", "tp-bye"]) }),
            ("walkthrough own tape in Thai", { SelfTest.walk("tape", snaps: ["tp-colour"], thai: true) }),
            ("notebook menu: show me how", {
                guard let e = SamutWalk.editor else { SelfTest.log("show me how FAIL (no notebook)"); return }
                let n = SamutWalk.menu(from: e).children.count
                SelfTest.log(n == SamutWalk.inNotebook.count ? "show me how PASS (\(n) tours)" : "show me how FAIL (\(n))")
            }),
            ("walkthrough today", { SelfTest.walk("today", snaps: ["td-plan", "td-cards"]) }),
            ("walkthrough tasks", { SelfTest.walk("tasks", snaps: ["tk-add"]) }),
            ("walkthrough planner", { SelfTest.walk("planner", snaps: ["pl-range"]) }),
            ("walkthrough focus", { SelfTest.walk("focus", snaps: ["fo-order"]) }),
            ("walkthrough study", { SelfTest.walk("study", snaps: []) }),
            ("walkthrough cards", { SelfTest.walk("cards", snaps: ["cd-now"]) }),
            ("walkthrough settings", { SelfTest.walk("settings", snaps: ["se-hand"]) }),
            ("walkthrough offer", {
                SelfTest.busy += 1
                SamutWalk.be("/planner") {
                    if let t = SamutWalk.tour("planner") { ShellOfferBar.show(t) }
                    SelfTest.log(SamutWalk.view("walk-offer") != nil ? "walk offer PASS" : "walk offer FAIL")
                    SelfTest.log("snap walk-offer")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { ShellOfferBar.close(); SelfTest.busy -= 1 }
                }
            }),
            ("native shell: the full tour, every chapter", {
                guard let r = OrbitShell.root else { return }
                let all = SamutGuide.chapters
                let things = all.flatMap { $0.items }
                let lost = things.filter { !$0.picture.isEmpty && SamutGuide.picture($0.picture) == nil }.map { $0.id }
                let bare = all.filter { UIImage(systemName: $0.symbol) == nil }.map { $0.symbol }
                let twice = things.count - Set(things.map { $0.id }).count
                SelfTest.log(all.count >= 25 && things.count >= 300 ? "guide words PASS (\(all.count) chapters, \(things.count) things)" : "guide words FAIL (\(all.count), \(things.count))")
                SelfTest.log(lost.isEmpty && bare.isEmpty && twice == 0 ? "guide pictures PASS" : "guide pictures FAIL \(lost) \(bare) twice \(twice)")
                guard !all.isEmpty else { return }
                let before = SamutGuide.read
                SamutGuide.read = []
                SelfTest.busy += 1
                r.go("/settings")
                r.settings.open("about")
                func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
                func end() { SamutGuide.read = before; SelfTest.busy -= 1 }
                after(1) {
                    SamutGuide.show(from: r)
                    after(1.5) {
                        guard let g = ShellGuide.shown, let nav = g.navigationController else { SelfTest.log("guide opens FAIL"); end(); return }
                        SelfTest.log("snap guide-contents")
                        after(6) {
                            g.find("backup")
                            let hits = g.found?.count ?? 0
                            SelfTest.log(hits > 0 ? "guide search PASS (\(hits))" : "guide search FAIL")
                            g.find("")
                            g.open(0)
                            // from the first chapter to the last with Next, as a reader would
                            func step(_ i: Int) {
                                guard let c = nav.topViewController as? ShellGuideChapter, c.title == all[i].title else { SelfTest.log("guide chapter \(i) FAIL (\(nav.topViewController?.title ?? "nothing"))"); nav.dismiss(animated: false); end(); return }
                                let picture = ["The toolbar", "Pens and colours", "Focus", "Flashcards", "Widgets"].contains(all[i].title)
                                if picture {
                                    if let row = all[i].items.firstIndex(where: { !$0.picture.isEmpty }) { c.tableView.scrollToRow(at: IndexPath(row: row, section: 0), at: .top, animated: false) }
                                    SelfTest.log("snap guide-\(all[i].id)")
                                }
                                after(picture ? 5 : 0.2) {
                                    let last = IndexPath(row: 0, section: 1)
                                    c.tableView.scrollToRow(at: last, at: .bottom, animated: false)
                                    c.tableView(c.tableView, didSelectRowAt: last)
                                    after(0.8) {
                                        if i + 1 < all.count { step(i + 1); return }
                                        let back = nav.topViewController is ShellGuide
                                        SelfTest.log(back && SamutGuide.read.count == all.count ? "guide start to end PASS" : "guide start to end FAIL (\(SamutGuide.read.count) read)")
                                        SelfTest.log("snap guide-done")
                                        after(2) {
                                            SamutGuide.open("/tasks", from: nav)
                                            func there(_ tries: Int) {
                                                let ok = r.window?.rootViewController?.presentedViewController == nil && r.pages["/tasks"]?.window != nil
                                                if ok || tries == 0 { SelfTest.log(ok ? "guide show me PASS" : "guide show me FAIL"); end(); return }
                                                after(0.5) { there(tries - 1) }
                                            }
                                            there(24)
                                        }
                                    }
                                }
                            }
                            after(1) { step(0) }
                        }
                    }
                }
            }),
            ("native shell: first deck card flips, cloze blanks", {
                let s = ShellDeckStack(theme: OrbitShell.state.theme, name: "Atropine", sample: "muscarinic antagonist")
                s.flip()
                SelfTest.log(s.isFlipped ? "cards sample flips PASS" : "cards sample flips FAIL")
                let a = ShellCardPictures.clozed("Histamine is stored in […] cells", font: .systemFont(ofSize: 20), color: .label, blank: .systemBlue)
                var blue = false
                a.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: a.length)) { v, _, _ in if (v as? UIColor) == .systemBlue { blue = true } }
                SelfTest.log(blue ? "cards cloze blank PASS" : "cards cloze blank FAIL")
            }),
            ("native shell: flash card options and full screen", {
                guard let r = OrbitShell.root, let page = r.pages["/"] else { return }
                r.go("/")
                let deck = "Selftest options"
                let lines: [String] = (1...24).map { "Term \($0) :: meaning \($0)" }
                OrbitShell.command("cardsAdd", ["deck": deck, "text": lines.joined(separator: "\n")])
                func top() -> UIViewController? {
                    var vc = r.window?.rootViewController
                    while let above = vc?.presentedViewController { vc = above }
                    return vc
                }
                func find(_ v: UIView, _ id: String) -> UIView? { v.accessibilityIdentifier == id ? v : v.subviews.lazy.compactMap { find($0, id) }.first }
                func after(_ s: Double, _ run: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: run) }
                // up to 12 s: test Macs are slow
                func soon(_ what: String, _ tries: Int, _ ok: @escaping () -> Bool, _ then: @escaping () -> Void) {
                    if ok() { SelfTest.log("\(what) PASS"); then(); return }
                    guard tries > 0 else {
                        SelfTest.log("\(what) FAIL")
                        ShellCardStudy.wantsFull = false
                        (top() as? ShellCardStudy)?.dismiss(animated: false)
                        OrbitShell.command("deckDelete", ["deck": deck])
                        SelfTest.busy -= 1
                        return
                    }
                    after(0.5) { soon(what, tries - 1, ok, then) }
                }
                SelfTest.busy += 1
                ShellCardStudy.wantsFull = false
                soon("card options deck", 24, { ShellPage.cardDecks(OrbitShell.state.cards).first { $0.name == deck }?.total == 24 }) {
                    page.openCardStudy(deck: deck)
                    soon("card options study", 24, { (top() as? ShellCardStudy)?.queue.count == 20 }) {
                        guard let study = top() as? ShellCardStudy else { return }
                        study.openOptions()
                        soon("card options sheet", 24, { (top() as? UINavigationController)?.topViewController is ShellCardOptions }) {
                            guard let options = (top() as? UINavigationController)?.topViewController as? ShellCardOptions else { return }
                            options.setCount(10)
                            options.set("order", "random")
                            SelfTest.log("snap cards-options")
                            after(5) {
                                SelfTest.log(study.queue.count == 10 ? "card options apply PASS" : "card options apply FAIL (\(study.queue.count) cards)")
                                options.dismiss(animated: false)
                                soon("card options saved", 24, { ShellCardChoice.saved(deck).count == 10 && ShellCardChoice.saved(deck).order == "random" }) {
                                    study.reveal()
                                    let first: String = study.queue.first?.str("id") ?? ""
                                    study.toggleFull()
                                    soon("card full screen", 24, { study.full && top() === study && study.view.window != nil }) {
                                        let kept = study.queue.first?.str("id") == first && find(study.view, "shell-card-grade-2") != nil
                                        SelfTest.log(kept ? "card full keeps the card PASS" : "card full keeps the card FAIL")
                                        SelfTest.log("snap cards-full")
                                        after(5) {
                                            study.grade(2)
                                            study.toggleFull()
                                            soon("card leaves full screen", 24, { !study.full && top() === study && study.view.window != nil }) {
                                                study.undo()
                                                let back = study.queue.first?.str("id") == first
                                                SelfTest.log(back ? "card undo after full screen PASS" : "card undo after full screen FAIL")
                                                // the ten of this sitting, then what's left
                                                for _ in 0..<10 {
                                                    study.reveal()
                                                    study.grade(2)
                                                }
                                                soon("card limit end", 24, { find(study.view, "shell-card-another") != nil }) {
                                                    let said: String = (find(study.view, "shell-card-left") as? UILabel)?.text ?? ""
                                                    SelfTest.log(said == "10 done. 10 more are due." ? "card limit words PASS" : "card limit words FAIL (\(said))")
                                                    study.dismiss(animated: false)
                                                    OrbitShell.command("deckDelete", ["deck": deck])
                                                    SelfTest.busy -= 1
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }),
        ] + studyShellSteps()
    }
}

extension SelfTest {
    /// a walkthrough from start to end: each step finds its button, and doing what it asks leads to the next one
    static func walk(_ id: String, snaps: [String], thai: Bool = false) {
        busy += 1
        SamutWalk.pretendThai = thai
        let seen = SamutWalk.seen
        SamutWalk.start(id)
        guard let w = SamutWalk.window?.walk, let first = w.step else { log("walk \(id) FAIL (didn't start)"); busy -= 1; return }
        var stuck: [String] = []
        func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
        func end() {
            let name = id + (thai ? " thai" : "")
            var fine: Set<String> = ["undo", "cd-first", "st-play", "cc-open", "fc-start"] // (nothing written; there are decks; no videos; already open or running)
            // the handwriting tour has steps for people with and without their letters made
            fine.formUnion(EditorViewController.handwritings.isEmpty ? ["hw-where", "hw-select", "hw-turn", "hw-again", "hw-switch", "hw-live"] : ["hw-make", "hw-letters", "hw-later"])
            // leave the notebook as the other checks expect it
            if id == "handwrite" { ShellNotebooks.openEditor()?.turnHandwriting(false) }
            if id == "notefocus" { ShellNotebooks.openEditor()?.focusAction("reset") }
            let gone = w.passed.filter { !fine.contains($0) }
            log(stuck.isEmpty && gone.isEmpty && !w.lit.isEmpty ? "walk \(name) PASS (\(w.lit.count) lit)" : "walk \(name) FAIL (stuck \(stuck), not there \(w.passed), \(w.lit.count) lit)")
            SamutWalk.stop()
            SamutWalk.pretendThai = nil
            SamutWalk.seen = seen
            busy -= 1
        }
        func next(_ was: String, _ tries: Int) {
            guard w.tour != nil, SamutWalk.running else { end(); return }
            if let s = w.step, s.id != was { on(s, 80); return }
            if tries == 0 { stuck.append(was); w.tappedNext(); after(0.3) { next(was, 40) }; return }
            after(0.1) { next(was, tries - 1) }
        }
        func on(_ s: WalkStep, _ tries: Int) {
            guard w.tour != nil, SamutWalk.running, w.step?.id == s.id else { next(s.id, 10); return }
            // its light first
            if !s.plain, !w.lit.contains(s.id), tries > 0 { after(0.15) { on(s, tries - 1) }; return }
            if !s.plain, !w.lit.contains(s.id) { stuck.append(s.id + " (no light)") }
            let picture = snaps.contains(s.id)
            after(picture ? 0.6 : 0.15) {
                if picture { log("snap walk-\(thai ? "th-" : "")\(s.id)") }
                after(picture ? 4 : 0.1) {
                    if s.done != nil, let a = s.act { a(); next(s.id, 120) } else { w.tappedNext(); next(s.id, 40) }
                }
            }
        }
        on(first, 80)
    }
}
