import UIKit

/// Today's "Exams" card: a countdown tile for each exam coming up (tasks tagged "exam"), the closest one in the
/// accent colour, and a line to add one ("Pharmacology 15 jan", "สอบเภสัช 15 ม.ค."). Tap a tile to change it.
extension ShellPage {
    static func examDays(_ key: String) -> Int {
        guard let d = ShellDates.parse(key) else { return 0 }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: d)).day ?? 0
    }

    func upcomingExams() -> [[String: Any]] {
        let today = ShellDates.key()
        return st.tasks.filter { ($0["tags"] as? [String] ?? []).contains("exam") && $0.str("status") != "done" && !$0.str("dueDate").isEmpty && $0.str("dueDate") >= today }
            .sorted { $0.str("dueDate") < $1.str("dueDate") }
    }

    func examsCard() -> UIView {
        let exams = upcomingExams()
        var body: [UIView] = []
        if exams.isEmpty {
            body.append(empty("Add your exams to count down to them. Type a name and a date, like “Pharmacology 15 jan” or “สอบเภสัช 15 ม.ค.”."))
        } else {
            let tiles = exams.prefix(4).enumerated().map { i, e in examTile(e, first: i == 0) }
            let r = row(Array(tiles), spacing: 10, equal: true, align: .fill)
            body.append(r)
            if exams.count > 4 { body.append(label("+ \(exams.count - 4) more exams in Tasks", t.font(13), t.text2)) }
        }
        body.append(entry("Add an exam and its date…", id: "shell-exam-add") { v in OrbitShell.command("addExam", ["title": v]) })
        return card("Exams", action: ("All tasks", { [weak self] in self?.root?.go("/tasks") }), body)
    }

    private func examTile(_ e: [String: Any], first: Bool) -> UIView {
        let n = ShellPage.examDays(e.str("dueDate"))
        let fg: UIColor = first ? .white : t.text
        let big = label(n == 0 ? "Today" : n == 1 ? "1" : "\(n)", .monospacedDigitSystemFont(ofSize: n == 0 ? 26 : 34, weight: .bold), first ? .white : (n <= 7 ? .systemRed : t.accentText))
        let unit = label(n == 0 ? "good luck!" : n == 1 ? "day left" : "days left", t.font(12, .medium), first ? UIColor.white.withAlphaComponent(0.85) : t.text2)
        let name = label(e.str("title"), t.font(15, .semibold), fg, lines: 2)
        var when = ShellDates.parse(e.str("dueDate")).map { ShellDates.fmt($0, "EEE d MMM") } ?? e.str("dueDate")
        if !e.str("dueTime").isEmpty { when += " · " + e.str("dueTime") }
        let date = label(when, t.font(12), first ? UIColor.white.withAlphaComponent(0.85) : t.text2)
        let c = column([row([big, unit], spacing: 6, align: .lastBaseline), name, date], spacing: 4)
        c.isUserInteractionEnabled = false
        let b = UIButton(type: .custom)
        b.backgroundColor = first ? t.accent : t.hover
        b.layer.cornerRadius = t.paper ? 4 : 14
        b.layer.cornerCurve = .continuous
        if t.paper && !first { b.backgroundColor = .clear; b.layer.borderWidth = 1; b.layer.borderColor = t.pInk.cgColor }
        b.accessibilityLabel = "\(e.str("title")), \(n == 0 ? "today" : "\(n) days left")"
        b.accessibilityIdentifier = "shell-exam-tile"
        b.menu = taskMenu(e)
        b.showsMenuAsPrimaryAction = true
        b.addSubview(c)
        c.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            c.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: 14),
            c.trailingAnchor.constraint(lessThanOrEqualTo: b.trailingAnchor, constant: -12),
            c.topAnchor.constraint(equalTo: b.topAnchor, constant: 12),
            c.bottomAnchor.constraint(equalTo: b.bottomAnchor, constant: -12),
        ])
        b.heightAnchor.constraint(greaterThanOrEqualToConstant: 104).isActive = true
        return b
    }
}
