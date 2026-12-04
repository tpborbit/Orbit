import UIKit

/// Tasks: Today / Upcoming / All / Done (and by project), add from the top, hold a task for its options.
final class ShellTasks: ShellPage {
    var filter = "today"
    var project = ""

    override func build() -> [UIView] {
        let today = ShellDates.key()
        let open = st.tasks.filter { $0.str("status") != "done" }
        var list: [[String: Any]]
        switch filter {
        case "today": list = open.filter { let d = $0.str("dueDate"); return !d.isEmpty && d <= today }
        case "upcoming": list = open.filter { $0.str("dueDate") > today }
        case "nodate": list = open.filter { $0.str("dueDate").isEmpty }
        case "done": list = st.tasks.filter { $0.str("status") == "done" }.sorted { $0.str("completedAt") > $1.str("completedAt") }
        default: list = open
        }
        if !project.isEmpty { list = list.filter { $0.str("projectId") == project } }
        if filter != "done" { list.sort { ($0.str("dueDate").isEmpty ? "9999" : $0.str("dueDate"), $0.str("dueTime")) < ($1.str("dueDate").isEmpty ? "9999" : $1.str("dueDate"), $1.str("dueTime")) } }

        let projName = st.projects.first { $0.str("id") == project }?.str("name")
        var out: [UIView] = [header("Tasks", projName.map { "Project · \($0)" }, buttons: [button("Projects", symbol: "folder") { [weak self] in self?.root?.go("/projects") }])]
        let counts: [(String, String, Int)] = [
            ("today", "Today", open.filter { let d = $0.str("dueDate"); return !d.isEmpty && d <= today }.count),
            ("upcoming", "Upcoming", open.filter { $0.str("dueDate") > today }.count),
            ("nodate", "No date", open.filter { $0.str("dueDate").isEmpty }.count),
            ("all", "All open", open.count),
            ("done", "Done", st.tasks.filter { $0.str("status") == "done" }.count),
        ]
        var chipsList = counts.map { c in chip("\(c.1)  \(c.2)", on: filter == c.0) { [weak self] in self?.filter = c.0; self?.apply(OrbitShell.state) } }
        if !project.isEmpty { chipsList.append(chip("✕ \(projName ?? "Project")", on: true) { [weak self] in self?.project = ""; self?.apply(OrbitShell.state) }) }
        out.append(chips(chipsList))
        let add = entry(filter == "today" ? "Add a task for today…" : "Add a task…", id: "shell-task-add") { [weak self] v in
            guard let self = self else { return }
            OrbitShell.command("addTask", ["title": v, "dueDate": self.filter == "today" ? today : self.filter == "upcoming" ? ShellDates.key(Date().addingTimeInterval(86400)) : "", "projectId": self.project])
        }
        var rows: [UIView] = [add]
        if list.isEmpty { rows.append(empty(filter == "done" ? "Nothing finished yet." : "All clear here.")) }
        // grouped by day for Upcoming
        var lastDay = ""
        for task in list.prefix(200) {
            if filter == "upcoming" || filter == "done" {
                let day = filter == "done" ? String(task.str("completedAt").prefix(10)) : task.str("dueDate")
                if day != lastDay {
                    lastDay = day
                    let d = ShellDates.date(day)
                    rows.append(label(d.map { ShellDates.fmt($0, "EEEE d MMMM") } ?? day, t.font(13, .semibold), t.text2))
                }
            }
            rows.append(taskRow(task, showDate: filter != "upcoming"))
        }
        out.append(card(nil, rows))
        out.append(label("Hold a task to change its date, priority or project, rename it, focus on it or delete it.", t.font(12), t.text3, lines: 0))
        return out
    }
}

/// Projects: numbers at the top, then a board by status; a project opens its tasks.
final class ShellProjects: ShellPage {
    override var maxWidth: CGFloat { 1300 }

    override func build() -> [UIView] {
        let today = ShellDates.key()
        let monthStart = String(today.prefix(7))
        func tasksOf(_ id: String) -> [[String: Any]] { st.tasks.filter { $0.str("projectId") == id } }
        let active = st.projects.filter { $0.str("status") == "active" }
        let inProgress = st.tasks.filter { $0.str("status") == "in_progress" || ($0.str("status") == "todo" && !$0.str("projectId").isEmpty) }.count
        let overdue = st.tasks.filter { let d = $0.str("dueDate"); return !d.isEmpty && d < today && $0.str("status") != "done" }.count
        let doneMonth = st.tasks.filter { $0.str("status") == "done" && $0.str("completedAt").hasPrefix(monthStart) }.count
        var out: [UIView] = [header("Projects", nil, buttons: [button("New project", symbol: "plus", primary: true) { [weak self] in
            self?.ask("New project", placeholder: "Project name", button: "Create") { v in OrbitShell.command("addProject", ["name": v]) }
        }])]
        out.append(row([stat("Active projects", "\(active.count)"), stat("Open tasks", "\(inProgress)"), stat("Overdue", "\(overdue)", overdue > 0 ? "needs a look" : "", noteColor: .systemRed), stat("Done this month", "\(doneMonth)")], spacing: 12, equal: true))
        let cols: [(String, String)] = [("planning", "Planned"), ("active", "Active"), ("on_hold", "Paused"), ("completed", "Completed")]
        var columns: [UIView] = []
        for (k, name) in cols {
            let ps = st.projects.filter { $0.str("status") == k }
            var items: [UIView] = [row([label(name, t.font(15, .bold), t.text), label("\(ps.count)", t.font(12, .semibold), t.text2), spacer()])]
            for p in ps {
                let ts = tasksOf(p.str("id"))
                let done = ts.filter { $0.str("status") == "done" }.count
                let pct = ts.isEmpty ? 0 : CGFloat(done) / CGFloat(ts.count)
                let bar = sized(UIView(), h: 5)
                bar.backgroundColor = t.hover
                bar.layer.cornerRadius = 2.5
                let fill = UIView()
                fill.backgroundColor = shellColor(p.str("color"), t.accent)
                fill.layer.cornerRadius = 2.5
                bar.addSubview(fill)
                let lay = ShellLayout { b in fill.frame = CGRect(x: 0, y: 0, width: b.width * pct, height: 5) }
                bar.addSubview(lay)
                lay.frame = bar.bounds
                lay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                var lines: [UIView] = [
                    row([label("●", t.font(12), shellColor(p.str("color"), t.accent)), label(p.str("name"), t.font(15, .semibold), t.text, lines: 2), spacer()], spacing: 6),
                ]
                if !p.str("description").isEmpty { lines.append(label(p.str("description"), t.font(12), t.text2, lines: 2)) }
                lines.append(row([label("Tasks", t.font(12), t.text2), spacer(), label("\(done)/\(ts.count)", t.font(12, .semibold), t.text)]))
                lines.append(bar)
                if !p.str("targetDate").isEmpty { lines.append(label("Ends \(p.str("targetDate"))", t.font(12), p.str("targetDate") < today && k != "completed" ? .systemRed : t.text2)) }
                let c = card(nil, lines, padding: 12)
                let tap = ShellTap(c) { [weak self] in
                    guard let self = self, let tasks = self.root?.pages["/tasks"] as? ShellTasks else { return }
                    tasks.project = p.str("id")
                    tasks.filter = "all"
                    self.root?.go("/tasks")
                }
                let holder = ShellMenuView(menu: menu(p))
                tap.translatesAutoresizingMaskIntoConstraints = false
                holder.addSubview(tap)
                NSLayoutConstraint.activate([tap.leadingAnchor.constraint(equalTo: holder.leadingAnchor), tap.trailingAnchor.constraint(equalTo: holder.trailingAnchor), tap.topAnchor.constraint(equalTo: holder.topAnchor), tap.bottomAnchor.constraint(equalTo: holder.bottomAnchor)])
                items.append(holder)
            }
            if ps.isEmpty { items.append(empty("None")) }
            let col = column(items, spacing: 10)
            col.alignment = .fill
            let wrap = UIView()
            col.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(col)
            NSLayoutConstraint.activate([col.leadingAnchor.constraint(equalTo: wrap.leadingAnchor), col.trailingAnchor.constraint(equalTo: wrap.trailingAnchor), col.topAnchor.constraint(equalTo: wrap.topAnchor), col.bottomAnchor.constraint(lessThanOrEqualTo: wrap.bottomAnchor)])
            columns.append(wrap)
        }
        out.append(row(columns, spacing: 14, equal: true, align: .top))
        if st.projects.contains(where: { $0.str("status") == "archived" }) {
            out.append(label("Archived projects: \(st.projects.filter { $0.str("status") == "archived" }.map { $0.str("name") }.joined(separator: ", "))", t.font(12), t.text3, lines: 0))
        }
        return out
    }

    private func menu(_ p: [String: Any]) -> UIMenu {
        let id = p.str("id")
        let statuses: [(String, String)] = [("planning", "Planned"), ("active", "Active"), ("on_hold", "Paused"), ("completed", "Completed"), ("archived", "Archived")]
        return UIMenu(children: [
            UIMenu(title: "Move to", image: UIImage(systemName: "arrow.right.square"), children: statuses.map { s in
                UIAction(title: s.1, state: p.str("status") == s.0 ? .on : .off) { _ in OrbitShell.command("updateProject", ["id": id, "patch": ["status": s.0]]) }
            }),
            UIAction(title: "Rename…", image: UIImage(systemName: "pencil")) { [weak self] _ in
                self?.ask("Rename project", text: p.str("name")) { v in OrbitShell.command("updateProject", ["id": id, "patch": ["name": v]]) }
            },
            UIAction(title: "Add a task…", image: UIImage(systemName: "plus")) { [weak self] _ in
                self?.ask("New task in \(p.str("name"))", placeholder: "Task", button: "Add") { v in OrbitShell.command("addTask", ["title": v, "projectId": id]) }
            },
            UIAction(title: "Details (classic)", image: UIImage(systemName: "doc.text")) { [weak self] _ in
                OrbitShell.command("openProject", ["id": id])
                self?.root?.showWeb()
            },
            UIAction(title: "Delete project", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in OrbitShell.command("deleteProject", ["id": id]) },
        ])
    }
}
