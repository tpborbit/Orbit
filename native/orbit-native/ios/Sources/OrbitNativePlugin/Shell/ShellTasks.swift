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
        case "overdue": list = open.filter { let d = $0.str("dueDate"); return !d.isEmpty && d < today }
        default: list = open
        }
        if !project.isEmpty { list = list.filter { $0.str("projectId") == project } }
        if filter != "done" { list.sort { ($0.str("dueDate").isEmpty ? "9999" : $0.str("dueDate"), $0.str("dueTime")) < ($1.str("dueDate").isEmpty ? "9999" : $1.str("dueDate"), $1.str("dueTime")) } }

        let projName = st.projects.first { $0.str("id") == project }?.str("name")
        let addExam = button("Exam", symbol: "plus") { [weak self] in self?.addExamAsk() }
        addExam.accessibilityIdentifier = "shell-exam-new"
        var line = open.isEmpty ? "Nothing open" : "\(open.count) open"
        if let p = projName { line = "Project · " + p }
        var out: [UIView] = [header("Tasks", line, buttons: [addExam, button("Projects", symbol: "folder") { [weak self] in self?.root?.go("/projects") }])]
        // exams first: countdown tiles (ShellExams.swift)
        if project.isEmpty { out.append(examsSection()) }
        let counts: [(String, String, Int)] = [
            ("today", "Today", open.filter { let d = $0.str("dueDate"); return !d.isEmpty && d <= today }.count),
            ("upcoming", "Upcoming", open.filter { $0.str("dueDate") > today }.count),
            ("nodate", "No date", open.filter { $0.str("dueDate").isEmpty }.count),
            ("overdue", "Overdue", open.filter { let d = $0.str("dueDate"); return !d.isEmpty && d < today }.count),
            ("all", "All open", open.count),
            ("done", "Done", st.tasks.filter { $0.str("status") == "done" }.count),
        ]
        var chipsList = counts.map { c in chip("\(c.1)  \(c.2)", on: filter == c.0) { [weak self] in self?.filter = c.0; self?.refresh() } }
        if !project.isEmpty { chipsList.append(chip("✕ \(projName ?? "Project")", on: true) { [weak self] in self?.project = ""; self?.refresh() }) }
        let filters = chips(chipsList)
        filters.accessibilityIdentifier = "task-filters"
        out.append(filters)
        let add = entry(filter == "today" ? "Add a task for today…" : "Add a task…", id: "shell-task-add") { [weak self] v in
            guard let self = self else { return }
            OrbitShell.command("addTask", ["title": v, "dueDate": self.filter == "today" ? today : self.filter == "upcoming" ? ShellDates.key(Date().addingTimeInterval(86400)) : "", "projectId": self.project])
        }
        var rows: [UIView] = [add]
        if list.isEmpty { rows.append(nothing(upcoming: counts[1].2)) }
        // grouped by day for Upcoming
        var lastDay = ""
        for task in list.prefix(200) {
            if filter == "upcoming" || filter == "done" {
                let day = filter == "done" ? String(task.str("completedAt").prefix(10)) : task.str("dueDate")
                if day != lastDay {
                    lastDay = day
                    let d = ShellDates.date(day)
                    rows.append(label(d.map { ShellDates.fmt($0, "EEEE d MMMM") } ?? day, t.font(13, .semibold), t.text2))
                    rows.last?.accessibilityTraits = .header
                }
            }
            rows.append(taskRow(task, showDate: filter != "upcoming"))
        }
        out.append(card(nil, rows))
        out.append(hint("Tap a task to change its date, priority or project, rename it, focus on it or delete it."))
        return out
    }

    /// an empty list says why, and (when there is one) where to look instead
    private func nothing(upcoming: Int) -> UIView {
        switch filter {
        case "today":
            guard upcoming > 0 else { return empty("Nothing due today. Add a task above.") }
            return empty("Nothing due today.", button("See upcoming", symbol: "calendar") { [weak self] in self?.filter = "upcoming"; self?.refresh() })
        case "upcoming": return empty("Nothing coming up. Give a task a date and it shows here.")
        case "nodate": return empty("Every task has a date.")
        case "overdue": return empty("Nothing overdue. You’re on top of it.")
        case "done": return empty("Nothing finished yet. Tick a task’s circle and it moves here.")
        default: return empty("No open tasks. Add one above.")
        }
    }
}

/// Projects: numbers at the top, then a board by status; a project opens its tasks.
final class ShellProjects: ShellPage {
    override var maxWidth: CGFloat { 1300 }

    func openDetail(_ id: String) {
        let nav = UINavigationController(rootViewController: ShellProjectDetail(id: id))
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }

    private func newProject() {
        ask("New project", placeholder: "Project name", button: "Create") { v in OrbitShell.command("addProject", ["name": v]) }
    }

    func pickProject(_ list: [[String: Any]]) {
        guard !list.isEmpty else { root?.toast("No active projects"); return }
        let a = UIAlertController(title: "Active projects", message: nil, preferredStyle: .alert)
        for p in list { a.addAction(UIAlertAction(title: p.str("name"), style: .default) { [weak self] _ in self?.openDetail(p.str("id")) }) }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        root?.present(a)
    }

    override func build() -> [UIView] {
        let today = ShellDates.key()
        let monthStart = String(today.prefix(7))
        func tasksOf(_ id: String) -> [[String: Any]] { st.tasks.filter { $0.str("projectId") == id } }
        let active = st.projects.filter { $0.str("status") == "active" }
        let inProgress = st.tasks.filter { $0.str("status") == "in_progress" || ($0.str("status") == "todo" && !$0.str("projectId").isEmpty) }.count
        let overdue = st.tasks.filter { let d = $0.str("dueDate"); return !d.isEmpty && d < today && $0.str("status") != "done" }.count
        let doneMonth = st.tasks.filter { $0.str("status") == "done" && $0.str("completedAt").hasPrefix(monthStart) }.count
        var out: [UIView] = [header("Projects", active.isEmpty ? "None active" : "\(active.count) active", buttons: [button("New project", symbol: "plus", primary: true) { [weak self] in
            self?.newProject()
        }])]
        if st.projects.isEmpty {
            out.append(emptyState("folder", "No projects yet", "A project keeps the tasks, notes and milestones of one course or piece of work together.", action: ("New project", "plus", { [weak self] in self?.newProject() })))
            return out
        }
        func showTasks(_ f: String) {
            guard let tasks = root?.pages["/tasks"] as? ShellTasks else { return }
            tasks.project = ""
            tasks.filter = f
            root?.go("/tasks")
        }
        out.append(stats([
            stat("Active projects", "\(active.count)", action: { [weak self] in self?.pickProject(active) }),
            stat("Open tasks", "\(inProgress)", action: { showTasks("all") }),
            stat("Overdue", "\(overdue)", overdue > 0 ? "needs a look" : "", noteColor: .systemRed, action: { showTasks("overdue") }),
            stat("Done this month", "\(doneMonth)", action: { showTasks("done") }),
        ]))
        out.append(hint("Tap a project for its notes, milestones and tasks. Hold one to rename it, move it to another column or delete it."))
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
                if !p.str("targetDate").isEmpty { lines.append(label("Ends \(ShellDates.friendly(p.str("targetDate")))", t.font(12), p.str("targetDate") < today && k != "completed" ? .systemRed : t.text2)) }
                let c = card(nil, lines, padding: 12)
                let tap = ShellTap(c) { [weak self] in self?.openDetail(p.str("id")) }
                let holder = ShellMenuView(menu: menu(p))
                tap.translatesAutoresizingMaskIntoConstraints = false
                holder.addSubview(tap)
                NSLayoutConstraint.activate([tap.leadingAnchor.constraint(equalTo: holder.leadingAnchor), tap.trailingAnchor.constraint(equalTo: holder.trailingAnchor), tap.topAnchor.constraint(equalTo: holder.topAnchor), tap.bottomAnchor.constraint(equalTo: holder.bottomAnchor)])
                items.append(holder)
            }
            if ps.isEmpty { items.append(empty("Nothing here")) }
            let col = column(items, spacing: 10)
            col.alignment = .fill
            let wrap = UIView()
            col.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(col)
            NSLayoutConstraint.activate([col.leadingAnchor.constraint(equalTo: wrap.leadingAnchor), col.trailingAnchor.constraint(equalTo: wrap.trailingAnchor), col.topAnchor.constraint(equalTo: wrap.topAnchor), col.bottomAnchor.constraint(lessThanOrEqualTo: wrap.bottomAnchor)])
            columns.append(wrap)
        }
        let across: Int = room >= 640 ? 4 : (room >= 400 ? 2 : 1)
        out.append(tiles(columns, across: across))
        if st.projects.contains(where: { $0.str("status") == "archived" }) {
            out.append(label("Archived projects: \(st.projects.filter { $0.str("status") == "archived" }.map { $0.str("name") }.joined(separator: ", "))", t.font(13), t.text2, lines: 0))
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
            UIAction(title: "Details, notes & milestones", image: UIImage(systemName: "doc.text")) { [weak self] _ in
                guard let root = self?.root else { return }
                let vc = ShellProjectDetail(id: id)
                let nav = UINavigationController(rootViewController: vc)
                nav.modalPresentationStyle = .formSheet
                root.present(nav)
            },
            UIAction(title: "Delete project", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in OrbitShell.command("deleteProject", ["id": id]) },
        ])
    }
}


/// a project's details: description, notes, milestones and its tasks (native)
final class ShellProjectDetail: UITableViewController, UITextViewDelegate {
    let id: String
    private var milestones: [[String: Any]] = []
    private let notes = UITextView()

    init(id: String) {
        self.id = id
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var project: [String: Any] { OrbitShell.state.projects.first { $0.str("id") == id } ?? [:] }
    private var full: [String: Any] { OrbitShell.state.projectsFull.first { $0.str("id") == id } ?? [:] }
    private var tasks: [[String: Any]] { OrbitShell.state.tasks.filter { $0.str("projectId") == id } }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = project.str("name")
        view.accessibilityIdentifier = "shell-project-detail"
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.saveNotes(); self?.dismiss(animated: true) })
        notes.font = .systemFont(ofSize: 16)
        notes.backgroundColor = .clear
        notes.delegate = self
        notes.text = full.str("notes")
        notes.accessibilityLabel = "Project notes"
        milestones = full["milestones"] as? [[String: Any]] ?? []
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveNotes()
    }

    private func saveNotes() {
        if notes.text != full.str("notes") { OrbitShell.command("projectNotes", ["id": id, "notes": notes.text ?? ""]) }
    }

    private func pushMilestones() {
        OrbitShell.command("projectMilestones", ["id": id, "milestones": milestones])
        tableView.reloadSections(IndexSet(integer: 2), with: .automatic)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 4 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        ["About", "Notes", "Milestones", "Tasks"][section]
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 2
        case 1: return 1
        case 2: return milestones.count + 1
        default: return tasks.count + 1   // + "Add a task…"
        }
    }
    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        indexPath.section == 1 ? 180 : UITableView.automaticDimension
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .value1, reuseIdentifier: nil)
        var cfg = UIListContentConfiguration.valueCell()
        switch ip.section {
        case 0:
            if ip.row == 0 {
                cfg = .subtitleCell()
                cfg.text = project.str("description").isEmpty ? "Add a description…" : project.str("description")
                cfg.textProperties.color = project.str("description").isEmpty ? .secondaryLabel : .label
                cfg.textProperties.numberOfLines = 0
            } else {
                cfg.text = "Dates"
                let s = full.str("startDate"), e = project.str("targetDate")
                cfg.secondaryText = s.isEmpty && e.isEmpty ? "Not set" : "\(s.isEmpty ? "…" : ShellDates.friendly(s)) → \(e.isEmpty ? "…" : ShellDates.friendly(e))"
                c.accessoryType = .disclosureIndicator
            }
        case 1:
            notes.translatesAutoresizingMaskIntoConstraints = false
            c.contentView.addSubview(notes)
            NSLayoutConstraint.activate([notes.leadingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.leadingAnchor), notes.trailingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.trailingAnchor), notes.topAnchor.constraint(equalTo: c.contentView.topAnchor, constant: 6), notes.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor, constant: -6)])
            c.selectionStyle = .none
            return c
        case 2:
            if ip.row == milestones.count {
                cfg.text = "Add a milestone…"
                cfg.textProperties.color = .tintColor
                cfg.image = UIImage(systemName: "plus.circle")
            } else {
                let m = milestones[ip.row]
                cfg.text = m.str("title")
                cfg.secondaryText = ShellDates.friendly(m.str("dueDate"))
                cfg.image = UIImage(systemName: m.bool("done") ? "checkmark.circle.fill" : "circle")
            }
        default:
            if ip.row == tasks.count {
                cfg.text = "Add a task…"
                cfg.textProperties.color = .tintColor
                cfg.image = UIImage(systemName: "plus.circle")
            } else {
                let tk = tasks[ip.row]
                let done = tk.str("status") == "done"
                cfg.text = tk.str("title")
                cfg.secondaryText = ShellDates.friendly(tk.str("dueDate"))
                cfg.image = UIImage(systemName: done ? "checkmark.circle.fill" : "circle")
                if done { cfg.textProperties.color = .secondaryLabel }
            }
        }
        c.contentConfiguration = cfg
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        switch ip.section {
        case 0 where ip.row == 0:
            ask("Description", text: project.str("description")) { [weak self] v in
                guard let self = self else { return }
                OrbitShell.command("updateProject", ["id": self.id, "patch": ["description": v]])
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.tableView.reloadData() }
            }
        case 0:
            shellPickDate(on: self, title: "End date", current: project.str("targetDate")) { [weak self] v in
                guard let self = self else { return }
                OrbitShell.command("updateProject", ["id": self.id, "patch": ["targetDate": v.isEmpty ? NSNull() as Any : v as Any]])
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.tableView.reloadData() }
            }
        case 2 where ip.row == milestones.count:
            ask("New milestone", text: "") { [weak self] v in
                self?.milestones.append(["id": "", "title": v, "dueDate": "", "done": false])
                self?.pushMilestones()
            }
        case 2:
            milestones[ip.row]["done"] = !milestones[ip.row].bool("done")
            pushMilestones()
        case 3 where ip.row == tasks.count:
            // a task in this project (optionally with a due date)
            let sheet = ShellNewTaskSheet(subtitle: project.str("name")) { [weak self] title, due in
                guard let self = self else { return }
                OrbitShell.command("addTask", ["title": title, "projectId": self.id, "dueDate": due])
                for d in [0.5, 1.2] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { self.tableView.reloadSections(IndexSet(integer: 3), with: .none) } }
            }
            let nav = UINavigationController(rootViewController: sheet)
            nav.modalPresentationStyle = .formSheet
            present(nav, animated: true)
        case 3:
            OrbitShell.command("toggleTask", ["id": tasks[ip.row].str("id"), "done": tasks[ip.row].str("status") != "done"])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.tableView.reloadSections(IndexSet(integer: 3), with: .none) }
        default: break
        }
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt ip: IndexPath) -> UISwipeActionsConfiguration? {
        guard ip.section == 2, ip.row < milestones.count else { return nil }
        return UISwipeActionsConfiguration(actions: [UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            self?.milestones.remove(at: ip.row)
            self?.pushMilestones()
            done(true)
        }])
    }

    private func ask(_ title: String, text: String, _ then: @escaping (String) -> Void) {
        let a = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        a.addTextField { f in f.text = text; f.autocapitalizationType = .sentences }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Save", style: .default) { [weak a] _ in
            let v = a?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            if !v.isEmpty || title.hasPrefix("Description") || title.hasPrefix("End") { then(v) }
        })
        present(a, animated: true)
    }
}
