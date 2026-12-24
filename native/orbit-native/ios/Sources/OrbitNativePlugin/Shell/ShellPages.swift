import UIKit

/*
 * Building blocks for the native pages (Today, Planner, Tasks, Projects, Focus, Study With Me, Insights,
 * Recycle Bin, Workspace): a scrolling column rebuilt from the state, plus cards, rows, chips and small charts
 * drawn in the app's theme.
 */

/// values from the web app's JSON
extension Dictionary where Key == String, Value == Any {
    func str(_ k: String) -> String { self[k] as? String ?? "" }
    func num(_ k: String) -> Double { (self[k] as? NSNumber)?.doubleValue ?? 0 }
    func bool(_ k: String) -> Bool { self[k] as? Bool ?? false }
    func strs(_ k: String) -> [String] { self[k] as? [String] ?? [] }
}

enum ShellDates {
    static let keyFmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()
    static func key(_ d: Date = Date()) -> String { keyFmt.string(from: d) }
    static func parse(_ k: String) -> Date? { k.isEmpty ? nil : keyFmt.date(from: k) }
    static func date(_ k: String) -> Date? { keyFmt.date(from: k) }
    static func fmt(_ d: Date, _ f: String) -> String { let o = DateFormatter(); o.dateFormat = f; return o.string(from: d) }
    static func minutes(_ ms: Double) -> String {
        let m = Int(ms / 60000)
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }
    static var startOfToday: Date { Calendar.current.startOfDay(for: Date()) }
    static func startOfWeek(_ d: Date) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        return c.dateInterval(of: .weekOfYear, for: d)?.start ?? Calendar.current.startOfDay(for: d)
    }
}

/// planner events (Orbit's own and the iPad's calendars), asked for by week and kept here
enum ShellEvents {
    private static var ranges: [String: [[String: Any]]] = [:]
    private static var asked = Set<String>()
    static func key(_ from: Double, _ to: Double) -> String { "\(Int(from))-\(Int(to))" }
    static func get(from: Date, to: Date) -> [[String: Any]]? {
        let k = key(from.timeIntervalSince1970 * 1000, to.timeIntervalSince1970 * 1000)
        if let r = ranges[k] { return r }
        if !asked.contains(k) {
            asked.insert(k)
            OrbitShell.command("events", ["from": from.timeIntervalSince1970 * 1000, "to": to.timeIntervalSince1970 * 1000])
        }
        return nil
    }
    static func store(_ d: [String: Any]) {
        ranges[key(d.num("from"), d.num("to"))] = d["events"] as? [[String: Any]] ?? []
    }
    static func clear() { ranges = [:]; asked = [] }
}

/// a native page: a column of cards rebuilt whenever the state changes
class ShellPage: UIView {
    weak var root: ShellRootView?
    private var drawnWidth: CGFloat = 0
    var st = ShellState()
    var t: ShellTheme { st.theme }
    let scroll = UIScrollView()
    let stack = UIStackView()
    /// the page decides how wide its column may grow
    var maxWidth: CGFloat { 1100 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .onDrag
        addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 18
        scroll.addSubview(stack)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var lastSig: Data?
    /// draw again even if the state is the same (a page's own filter changed)
    func refresh() { lastSig = nil; apply(OrbitShell.state) }
    func invalidate() { lastSig = nil }

    func apply(_ s: ShellState) {
        // nothing changed: keep the page as it is (and whatever you're typing)
        let sig = try? JSONSerialization.data(withJSONObject: s.raw, options: [.sortedKeys])
        if let sig = sig, sig == lastSig { st = s; return }
        lastSig = sig
        st = s
        // typing in a field: the redrawn page gets your text and the keyboard back
        let typing = ShellPage.firstEntry(in: stack)
        let key = typing.map { $0.accessibilityIdentifier ?? $0.placeholder ?? "" }
        let text = typing?.text
        // the new field takes the keyboard before the old one goes (removing it first closed the keyboard and
        // opened it again — over and over while a new task's updates came in)
        let old = stack.arrangedSubviews
        let fresh = build()
        for v in fresh { stack.addArrangedSubview(v) }
        if let key = key, let f = fresh.lazy.compactMap({ ShellPage.entry(in: $0, key: key) }).first {
            f.text = text
            UIView.performWithoutAnimation { f.becomeFirstResponder() }
        }
        old.forEach { $0.removeFromSuperview() }
        setNeedsLayout()
    }

    static func firstEntry(in v: UIView) -> UITextField? {
        if let f = v as? UITextField, f.isFirstResponder { return f }
        for s in v.subviews { if let f = firstEntry(in: s) { return f } }
        return nil
    }

    static func entry(in v: UIView, key: String) -> UITextField? {
        if let f = v as? UITextField, (f.accessibilityIdentifier ?? f.placeholder ?? "") == key { return f }
        for s in v.subviews { if let f = entry(in: s, key: key) { return f } }
        return nil
    }

    /// override: the page's cards, top to bottom
    func build() -> [UIView] { [] }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
        // turned, or the window resized: laid out again for the new width (buttons beside or under the title)
        // (measured from the width it was last drawn for: a window dragged slowly changes a few points at a time)
        if drawnWidth == 0 { drawnWidth = bounds.width }
        if abs(drawnWidth - bounds.width) > 40, !isHidden {
            drawnWidth = bounds.width
            DispatchQueue.main.async { [weak self] in self?.refresh() }
        }
        let w = min(maxWidth, bounds.width - 56)
        let h = stack.systemLayoutSizeFitting(CGSize(width: w, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        let top = safeAreaInsets.top + 12
        stack.frame = CGRect(x: max(28, (bounds.width - w) / 2), y: top, width: w, height: h)
        scroll.contentSize = CGSize(width: bounds.width, height: top + h + 60)
    }

    // MARK: builders

    func label(_ text: String, _ font: UIFont, _ color: UIColor, lines: Int = 1) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = font
        l.textColor = color
        l.numberOfLines = lines
        return l
    }

    func row(_ views: [UIView], spacing: CGFloat = 10, equal: Bool = false, align: UIStackView.Alignment = .center) -> UIStackView {
        let s = UIStackView(arrangedSubviews: views)
        s.axis = .horizontal
        s.spacing = spacing
        s.alignment = equal ? .fill : align
        if equal { s.distribution = .fillEqually }
        return s
    }

    func column(_ views: [UIView], spacing: CGFloat = 8) -> UIStackView {
        let s = UIStackView(arrangedSubviews: views)
        s.axis = .vertical
        s.spacing = spacing
        return s
    }

    func spacer() -> UIView {
        let v = UIView()
        v.setContentHuggingPriority(.init(1), for: .horizontal)
        v.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return v
    }

    /// page title (serif in Paper), a line under it, and buttons on the right
    /// the title with its buttons beside it, or under it when there isn't the width (portrait, Split View): a
    /// button's words stay on one line, never squashed into a tall strip
    private func headerRow(_ col: UIView, _ title: String, _ font: UIFont, _ buttons: [UIView], less: CGFloat) -> UIStackView {
        var need: CGFloat = 0
        for b in buttons {
            if let u = b as? UIButton, var c = u.configuration {
                c.titleLineBreakMode = .byTruncatingTail
                u.configuration = c
                u.setContentCompressionResistancePriority(.required, for: .horizontal)
            }
            need += b.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width + 8
        }
        let words = (title as NSString).size(withAttributes: [.font: font]).width
        let room = min(maxWidth, (bounds.width > 0 ? bounds.width : root?.content.bounds.width ?? 0) - 56) - less
        if room > 0, buttons.count > 1, words + need + 16 > room {
            for b in buttons { b.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal) }
            return column([row([col, spacer()], spacing: 8, align: .bottom), row(buttons + [spacer()], spacing: 8, align: .center)], spacing: 12)
        }
        return row([col, spacer()] + buttons, spacing: 8, align: .bottom)
    }

    func header(_ title: String, _ subtitle: String? = nil, buttons: [UIView] = []) -> UIView {
        if t.paper {
            // Paper: a small-caps line, the title in italic serif, and a ruled line under them
            let eyebrow = UILabel()
            eyebrow.attributedText = t.caps(subtitle ?? title)
            eyebrow.numberOfLines = 1
            let tl = label(title, t.paperTitle(46), t.pInk)
            let col = column([eyebrow, tl], spacing: 2)
            let r = headerRow(col, title, t.paperTitle(46), buttons, less: 0)
            let rule = UIView()
            rule.backgroundColor = t.pInk
            rule.heightAnchor.constraint(equalToConstant: 1).isActive = true
            return column([r, rule], spacing: 14)
        }
        let tl = label(title, t.title(32), t.text)
        var left: [UIView] = []
        if let s = subtitle { left.append(label(s.uppercased(), t.font(12, .semibold), t.text3)) }
        left.append(tl)
        let col = column(left, spacing: 2)
        // leave room for the floating focus pill
        let r = headerRow(col, title, t.title(32), buttons, less: st.focusStatus == "idle" ? 0 : 150)
        r.isLayoutMarginsRelativeArrangement = true
        r.layoutMargins = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: st.focusStatus == "idle" ? 0 : 150)
        return r
    }

    /// a panel with a title (and an optional action on the right)
    func card(_ title: String?, action: (String, () -> Void)? = nil, _ body: [UIView], padding: CGFloat = 16) -> UIView {
        let v = UIView()
        v.backgroundColor = t.panel
        v.layer.cornerRadius = t.radius + 4
        v.layer.cornerCurve = .continuous
        if t.serif { v.layer.borderWidth = 0.5; v.layer.borderColor = t.separator.cgColor }
        var items: [UIView] = []
        if t.paper {
            // Paper: no boxes, a planner section: SMALL CAPS TITLE, a ruled line, then the content
            v.backgroundColor = .clear
            v.layer.borderWidth = 0
            v.layer.cornerRadius = 0
            if title != nil || action != nil {
                let cap = UILabel()
                cap.attributedText = NSAttributedString(string: (title ?? "").uppercased(), attributes: [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .kern: 1.6, .foregroundColor: t.pInk])
                var h: [UIView] = [cap, spacer()]
                if let a = action {
                    let b = UIButton(type: .system)
                    b.setAttributedTitle(NSAttributedString(string: a.0 + " →", attributes: [.font: t.font(12, .semibold), .foregroundColor: t.dark ? t.pInk.withAlphaComponent(0.85) : t.pDark]), for: .normal)
                    b.addAction(UIAction { _ in a.1() }, for: .touchUpInside)
                    h.append(b)
                }
                let rule = UIView()
                rule.backgroundColor = t.pInk
                rule.heightAnchor.constraint(equalToConstant: 1).isActive = true
                items.append(column([row(h), rule], spacing: 6))
            }
            items += body
            let c = column(items, spacing: 10)
            c.translatesAutoresizingMaskIntoConstraints = false
            v.addSubview(c)
            NSLayoutConstraint.activate([
                c.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 2),
                c.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -2),
                c.topAnchor.constraint(equalTo: v.topAnchor, constant: 4),
                c.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -8),
            ])
            return v
        }
        if title != nil || action != nil {
            var h: [UIView] = [label(title ?? "", t.title(17), t.text), spacer()]
            if let a = action {
                let b = UIButton(type: .system)
                b.setTitle(a.0, for: .normal)
                b.titleLabel?.font = t.font(14, .semibold)
                b.tintColor = t.accentText
                b.addAction(UIAction { _ in a.1() }, for: .touchUpInside)
                h.append(b)
            }
            items.append(row(h))
        }
        items += body
        let c = column(items, spacing: 10)
        c.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(c)
        NSLayoutConstraint.activate([
            c.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: padding),
            c.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -padding),
            c.topAnchor.constraint(equalTo: v.topAnchor, constant: padding),
            c.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -padding),
        ])
        return v
    }

    /// a number with its label (and a small note)
    /// a number box; with an action, tapping it opens what it counts (every box leads somewhere)
    func stat(_ title: String, _ value: String, _ note: String = "", noteColor: UIColor? = nil, action: (() -> Void)? = nil) -> UIView {
        let n = label(note, t.font(12, .medium), noteColor ?? t.text3)
        var top: [UIView] = [label(title, t.font(13), t.text2), spacer()]
        if action != nil {
            let c = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
            c.tintColor = t.text3
            top.append(c)
        }
        let box = card(nil, [row(top), row([label(value, t.font(26, .bold), t.text), n, spacer()], align: .lastBaseline)], padding: 14)
        guard let a = action else { return box }
        let tap = ShellTap(box, action: a)
        tap.accessibilityLabel = "\(title): \(value)"
        return tap
    }

    func chip(_ text: String, on: Bool, dot: UIColor? = nil, action: @escaping () -> Void) -> UIButton {
        var c = UIButton.Configuration.filled()
        c.title = text
        c.cornerStyle = .capsule
        c.baseBackgroundColor = on ? t.accent : t.hover
        c.baseForegroundColor = on ? t.onAccent : t.text
        if let d = dot {
            c.image = UIImage(systemName: "circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 8))?.withTintColor(d, renderingMode: .alwaysOriginal)
            c.imagePadding = 6
        }
        let tt = t
        c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = tt.font(13, .medium); return a }
        c.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12)
        let b = UIButton(configuration: c)
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return b
    }

    func chips(_ items: [UIButton]) -> UIView {
        let s = UIScrollView()
        s.showsHorizontalScrollIndicator = false
        let r = row(items, spacing: 8)
        r.translatesAutoresizingMaskIntoConstraints = false
        s.addSubview(r)
        NSLayoutConstraint.activate([
            s.heightAnchor.constraint(equalToConstant: 36),
            r.leadingAnchor.constraint(equalTo: s.contentLayoutGuide.leadingAnchor),
            r.trailingAnchor.constraint(equalTo: s.contentLayoutGuide.trailingAnchor),
            r.topAnchor.constraint(equalTo: s.contentLayoutGuide.topAnchor),
            r.bottomAnchor.constraint(equalTo: s.contentLayoutGuide.bottomAnchor),
            r.heightAnchor.constraint(equalTo: s.frameLayoutGuide.heightAnchor),
        ])
        return s
    }

    func button(_ title: String, symbol: String? = nil, primary: Bool = false, action: @escaping () -> Void) -> UIButton {
        shellButton(title, symbol: symbol, theme: t, primary: primary, action: action)
    }

    /// a text field that runs `submit` with its text when Return is pressed
    func entry(_ placeholder: String, id: String? = nil, submit: @escaping (String) -> Void) -> UITextField {
        let f = ShellEntry(submit)
        f.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: t.text3, .font: t.font(15)])
        f.font = t.font(15)
        f.textColor = t.text
        f.backgroundColor = t.hover
        f.layer.cornerRadius = 10
        f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        f.leftViewMode = .always
        f.returnKeyType = .send
        f.enablesReturnKeyAutomatically = true
        f.accessibilityIdentifier = id ?? "entry-" + placeholder
        f.heightAnchor.constraint(equalToConstant: 42).isActive = true
        return f
    }

    /// a task with its tick box
    func taskRow(_ task: [String: Any], showDate: Bool = true) -> UIView {
        let id = task.str("id")
        let done = task.str("status") == "done"
        let box = UIButton(type: .system)
        box.setImage(UIImage(systemName: done ? "checkmark.circle.fill" : "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21)), for: .normal)
        box.tintColor = done ? t.accent : t.text3
        box.accessibilityLabel = done ? "Mark not done" : "Mark done"
        box.addAction(UIAction { _ in OrbitShell.command("toggleTask", ["id": id, "done": !done]) }, for: .touchUpInside)
        box.widthAnchor.constraint(equalToConstant: 30).isActive = true
        let title = label(task.str("title"), t.font(15, .medium), done ? t.text3 : t.text, lines: 2)
        var meta: [String] = []
        let due = task.str("dueDate")
        if showDate, !due.isEmpty {
            let today = ShellDates.key()
            meta.append(due == today ? "Today" : due < today && !done ? "Overdue · \(due)" : due)
        }
        if !task.str("dueTime").isEmpty { meta.append(task.str("dueTime")) }
        if task.num("subtasks") > 0 { meta.append("☑︎ \(Int(task.num("subtasksDone")))/\(Int(task.num("subtasks")))") }
        let tags = task["tags"] as? [String] ?? []
        if task.num("review") >= 0, task["review"] != nil { meta.append("📖 review \(Int(task.num("review")) + 1) of 5") }
        if tags.contains("exam"), !due.isEmpty { let n = ShellPage.examDays(due); meta.append(n > 1 ? "🎓 exam in \(n) days" : n == 1 ? "🎓 exam tomorrow" : n == 0 ? "🎓 exam today" : "🎓 exam") }
        if !task.str("repeat").isEmpty { meta.append("↻ " + (["daily:1": "daily", "weekly:1": "weekly", "weekly:2": "every 2 weeks", "monthly:1": "monthly"][task.str("repeat")] ?? "repeats")) }
        var right: [UIView] = []
        // a study task: "for Pharmacology" (its exam)
        if !task.str("forExam").isEmpty, let ex = st.tasks.first(where: { $0.str("id") == task.str("forExam") }) {
            let pill = PillLabel()
            pill.text = "for " + ex.str("title")
            pill.font = t.font(11, .semibold)
            pill.textColor = t.dark ? UIColor(red: 1, green: 0.62, blue: 0.55, alpha: 1) : UIColor(red: 0.64, green: 0.27, blue: 0.18, alpha: 1)
            pill.backgroundColor = UIColor.systemRed.withAlphaComponent(t.dark ? 0.2 : 0.1)
            pill.layer.cornerRadius = 9
            pill.clipsToBounds = true
            pill.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            pill.accessibilityIdentifier = "shell-task-for-exam"
            right.append(pill)
        }
        if let p = st.projects.first(where: { $0.str("id") == task.str("projectId") }) {
            let pl = label("● \(p.str("name"))", t.font(12, .medium), shellColor(p.str("color"), t.text2))
            pl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            right.append(pl)
        }
        let pr = task.str("priority")
        if pr == "high" || pr == "medium" {
            let f = UIImageView(image: UIImage(systemName: "flag.fill"))
            f.tintColor = pr == "high" ? .systemRed : .systemOrange
            right.append(f)
        }
        // linked to a notebook (page reviews, exam study): open it right from the row
        if !task.str("doc").isEmpty {
            let open = UIButton(type: .system)
            open.setImage(UIImage(systemName: "book.pages", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)), for: .normal)
            open.tintColor = t.accentText
            open.accessibilityLabel = "Open the notebook"
            open.addAction(UIAction { _ in OrbitShell.command("openDoc", ["id": task.str("doc"), "pageId": task.str("page")]) }, for: .touchUpInside)
            open.widthAnchor.constraint(equalToConstant: 34).isActive = true
            right.append(open)
        }
        let texts = column([title] + (meta.isEmpty ? [] : [label(meta.joined(separator: " · "), t.font(12), due < ShellDates.key() && !done && !due.isEmpty ? .systemRed : t.text2)]), spacing: 2)
        let r = row([box, texts, spacer()] + right, spacing: 10)
        r.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        let holder = ShellMenuView(menu: taskMenu(task))
        holder.addSubview(r)
        r.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([r.leadingAnchor.constraint(equalTo: holder.leadingAnchor), r.trailingAnchor.constraint(equalTo: holder.trailingAnchor), r.topAnchor.constraint(equalTo: holder.topAnchor), r.bottomAnchor.constraint(equalTo: holder.bottomAnchor)])
        // tap the task (not the circle) to change it: date, priority, project, rename, focus, delete
        let edit = UIButton(type: .custom)
        edit.menu = taskMenu(task)
        edit.showsMenuAsPrimaryAction = true
        edit.accessibilityLabel = "Edit \(task.str("title"))"
        edit.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(edit)
        NSLayoutConstraint.activate([edit.leadingAnchor.constraint(equalTo: texts.leadingAnchor), edit.trailingAnchor.constraint(equalTo: holder.trailingAnchor), edit.topAnchor.constraint(equalTo: holder.topAnchor), edit.bottomAnchor.constraint(equalTo: holder.bottomAnchor)])
        holder.accessibilityIdentifier = "shell-task"
        return holder
    }

    /// any due date, from a calendar
    func pickDue(_ task: [String: Any]) {
        let vc = UIViewController()
        let p = UIDatePicker()
        p.datePickerMode = .date
        p.preferredDatePickerStyle = .inline
        if let d = ShellDates.parse(task.str("dueDate")) { p.date = d }
        p.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(p)
        vc.view.backgroundColor = .systemBackground
        NSLayoutConstraint.activate([p.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor, constant: 12), p.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor, constant: -12), p.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor, constant: 8)])
        vc.title = task.str("title")
        vc.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak vc] _ in vc?.dismiss(animated: true) })
        let done = UIBarButtonItem(title: "Set date", primaryAction: UIAction { [weak vc, weak p] _ in
            if let d = p?.date { OrbitShell.command("updateTask", ["id": task.str("id"), "patch": ["dueDate": ShellDates.key(d)]]) }
            vc?.dismiss(animated: true)
        })
        done.style = .done
        vc.navigationItem.rightBarButtonItem = done
        vc.preferredContentSize = CGSize(width: 400, height: 440)
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }

    func taskMenu(_ task: [String: Any]) -> UIMenu {
        let id = task.str("id")
        let cal = Calendar.current
        let dates: [(String, String)] = [
            ("Today", ShellDates.key()),
            ("Tomorrow", ShellDates.key(cal.date(byAdding: .day, value: 1, to: Date())!)),
            ("Next week", ShellDates.key(cal.date(byAdding: .day, value: 7, to: Date())!)),
            ("No date", ""),
        ]
        let due = UIMenu(title: "Due", image: UIImage(systemName: "calendar"), children: dates.map { d in
            UIAction(title: d.0, state: task.str("dueDate") == d.1 ? .on : .off) { _ in OrbitShell.command("updateTask", ["id": id, "patch": ["dueDate": d.1.isEmpty ? NSNull() as Any : d.1 as Any]]) }
        } + [
            UIAction(title: "In 2 days", state: .off) { _ in OrbitShell.command("updateTask", ["id": id, "patch": ["dueDate": ShellDates.key(cal.date(byAdding: .day, value: 2, to: Date())!)]]) },
            UIAction(title: "This weekend", state: .off) { _ in
                let wd = cal.component(.weekday, from: Date())
                let sat = cal.date(byAdding: .day, value: (7 - wd + 7) % 7, to: Date())!
                OrbitShell.command("updateTask", ["id": id, "patch": ["dueDate": ShellDates.key(sat)]])
            },
            UIAction(title: "Next month", state: .off) { _ in OrbitShell.command("updateTask", ["id": id, "patch": ["dueDate": ShellDates.key(cal.date(byAdding: .month, value: 1, to: Date())!)]]) },
            UIAction(title: "Pick a date…", image: UIImage(systemName: "calendar.badge.plus")) { [weak self] _ in self?.pickDue(task) },
        ])
        let pri = UIMenu(title: "Priority", image: UIImage(systemName: "flag"), children: [("high", "High"), ("medium", "Medium"), ("low", "Low"), ("none", "None")].map { p in
            UIAction(title: p.1, state: task.str("priority") == p.0 ? .on : .off) { _ in OrbitShell.command("updateTask", ["id": id, "patch": ["priority": p.0]]) }
        })
        let proj = UIMenu(title: "Project", image: UIImage(systemName: "folder"), children:
            [UIAction(title: "No project", state: task.str("projectId").isEmpty ? .on : .off) { _ in OrbitShell.command("updateTask", ["id": id, "patch": ["projectId": NSNull()]]) }] +
            st.projects.filter { $0.str("status") != "archived" }.map { p in
                UIAction(title: p.str("name"), state: task.str("projectId") == p.str("id") ? .on : .off) { _ in OrbitShell.command("updateTask", ["id": id, "patch": ["projectId": p.str("id")]]) }
            })
        // repeats: done → the next one appears (every day / week / month, or every 2 weeks …)
        let rep = task.str("repeat")
        let repeats: [(String, String)] = [("", "Never"), ("daily:1", "Every day"), ("weekly:1", "Every week"), ("weekly:2", "Every 2 weeks"), ("monthly:1", "Every month")]
        let repeatMenu = UIMenu(title: "Repeat", image: UIImage(systemName: "repeat"), children: repeats.map { r in
            UIAction(title: r.1, state: rep == r.0 ? .on : .off) { _ in
                let parts = r.0.split(separator: ":")
                let patch: [String: Any] = r.0.isEmpty ? ["recurrence": NSNull()] : ["recurrence": ["freq": String(parts[0]), "interval": Int(parts[1]) ?? 1], "dueDate": task.str("dueDate").isEmpty ? ShellDates.key() : task.str("dueDate")]
                OrbitShell.command("updateTask", ["id": id, "patch": patch])
            }
        })
        let time = UIMenu(title: "Time", image: UIImage(systemName: "clock"), children: ["08:00", "09:00", "12:00", "15:00", "18:00", "20:00"].map { tm in
            UIAction(title: tm, state: task.str("dueTime") == tm ? .on : .off) { _ in OrbitShell.command("updateTask", ["id": id, "patch": ["dueTime": tm, "dueDate": task.str("dueDate").isEmpty ? ShellDates.key() : task.str("dueDate")]]) }
        } + [UIAction(title: "No time", state: task.str("dueTime").isEmpty ? .on : .off) { _ in OrbitShell.command("updateTask", ["id": id, "patch": ["dueTime": NSNull()]]) }])
        let n = Int(task.num("subtasks"))
        let checklist = UIAction(title: n > 0 ? "Checklist (\(Int(task.num("subtasksDone")))/\(n))…" : "Checklist…", image: UIImage(systemName: "checklist")) { [weak self] _ in
            let c = ShellSubtasks(task: task)
            let nav = UINavigationController(rootViewController: c)
            nav.modalPresentationStyle = .formSheet
            self?.root?.present(nav)
        }
        // a task linked to a notebook page (page reviews): open it there
        let openPage: [UIMenuElement] = task.str("doc").isEmpty ? [] : [UIAction(title: "Open the page", image: UIImage(systemName: "book")) { _ in
            OrbitShell.command("openDoc", ["id": task.str("doc"), "pageId": task.str("page")])
        }]
        return UIMenu(children: openPage + [
            UIAction(title: "Focus on this", image: UIImage(systemName: "timer")) { [weak self] _ in
                OrbitShell.command("focusStart", ["taskId": id])
                self?.root?.go("/focus")
            },
            UIAction(title: "Rename…", image: UIImage(systemName: "pencil")) { [weak self] _ in
                self?.ask("Rename task", text: task.str("title")) { v in OrbitShell.command("updateTask", ["id": id, "patch": ["title": v]]) }
            },
            checklist,
            due, time, repeatMenu, pri, proj,
            UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in OrbitShell.command("deleteTask", ["id": id]) },
        ])
    }

    /// a one-line question (rename, new …)
    func ask(_ title: String, text: String = "", placeholder: String = "", button: String = "Save", done: @escaping (String) -> Void) {
        let a = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        a.addTextField { f in f.text = text; f.placeholder = placeholder; f.autocapitalizationType = .sentences; f.clearButtonMode = .whileEditing }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: button, style: .default) { [weak a] _ in
            let v = (a?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty { done(v) }
        })
        root?.present(a)
    }

    /// focus minutes per day key
    func focusByDay() -> [String: Double] {
        var m: [String: Double] = [:]
        for x in st.sessions where x.str("mode") == "focus" { m[x.str("date"), default: 0] += x.num("elapsedMs") }
        return m
    }

    func streak() -> Int {
        let by = focusByDay()
        var n = 0
        var d = Date()
        if (by[ShellDates.key(d)] ?? 0) == 0 { d = Calendar.current.date(byAdding: .day, value: -1, to: d)! }
        while (by[ShellDates.key(d)] ?? 0) > 0 {
            n += 1
            d = Calendar.current.date(byAdding: .day, value: -1, to: d)!
        }
        return n
    }

    func empty(_ text: String) -> UILabel {
        let l = label(text, t.font(14), t.text3, lines: 0)
        return l
    }

    /// a page with nothing in it yet: a picture, a title, a line of help and (maybe) the one thing to do next
    func emptyState(_ symbol: String, _ title: String, _ body: String, action: (String, String, () -> Void)? = nil) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 40, weight: .light)))
        icon.tintColor = t.text3
        icon.contentMode = .center
        let head = label(title, t.font(18, .semibold), t.text, lines: 0)
        head.textAlignment = .center
        let sub = label(body, t.font(14), t.text2, lines: 0)
        sub.textAlignment = .center
        var parts: [UIView] = [sized(icon, h: 56), head, sub]
        if let a = action { parts.append(button(a.0, symbol: a.1, primary: true, action: a.2)) }
        let c = column(parts, spacing: 10)
        c.alignment = .center
        c.setCustomSpacing(16, after: sub)
        let box = UIView()
        c.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(c)
        NSLayoutConstraint.activate([
            c.topAnchor.constraint(equalTo: box.topAnchor, constant: 80),
            c.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -40),
            c.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            c.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            c.leadingAnchor.constraint(greaterThanOrEqualTo: box.leadingAnchor, constant: 20),
        ])
        box.accessibilityIdentifier = "empty-state"
        return box
    }
}

/// a text field that runs a closure on Return
final class ShellEntry: UITextField, UITextFieldDelegate {
    let submit: (String) -> Void
    init(_ submit: @escaping (String) -> Void) {
        self.submit = submit
        super.init(frame: .zero)
        delegate = self
    }
    required init?(coder: NSCoder) { fatalError() }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        // Return (or the keyboard's done) adds it and keeps the field open for the next one
        let v = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { resignFirstResponder(); return false }
        submit(v)
        text = ""
        OrbitShell.root?.toast("Added “\(v)”")
        return false
    }
}

/// hold for a menu
final class ShellMenuView: UIView, UIContextMenuInteractionDelegate {
    let menu: UIMenu
    init(menu: UIMenu) {
        self.menu = menu
        super.init(frame: .zero)
        addInteraction(UIContextMenuInteraction(delegate: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [menu] _ in menu }
    }
}

/// a tappable card
final class ShellTap: UIControl {
    init(_ content: UIView, action: @escaping () -> Void) {
        super.init(frame: .zero)
        content.isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([content.leadingAnchor.constraint(equalTo: leadingAnchor), content.trailingAnchor.constraint(equalTo: trailingAnchor), content.topAnchor.constraint(equalTo: topAnchor), content.bottomAnchor.constraint(equalTo: bottomAnchor)])
        addAction(UIAction { _ in action() }, for: .touchUpInside)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// a day from 06:00 to 22:00 with blocks: solid = done, dashed = planned; a line for now
final class ShellTimeline: UIView {
    struct Block { var start: Date; var end: Date; var color: UIColor; var dashed: Bool; var title: String = "" }
    var blocks: [Block] = []
    private var tapAdded = false
    var day = Date()
    var theme = ShellTheme()
    var showHours = true
    var showNow = true

    override func draw(_ rect: CGRect) {
        let c = UIGraphicsGetCurrentContext()!
        let barH: CGFloat = showHours ? bounds.height - 18 : bounds.height
        let track = UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: bounds.width, height: barH), cornerRadius: 8)
        theme.hover.setFill()
        track.fill()
        let d0 = Calendar.current.startOfDay(for: day).addingTimeInterval(6 * 3600)
        let span: Double = 16 * 3600
        func x(_ d: Date) -> CGFloat { CGFloat(max(0, min(1, d.timeIntervalSince(d0) / span))) * bounds.width }
        for b in blocks {
            let r = CGRect(x: x(b.start), y: 3, width: max(4, x(b.end) - x(b.start)), height: barH - 6)
            let p = UIBezierPath(roundedRect: r, cornerRadius: 6)
            if b.dashed {
                b.color.setStroke()
                p.lineWidth = 1.5
                p.setLineDash([4, 3], count: 2, phase: 0)
                p.stroke()
            } else {
                b.color.setFill()
                p.fill()
            }
            // what it is, written in the block when there's room
            if !b.title.isEmpty, r.width > 34 {
                let fg: UIColor = b.dashed ? theme.text : .white
                let ps = NSMutableParagraphStyle()
                ps.lineBreakMode = .byTruncatingTail
                (b.title as NSString).draw(in: r.insetBy(dx: 6, dy: max(2, (r.height - 14) / 2)), withAttributes: [.font: theme.font(11, .semibold), .foregroundColor: fg, .paragraphStyle: ps])
            }
        }
        if !tapAdded {
            tapAdded = true
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
            isAccessibilityElement = true
        }
        accessibilityLabel = blocks.filter { !$0.title.isEmpty }.map { b in
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            return "\(f.string(from: b.start)) \(b.title)"
        }.joined(separator: ", ")
        if showNow, Calendar.current.isDateInToday(day) {
            c.setFillColor(theme.text.cgColor)
            c.fill(CGRect(x: x(Date()) - 1, y: -2, width: 2, height: barH + 4))
        }
        if showHours {
            let a: [NSAttributedString.Key: Any] = [.font: theme.font(10), .foregroundColor: theme.text3]
            for h in stride(from: 6, through: 22, by: 2) {
                let s = String(format: "%02d", h) as NSString
                let px = CGFloat(h - 6) / 16 * bounds.width
                s.draw(at: CGPoint(x: min(bounds.width - 14, max(0, px - 7)), y: barH + 4), withAttributes: a)
            }
        }
    }
}

extension ShellTimeline {
    /// tap a block: what it is and when (blocks are small on a whole day)
    @objc func tapped(_ g: UITapGestureRecognizer) {
        let d0 = Calendar.current.startOfDay(for: day).addingTimeInterval(6 * 3600)
        let px = g.location(in: self).x
        let at = d0.addingTimeInterval(Double(px / max(1, bounds.width)) * 16 * 3600)
        let pad: TimeInterval = 12 * 60
        guard let b = blocks.filter({ $0.start.addingTimeInterval(-pad) <= at && at <= $0.end.addingTimeInterval(pad) }).sorted(by: { abs($0.start.timeIntervalSince(at)) < abs($1.start.timeIntervalSince(at)) }).first else { return }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        OrbitShell.root?.toast("\(f.string(from: b.start))–\(f.string(from: b.end))  \(b.title.isEmpty ? (b.dashed ? "Planned" : "Focus") : b.title)")
    }
}

/// simple bars (minutes per day)
final class ShellBars: UIView {
    var values: [Double] = []
    var labels: [String] = []
    var color = UIColor.systemBlue
    var highlight = -1
    var theme = ShellTheme()
    override func draw(_ rect: CGRect) {
        guard !values.isEmpty else { return }
        let top = max(1, values.max() ?? 1)
        let lh: CGFloat = labels.isEmpty ? 0 : 16
        let w = bounds.width / CGFloat(values.count)
        for (i, v) in values.enumerated() {
            let h = CGFloat(v / top) * (bounds.height - lh - 4)
            let r = CGRect(x: CGFloat(i) * w + w * 0.2, y: bounds.height - lh - h, width: w * 0.6, height: max(2, h))
            (i == highlight ? color : color.withAlphaComponent(0.4)).setFill()
            UIBezierPath(roundedRect: r, cornerRadius: min(5, w * 0.3)).fill()
            if i < labels.count {
                let s = labels[i] as NSString
                let a: [NSAttributedString.Key: Any] = [.font: theme.font(10), .foregroundColor: theme.text3]
                let sz = s.size(withAttributes: a)
                s.draw(at: CGPoint(x: CGFloat(i) * w + (w - sz.width) / 2, y: bounds.height - lh + 2), withAttributes: a)
            }
        }
    }
}

/// a progress ring with text in the middle
final class ShellRing: UIView {
    var progress: CGFloat = 0
    var color = UIColor.systemBlue
    var track = UIColor.systemGray5
    var line: CGFloat = 12
    override func draw(_ rect: CGRect) {
        let r = min(bounds.width, bounds.height) / 2 - line / 2
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let base = UIBezierPath(arcCenter: c, radius: r, startAngle: 0, endAngle: .pi * 2, clockwise: true)
        base.lineWidth = line
        track.setStroke()
        base.stroke()
        let p = UIBezierPath(arcCenter: c, radius: r, startAngle: -.pi / 2, endAngle: -.pi / 2 + .pi * 2 * max(0.001, min(1, progress)), clockwise: true)
        p.lineWidth = line
        p.lineCapStyle = .round
        color.setStroke()
        p.stroke()
    }
}

/// a fixed-size wrapper (for custom drawn views inside stacks)
func sized(_ v: UIView, w: CGFloat? = nil, h: CGFloat? = nil) -> UIView {
    v.translatesAutoresizingMaskIntoConstraints = false
    if let w = w { v.widthAnchor.constraint(equalToConstant: w).isActive = true }
    if let h = h { v.heightAnchor.constraint(equalToConstant: h).isActive = true }
    v.backgroundColor = v.backgroundColor ?? .clear
    v.contentMode = .redraw
    return v
}

/// pictures from the web (YouTube thumbnails), kept in memory
enum ShellImages {
    private static let cache = NSCache<NSString, UIImage>()
    static func load(_ url: String, into v: UIImageView) {
        if let i = cache.object(forKey: url as NSString) { v.image = i; return }
        guard let u = URL(string: url) else { return }
        v.accessibilityValue = url
        URLSession.shared.dataTask(with: u) { d, _, _ in
            guard let d = d, let i = UIImage(data: d) else { return }
            cache.setObject(i, forKey: url as NSString)
            DispatchQueue.main.async { if v.accessibilityValue == url { v.image = i } }
        }.resume()
    }
}


/// a tap with its spot (for views that hold several things you can tap)
final class ShellTapGesture: UITapGestureRecognizer {
    private let handler: (CGPoint) -> Void
    init(_ handler: @escaping (CGPoint) -> Void) {
        self.handler = handler
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(fire))
    }
    @objc private func fire() {
        guard let v = view else { return }
        handler(location(in: v))
    }
}

/// a date chosen on a calendar (not typed): `done` gets yyyy-MM-dd, or "" for No date
func shellPickDate(on host: UIViewController, title: String, current: String, allowNone: Bool = true, _ done: @escaping (String) -> Void) {
    let vc = UIViewController()
    let p = UIDatePicker()
    p.datePickerMode = .date
    p.preferredDatePickerStyle = .inline
    if let d = ShellDates.parse(current) { p.date = d }
    p.translatesAutoresizingMaskIntoConstraints = false
    vc.view.addSubview(p)
    vc.view.backgroundColor = .systemBackground
    NSLayoutConstraint.activate([p.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor, constant: 12), p.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor, constant: -12), p.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor, constant: 8)])
    vc.title = title
    var left: [UIBarButtonItem] = [UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak vc] _ in vc?.dismiss(animated: true) })]
    if allowNone && !current.isEmpty { left.append(UIBarButtonItem(title: "No date", primaryAction: UIAction { [weak vc] _ in done(""); vc?.dismiss(animated: true) })) }
    vc.navigationItem.leftBarButtonItems = left
    let ok = UIBarButtonItem(title: "Set date", primaryAction: UIAction { [weak vc, weak p] _ in
        if let d = p?.date { done(ShellDates.key(d)) }
        vc?.dismiss(animated: true)
    })
    ok.style = .done
    vc.navigationItem.rightBarButtonItem = ok
    vc.preferredContentSize = CGSize(width: 400, height: 440)
    let nav = UINavigationController(rootViewController: vc)
    nav.modalPresentationStyle = .formSheet
    var top = host
    while let p = top.presentedViewController { top = p }
    top.present(nav, animated: true)
}

/// a new task: its title, and (if you want) a due date picked on a calendar
final class ShellNewTaskSheet: UITableViewController {
    private let field = UITextField()
    private var due: Date?
    private let subtitle: String
    private let done: (String, String) -> Void
    init(subtitle: String, done: @escaping (String, String) -> Void) {
        self.subtitle = subtitle
        self.done = done
        super.init(style: .insetGrouped)
        title = "New task"
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let add = UIBarButtonItem(title: "Add", primaryAction: UIAction { [weak self] _ in
            guard let self = self else { return }
            let t = (self.field.text ?? "").trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty else { self.field.becomeFirstResponder(); return }
            self.done(t, self.due.map { ShellDates.key($0) } ?? "")
            self.dismiss(animated: true)
        })
        add.style = .done
        navigationItem.rightBarButtonItem = add
        field.placeholder = "Task"
        field.autocapitalizationType = .sentences
        field.font = .systemFont(ofSize: 17, weight: .medium)
        preferredContentSize = CGSize(width: 440, height: 300)
    }
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); field.becomeFirstResponder() }
    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { s == 0 ? 1 : (due == nil ? 1 : 2) }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? { s == 0 ? subtitle : nil }
    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .default, reuseIdentifier: nil)
        c.selectionStyle = .none
        if ip.section == 0 {
            field.translatesAutoresizingMaskIntoConstraints = false
            c.contentView.addSubview(field)
            NSLayoutConstraint.activate([field.leadingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.leadingAnchor), field.trailingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.trailingAnchor), field.topAnchor.constraint(equalTo: c.contentView.topAnchor, constant: 10), field.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor, constant: -10)])
            return c
        }
        var cfg = UIListContentConfiguration.valueCell()
        if ip.row == 0 {
            cfg.text = "Due date"
            let sw = UISwitch()
            sw.isOn = due != nil
            sw.addAction(UIAction { [weak self, weak sw] _ in
                self?.due = sw?.isOn == true ? Calendar.current.startOfDay(for: Date()) : nil
                self?.tableView.reloadSections(IndexSet(integer: 1), with: .automatic)
            }, for: .valueChanged)
            c.accessoryView = sw
        } else {
            cfg.text = "Date"
            let p = UIDatePicker()
            p.datePickerMode = .date
            p.preferredDatePickerStyle = .compact
            p.date = due ?? Date()
            p.addAction(UIAction { [weak self, weak p] _ in self?.due = p?.date }, for: .valueChanged)
            p.sizeToFit()
            c.accessoryView = p
        }
        c.contentConfiguration = cfg
        return c
    }
}


/// a task's checklist: tick, add, rename (tap), delete (swipe); saved as you go
final class ShellSubtasks: UITableViewController {
    private let taskId: String
    private var items: [[String: Any]]
    init(task: [String: Any]) {
        taskId = task.str("id")
        items = (task["subtaskList"] as? [[String: Any]]) ?? []
        super.init(style: .insetGrouped)
        title = task.str("title")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in self?.add() })
        preferredContentSize = CGSize(width: 460, height: 520)
    }
    private func save() {
        OrbitShell.command("updateTask", ["id": taskId, "patch": ["subtasks": items]])
    }
    private func add() {
        let a = UIAlertController(title: "Add to checklist", message: nil, preferredStyle: .alert)
        a.addTextField { $0.placeholder = "Step"; $0.autocapitalizationType = .sentences }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Add", style: .default) { [weak self, weak a] _ in
            let v = a?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let self = self, !v.isEmpty else { return }
            self.items.append(["id": UUID().uuidString.lowercased(), "title": v, "done": false])
            self.save(); self.tableView.reloadData()
        })
        present(a, animated: true)
    }
    override func tableView(_ tv: UITableView, numberOfRowsInSection s: Int) -> Int { max(1, items.count) }
    override func tableView(_ tv: UITableView, titleForFooterInSection s: Int) -> String? { "Tap the circle to tick a step, tap its name to rename it, swipe to delete. + adds a step." }
    override func tableView(_ tv: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .default, reuseIdentifier: nil)
        guard !items.isEmpty else {
            c.textLabel?.text = "No steps yet — tap + to add one"
            c.textLabel?.textColor = .secondaryLabel
            return c
        }
        let it = items[ip.row]
        let done = it["done"] as? Bool ?? false
        var cfg = c.defaultContentConfiguration()
        cfg.text = it["title"] as? String ?? ""
        cfg.textProperties.color = done ? .secondaryLabel : .label
        cfg.image = UIImage(systemName: done ? "checkmark.circle.fill" : "circle")
        cfg.imageProperties.tintColor = done ? .tintColor : .tertiaryLabel
        c.contentConfiguration = cfg
        let tick = UIButton(type: .custom)
        tick.frame = CGRect(x: 0, y: 0, width: 54, height: 44)
        tick.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.items[ip.row]["done"] = !done
            self.save(); self.tableView.reloadRows(at: [ip], with: .none)
        }, for: .touchUpInside)
        tick.translatesAutoresizingMaskIntoConstraints = false
        c.contentView.addSubview(tick)
        NSLayoutConstraint.activate([tick.leadingAnchor.constraint(equalTo: c.contentView.leadingAnchor), tick.topAnchor.constraint(equalTo: c.contentView.topAnchor), tick.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor), tick.widthAnchor.constraint(equalToConstant: 54)])
        return c
    }
    override func tableView(_ tv: UITableView, didSelectRowAt ip: IndexPath) {
        tv.deselectRow(at: ip, animated: true)
        guard !items.isEmpty else { add(); return }
        let a = UIAlertController(title: "Rename step", message: nil, preferredStyle: .alert)
        a.addTextField { $0.text = self.items[ip.row]["title"] as? String }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak a] _ in
            guard let self = self else { return }
            self.items[ip.row]["title"] = a?.textFields?.first?.text ?? ""
            self.save(); self.tableView.reloadRows(at: [ip], with: .none)
        })
        present(a, animated: true)
    }
    override func tableView(_ tv: UITableView, trailingSwipeActionsConfigurationForRowAt ip: IndexPath) -> UISwipeActionsConfiguration? {
        guard !items.isEmpty else { return nil }
        return UISwipeActionsConfiguration(actions: [UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            self?.items.remove(at: ip.row); self?.save(); self?.tableView.reloadData(); done(true)
        }])
    }
}


/// a label with room around its text (small pills)
final class PillLabel: UILabel {
    var insets = UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: insets)) }
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + insets.left + insets.right, height: s.height + insets.top + insets.bottom)
    }
}
