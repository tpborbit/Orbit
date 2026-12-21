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
        let fg: UIColor = first ? t.onAccent : t.text
        let big = label(n == 0 ? "Today" : n == 1 ? "1" : "\(n)", .monospacedDigitSystemFont(ofSize: n == 0 ? 26 : 34, weight: .bold), first ? t.onAccent : (n <= 7 ? .systemRed : t.accentText))
        let unit = label(n == 0 ? "good luck!" : n == 1 ? "day left" : "days left", t.font(12, .medium), first ? t.onAccent.withAlphaComponent(0.85) : t.text2)
        let name = label(e.str("title"), t.font(15, .semibold), fg, lines: 2)
        var when = ShellDates.parse(e.str("dueDate")).map { ShellDates.fmt($0, "EEE d MMM") } ?? e.str("dueDate")
        if !e.str("dueTime").isEmpty { when += " · " + e.str("dueTime") }
        let date = label(when, t.font(12), first ? t.onAccent.withAlphaComponent(0.85) : t.text2)
        var lines: [UIView] = [row([big, unit, spacer()], spacing: 6, align: .lastBaseline), name, date]
        // its study plan: how much is done
        let studyTasks = st.tasks.filter { $0.str("forExam") == e.str("id") }
        if !studyTasks.isEmpty {
            let done = studyTasks.filter { $0.str("status") == "done" }.count
            let bar = ShellProgress(Double(done) / Double(studyTasks.count), color: first ? t.onAccent : t.accent, track: first ? t.onAccent.withAlphaComponent(0.3) : t.separator)
            lines.append(column([bar, label("\(done) of \(studyTasks.count) studied", t.font(11, .medium), first ? t.onAccent.withAlphaComponent(0.9) : t.text2)], spacing: 3))
        }
        let c = column(lines, spacing: 4)
        c.isUserInteractionEnabled = false
        let b = UIButton(type: .custom)
        b.backgroundColor = first ? t.accent : t.hover
        b.layer.cornerRadius = t.paper ? 4 : 14
        b.layer.cornerCurve = .continuous
        if t.paper && !first { b.backgroundColor = .clear; b.layer.borderWidth = 1; b.layer.borderColor = t.pInk.cgColor }
        b.accessibilityLabel = "\(e.str("title")), \(n == 0 ? "today" : "\(n) days left")"
        b.accessibilityIdentifier = "shell-exam-tile"
        // plan study for it (pick the lecture notebooks), then everything a task can do
        let plan = UIAction(title: "Plan study for this exam…", image: UIImage(systemName: "list.bullet.clipboard")) { [weak self] _ in
            let pick = ShellExamPlan(exam: e, docs: self?.st.docs.filter { !$0.planner } ?? [])
            let nav = UINavigationController(rootViewController: pick)
            nav.modalPresentationStyle = .formSheet
            self?.root?.present(nav)
        }
        b.menu = UIMenu(children: [UIMenu(options: .displayInline, children: [plan])] + taskMenu(e).children)
        b.showsMenuAsPrimaryAction = true
        b.addSubview(c)
        c.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            c.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: 14),
            c.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -12),
            c.topAnchor.constraint(equalTo: b.topAnchor, constant: 12),
            c.bottomAnchor.constraint(equalTo: b.bottomAnchor, constant: -12),
        ])
        b.heightAnchor.constraint(greaterThanOrEqualToConstant: 104).isActive = true
        return b
    }
}

/// "Plan study for this exam": tick the notebooks (lectures) it covers; Orbit spreads one "Study …" task per
/// notebook from tomorrow to two days before, and "Revise everything" the day before (studyPlan.ts planExam)
final class ShellExamPlan: UITableViewController {
    private let exam: [String: Any]
    private let docs: [ShellDoc]
    private var picked: [String] = []

    init(exam: [String: Any], docs: [ShellDoc]) {
        self.exam = exam
        self.docs = docs.sorted { $0.updatedAt > $1.updatedAt }
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = exam.str("title")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let done = UIBarButtonItem(title: "Plan", primaryAction: UIAction { [weak self] _ in
            guard let self = self else { return }
            OrbitShell.command("planExam", ["id": self.exam.str("id"), "docs": self.picked])
            self.dismiss(animated: true)
        })
        done.style = .done
        done.isEnabled = false
        navigationItem.rightBarButtonItem = done
        preferredContentSize = CGSize(width: 460, height: 620)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { docs.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        let n = ShellPage.examDays(exam.str("dueDate"))
        return "The exam is in \(n) day\(n == 1 ? "" : "s"). Tick what it covers."
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        docs.isEmpty ? "Import your lecture PDFs or make notebooks first." : "Each one becomes a “Study …” task, spread evenly from tomorrow; the day before the exam is for revising everything. They show in Today and Tasks."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: ip)
        let d = docs[ip.row]
        var conf = c.defaultContentConfiguration()
        conf.text = d.title
        conf.secondaryText = "\(d.pages) page\(d.pages == 1 ? "" : "s")"
        conf.image = UIImage(systemName: d.kind == "pdf" ? "doc.richtext" : "book.closed")
        c.contentConfiguration = conf
        c.accessoryType = picked.contains(d.id) ? .checkmark : .none
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        let id = docs[ip.row].id
        if let i = picked.firstIndex(of: id) { picked.remove(at: i) } else { picked.append(id) }
        tableView.reloadRows(at: [ip], with: .none)
        navigationItem.rightBarButtonItem?.isEnabled = !picked.isEmpty
        navigationItem.rightBarButtonItem?.title = picked.isEmpty ? "Plan" : "Plan \(picked.count)"
    }
}

/// a thin progress bar
final class ShellProgress: UIView {
    private let fill = UIView()
    private let value: Double
    init(_ value: Double, color: UIColor, track: UIColor) {
        self.value = max(0, min(1, value))
        super.init(frame: .zero)
        backgroundColor = track
        layer.cornerRadius = 2.5
        fill.backgroundColor = color
        fill.layer.cornerRadius = 2.5
        addSubview(fill)
        heightAnchor.constraint(equalToConstant: 5).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        fill.frame = CGRect(x: 0, y: 0, width: bounds.width * value, height: bounds.height)
    }
}
