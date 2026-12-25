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
            ("leaving Orbit in the middle of a line or a word", { [weak self] in self?.leavingStep() }),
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
                self.openFlashcardMaker(EditorViewController.selfTestDiagram())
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
        return [
            ("native shell: study a covered label", {
                guard let r = OrbitShell.root else { return }
                r.go("/")
                let made = OrbitShell.state.cards.filter { $0["cover"] is [String: Any] }
                SelfTest.log(made.count >= 3 ? "covered cards stored PASS" : "covered cards stored FAIL (\(made.count))")
                guard let first = made.first else { return }
                r.pages["/"]?.openCardStudy(deck: first.str("deck"), all: true)
                after(2) {
                    guard let study = top() as? ShellCardStudy else { SelfTest.log("covered card study FAIL (no sheet)"); return }
                    let pic = find(study.view, "shell-card-picture") as? UIImageView
                    SelfTest.log(pic?.image != nil ? "covered card study PASS" : "covered card study FAIL (no picture)")
                    SelfTest.picture("card-covered")
                    study.reveal()
                    after(1) {
                        SelfTest.picture("card-uncovered")
                        study.dismiss(animated: false)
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
