import UIKit

/// Planner: the week as timelines (focus done, events, planned tasks), or the month as a grid.
/// Each day opens its day page (the infinite canvas for that date).
final class ShellPlanner: ShellPage {
    private var month = false
    private var anchor = Date()

    override func build() -> [UIView] {
        let cal = Calendar.current
        let range = UISegmentedControl(items: ["Week", "Month"])
        range.selectedSegmentIndex = month ? 1 : 0
        range.selectedSegmentTintColor = t.accent
        range.setTitleTextAttributes([.foregroundColor: t.onAccent], for: .selected)
        range.setTitleTextAttributes([.foregroundColor: t.text], for: .normal)
        range.addAction(UIAction { [weak self] _ in self?.month = range.selectedSegmentIndex == 1; self?.apply(OrbitShell.state) }, for: .valueChanged)
        let prev = button("", symbol: "chevron.left") { [weak self] in self?.shift(-1) }
        prev.accessibilityLabel = month ? "Previous month" : "Previous week"
        let next = button("", symbol: "chevron.right") { [weak self] in self?.shift(1) }
        next.accessibilityLabel = month ? "Next month" : "Next week"
        let todayB = button("Today") { [weak self] in self?.anchor = Date(); self?.apply(OrbitShell.state) }
        let addB = button("Add event", symbol: "plus", primary: true) { [weak self] in self?.addEvent() }
        var out: [UIView] = [header("Planner", month ? ShellDates.fmt(anchor, "MMMM yyyy") : weekTitle(), buttons: [range, prev, todayB, next, addB])]

        let by = focusByDay()
        if !month {
            let ws = ShellDates.startOfWeek(anchor)
            let events = ShellEvents.get(from: ws, to: ws.addingTimeInterval(7 * 86400)) ?? []
            for i in 0..<7 {
                let d = cal.date(byAdding: .day, value: i, to: ws)!
                let key = ShellDates.key(d)
                let d0 = cal.startOfDay(for: d), d1 = d0.addingTimeInterval(86400)
                let tl = ShellTimeline()
                tl.theme = t
                tl.day = d
                var blocks: [ShellTimeline.Block] = []
                for x in st.sessions where x.str("date") == key && x.str("mode") == "focus" {
                    blocks.append(.init(start: Date(timeIntervalSince1970: x.num("startedAt") / 1000), end: Date(timeIntervalSince1970: x.num("endedAt") / 1000), color: t.accent, dashed: false))
                }
                let dayEvents = events.filter { $0.num("start") < d1.timeIntervalSince1970 * 1000 && $0.num("end") > d0.timeIntervalSince1970 * 1000 }
                for e in dayEvents where !e.bool("allDay") {
                    blocks.append(.init(start: Date(timeIntervalSince1970: e.num("start") / 1000), end: Date(timeIntervalSince1970: e.num("end") / 1000), color: shellColor(e.str("color"), .systemGray), dashed: true))
                }
                for x in st.tasks where x.num("scheduledStart") > 0 {
                    let s = Date(timeIntervalSince1970: x.num("scheduledStart") / 1000)
                    if cal.isDate(s, inSameDayAs: d) { blocks.append(.init(start: s, end: s.addingTimeInterval(max(30, x.num("estimate")) * 60), color: t.accentText, dashed: true)) }
                }
                tl.blocks = blocks
                let ms = by[key] ?? 0
                let today = cal.isDateInToday(d)
                let due = st.tasks.filter { $0.str("dueDate") == key }
                var notes: [String] = []
                if !due.isEmpty { notes.append("\(due.filter { $0.str("status") == "done" }.count)/\(due.count) tasks") }
                if !dayEvents.isEmpty { notes.append(dayEvents.prefix(3).map { $0.str("title") }.joined(separator: ", ")) }
                let head = row([label(ShellDates.fmt(d, "EEE d"), t.font(16, .bold), today ? t.accentText : t.text), label(ms > 0 ? ShellDates.minutes(ms) : "", t.font(14, .medium), t.text2), spacer(), label(notes.joined(separator: " · "), t.font(12), t.text2)])
                let c = card(nil, [head, sized(tl, h: 40)], padding: 12)
                if today { c.layer.borderWidth = 1.5; c.layer.borderColor = t.accent.cgColor }
                out.append(ShellTap(c) { OrbitShell.command("dayPage", ["date": key]) })
            }
            out.append(legend())
        } else {
            out.append(monthGrid(by: by))
        }
        return out
    }

    private func weekTitle() -> String {
        let ws = ShellDates.startOfWeek(anchor)
        return "\(ShellDates.fmt(ws, "d MMM")) – \(ShellDates.fmt(ws.addingTimeInterval(6 * 86400), "d MMM yyyy"))"
    }

    private func shift(_ n: Int) {
        anchor = Calendar.current.date(byAdding: month ? .month : .weekOfYear, value: n, to: anchor) ?? anchor
        apply(OrbitShell.state)
    }

    private func legend() -> UIView {
        func dot(_ c: UIColor, _ text: String, dashed: Bool = false) -> UIView {
            let v = sized(UIView(), w: 14, h: 8)
            v.layer.cornerRadius = 3
            if dashed { v.layer.borderWidth = 1.5; v.layer.borderColor = c.cgColor } else { v.backgroundColor = c }
            return row([v, label(text, t.font(12), t.text2)], spacing: 6)
        }
        return row([dot(t.accent, "Focus done"), dot(t.text2, "Events", dashed: true), dot(t.accentText, "Planned tasks", dashed: true), spacer(), label("Tap a day for its page", t.font(12), t.text3)], spacing: 16)
    }

    private func monthGrid(by: [String: Double]) -> UIView {
        let cal = Calendar.current
        let first = cal.date(from: cal.dateComponents([.year, .month], from: anchor))!
        let start = ShellDates.startOfWeek(first)
        let events = ShellEvents.get(from: start, to: start.addingTimeInterval(42 * 86400)) ?? []
        var rows: [UIView] = [row(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].map { label($0.uppercased(), t.font(11, .semibold), t.text3) }, equal: true)]
        for w in 0..<6 {
            var cells: [UIView] = []
            for i in 0..<7 {
                let d = cal.date(byAdding: .day, value: w * 7 + i, to: start)!
                let key = ShellDates.key(d)
                let inMonth = cal.isDate(d, equalTo: anchor, toGranularity: .month)
                let today = cal.isDateInToday(d)
                let n = label("\(cal.component(.day, from: d))", t.font(13, today ? .bold : .medium), today ? t.onAccent : inMonth ? t.text : t.text3)
                n.textAlignment = .center
                let badge = sized(UIView(), w: 26, h: 26)
                badge.backgroundColor = today ? t.accent : .clear
                badge.layer.cornerRadius = 13
                n.frame = CGRect(x: 0, y: 0, width: 26, height: 26)
                badge.addSubview(n)
                var lines: [UIView] = [row([badge, spacer()])]
                let d0 = d.timeIntervalSince1970 * 1000, d1 = d0 + 86_400_000
                for e in events.filter({ $0.num("start") < d1 && $0.num("end") > d0 }).prefix(2) {
                    let l = label(e.str("title"), t.font(10, .medium), t.text)
                    l.backgroundColor = shellColor(e.str("color"), .systemGray).withAlphaComponent(0.22)
                    l.layer.cornerRadius = 3
                    l.clipsToBounds = true
                    lines.append(l)
                }
                let due = st.tasks.filter { $0.str("dueDate") == key && $0.str("status") != "done" }.count
                if due > 0 { lines.append(label("\(due) task\(due == 1 ? "" : "s")", t.font(10), t.text2)) }
                if let ms = by[key], ms > 0 { lines.append(label(ShellDates.minutes(ms), t.font(10, .semibold), t.accentText)) }
                let col = column(lines, spacing: 2)
                col.alignment = .fill
                let box = UIView()
                box.backgroundColor = inMonth ? t.panel : t.hover
                box.layer.cornerRadius = 8
                col.translatesAutoresizingMaskIntoConstraints = false
                box.addSubview(col)
                NSLayoutConstraint.activate([col.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 6), col.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -6), col.topAnchor.constraint(equalTo: box.topAnchor, constant: 6), box.heightAnchor.constraint(equalToConstant: 96)])
                cells.append(ShellTap(box) { OrbitShell.command("dayPage", ["date": key]) })
            }
            rows.append(row(cells, spacing: 6, equal: true))
        }
        return column(rows, spacing: 6)
    }

    private func addEvent() {
        let a = UIAlertController(title: "Add event", message: "Today, at the next full hour", preferredStyle: .alert)
        a.addTextField { f in f.placeholder = "Title"; f.autocapitalizationType = .sentences }
        a.addTextField { f in f.placeholder = "Start time (e.g. 14:30)"; f.keyboardType = .numbersAndPunctuation }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Add", style: .default) { [weak a] _ in
            let title = a?.textFields?[0].text ?? ""
            let tt = (a?.textFields?[1].text ?? "").split(separator: ":").compactMap { Int($0) }
            var start = Calendar.current.date(bySetting: .minute, value: 0, of: Date().addingTimeInterval(3600)) ?? Date()
            if tt.count >= 1, let d = Calendar.current.date(bySettingHour: tt[0], minute: tt.count > 1 ? tt[1] : 0, second: 0, of: Date()) { start = d }
            let ms = start.timeIntervalSince1970 * 1000
            OrbitShell.command("addEvent", ["title": title, "start": ms, "end": ms + 3_600_000])
        })
        root?.present(a)
    }
}
