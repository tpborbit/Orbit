import UIKit

/// Insights: focus over the last 14 days, by subject / task, and how tasks went.
final class ShellInsights: ShellPage {
    private var days = SamutPlan.full ? 14 : 7

    override func build() -> [UIView] {
        let by = focusByDay()
        let cal = Calendar.current
        let today = Date()
        var vals: [Double] = [], labs: [String] = []
        for i in stride(from: days - 1, through: 0, by: -1) {
            let d = cal.date(byAdding: .day, value: -i, to: today)!
            vals.append((by[ShellDates.key(d)] ?? 0) / 60000)
            labs.append(days <= 14 ? ShellDates.fmt(d, "d") : (i % 5 == 0 ? ShellDates.fmt(d, "d/M") : ""))
        }
        let total = vals.reduce(0, +)
        let activeDays = vals.filter { $0 > 0 }.count
        let since = ShellDates.key(cal.date(byAdding: .day, value: -(days - 1), to: today)!)
        let doneTasks = st.tasks.filter { $0.str("status") == "done" && $0.str("completedAt") >= since }.count
        let seg = UISegmentedControl(items: ["7 days", "14 days", "30 days", "90 days"])
        seg.selectedSegmentIndex = [7, 14, 30, 90].firstIndex(of: days) ?? 0
        seg.selectedSegmentTintColor = t.accent
        seg.setTitleTextAttributes([.foregroundColor: t.onAccent], for: .selected)
        seg.setTitleTextAttributes([.foregroundColor: t.text], for: .normal)
        seg.addAction(UIAction { [weak self] _ in 
            let d = [7, 14, 30, 90][seg.selectedSegmentIndex]
            guard d == 7 || SamutPlan.ask(.insights) else { seg.selectedSegmentIndex = 0; self?.days = 7; self?.refresh(); return }
            self?.days = d
            self?.refresh()
        }, for: .valueChanged)
        var out: [UIView] = [header("Insights", "Last \(days) days", buttons: [seg])]
        let run = streak()
        out.append(stats([
            stat("Focused", ShellDates.minutes(total * 60000), action: { [weak self] in self?.root?.go("/focus") }),
            stat("Daily average", ShellDates.minutes(total / Double(max(1, activeDays)) * 60000), "a study day", action: { [weak self] in self?.root?.go("/planner") }),
            stat("Streak", "\(run) day\(run == 1 ? "" : "s")", action: { [weak self] in self?.root?.go("/planner") }),
            stat("Tasks done", "\(doneTasks)", action: { [weak self] in
                guard let tasks = self?.root?.pages["/tasks"] as? ShellTasks else { return }
                tasks.project = ""
                tasks.filter = "done"
                self?.root?.go("/tasks")
            }),
        ]))
        if total == 0 {
            // no empty charts: what they will show, and how to start
            out.append(emptyState("chart.bar", "No focus time yet", "Focus on something for a while and you’ll see your minutes each day here, and what they went to.", action: ("Open Focus", "timer", { [weak self] in self?.root?.go("/focus") })))
            return out
        }
        let bars = ShellBars()
        bars.theme = t
        bars.color = t.accent
        bars.values = vals
        bars.labels = labs
        bars.highlight = vals.count - 1
        out.append(card("Minutes of focus a day", [sized(bars, h: 180)]))

        // by what you worked on
        var what: [String: Double] = [:]
        for x in st.sessions where x.str("mode") == "focus" && x.str("date") >= since {
            let name = st.tasks.first { $0.str("id") == x.str("taskId") }?.str("title") ?? (x.str("subject").isEmpty ? (st.projects.first { $0.str("id") == x.str("projectId") }?.str("name") ?? "Unlabelled") : x.str("subject"))
            what[name, default: 0] += x.num("elapsedMs")
        }
        let top = what.sorted { $0.value > $1.value }.prefix(8)
        let mx = top.first?.value ?? 1
        var rows: [UIView] = []
        for (name, ms) in top {
            let bar = sized(UIView(), h: 8)
            bar.backgroundColor = t.hover
            bar.layer.cornerRadius = 4
            let fill = UIView()
            fill.backgroundColor = t.accent
            fill.layer.cornerRadius = 4
            bar.addSubview(fill)
            let pct = CGFloat(ms / mx)
            let lay = ShellLayout { b in fill.frame = CGRect(x: 0, y: 0, width: b.width * pct, height: 8) }
            bar.addSubview(lay)
            lay.frame = bar.bounds
            lay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            rows.append(column([row([label(name, t.font(14, .medium), t.text), spacer(), label(ShellDates.minutes(ms), t.font(13), t.text2)]), bar], spacing: 4))
        }
        if rows.isEmpty { rows.append(empty("Start a focus session and link it to a task to see where your time goes.")) }
        out.append(card("Where your focus went", rows))
        return out
    }
}

/// Recycle Bin: put back or remove for good (items go after 30 days).
final class ShellTrash: ShellPage {
    override func build() -> [UIView] {
        let items = st.trash.sorted { $0.str("deletedAt") > $1.str("deletedAt") }
        let emptyB = button("Empty bin", symbol: "trash") { [weak self] in
            let a = UIAlertController(title: "Empty the Recycle Bin?", message: "Everything in it is removed for good.", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            a.addAction(UIAlertAction(title: "Empty", style: .destructive) { _ in OrbitShell.command("emptyTrash") })
            self?.root?.present(a)
        }
        let headButtons: [UIView] = items.isEmpty ? [] : [emptyB]
        var out: [UIView] = [header("Recycle Bin", "Removed for good after 30 days", buttons: headButtons)]
        var rows: [UIView] = []
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for it in items {
            let sym = ["document": "doc.richtext", "folder": "folder", "note": "note.text", "board": "square.grid.2x2", "recording": "waveform", "handwriting": "signature"][it.str("kind")] ?? "doc"
            let i = UIImageView(image: UIImage(systemName: sym))
            i.tintColor = t.text2
            let when = iso.date(from: it.str("deletedAt")) ?? Date()
            let left = max(0, 30 - (Calendar.current.dateComponents([.day], from: when, to: Date()).day ?? 0))
            let id = it.str("id")
            let name = it.str("name")
            // only the symbols in a narrow window, so the name keeps its room
            let small = room < 520
            let restore = button(small ? "" : "Restore", symbol: "arrow.uturn.backward") { OrbitShell.command("restoreTrash", ["id": id]) }
            let delete = button(small ? "" : "Delete", symbol: "trash") { [weak self] in
                let a = UIAlertController(title: "Delete “\(name)” for good?", message: "This can’t be undone.", preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                a.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in OrbitShell.command("purgeTrash", ["id": id]) })
                self?.root?.present(a)
            }
            restore.accessibilityLabel = "Restore \(name)"
            delete.accessibilityLabel = "Delete \(name) for good"
            for b in [restore, delete] { b.setContentCompressionResistancePriority(.required, for: .horizontal) }
            let info = column([label(name, t.font(15, .medium), t.text, lines: 2), label("\(it.str("kind").capitalized) · \(left) day\(left == 1 ? "" : "s") left", t.font(12), left < 5 ? .systemRed : t.text2)], spacing: 2)
            let parts: [UIView] = [sized(i, w: 24, h: 24), info, spacer(), restore, delete]
            rows.append(row(parts))
        }
        if rows.isEmpty {
            out.append(emptyState("trash", "The Recycle Bin is empty", "Notebooks, PDFs, folders, notes and boards you delete wait here for 30 days."))
            return out
        }
        out.append(card(nil, rows))
        return out
    }
}

/// My Workspace: your boards (infinite canvases); the day pages live in the Planner.
final class ShellWorkspace: ShellPage {
    override func build() -> [UIView] {
        let boards = st.boards.filter { $0.str("plannerDate").isEmpty }
        var out: [UIView] = [header("My Workspace", "Boards: infinite canvases", buttons: [
            button("Today canvas", symbol: "scribble.variable") { OrbitShell.command("todayCanvas") },
            button("New board", symbol: "plus", primary: true) { [weak self] in
                self?.ask("New board", placeholder: "Board name", button: "Create") { v in OrbitShell.command("newBoard", ["name": v]) }
            },
        ])]
        let cells: [UIView] = boards.map { (b: [String: Any]) -> UIView in
            // a board: a dotted canvas with its mark, then its name and when it changed
            let preview = ShellBoardPreview()
            preview.theme = t
            let name = b.str("name").isEmpty || b.str("name") == "Untitled board" ? "Untitled board" : b.str("name")
            let c = column([sized(preview, h: 120), label(name, t.font(15, .semibold), t.text, lines: 1), label(ShellDocCell.when(b.str("updatedAt")), t.font(12), t.text2)], spacing: 6)
            let tap = ShellTap(c) { OrbitShell.command("openBoard", ["id": b.str("id")]) }
            tap.accessibilityLabel = "Board \(name)"
            return tap
        }
        if cells.isEmpty {
            out.append(emptyState("rectangle.on.rectangle.angled", "No boards yet", "A board is an infinite canvas for notes, pictures and ideas.", action: ("New board", "plus", { [weak self] in
                self?.ask("New board", placeholder: "Board name", button: "Create") { v in OrbitShell.command("newBoard", ["name": v]) }
            })))
            return out
        }
        out.append(tiles(cells, across: max(1, min(4, Int(room / 190)))))
        return out
    }
}


/// a board's tile: a dotted infinite canvas with a scribble, like the board itself
final class ShellBoardPreview: UIView {
    var theme = ShellTheme() { didSet { setNeedsDisplay() } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        clipsToBounds = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ rect: CGRect) {
        theme.panel.setFill()
        UIRectFill(bounds)
        theme.text3.withAlphaComponent(0.35).setFill()
        var y: CGFloat = 10
        while y < bounds.height {
            var x: CGFloat = 10
            while x < bounds.width { UIBezierPath(ovalIn: CGRect(x: x, y: y, width: 2, height: 2)).fill(); x += 14 }
            y += 14
        }
        let r: CGFloat = 26
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        theme.accentSoft.setFill()
        UIBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)).fill()
        if let img = UIImage(systemName: "scribble.variable", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold))?.withTintColor(theme.accentText, renderingMode: .alwaysOriginal) {
            img.draw(at: CGPoint(x: c.x - img.size.width / 2, y: c.y - img.size.height / 2))
        }
        theme.separator.setStroke()
        let b = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 14)
        b.lineWidth = 1
        b.stroke()
    }
}

/// Version history of one notebook (⋯ › Version history): saved on this iPad while you write — every 10 minutes
/// for 2 hours, hourly for a day, daily for 30 days. Restore puts it back (saving how it is now first); Open as a
/// copy makes a new notebook from it.
final class ShellVersions: ShellPage {
    override func build() -> [UIView] {
        let v = st.versions
        let title = v["title"] as? String ?? ""
        let list = v["list"] as? [[String: Any]] ?? []
        var out: [UIView] = [header("Version history", title.isEmpty ? "Kept on this \(OrbitDevice.name)" : "\(title) · kept on this \(OrbitDevice.name)", buttons: [
            button("Notebooks", symbol: "chevron.left") { [weak self] in self?.root?.go("/documents") },
        ])]
        var rows: [UIView] = []
        let df = DateFormatter()
        df.dateFormat = "d MMM yyyy, HH:mm"
        let rel = RelativeDateTimeFormatter()
        for (k, it) in list.enumerated() {
            let at = Date(timeIntervalSince1970: ((it["at"] as? NSNumber)?.doubleValue ?? 0) / 1000)
            let pages = (it["pages"] as? NSNumber)?.intValue ?? 0
            let changed = (it["changed"] as? NSNumber)?.intValue ?? 0
            let id = it.str("id")
            let icon = UIImageView(image: UIImage(systemName: k == 0 ? "clock.badge.checkmark" : "clock"))
            icon.tintColor = t.text2
            let info = column([label(df.string(from: at) + (k == 0 ? " · latest" : ""), t.font(15, .medium), t.text),
                               label("\(rel.localizedString(for: at, relativeTo: Date())) · \(pages) page\(pages == 1 ? "" : "s") · \(changed) change\(changed == 1 ? "" : "s")", t.font(12), t.text2)], spacing: 2)
            let small = room < 620
            let copy = button(small ? "" : "Open as a copy", symbol: "plus.square.on.square") { OrbitShell.command("restoreVersion", ["id": id, "copy": true]) }
            let restore = button(small ? "" : "Restore", symbol: "arrow.uturn.backward") { [weak self] in
                let a = UIAlertController(title: "Restore this version?", message: "The notebook goes back to how it was on \(df.string(from: at)). How it is now is saved first, so you can come back to it.", preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                a.addAction(UIAlertAction(title: "Restore", style: .default) { _ in OrbitShell.command("restoreVersion", ["id": id]) })
                self?.root?.present(a)
            }
            copy.accessibilityLabel = "Open as a copy"
            restore.accessibilityLabel = "Restore this version"
            for b in [copy, restore] { b.setContentCompressionResistancePriority(.required, for: .horizontal) }
            rows.append(row([sized(icon, w: 24, h: 24), info, spacer(), copy, restore]))
        }
        if rows.isEmpty { rows.append(empty("No versions yet. They're saved while you write, every few minutes.")) }
        out.append(card(nil, rows))
        return out
    }
}
