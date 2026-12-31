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
    /// a due date in words: Today, Tomorrow, Yesterday, "Thu 24 Dec" (with the year when it's another one)
    static func friendly(_ k: String) -> String {
        guard let d = parse(k) else { return k }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInTomorrow(d) { return "Tomorrow" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        return fmt(d, cal.isDate(d, equalTo: Date(), toGranularity: .year) ? "EEE d MMM" : "d MMM yyyy")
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
    /// the page's width when its cards were last built
    private var builtWidth: CGFloat = 0
    var st = ShellState()
    var t: ShellTheme { st.theme }
    let scroll = UIScrollView()
    let stack = UIStackView()
    /// the page decides how wide its column may grow
    var maxWidth: CGFloat { 1100 }
    private var pageWidth: CGFloat { bounds.width > 0 ? bounds.width : root?.content.bounds.width ?? 0 }
    /// the white at each side: less of it in a narrow window (Split View)
    private var margin: CGFloat { pageWidth < 500 ? 16 : 28 }
    /// how wide the column is right now: what decides beside or under, and how many across
    var room: CGFloat { pageWidth > 0 ? min(maxWidth, pageWidth - margin * 2) : 1000 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .onDrag
        // (the room under the clock is in the column already: on an iPhone it counted twice)
        if OrbitDevice.phone { scroll.contentInsetAdjustmentBehavior = .never }
        addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 18
        scroll.addSubview(stack)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var lastSig: Int?
    /// draw again even if the state is the same (a page's own filter changed)
    func refresh() { lastSig = nil; apply(OrbitShell.state) }
    func invalidate() { lastSig = nil }

    func apply(_ s: ShellState) {
        // nothing changed: keep the page as it is (and whatever you're typing)
        // (the state counts its own changes; writing all of it out to compare took longer than drawing the page)
        let sig = s.rev
        if sig == lastSig, abs(builtWidth - pageWidth) <= 40 { st = s; return }
        lastSig = sig
        st = s
        builtWidth = pageWidth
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
        if bounds.width > 0, lastSig != nil, abs(builtWidth - bounds.width) > 40, !isHidden { DispatchQueue.main.async { [weak self] in self?.refresh() } }
        let w = max(0, min(maxWidth, bounds.width - margin * 2))
        let h = stack.systemLayoutSizeFitting(CGSize(width: w, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        let top = safeAreaInsets.top + 12
        stack.frame = CGRect(x: max(margin, (bounds.width - w) / 2), y: top, width: w, height: h)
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
        let s = ShellRow(arrangedSubviews: views)
        s.axis = .horizontal
        s.spacing = spacing
        s.alignment = equal ? .fill : align
        if equal {
            s.distribution = .fillEqually
        } else {
            // only as tall as what's in it, also in a card stretched to match its neighbour
            let snug = s.heightAnchor.constraint(equalToConstant: 0)
            snug.priority = .init(30)
            snug.isActive = true
        }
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

    /// in the middle of the card
    func centred(_ v: UIView) -> UIView {
        let box = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(v)
        NSLayoutConstraint.activate([
            v.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            v.topAnchor.constraint(equalTo: box.topAnchor),
            v.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            v.leadingAnchor.constraint(greaterThanOrEqualTo: box.leadingAnchor),
        ])
        return box
    }

    /// two cards beside each other with their bottoms lined up; one under the other when there isn't the width
    func pair(_ a: UIView, _ b: UIView, needs: CGFloat, equal: Bool = false) -> UIView {
        if room < needs { return column([a, b], spacing: 18) }
        return row([a, b], spacing: 14, equal: equal, align: .fill)
    }

    /// a grid with `across` in each line (a short last line keeps its columns)
    func tiles(_ views: [UIView], across n: Int, spacing: CGFloat = 14) -> UIStackView {
        var lines: [UIView] = []
        for i in stride(from: 0, to: views.count, by: n) {
            var line: [UIView] = Array(views[i..<min(i + n, views.count)])
            while line.count < n { line.append(UIView()) }
            lines.append(row(line, spacing: spacing, equal: true))
        }
        return column(lines, spacing: spacing)
    }

    /// the number boxes at the top of a page: four across, or two by two in a narrow window
    func stats(_ boxes: [UIView]) -> UIView { tiles(boxes, across: room < 560 ? 2 : boxes.count, spacing: 12) }

    /// a small line of help
    func hint(_ text: String) -> UILabel { label(text, t.font(13), t.text2, lines: 0) }

    /// a small button that is only a symbol, with room for a finger
    func iconButton(_ symbol: String, _ name: String, tint: UIColor, size: CGFloat = 16) -> UIButton {
        let b = ShellHitButton(frame: .zero)
        b.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .medium)), for: .normal)
        b.tintColor = tint
        b.accessibilityLabel = name
        b.widthAnchor.constraint(equalToConstant: 36).isActive = true
        b.heightAnchor.constraint(equalToConstant: 32).isActive = true
        return b
    }

    /// ticked off: the circle fills and pops at once and what's beside it dims, then Orbit is told
    static func tick(_ b: UIButton, size: CGFloat, color: UIColor, dim: [UIView], then: @escaping () -> Void) {
        b.isUserInteractionEnabled = false
        b.setImage(UIImage(systemName: "checkmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: size)), for: .normal)
        b.tintColor = color
        OrbitMotion.pop(b, from: 0.6)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        OrbitMotion.fade(0.25, { dim.forEach { $0.alpha = 0.4 } })
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { then() }
    }

    /// page title (serif in Paper), a line under it, and buttons on the right
    /// the title with its buttons beside it, or under it when there isn't the width (portrait, Split View): a
    /// button's words stay on one line, never squashed into a tall strip
    private func headerRow(_ col: UIView, _ title: String, _ font: UIFont, _ buttons: [UIView], less: CGFloat) -> UIStackView {
        var need: CGFloat = 0
        var sizes: [CGFloat] = []
        for b in buttons {
            // (‹ Today › in the Planner is one group, so it stays together)
            let parts: [UIView] = (b as? UIStackView)?.arrangedSubviews ?? [b]
            for p in parts {
                guard let u = p as? UIButton, var c = u.configuration else { continue }
                c.titleLineBreakMode = .byTruncatingTail
                u.configuration = c
                u.setContentCompressionResistancePriority(.required, for: .horizontal)
            }
            let wide = b.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
            // one longer than the whole line (an exam's name) shortens its words
            if wide > room - less { b.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
            sizes.append(wide)
            need += wide + 8
        }
        let words = (title as NSString).size(withAttributes: [.font: font]).width
        if buttons.isEmpty { return row([col, spacer()], spacing: 8, align: .bottom) }
        if words + need + 16 > room - less {
            // under the title, on as many lines as they need: every button is in sight (scrolled sideways, Planner's
            // Add event and Today's Plan were past the edge of a narrow window)
            var lines: [UIView] = [row([col, spacer()], spacing: 8, align: .bottom)]
            var line: [UIView] = []
            var used: CGFloat = 0
            for (i, b) in buttons.enumerated() {
                if !line.isEmpty, used + sizes[i] > room - less {
                    lines.append(row(line + [spacer()], spacing: 8))
                    line = []
                    used = 0
                }
                line.append(b)
                used += sizes[i] + 8
            }
            lines.append(row(line + [spacer()], spacing: 8))
            let all = column(lines, spacing: 8)
            all.setCustomSpacing(12, after: lines[0])
            return all
        }
        // (their own line, so controls of different heights sit on one middle)
        return row([col, spacer(), row(buttons, spacing: 8)], spacing: 8, align: .bottom)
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
        // the small timer sits at the top right on iPad; on iPhone it is over the tabs
        let room: CGFloat = st.focusStatus == "idle" || UIDevice.current.userInterfaceIdiom == .phone ? 0 : 150
        let r = headerRow(col, title, t.title(32), buttons, less: room)
        r.isLayoutMarginsRelativeArrangement = true
        r.layoutMargins = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: room)
        return r
    }

    /// a panel with a title (and an optional action on the right)
    func card(_ title: String?, action: (String, () -> Void)? = nil, _ body: [UIView], padding: CGFloat = 16) -> UIView {
        let v = UIView()
        if let name = title { v.accessibilityIdentifier = "card:" + name } // (the walkthrough lights it up)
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
                    h.append(cardLink(a.0, a.0 + " →", t.font(12, .semibold), t.dark ? t.pInk.withAlphaComponent(0.85) : t.pDark, a.1))
                }
                let rule = UIView()
                rule.backgroundColor = t.pInk
                rule.heightAnchor.constraint(equalToConstant: 1).isActive = true
                let head = row(h)
                // as tall with a link as without, so titles side by side share a line
                head.heightAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true
                items.append(column([head, rule], spacing: 4))
            }
            items += body
            let c = column(items, spacing: 10)
            keepAtTop(c)
            c.translatesAutoresizingMaskIntoConstraints = false
            v.addSubview(c)
            NSLayoutConstraint.activate([
                c.leadingAnchor.constraint(equalTo: v.leadingAnchor),
                c.trailingAnchor.constraint(equalTo: v.trailingAnchor),
                c.topAnchor.constraint(equalTo: v.topAnchor, constant: 4),
                c.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -8),
            ])
            return v
        }
        if title != nil || action != nil {
            var h: [UIView] = [label(title ?? "", t.title(17), t.text), spacer()]
            if let a = action {
                h.append(cardLink(a.0, a.0, t.font(14, .semibold), t.accentText, a.1))
            }
            let head = row(h)
            head.heightAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true
            items.append(head)
        }
        items += body
        let c = column(items, spacing: 10)
        keepAtTop(c)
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

    /// a card's link on the right of its title
    private func cardLink(_ name: String, _ text: String, _ font: UIFont, _ color: UIColor, _ run: @escaping () -> Void) -> UIButton {
        let b = ShellHitButton(frame: .zero)
        b.setAttributedTitle(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]), for: .normal)
        b.accessibilityLabel = name
        b.setContentCompressionResistancePriority(.required, for: .horizontal)
        OrbitMotion.press(b, to: 0.94)
        b.addAction(UIAction { _ in run() }, for: .touchUpInside)
        return b
    }

    /// a card stretched to its neighbour's height: the extra goes under the content, not into its title
    private func keepAtTop(_ c: UIStackView) {
        guard let last = c.arrangedSubviews.last else { return }
        let rest = UIView()
        rest.setContentHuggingPriority(.init(1), for: .vertical)
        let none = rest.heightAnchor.constraint(equalToConstant: 0)
        none.priority = .init(2)
        none.isActive = true
        c.setCustomSpacing(0, after: last)
        c.addArrangedSubview(rest)
    }

    /// a number with its label (and a small note)
    /// a number box; with an action, tapping it opens what it counts (every box leads somewhere)
    func stat(_ title: String, _ value: String, _ note: String = "", noteColor: UIColor? = nil, action: (() -> Void)? = nil) -> UIView {
        let n = label(note, t.font(12, .medium), noteColor ?? t.text3)
        var top: [UIView] = [label(title, t.font(13), t.text2), spacer()]
        if action != nil {
            let c = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
            c.tintColor = t.text3
            // Paper has no box around it: at the far end the arrow looked like the next number's, so it follows the words
            if t.paper { top.insert(c, at: 1) } else { top.append(c) }
        }
        let box = card(nil, [row(top, spacing: t.paper ? 5 : 10), row([label(value, t.font(26, .bold), t.text), n, spacer()], align: .lastBaseline)], padding: 14)
        guard let a = action else { return box }
        let tap = ShellTap(box, action: a)
        tap.accessibilityLabel = "\(title): \(value)" + (note.isEmpty ? "" : ", \(note)")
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
        let b = ShellHitButton(configuration: c)
        b.accessibilityTraits = on ? [.button, .selected] : .button
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return b
    }

    func chips(_ items: [UIButton]) -> UIView { strip(items) }

    /// buttons in a line that scrolls sideways when they don't all fit
    func strip(_ items: [UIView]) -> UIView {
        let s = UIScrollView()
        s.showsHorizontalScrollIndicator = false
        let r = row(items, spacing: 8)
        r.translatesAutoresizingMaskIntoConstraints = false
        s.addSubview(r)
        NSLayoutConstraint.activate([
            s.heightAnchor.constraint(equalToConstant: 44),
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
        f.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return f
    }

    /// a task with its tick box
    func taskRow(_ task: [String: Any], showDate: Bool = true) -> UIView {
        let id = task.str("id")
        let done = task.str("status") == "done"
        let box = ShellHitButton(frame: .zero)
        box.setImage(UIImage(systemName: done ? "checkmark.circle.fill" : "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21)), for: .normal)
        box.tintColor = done ? t.accent : t.text3
        box.accessibilityLabel = (done ? "Mark not done: " : "Mark done: ") + task.str("title")
        // a full finger's width, with the circle at its left edge
        box.contentHorizontalAlignment = .leading
        box.widthAnchor.constraint(equalToConstant: 40).isActive = true
        box.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let look = t
        let title = label(task.str("title"), t.font(15, .medium), done ? t.text3 : t.text, lines: 2)
        var meta: [String] = []
        let due = task.str("dueDate")
        if showDate, !due.isEmpty {
            let day = ShellDates.friendly(due)
            meta.append(due < ShellDates.key() && !done ? "Overdue · \(day)" : day)
        }
        if !task.str("dueTime").isEmpty { meta.append(task.str("dueTime")) }
        if task.num("subtasks") > 0 { meta.append("\(Int(task.num("subtasksDone"))) of \(Int(task.num("subtasks"))) steps") }
        let tags = task["tags"] as? [String] ?? []
        if task.num("review") >= 0, task["review"] != nil { meta.append("Review \(Int(task.num("review")) + 1) of 5") }
        if tags.contains("exam"), !due.isEmpty { let n = ShellPage.examDays(due); meta.append(n > 1 ? "Exam in \(n) days" : n == 1 ? "Exam tomorrow" : n == 0 ? "Exam today" : "Exam") }
        if !task.str("repeatDays").isEmpty { meta.append("Repeats " + ShellWeekdays.names(task.str("repeatDays"))) }
        else if !task.str("repeat").isEmpty { meta.append("Repeats " + (["daily:1": "daily", "weekly:1": "weekly", "weekly:2": "every 2 weeks", "monthly:1": "monthly"][task.str("repeat")] ?? "regularly")) }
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
            f.setContentHuggingPriority(.required, for: .horizontal)
            right.append(f)
        }
        // linked to a notebook (page reviews, exam study): open it right from the row
        var openBook: UIButton?
        if !task.str("doc").isEmpty {
            let open = iconButton("book", "Open the notebook", tint: t.accentText)
            open.addAction(UIAction { _ in OrbitShell.command("openDoc", ["id": task.str("doc"), "pageId": task.str("page")]) }, for: .touchUpInside)
            right.append(open)
            openBook = open
        }
        let texts = column([title] + (meta.isEmpty ? [] : [label(meta.joined(separator: " · "), t.font(12), due < ShellDates.key() && !done && !due.isEmpty ? .systemRed : t.text2)]), spacing: 2)
        let r = row([box, texts, spacer()] + right, spacing: 10)
        r.setCustomSpacing(0, after: box)
        box.addAction(UIAction { [weak box] _ in
            let tell: () -> Void = { OrbitShell.command("toggleTask", ["id": id, "done": !done]) }
            guard !done, let b = box else { tell(); return }
            ShellPage.tick(b, size: 21, color: look.accent, dim: [texts], then: tell)
        }, for: .touchUpInside)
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
        // (it stops before the notebook button, which has its own tap)
        let end: NSLayoutXAxisAnchor = openBook?.leadingAnchor ?? holder.trailingAnchor
        NSLayoutConstraint.activate([edit.leadingAnchor.constraint(equalTo: texts.leadingAnchor), edit.trailingAnchor.constraint(equalTo: end), edit.topAnchor.constraint(equalTo: holder.topAnchor), edit.bottomAnchor.constraint(equalTo: holder.bottomAnchor)])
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
        let repDays: String = task.str("repeatDays")
        let fixedRepeats: [UIAction] = repeats.map { r in
            UIAction(title: r.1, state: rep == r.0 && repDays.isEmpty ? .on : .off) { _ in
                let parts = r.0.split(separator: ":")
                let patch: [String: Any] = r.0.isEmpty ? ["recurrence": NSNull()] : ["recurrence": ["freq": String(parts[0]), "interval": Int(parts[1]) ?? 1], "dueDate": task.str("dueDate").isEmpty ? ShellDates.key() : task.str("dueDate")]
                OrbitShell.command("updateTask", ["id": id, "patch": patch])
            }
        }
        let weekdays = UIAction(title: repDays.isEmpty ? "Weekdays…" : "Weekdays: \(ShellWeekdays.names(repDays))", state: repDays.isEmpty ? .off : .on) { [weak self] _ in
            let nav = UINavigationController(rootViewController: ShellWeekdays(task: task))
            nav.modalPresentationStyle = .formSheet
            self?.root?.present(nav)
        }
        let repeatMenu = UIMenu(title: "Repeat", image: UIImage(systemName: "repeat"), children: fixedRepeats + [weekdays])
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
        let l = label(text, t.font(14), t.text2, lines: 0)
        return l
    }

    /// nothing here yet, and the one thing to do next, on one line (under each other in a narrow window)
    func empty(_ text: String, _ next: UIButton) -> UIView {
        if room < 460 { return column([empty(text), row([next, spacer()])], spacing: 10) }
        let l = empty(text)
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        next.setContentCompressionResistancePriority(.required, for: .horizontal)
        return row([l, spacer(), next])
    }

    func emptyState(_ symbol: String, _ title: String, _ body: String, action: (String, String, () -> Void)? = nil) -> UIView {
        shellEmptyState(symbol, title, body, theme: t, action: action)
    }
}

/// a page with nothing in it yet: a picture, a title, a line of help and (maybe) the one thing to do next
func shellEmptyState(_ symbol: String, _ title: String, _ body: String, theme t: ShellTheme, top: CGFloat = 80, action: (String, String, () -> Void)? = nil) -> UIView {
    let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 40, weight: .light)))
    icon.tintColor = t.text3
    icon.contentMode = .center
    icon.heightAnchor.constraint(equalToConstant: 56).isActive = true
    let head = UILabel()
    head.text = title
    head.font = t.font(18, .semibold)
    head.textColor = t.text
    let sub = UILabel()
    sub.text = body
    sub.font = t.font(14)
    sub.textColor = t.text2
    for l in [head, sub] { l.numberOfLines = 0; l.textAlignment = .center }
    let c = UIStackView(arrangedSubviews: [icon, head, sub])
    if let a = action { c.addArrangedSubview(shellButton(a.0, symbol: a.1, theme: t, primary: true, action: a.2)) }
    c.axis = .vertical
    c.spacing = 10
    c.alignment = .center
    c.setCustomSpacing(16, after: sub)
    let box = UIView()
    c.translatesAutoresizingMaskIntoConstraints = false
    box.addSubview(c)
    NSLayoutConstraint.activate([
        c.topAnchor.constraint(equalTo: box.topAnchor, constant: top),
        c.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -40),
        c.centerXAnchor.constraint(equalTo: box.centerXAnchor),
        c.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
        c.leadingAnchor.constraint(greaterThanOrEqualTo: box.leadingAnchor, constant: 8),
    ])
    box.accessibilityIdentifier = "empty-state"
    return box
}

/// a button that takes a finger's 44 points, however small it's drawn
final class ShellHitButton: UIButton {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let dx: CGFloat = min(0, (bounds.width - 44) / 2)
        let dy: CGFloat = min(0, (bounds.height - 44) / 2)
        return bounds.insetBy(dx: dx, dy: dy).contains(point)
    }
}

/// a line of a card; its small buttons can be tapped a little above and below it
final class ShellRow: UIStackView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if bounds.contains(point) { return super.hitTest(point, with: event) }
        guard axis == .horizontal, isUserInteractionEnabled, !isHidden, alpha > 0.01, bounds.insetBy(dx: 0, dy: -10).contains(point) else { return nil }
        for v in arrangedSubviews where v is ShellHitButton {
            if let hit = v.hitTest(v.convert(point, from: self), with: event) { return hit }
        }
        return nil
    }
}

/// the search box of every page, drawn like the one in Settings: flat, a magnifying glass, grey words you can read
/// (the iPad's own search field floats on a shadow and its words are very faint)
final class ShellSearchField: UITextField {
    private let glass = UIImageView(image: UIImage(systemName: "magnifyingglass", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)))

    init() {
        super.init(frame: .zero)
        glass.contentMode = .center
        // (a box around it: a text field shrinks a bare picture to its own size)
        let box = UIView(frame: CGRect(x: 0, y: 0, width: 36, height: 38))
        glass.frame = CGRect(x: 4, y: 0, width: 28, height: 38)
        box.addSubview(glass)
        box.widthAnchor.constraint(equalToConstant: 36).isActive = true
        box.heightAnchor.constraint(equalToConstant: 38).isActive = true
        leftView = box
        leftViewMode = .always
        clearButtonMode = .whileEditing
        returnKeyType = .search
        autocorrectionType = .no
        layer.cornerRadius = 11
        layer.cornerCurve = .continuous
    }
    required init?(coder: NSCoder) { fatalError() }

    func style(_ words: String, theme t: ShellTheme) {
        font = t.font(15)
        textColor = t.text
        tintColor = t.accent
        glass.tintColor = t.text3
        backgroundColor = t.hover
        attributedPlaceholder = NSAttributedString(string: words, attributes: [.foregroundColor: t.text3, .font: t.font(15)])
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

    /// it gives a little under the finger (with Reduce Motion it only dims)
    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            let on = isHighlighted
            OrbitMotion.highlight(self, on, to: max(0.965, 1 - 10 / max(1, bounds.width)))
            OrbitMotion.fade(on ? 0.08 : 0.2, { self.alpha = on ? 0.75 : 1 })
        }
    }

    /// VoiceOver reads the words on it, unless it was given a name
    override var accessibilityLabel: String? {
        get { super.accessibilityLabel ?? ShellTap.words(self) }
        set { super.accessibilityLabel = newValue }
    }
    private static func words(_ v: UIView) -> String {
        if let l = v as? UILabel { return l.text ?? "" }
        let all: [String] = v.subviews.map { ShellTap.words($0) }
        return all.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// a day from 06:00 to 22:00 with blocks: solid = done, dashed = planned; a line for now
final class ShellTimeline: UIView {
    struct Block { var start: Date; var end: Date; var color: UIColor; var dashed: Bool; var title: String = "" }
    var blocks: [Block] = []
    private var tapAdded = false
    var day = Date()
    var theme = ShellTheme()
    var showHours = true
    /// said in the empty bar when the day has no blocks
    var quiet = ""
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
        if blocks.isEmpty, !quiet.isEmpty {
            let a: [NSAttributedString.Key: Any] = [.font: theme.font(13), .foregroundColor: theme.text2]
            // clear of the line that marks now: in the middle, else on the longer side of it, else in fewer words
            let now: CGFloat = showNow && Calendar.current.isDateInToday(day) ? x(Date()) : -20
            let from: CGFloat = now > bounds.width / 2 ? 0 : max(0, now)
            let to: CGFloat = now > bounds.width / 2 ? now : bounds.width
            for text in [quiet, "Nothing planned yet"] {
                let words = text as NSString
                let size = words.size(withAttributes: a)
                if size.width > to - from - 20 { continue }
                var at: CGFloat = (bounds.width - size.width) / 2
                if at < from + 10 || at + size.width > to - 10 { at = (from + to - size.width) / 2 }
                words.draw(at: CGPoint(x: at, y: (barH - size.height) / 2), withAttributes: a)
                break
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
        if blocks.isEmpty { accessibilityLabel = "Nothing on this day" }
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
    override var isAccessibilityElement: Bool { get { true } set {} }
    override var accessibilityLabel: String? {
        get { "Minutes each day: " + values.map { "\(Int($0))" }.joined(separator: ", ") }
        set {}
    }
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
    // (a picture keeps its shape)
    if v is UIImageView { if v.contentMode == .scaleToFill { v.contentMode = .scaleAspectFit } } else { v.contentMode = .redraw }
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
        tick.accessibilityLabel = done ? "Mark as not done" : "Mark as done"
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

/// the weekdays a task repeats on: tick them, then Save
final class ShellWeekdays: UITableViewController {
    /// Monday first; the numbers are the web app's (0 = Sunday)
    private static let week: [(Int, String, String)] = [(1, "Mon", "Monday"), (2, "Tue", "Tuesday"), (3, "Wed", "Wednesday"), (4, "Thu", "Thursday"), (5, "Fri", "Friday"), (6, "Sat", "Saturday"), (0, "Sun", "Sunday")]
    private static func parse(_ s: String) -> Set<Int> { Set(s.split(separator: ",").compactMap { Int($0) }) }
    /// "1,4" → "Mon, Thu"
    static func names(_ s: String) -> String {
        let days: Set<Int> = parse(s)
        return week.filter { days.contains($0.0) }.map { $0.1 }.joined(separator: ", ")
    }

    private let taskId: String
    private let due: String
    private let had: Bool
    private var days: Set<Int>
    init(task: [String: Any]) {
        taskId = task.str("id")
        due = task.str("dueDate")
        days = ShellWeekdays.parse(task.str("repeatDays"))
        had = !task.str("repeatDays").isEmpty
        super.init(style: .insetGrouped)
        title = "Repeat on"
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .save, primaryAction: UIAction { [weak self] _ in self?.save() })
        preferredContentSize = CGSize(width: 400, height: 480)
    }
    private func save() {
        if !days.isEmpty {
            var patch: [String: Any] = ["recurrence": ["freq": "weekly", "interval": 1, "days": days.sorted()] as [String: Any]]
            // no date yet: the first chosen day from today
            if due.isEmpty {
                let cal = Calendar.current
                for i in 0..<7 {
                    guard let d = cal.date(byAdding: .day, value: i, to: Date()) else { continue }
                    if days.contains(cal.component(.weekday, from: d) - 1) {
                        patch["dueDate"] = ShellDates.key(d)
                        break
                    }
                }
            }
            OrbitShell.command("updateTask", ["id": taskId, "patch": patch])
        } else if had {
            OrbitShell.command("updateTask", ["id": taskId, "patch": ["recurrence": NSNull()]])
        }
        dismiss(animated: true)
    }
    override func tableView(_ tv: UITableView, numberOfRowsInSection s: Int) -> Int { ShellWeekdays.week.count }
    override func tableView(_ tv: UITableView, titleForFooterInSection s: Int) -> String? { "When you tick the task, the next one is due on the next day chosen here." }
    override func tableView(_ tv: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .default, reuseIdentifier: nil)
        let day = ShellWeekdays.week[ip.row]
        var cfg = c.defaultContentConfiguration()
        cfg.text = day.2
        c.contentConfiguration = cfg
        c.accessoryType = days.contains(day.0) ? .checkmark : .none
        return c
    }
    override func tableView(_ tv: UITableView, didSelectRowAt ip: IndexPath) {
        tv.deselectRow(at: ip, animated: true)
        let n: Int = ShellWeekdays.week[ip.row].0
        if days.contains(n) { days.remove(n) } else { days.insert(n) }
        tv.reloadRows(at: [ip], with: .none)
    }
}
