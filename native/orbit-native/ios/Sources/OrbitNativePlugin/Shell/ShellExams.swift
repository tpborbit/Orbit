import UIKit

/// Exams (tasks tagged "exam"): on the Tasks page, a row of countdown tiles at the top (the closest one in the
/// theme colour, a week or less in red, how much of its study plan is done); tap a tile for the exam itself.
/// "＋ Exam" adds one ("Pharmacology 15 jan", "สอบเภสัช 15 ม.ค.", "อีก 12 วัน"), then asks what it covers.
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

    /// Tasks › Exams: the tiles in a row that scrolls sideways, or a line to add the first one
    func examsSection() -> UIView {
        let exams = upcomingExams()
        let past = st.tasks.filter { ($0["tags"] as? [String] ?? []).contains("exam") && ($0.str("status") == "done" || (!$0.str("dueDate").isEmpty && $0.str("dueDate") < ShellDates.key())) }
        var body: [UIView] = []
        if exams.isEmpty {
            body.append(row([label("No exams coming. Add one to count down to it and plan what to study.", t.font(13), t.text2, lines: 2), spacer(), button("Exam", symbol: "plus") { [weak self] in self?.addExamAsk() }], spacing: 10))
        } else {
            let tiles: [UIView] = exams.enumerated().map { i, e in
                let tile = examTile(e, first: i == 0) { [weak self] in self?.openExam(e) }
                tile.widthAnchor.constraint(equalToConstant: 236).isActive = true
                return tile
            }
            let sc = UIScrollView()
            sc.showsHorizontalScrollIndicator = false
            let r = row(tiles, spacing: 10, align: .fill)
            r.translatesAutoresizingMaskIntoConstraints = false
            sc.addSubview(r)
            NSLayoutConstraint.activate([
                r.leadingAnchor.constraint(equalTo: sc.contentLayoutGuide.leadingAnchor),
                r.trailingAnchor.constraint(equalTo: sc.contentLayoutGuide.trailingAnchor),
                r.topAnchor.constraint(equalTo: sc.contentLayoutGuide.topAnchor),
                r.bottomAnchor.constraint(equalTo: sc.contentLayoutGuide.bottomAnchor),
                r.heightAnchor.constraint(equalTo: sc.frameLayoutGuide.heightAnchor),
                sc.heightAnchor.constraint(equalToConstant: 128),
            ])
            sc.accessibilityIdentifier = "shell-exams-row"
            body.append(sc)
        }
        let n = exams.count
        let title = n == 0 ? "Exams" : "Exams · \(n) coming"
        // spelled out step by step: as one ternary with a closure inside a tuple the Swift compiler crashed
        var pastAction: (String, () -> Void)?
        if !past.isEmpty {
            let open: () -> Void = { [weak self] in self?.openPastExams(past) }
            pastAction = ("Past exams", open)
        }
        return card(title, action: pastAction, body)
    }

    /// ＋ Exam: its name and date in one line (Thai too), then which notebooks it covers
    func addExamAsk() {
        let before = Set(upcomingExams().map { $0.str("id") })
        ask("New exam", placeholder: "Pharmacology 15 Jan · สอบเภสัช 15 ม.ค. · อีก 12 วัน", button: "Add") { [weak self] v in
            OrbitShell.command("addExam", ["title": v])
            // when it arrives: plan study for it right away
            var token: NSObjectProtocol?
            token = NotificationCenter.default.addObserver(forName: OrbitShell.changed, object: nil, queue: .main) { _ in
                guard let self = self, let e = self.upcomingExams().first(where: { !before.contains($0.str("id")) }) else { return }
                if let tk = token { NotificationCenter.default.removeObserver(tk) }
                token = nil
                self.planExam(e)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if let tk = token { NotificationCenter.default.removeObserver(tk) } }
        }
    }

    func planExam(_ e: [String: Any]) {
        let pick = ShellExamPlan(exam: e, docs: st.docs.filter { !$0.planner }, decks: ShellPage.cardDecks(st.cards))
        let nav = UINavigationController(rootViewController: pick)
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }

    /// an exam: when, its study plan, the notebooks and decks for it, done / delete
    func openExam(_ e: [String: Any]) {
        let nav = UINavigationController(rootViewController: ShellExamDetail(id: e.str("id"), theme: t) { [weak self] in self?.planExam($0) })
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }

    private func openPastExams(_ past: [[String: Any]]) {
        let vc = ShellPastExams(exams: past.sorted { $0.str("dueDate") > $1.str("dueDate") }) { [weak self] e in self?.openExam(e) }
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }

    func examTile(_ e: [String: Any], first: Bool, tap: (() -> Void)? = nil) -> UIView {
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
        } else if tap != nil {
            lines.append(label("Plan study ›", t.font(12, .semibold), first ? t.onAccent : t.accentText))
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
            self?.planExam(e)
        }
        b.menu = UIMenu(children: [UIMenu(options: .displayInline, children: [plan])] + taskMenu(e).children)
        // in Tasks: tap opens the exam, hold for its menu
        if let tap = tap {
            b.showsMenuAsPrimaryAction = false
            b.addAction(UIAction { _ in tap() }, for: .touchUpInside)
        } else {
            b.showsMenuAsPrimaryAction = true
        }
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

/// "Plan study for this exam": tick the notebooks (lectures) and flashcard decks it covers; Orbit spreads one task
/// for each from tomorrow to two days before, and "Revise everything" the day before (studyPlan.ts planExam)
final class ShellExamPlan: UITableViewController {
    private let exam: [String: Any]
    private let docs: [ShellDoc]
    private let decks: [ShellPage.CardDeck]
    private var picked: [String] = []
    private var pickedDecks: [String] = []

    init(exam: [String: Any], docs: [ShellDoc], decks: [ShellPage.CardDeck] = []) {
        self.exam = exam
        self.docs = docs.sorted { $0.updatedAt > $1.updatedAt }
        self.decks = decks.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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
            OrbitShell.command("planExam", ["id": self.exam.str("id"), "docs": self.picked, "decks": self.pickedDecks])
            self.dismiss(animated: true)
        })
        done.style = .done
        done.isEnabled = false
        navigationItem.rightBarButtonItem = done
        preferredContentSize = CGSize(width: 460, height: 620)
    }

    /// flashcard decks first (few), then the notebooks
    private func isDecks(_ section: Int) -> Bool { !decks.isEmpty && section == 0 }

    override func numberOfSections(in tableView: UITableView) -> Int { decks.isEmpty ? 1 : 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { isDecks(section) ? decks.count : docs.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section == 1 { return "Notebooks" }
        let n = ShellPage.examDays(exam.str("dueDate"))
        return "The exam is in \(n) day\(n == 1 ? "" : "s"). Tick what it covers."
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if isDecks(section) { return nil }
        return docs.isEmpty ? "Import your lecture PDFs or make notebooks first." : "Each one becomes a study task, spread evenly from tomorrow; the day before the exam is for revising everything. They show in Today and Tasks. Miss a day, and what’s left moves to the days still free."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: ip)
        var conf = c.defaultContentConfiguration()
        let on: Bool
        if isDecks(ip.section) {
            let d = decks[ip.row]
            conf.text = d.name
            conf.secondaryText = "\(d.total) card\(d.total == 1 ? "" : "s")"
            conf.image = UIImage(systemName: "rectangle.on.rectangle.angled")
            on = pickedDecks.contains(d.name)
        } else {
            let d = docs[ip.row]
            conf.text = d.title
            conf.secondaryText = "\(d.pages) page\(d.pages == 1 ? "" : "s")"
            conf.image = UIImage(systemName: d.kind == "pdf" ? "doc.richtext" : "book.closed")
            on = picked.contains(d.id)
        }
        c.contentConfiguration = conf
        c.accessoryType = on ? .checkmark : .none
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        if isDecks(ip.section) {
            let name = decks[ip.row].name
            if let i = pickedDecks.firstIndex(of: name) { pickedDecks.remove(at: i) } else { pickedDecks.append(name) }
        } else {
            let id = docs[ip.row].id
            if let i = picked.firstIndex(of: id) { picked.remove(at: i) } else { picked.append(id) }
        }
        tableView.reloadRows(at: [ip], with: .none)
        let n = picked.count + pickedDecks.count
        navigationItem.rightBarButtonItem?.isEnabled = n > 0
        navigationItem.rightBarButtonItem?.title = n == 0 ? "Plan" : "Plan \(n)"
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


/// one exam: its date, the study plan (tick tasks off here), the notebooks and flashcard decks for it, done / delete
final class ShellExamDetail: UITableViewController {
    private let id: String
    private let theme: ShellTheme
    private let plan: ([String: Any]) -> Void
    private var exam: [String: Any] = [:]
    private var study: [[String: Any]] = []
    private var docs: [ShellDoc] = []
    private var decks: [ShellPage.CardDeck] = []
    /// from the web app (summary.ts): cards still to learn in each deck, how many a day that is, study tasks left behind
    private var left: [String: Int] = [:]
    private var perDay = 0
    private var missed = 0
    private var token: NSObjectProtocol?

    init(id: String, theme: ShellTheme, plan: @escaping ([String: Any]) -> Void) {
        self.id = id
        self.theme = theme
        self.plan = plan
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { if let tk = token { NotificationCenter.default.removeObserver(tk) } }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        preferredContentSize = CGSize(width: 500, height: 640)
        view.tintColor = theme.accentText
        tableView.accessibilityIdentifier = "shell-exam-detail"
        token = NotificationCenter.default.addObserver(forName: OrbitShell.changed, object: nil, queue: .main) { [weak self] _ in self?.reload() }
        reload()
    }

    private func reload() {
        let st = OrbitShell.state
        guard let e = st.tasks.first(where: { $0.str("id") == id }) else { dismiss(animated: true); return }
        exam = e
        title = e.str("title")
        study = st.tasks.filter { $0.str("forExam") == id }.sorted { $0.str("dueDate") < $1.str("dueDate") }
        let docIds = Set(study.map { $0.str("doc") }.filter { !$0.isEmpty })
        docs = st.docs.filter { docIds.contains($0.id) }
        // decks for it: named like the exam (or its first word: "Pharmacology" → "Pharmacology L14 · Autacoids")
        let key = e.str("title").lowercased().replacingOccurrences(of: "สอบ", with: "").trimmingCharacters(in: .whitespaces)
        let first = key.split(separator: " ").first.map(String.init) ?? key
        decks = ShellPage.cardDecks(st.cards).filter { d in
            let n = d.name.lowercased()
            return !first.isEmpty && (n.contains(first) || key.contains(n))
        }
        // a coming exam: the decks chosen for it (or named like it) and what's left of them, worked out by the web app
        left = [:]
        perDay = 0
        missed = 0
        let info = st.raw["cardsInfo"] as? [String: Any]
        if let x = (info?["exams"] as? [[String: Any]])?.first(where: { $0.str("id") == id }) {
            for d in x["decks"] as? [[String: Any]] ?? [] { left[d.str("deck")] = Int(d.num("left")) }
            perDay = Int(x.num("cardsPerDay"))
            missed = Int(x.num("missed"))
            decks = ShellPage.cardDecks(st.cards).filter { left[$0.name] != nil }
        }
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 5 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int {
        switch s {
        case 0: return 1
        case 1: return study.count + (missed > 0 ? 2 : 1)
        case 2: return docs.count
        case 3: return decks.count
        default: return 2
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? {
        switch s {
        case 0: return nil
        case 1:
            let done = study.filter { $0.str("status") == "done" }.count
            return study.isEmpty ? "Study plan" : "Study plan · \(done) of \(study.count) done"
        case 2: return docs.isEmpty ? nil : "Notebooks"
        case 3:
            if decks.isEmpty { return nil }
            return perDay > 0 ? "Flashcard decks · about \(perDay) card\(perDay == 1 ? "" : "s") a day" : "Flashcard decks"
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: ip)
        var conf = c.defaultContentConfiguration()
        c.accessoryType = .none
        conf.textProperties.color = .label
        switch ip.section {
        case 0:
            let n = ShellPage.examDays(exam.str("dueDate"))
            var when = ShellDates.parse(exam.str("dueDate")).map { ShellDates.fmt($0, "EEEE d MMMM yyyy") } ?? "No date"
            if !exam.str("dueTime").isEmpty { when += " · " + exam.str("dueTime") }
            conf.text = n < 0 ? "Was on \(when)" : n == 0 ? "Today · \(when)" : n == 1 ? "Tomorrow · \(when)" : "In \(n) days · \(when)"
            conf.secondaryText = "Tap to change the date"
            conf.image = UIImage(systemName: "calendar")
            conf.textProperties.font = .systemFont(ofSize: 17, weight: .semibold)
            conf.textProperties.color = n >= 0 && n <= 7 ? .systemRed : .label
        case 1 where ip.row < study.count:
            let task = study[ip.row]
            let done = task.str("status") == "done"
            conf.text = task.str("title")
            let day = ShellDates.parse(task.str("dueDate")).map { ShellDates.fmt($0, "EEE d MMM") } ?? ""
            let late = !done && task.str("dueDate") < ShellDates.key()
            conf.secondaryText = late ? "Missed · " + day : day
            if late { conf.secondaryTextProperties.color = .systemOrange }
            conf.image = UIImage(systemName: done ? "checkmark.circle.fill" : "circle")
            conf.imageProperties.tintColor = done ? theme.accent : .tertiaryLabel
            if done { conf.textProperties.color = .secondaryLabel }
        case 1 where missed > 0 && ip.row == study.count:
            conf.text = "Fit \(missed == 1 ? "it" : "them") into the days left"
            conf.secondaryText = missed == 1 ? "1 study task was left behind" : "\(missed) study tasks were left behind"
            conf.image = UIImage(systemName: "calendar.badge.clock")
            conf.textProperties.color = theme.accentText
        case 1:
            conf.text = study.isEmpty ? "Plan study…" : "Change the plan…"
            conf.secondaryText = study.isEmpty ? "Tick the notebooks and decks it covers" : nil
            conf.image = UIImage(systemName: "list.bullet.clipboard")
            conf.textProperties.color = theme.accentText
        case 2:
            let d = docs[ip.row]
            conf.text = d.title
            conf.secondaryText = "\(d.pages) page\(d.pages == 1 ? "" : "s")"
            conf.image = UIImage(systemName: d.kind == "pdf" ? "doc.richtext" : "book.closed")
            c.accessoryType = .disclosureIndicator
        case 3:
            let d = decks[ip.row]
            conf.text = d.name
            let toGo = left[d.name] ?? 0
            if toGo > 0 {
                let now = d.newToday > 0 ? " · \(d.newToday) new today" : ""
                conf.secondaryText = "\(toGo) of \(d.total) still to go before the exam" + now
            } else {
                conf.secondaryText = d.due > 0 ? "\(d.due) to study today · \(d.total) cards" : "\(d.total) cards · ready"
            }
            conf.image = UIImage(systemName: "rectangle.on.rectangle.angled")
            c.accessoryType = .disclosureIndicator
        default:
            let doneExam = exam.str("status") == "done"
            conf.text = ip.row == 0 ? (doneExam ? "Not done yet" : "Mark the exam done") : "Delete exam"
            conf.image = UIImage(systemName: ip.row == 0 ? "checkmark.seal" : "trash")
            conf.textProperties.color = ip.row == 0 ? theme.accentText : .systemRed
            conf.imageProperties.tintColor = ip.row == 0 ? theme.accentText : .systemRed
        }
        c.contentConfiguration = conf
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        switch ip.section {
        case 0:
            shellPickDate(on: self, title: "Exam date", current: exam.str("dueDate"), allowNone: false) { [id] d in
                if !d.isEmpty { OrbitShell.command("updateTask", ["id": id, "patch": ["dueDate": d]]) }
            }
        case 1 where ip.row < study.count:
            let task = study[ip.row]
            OrbitShell.command("toggleTask", ["id": task.str("id"), "done": task.str("status") != "done"])
        case 1 where missed > 0 && ip.row == study.count:
            OrbitShell.command("examCatchUp", [:])
        case 1:
            let e = exam
            dismiss(animated: true) { [plan] in plan(e) }
        case 2:
            let d = docs[ip.row]
            dismiss(animated: true) { OrbitShell.command("openDoc", ["id": d.id]) }
        case 3:
            // today's cards, else the new ones waiting, else all of them
            let d = decks[ip.row]
            let more = d.due == 0 && d.more > 0
            let all = d.due == 0 && d.more == 0
            dismiss(animated: true) { OrbitShell.root?.pages["/"]?.openCardStudy(deck: d.name, all: all, more: more) }
        default:
            if ip.row == 0 {
                OrbitShell.command("toggleTask", ["id": id, "done": exam.str("status") != "done"])
                dismiss(animated: true)
            } else {
                let a = UIAlertController(title: "Delete “\(exam.str("title"))”?", message: study.isEmpty ? nil : "Its study tasks stay in Tasks.", preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                a.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self, id] _ in
                    OrbitShell.command("deleteTask", ["id": id])
                    self?.dismiss(animated: true)
                })
                present(a, animated: true)
            }
        }
    }
}

/// exams that are over (or marked done), newest first
final class ShellPastExams: UITableViewController {
    private let exams: [[String: Any]]
    private let open: ([String: Any]) -> Void
    init(exams: [[String: Any]], open: @escaping ([String: Any]) -> Void) {
        self.exams = exams
        self.open = open
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Past exams"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        preferredContentSize = CGSize(width: 460, height: 560)
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { exams.count }
    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: ip)
        let e = exams[ip.row]
        var conf = c.defaultContentConfiguration()
        conf.text = e.str("title")
        conf.secondaryText = ShellDates.parse(e.str("dueDate")).map { ShellDates.fmt($0, "EEE d MMM yyyy") }
        conf.image = UIImage(systemName: e.str("status") == "done" ? "checkmark.seal.fill" : "graduationcap")
        c.contentConfiguration = conf
        c.accessoryType = .disclosureIndicator
        return c
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        let e = exams[ip.row]
        dismiss(animated: true) { [open] in open(e) }
    }
}
