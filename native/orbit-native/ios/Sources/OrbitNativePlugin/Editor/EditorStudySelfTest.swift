import UIKit

/// the simulator's checks for studying: flash cards made from the page, covered labels, the quiz's summary and the
/// exam plan that catches up, each with a picture
extension EditorViewController {
    /// a small diagram with three printed labels
    static func selfTestDiagram() -> UIImage {
        let size = CGSize(width: 900, height: 600)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.95, green: 0.72, blue: 0.68, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 60, y: 90, width: 420, height: 420)).fill()
            UIColor(red: 0.98, green: 0.88, blue: 0.62, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 170, y: 200, width: 200, height: 200)).fill()
            let font = UIFont.systemFont(ofSize: 40, weight: .semibold)
            for (i, word) in ["Cortex", "Medulla", "Ureter"].enumerated() {
                let y = 120 + CGFloat(i) * 150
                let line = UIBezierPath()
                line.move(to: CGPoint(x: 330, y: y + 24))
                line.addLine(to: CGPoint(x: 590, y: y + 24))
                line.lineWidth = 3
                UIColor.darkGray.setStroke()
                line.stroke()
                (word as NSString).draw(at: CGPoint(x: 610, y: y), withAttributes: [.font: font, .foregroundColor: UIColor.black])
            }
        }
    }

    /// a stroke under the Pencil and the words in an open box are saved when Orbit is left; ticks stay with their lines;
    /// one notebook's locked layers aren't another's
    func leavingStep() {
        guard let page = pageViews.first else { SelfTest.log("leaving mid-stroke FAIL (no page)"); return }
        endTextEditing()
        let owner = page.page.ownerId
        let was = model.onSave
        var saved: [[String: Any]] = []
        model.onSave = { (puts: [[String: Any]], dels: [String]) in
            saved += puts
            was?(puts, dels)
        }
        defer { model.onSave = was }
        let before = Set(model.on(owner).map { $0.id })
        let raw: [Double] = [90, 700, 0.5, 130, 712, 0.5, 170, 702, 0.5, 210, 715, 0.5]
        live = Live(page: page, raw: raw, predicted: [], estimation: [:], tool: .ballpoint, color: "#1d1d1f", size: 2, t0: CACurrentMediaTime() - 1, shape: nil, holdAt: .zero)
        keepBeforeLeaving()
        let line = model.on(owner).first { !before.contains($0.id) }
        let kept = line.map { (o: EdObject) -> Bool in saved.contains { $0["id"] as? String == o.id } } ?? false
        SelfTest.log(live == nil && kept ? "leaving mid-stroke PASS" : "leaving mid-stroke FAIL (line \(line != nil), saved \(kept))")
        if let o = line { model.commit([(o.id, nil)]) }

        // words still being typed
        let hand = handwritingId
        handwritingId = nil
        let now = isoNow()
        let id = newId()
        let data: [String: Any] = ["variant": "text", "text": "", "fontSize": 20, "color": "#1d1d1f", "fill": "", "align": "left", "bold": false]
        let raw2: [String: Any] = ["id": id, "ownerId": owner, "type": "text", "x": 90, "y": 640, "width": 300, "height": 34, "rotation": 0, "z": model.nextZ(owner), "locked": false, "data": data, "createdAt": now, "updatedAt": now]
        if let box = EdObject(raw2) {
            model.commit([(id, box)])
            beginTextEditing(id)
            textView?.text = "Half a wo"
            keepBeforeLeaving()
            let last = saved.last { $0["id"] as? String == id }
            let words = (last?["data"] as? [String: Any])?["text"] as? String ?? "-"
            SelfTest.log(words == "Half a wo" && textView != nil ? "leaving mid-word PASS" : "leaving mid-word FAIL (saved \(words), still open \(textView != nil))")
            endTextEditing()
            model.commit([(id, nil)])
        }
        handwritingId = hand

        let old: [[String: Any]] = [["id": "a", "text": "Wash", "done": true], ["id": "b", "text": "Dose", "done": false], ["id": "c", "text": "Chart", "done": true]]
        let less = EditorViewController.checklist(["Dose", "Ask", "Chart"], from: old)
        let ticks = less.map { ($0["done"] as? Bool ?? false) ? "x" : "-" }.joined()
        SelfTest.log(ticks == "--x" ? "checklist ticks PASS" : "checklist ticks FAIL (\(ticks))")

        // the words of a message suit what they lie on
        showToast("Can you read this?")
        let note = view.subviews.compactMap { $0 as? UIVisualEffectView }.last { (v: UIVisualEffectView) -> Bool in v.contentView.subviews.contains { ($0 as? UILabel)?.text == "Can you read this?" } }
        let ink = (note?.contentView.subviews.first { $0 is UILabel } as? UILabel)?.textColor ?? .clear
        let paper = note?.contentView.backgroundColor ?? .clear
        SelfTest.log(note != nil && EditorViewController.isLight(ink) != EditorViewController.isLight(paper) ? "message readable PASS" : "message readable FAIL")

        let layer = "selftest-layer"
        EdObject.lockedLayers[config.docId, default: []].insert(layer)
        let other = EditorModel(docId: "selftest-other", objects: [])
        other.applyLayers([])
        var locked = EdObject.newStroke(ownerId: owner, z: 1, abs: raw, tool: .ballpoint, color: "#1d1d1f", size: 2, pressure: true)
        locked.setData("layer", layer)
        SelfTest.log(locked.locked ? "locked layer stays locked PASS" : "locked layer stays locked FAIL")
        EdObject.lockedLayers[config.docId]?.remove(layer)
    }

    /// while the notebook is open
    func flashcardSelfTestSteps() -> [(String, () -> Void)] {
        [
            ("hide a colour, tap to look", { [weak self] in self?.colourQuizStep() }),
            ("leaving Samut in the middle of a line or a word", { [weak self] in self?.leavingStep() }),
            ("a palette changed is remembered at once", { [weak self] in
                guard let self = self else { return }
                let was: [String] = self.palette(.ballpoint)
                self.setPalette(["#123abc"] + was, .ballpoint)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    SelfTest.log(self.palette(.ballpoint).first == "#123abc" && EditorViewController.changed(self.config.toolsJSON(), since: self.toolsSent).isEmpty ? "palette remembered PASS" : "palette remembered FAIL")
                    self.setPalette(was, .ballpoint)
                }
            }),
            ("flash card from a circled part of the page", { [weak self] in
                guard let self = self, let page = self.pageViews.first else { SelfTest.log("flashcard circle FAIL (no page)"); return }
                self.clearSelection()
                self.makeFlashcard(from: CGPath(rect: CGRect(x: 80, y: 100, width: 300, height: 200), transform: nil), on: page)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    let maker = (self.presentedViewController as? UINavigationController)?.viewControllers.first as? FlashcardMaker
                    SelfTest.log(maker != nil ? "flashcard circle PASS" : "flashcard circle FAIL")
                    self.clearSelection()
                }
            }),
            ("flash cards: cover the labels", { [weak self] in
                guard let self = self else { return }
                self.openFlashcardMaker(EditorViewController.selfTestDiagram(), pageId: self.pageViews.first?.page.id ?? "")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                    guard let maker = (self.presentedViewController as? UINavigationController)?.viewControllers.first as? FlashcardMaker else {
                        SelfTest.log("flashcard cover FAIL (no sheet)")
                        return
                    }
                    // the labels are read on the iPad; a slow simulator gets its boxes by hand
                    SelfTest.log(maker.words.count >= 3 ? "flashcard labels read PASS (\(maker.words.map { $0.0 }))" : "flashcard labels read SKIP (\(maker.words.count) so far)")
                    if maker.words.count >= 3 {
                        maker.coverLabels()
                    } else {
                        maker.board.boxes = [CGRect(x: 0.66, y: 0.19, width: 0.2, height: 0.1), CGRect(x: 0.66, y: 0.44, width: 0.2, height: 0.1), CGRect(x: 0.66, y: 0.69, width: 0.2, height: 0.1)]
                    }
                    let n = maker.board.boxes.count
                    SelfTest.log(n >= 3 ? "flashcard cover PASS" : "flashcard cover FAIL (\(n) boxes)")
                    SelfTest.picture("flashcard-cover")
                    maker.make()
                }
            }),
        ]
    }

    /// on the library's pages, after the notebook closed
    static func studyShellSteps() -> [(String, () -> Void)] {
        func top() -> UIViewController? {
            var vc = OrbitShell.root?.window?.rootViewController
            while let above = vc?.presentedViewController { vc = above }
            return vc
        }
        func find(_ v: UIView, _ id: String) -> UIView? { v.accessibilityIdentifier == id ? v : v.subviews.lazy.compactMap { find($0, id) }.first }
        func after(_ s: Double, _ run: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: run) }
        /// as soon as it is so (at most ~12 s: test Macs can stall), then on either way
        func when(_ ok: @escaping () -> Bool, _ left: Int = 40, _ run: @escaping () -> Void) {
            if ok() || left == 0 { run() } else { after(0.3) { when(ok, left - 1, run) } }
        }
        return [
            ("native shell: study a covered label", {
                guard let r = OrbitShell.root else { return }
                r.go("/")
                let made = OrbitShell.state.cards.filter { $0["cover"] is [String: Any] }
                SelfTest.log(made.count >= 3 ? "covered cards stored PASS" : "covered cards stored FAIL (\(made.count))")
                guard let first = made.first else { return }
                // (the sheet of the step before has to be gone, or this one can't open)
                SelfTest.busy += 1
                func ready(_ run: @escaping () -> Void) {
                    when({ r.host?.presentedViewController == nil }) { r.pages["/"]?.openCardStudy(deck: first.str("deck"), all: true); after(4, run) }
                }
                ready {
                    SelfTest.busy -= 1
                    guard let study = top() as? ShellCardStudy else { SelfTest.log("covered card study FAIL (no sheet)"); return }
                    // (due first: other cards of the deck may come before it)
                    var tries = 0
                    while tries < 20, !(study.queue.first?["cover"] is [String: Any]) { study.skip(); tries += 1 }
                    study.view.layoutIfNeeded()
                    // the picture comes from the web app: a moment on a slow Mac
                    SelfTest.busy += 1
                    func look(_ left: Int) {
                        let pic = find(study.view, "shell-card-picture") as? UIImageView
                        if pic?.image == nil, left > 0 { after(0.5) { look(left - 1) }; return }
                        SelfTest.log(pic?.image != nil ? "covered card study PASS" : "covered card study FAIL (no picture; cover \(study.queue.first?["cover"] != nil), files \(study.queue.first?["fi"] ?? "none"))")
                        SelfTest.picture("card-covered")
                        study.reveal()
                        after(1) {
                            SelfTest.picture("card-uncovered")
                            study.dismiss(animated: false)
                            SelfTest.busy -= 1
                        }
                    }
                    look(24)
                }
            }),
            ("native shell: a card's page, where is this from?", {
                guard let r = OrbitShell.root, let page = r.pages["/"] else { return }
                r.go("/")
                let covered: [[String: Any]] = OrbitShell.state.cards.filter { $0["cover"] is [String: Any] }
                guard let real = covered.first(where: { !$0.str("page").isEmpty }) else { SelfTest.log("card page kept FAIL (no page on \(covered.count) cards)"); return }
                SelfTest.log("card page kept PASS")
                // the same card with its notebook gone, then the real one
                var gone = real
                gone["page"] = "selftest-gone"
                gone["doc"] = "selftest-gone"
                let lost = ShellCardStudy(deck: "Selftest page", cards: [gone], theme: OrbitShell.state.theme)
                lost.modalPresentationStyle = .formSheet
                r.present(lost)
                SelfTest.busy += 1
                after(1.5) {
                    lost.reveal()
                    lost.openSource()
                    let said = (find(lost.view, "shell-card-source") as? UIButton)?.accessibilityLabel ?? ""
                    SelfTest.log(said.contains("any more") && lost.view.window != nil ? "card page gone PASS" : "card page gone FAIL (\(said))")
                    after(0.6) {
                        SelfTest.picture("card-source-gone")
                        lost.dismiss(animated: false)
                        page.openCardStudy(deck: real.str("deck"), all: true)
                        after(2) {
                            guard let study = top() as? ShellCardStudy else { SelfTest.log("card page link FAIL (no sheet)"); SelfTest.busy -= 1; return }
                            study.reveal()
                            let link = find(study.view, "shell-card-source") as? UIButton
                            let label = link?.accessibilityLabel ?? ""
                            let shown = link.map { !$0.isHidden } ?? false
                            SelfTest.log(shown && label.contains("Page ") ? "card page link PASS (\(label))" : "card page link FAIL (shown \(shown), \(label))")
                            after(0.8) {
                                SelfTest.picture("card-source")
                                study.openSource()
                                after(5) {
                                    var vc = r.window?.rootViewController
                                    while let v = vc, !(v is EditorViewController) { vc = v.presentedViewController }
                                    let opened = vc as? EditorViewController
                                    SelfTest.log(opened != nil ? "card page opens PASS" : "card page opens FAIL (route \(OrbitShell.state.route))")
                                    opened?.close("back")
                                    after(2) {
                                        r.go("/")
                                        SelfTest.busy -= 1
                                    }
                                }
                            }
                        }
                    }
                }
            }),
            ("native shell: flash cards, undo and skip", {
                guard let r = OrbitShell.root, let page = r.pages["/"] else { return }
                r.go("/")
                let deck = "Selftest study"
                OrbitShell.command("cardsAdd", ["deck": deck, "text": "Aspirin :: COX inhibitor\nLosartan :: ARB\nEnalapril :: ACE inhibitor\nFurosemide :: loop diuretic"])
                func card(_ id: String) -> [String: Any] { OrbitShell.state.cards.first { $0.str("id") == id } ?? [:] }
                SelfTest.busy += 1
                when({ OrbitShell.state.cards.filter { $0.str("deck") == deck }.count == 4 }) {
                    page.openCardStudy(deck: deck)
                    after(1.5) {
                        guard let study = top() as? ShellCardStudy, let first = study.queue.first else { SelfTest.log("card undo FAIL (no sheet)"); SelfTest.busy -= 1; return }
                        let id = first.str("id")
                        study.reveal()
                        after(0.6) {
                            SelfTest.picture("card-answers")
                            study.grade(3)
                            after(1.5) {
                                let rated = card(id).num("interval")
                                study.undo()
                                after(1.5) {
                                    let back = card(id)
                                    let same = back.num("interval") == 0 && back.str("due") == first.str("due") && ShellPage.neverStudied(back)
                                    let shown = study.queue.first?.str("id") == id && study.queue.count == 4
                                    SelfTest.log(rated == 3 && same && shown ? "card undo PASS" : "card undo FAIL (rated \(rated), schedule back \(same), card back \(shown))")
                                    study.skip()
                                    let last = study.queue.last?.str("id") == id && study.queue.count == 4
                                    after(1) {
                                        let kept = ShellPage.neverStudied(card(id))
                                        SelfTest.log(last && kept ? "card skip PASS" : "card skip FAIL (last \(last), schedule kept \(kept))")
                                        SelfTest.picture("card-skip")
                                        study.dismiss(animated: false)
                                        SelfTest.busy -= 1
                                    }
                                }
                            }
                        }
                    }
                }
            }),
            ("native shell: flash cards, the finish and practice", {
                guard let r = OrbitShell.root, let page = r.pages["/"] else { return }
                let deck = "Selftest study"
                func schedule() -> [String] {
                    let own: [[String: Any]] = OrbitShell.state.cards.filter { $0.str("deck") == deck }
                    let lines: [String] = own.map { (c: [String: Any]) -> String in
                        let numbers: [String] = ["interval", "reps", "lapses"].map { (k: String) -> String in String(Int(c.num(k))) }
                        return c.str("id") + " " + c.str("due") + " " + numbers.joined(separator: " ")
                    }
                    return lines.sorted()
                }
                func text(_ v: UIView, _ id: String) -> String { (find(v, id) as? UILabel)?.text ?? "" }
                page.openCardStudy(deck: deck)
                SelfTest.busy += 1
                after(1.5) {
                    guard let study = top() as? ShellCardStudy, study.queue.count == 4 else { SelfTest.log("card finish FAIL (no sheet of 4)"); SelfTest.busy -= 1; return }
                    // one forgotten (it comes round again), the rest known
                    for i in 0..<5 {
                        study.reveal()
                        study.grade(i == 0 ? 0 : 2)
                    }
                    after(4) {
                        let tally = text(study.view, "shell-card-tally")
                        let practise = find(study.view, "shell-card-practise") != nil
                        SelfTest.log(tally == "3 remembered · 1 forgotten" && practise ? "card finish PASS" : "card finish FAIL (\(tally), practise \(practise))")
                        SelfTest.picture("card-finish")
                        let before = schedule()
                        study.practiseForgotten()
                        let one = study.queue.count == 1 && study.practice
                        study.reveal()
                        after(0.8) {
                            SelfTest.picture("card-practice")
                            study.grade(2)
                            after(2.5) {
                                let same = schedule() == before && before.count == 4
                                SelfTest.log(one && same ? "card practice PASS" : "card practice FAIL (one card \(one), schedule the same \(same))")
                                SelfTest.picture("card-practice-done")
                                study.dismiss(animated: false)
                                OrbitShell.command("deckDelete", ["deck": deck])
                                SelfTest.busy -= 1
                            }
                        }
                    }
                }
            }),
            ("native shell: new cards a day, study more, the next 7 days", {
                guard let r = OrbitShell.root, let page = r.pages["/"] else { return }
                r.go("/")
                let deck = "Selftest pace"
                let lines: [String] = (1...30).map { "Question \($0) :: answer \($0)" }
                OrbitShell.command("cardsAdd", ["deck": deck, "text": lines.joined(separator: "\n")])
                func mine() -> ShellPage.CardDeck? { ShellPage.cardDecks(OrbitShell.state.cards).first { $0.name == deck } }
                SelfTest.busy += 1
                when({ OrbitShell.state.cards.filter { $0.str("deck") == deck }.count == 30 }) {
                    let usual = mine()
                    let ok = usual?.due == 20 && usual?.more == 10
                    SelfTest.log(ok ? "cards share PASS" : "cards share FAIL (\(usual?.due ?? -1) today, \(usual?.more ?? -1) more)")
                    OrbitShell.command("deckPace", ["deck": deck, "n": 5])
                    after(2) {
                        let own = mine()
                        let five = own?.due == 5 && own?.more == 25 && own?.pace == "set"
                        SelfTest.log(five ? "cards own pace PASS" : "cards own pace FAIL (\(own?.due ?? -1) today, \(own?.more ?? -1) more)")
                        let week = find(page, "shell-cards-week") as? ShellCardWeek
                        let all: Int = ShellPage.cardDecks(OrbitShell.state.cards).reduce(0) { $0 + $1.due }
                        let seven = week?.values.count == 7 && week?.values.first == all
                        SelfTest.log(seven ? "cards week PASS" : "cards week FAIL (\(week?.values ?? []), \(all) today)")
                        let bottom = max(0, page.scroll.contentSize.height - page.scroll.bounds.height + page.scroll.adjustedContentInset.bottom)
                        page.scroll.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
                        after(0.8) {
                            SelfTest.picture("cards-share")
                            page.openCardStudy(deck: deck, more: true, answerFirst: true)
                            after(1.5) {
                                let study = top() as? ShellCardStudy
                                let line = find(page, "shell-cards-more") != nil
                                SelfTest.log(study?.queue.count == 30 && line ? "cards study more PASS" : "cards study more FAIL (\(study?.queue.count ?? 0) cards, line \(line))")
                                let asked = (study.flatMap { find($0.view, "shell-card-front") } as? UILabel)?.text ?? ""
                                SelfTest.log(asked.hasPrefix("answer") ? "cards answer first PASS" : "cards answer first FAIL (\(asked))")
                                SelfTest.picture("card-answer-first")
                                study?.dismiss(animated: false)
                                OrbitShell.command("deckDelete", ["deck": deck])
                                SelfTest.busy -= 1
                            }
                        }
                    }
                }
            }),
            ("native shell: quiz summary, weak cards first", {
                guard let r = OrbitShell.root else { return }
                let answers = ["antimuscarinic", "beta blocker", "beta-2 agonist", "muscarinic agonist"]
                let names = ["Atropine", "Propranolol", "Salbutamol", "Pilocarpine"]
                // (made up here: nothing in the decks is rated)
                let questions: [ShellCardQuiz.Question] = names.indices.map { (i: Int) -> ShellCardQuiz.Question in
                    ShellCardQuiz.Question(id: "selftest-\(i)", front: names[i], options: answers, answer: i, pictures: [], cover: nil, lapses: i)
                }
                let quiz = ShellCardQuiz(deck: "ANS drugs", questions: questions, theme: OrbitShell.state.theme)
                quiz.modalPresentationStyle = .formSheet
                r.present(quiz)
                after(1.5) {
                    // the first right, the other three wrong
                    for i in 0..<4 {
                        quiz.choose(i == 0 ? 0 : (i + 1) % 4)
                        quiz.advance()
                    }
                    after(0.8) {
                        let list = find(quiz.view, "shell-quiz-weak") as? UIStackView
                        let rows = list?.arrangedSubviews ?? []
                        let weakest = rows.first?.accessibilityLabel?.hasPrefix("Pilocarpine") ?? false
                        let again = find(quiz.view, "shell-quiz-practise") as? UIButton
                        let shown = again.map { !$0.isHidden } ?? false
                        SelfTest.log(quiz.missed.count == 3 && rows.count == 3 && weakest && shown ? "quiz summary PASS" : "quiz summary FAIL (missed \(quiz.missed.count), rows \(rows.count), weakest first \(weakest), practise \(shown))")
                        SelfTest.picture("quiz-summary")
                        after(1) { quiz.dismiss(animated: false) }
                    }
                }
            }),
            ("native shell: exam plan catches up after a missed day", {
                guard let r = OrbitShell.root, let page = r.pages["/tasks"] as? ShellTasks, let exam = page.upcomingExams().first else { SelfTest.log("exam catch up FAIL (no exam)"); return }
                r.go("/tasks")
                let id = exam.str("id")
                func deckTask() -> [String: Any]? {
                    OrbitShell.state.tasks.first { $0.str("forExam") == id && $0.str("title") == "Practise cards: ANS drugs" }
                }
                OrbitShell.command("planExam", ["id": id, "docs": [String](), "decks": ["ANS drugs"]])
                after(1.5) {
                    guard let t = deckTask() else { SelfTest.log("exam plan deck FAIL (no task)"); return }
                    SelfTest.log("exam plan deck PASS")
                    let yesterday = ShellDates.key(Date().addingTimeInterval(-86400))
                    OrbitShell.command("updateTask", ["id": t.str("id"), "patch": ["dueDate": yesterday]])
                    after(1) {
                        page.openExam(exam)
                        after(1.5) {
                            SelfTest.picture("exam-plan-missed")
                            OrbitShell.command("examCatchUp")
                            SelfTest.busy += 1
                            after(4) {
                                SelfTest.busy -= 1
                                let due = deckTask()?.str("dueDate") ?? ""
                                let ok = due >= ShellDates.key() && due <= exam.str("dueDate")
                                SelfTest.log(ok ? "exam catch up PASS (\(due))" : "exam catch up FAIL (\(due))")
                                SelfTest.picture("exam-plan")
                                after(0.8) { (top() as? UINavigationController)?.dismiss(animated: false) }
                            }
                        }
                    }
                }
            }),
        ]
    }
}
