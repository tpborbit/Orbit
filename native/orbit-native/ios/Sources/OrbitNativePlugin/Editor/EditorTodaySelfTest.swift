import UIKit

/// the simulator's checks for the Today / Tasks / Flashcards redesign (Orbit-today-tasks-flashcards-design.pdf),
/// each with a named picture ("snap <name>") to look at
extension EditorViewController {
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
            ("native shell: first deck card flips, cloze blanks", {
                let s = ShellDeckStack(theme: OrbitShell.state.theme, name: "Atropine", sample: "muscarinic antagonist")
                s.flip()
                SelfTest.log(s.isFlipped ? "cards sample flips PASS" : "cards sample flips FAIL")
                let a = ShellCardPictures.clozed("Histamine is stored in […] cells", font: .systemFont(ofSize: 20), color: .label, blank: .systemBlue)
                var blue = false
                a.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: a.length)) { v, _, _ in if (v as? UIColor) == .systemBlue { blue = true } }
                SelfTest.log(blue ? "cards cloze blank PASS" : "cards cloze blank FAIL")
            }),
        ] + studyShellSteps()
    }
}
