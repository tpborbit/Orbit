import UIKit

/// Today › Study log: what today's studying added up to (focus, flashcards, tasks), "What did you learn today?"
/// (a line or two, kept on the day), and yesterday's lines back as a quick check that they stuck.
/// The lines live in the web app's dayPlans (features/studyLog/studyLog.ts).
extension ShellPage {
    func studyLogCard() -> UIView {
        let today = ShellDates.key()
        let yesterday = ShellDates.key(Date().addingTimeInterval(-86400))
        let focused = focusByDay()[today] ?? 0
        let cardsToday = st.cards.filter { $0.str("reviewedOn") == today }.count
        let doneToday = st.tasks.filter { $0.str("status") == "done" && $0.str("completedAt").hasPrefix(today) }.count
        var body: [UIView] = []
        func fact(_ value: String, _ what: String, _ symbol: String) -> UIView {
            let iv = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
            iv.tintColor = t.accentText
            iv.setContentHuggingPriority(.required, for: .horizontal)
            return row([iv, label(value, t.font(15, .semibold), t.text), label(what, t.font(13), t.text2)], spacing: 5, align: .firstBaseline)
        }
        body.append(row([fact(ShellDates.minutes(focused), "focused", "timer"), fact("\(cardsToday)", cardsToday == 1 ? "card" : "cards", "rectangle.on.rectangle.angled"),
                         fact("\(doneToday)", doneToday == 1 ? "task done" : "tasks done", "checkmark.circle"), spacer()], spacing: 18))
        let days = st.learned
        let mine = days.first { $0.str("date") == today }?.strs("items") ?? []
        for (i, line) in mine.enumerated() { body.append(learnedRow(line, date: today, index: i)) }
        body.append(entry(mine.isEmpty ? "What did you learn today? One line is enough…" : "Something else you learned…", id: "shell-learn-add") { v in
            OrbitShell.command("learnAdd", ["text": v])
        })
        // yesterday's lines: do you still remember them?
        let before = days.first { $0.str("date") == yesterday }?.strs("items") ?? []
        if !before.isEmpty {
            body.append(label("Yesterday — still remember?", t.font(12, .semibold), t.text3))
            for l in before.prefix(4) { body.append(label("• " + l, t.font(14), t.text2, lines: 3)) }
        }
        let all = days.reduce(0) { $0 + $1.strs("items").count }
        var action: (String, () -> Void)?
        if all > mine.count { action = ("Last 2 weeks", { [weak self] in self?.showLearnedHistory() }) }
        return card("Study log", action: action, body)
    }

    private func learnedRow(_ text: String, date: String, index: Int) -> UIView {
        let dot = label("•", t.font(15, .bold), t.accentText)
        dot.setContentHuggingPriority(.required, for: .horizontal)
        let l = label(text, t.font(15), t.text, lines: 4)
        let x = UIButton(type: .system)
        x.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)), for: .normal)
        x.tintColor = t.text3
        x.accessibilityLabel = "Remove “\(text)”"
        x.setContentHuggingPriority(.required, for: .horizontal)
        x.addAction(UIAction { _ in OrbitShell.command("learnRemove", ["date": date, "index": index]) }, for: .touchUpInside)
        return row([dot, l, x], spacing: 8, align: .firstBaseline)
    }

    /// the last two weeks' lines, newest first
    private func showLearnedHistory() {
        var text = ""
        for d in st.learned {
            let when = ShellDates.parse(d.str("date")).map { ShellDates.fmt($0, "EEEE d MMM") } ?? d.str("date")
            text += when + "\n" + d.strs("items").map { "• " + $0 }.joined(separator: "\n") + "\n\n"
        }
        let a = UIAlertController(title: "What you learned", message: text.trimmingCharacters(in: .whitespacesAndNewlines), preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Done", style: .cancel))
        var top = window?.rootViewController
        while let p = top?.presentedViewController { top = p }
        top?.present(a, animated: true)
    }
}

extension ShellState {
    /// [{ date, items }], newest first (nativeShell.ts)
    var learned: [[String: Any]] { raw["learned"] as? [[String: Any]] ?? [] }
}
