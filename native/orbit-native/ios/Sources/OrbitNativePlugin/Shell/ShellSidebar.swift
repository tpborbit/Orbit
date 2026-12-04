import UIKit

/// The native sidebar: Orbit, "Add to today", the sections in groups (Library · Plan · Study · Review),
/// Notebooks with its top folders, the open notebooks. Collapse and Settings sit at the top, beside "Orbit".
final class ShellSidebar: UIView {
    var onPick: ((String) -> Void)?
    var onCollapse: (() -> Void)?
    private var collapsed: Bool { ShellRootView.collapsed }

    /// sections switched off in Settings › Sidebar menu (this iPad)
    static var hidden: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "orbit-shell-hidden") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "orbit-shell-hidden") }
    }

    /// draw again from scratch (after collapsing or expanding)
    func reset() { lastKey = "" }
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let bottom = UIStackView()
    private var lastKey = ""

    static let groups: [(String, [(route: String, label: String, symbol: String)])] = [
        ("Library", [("/documents", "Notebooks", "books.vertical"), ("/workspace", "My Workspace", "square.grid.2x2")]),
        ("Plan", [("/", "Today", "sun.max"), ("/planner", "Planner", "calendar"), ("/tasks", "Tasks", "checklist"), ("/projects", "Projects", "folder")]),
        ("Study", [("/focus", "Focus", "timer"), ("/study", "Study With Me", "play.rectangle")]),
        ("Review", [("/analytics", "Insights", "chart.bar"), ("/trash", "Recycle Bin", "trash")]),
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "shell-sidebar"
        scroll.showsVerticalScrollIndicator = false
        addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 2
        scroll.addSubview(stack)
        bottom.axis = .vertical
        addSubview(bottom)
    }
    required init?(coder: NSCoder) { fatalError() }

    var onFolder: ((String) -> Void)?
    var onSearch: (() -> Void)?

    func apply(_ s: ShellState, current: String, folder: String = "") {
        let t = s.theme
        let open = s.open.compactMap { id in s.doc(id).map { (id, $0) } }
        let ids = Set(s.folders.map { $0.id })
        let tops = s.folders.filter { $0.parentId.isEmpty || !ids.contains($0.parentId) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let key = "\(collapsed)|\(current)|\(folder)|\(t.dark)|\(t.style)|\(t.accent)|\(t.serif)|\(open.map { $0.0 + $0.1.title })|\(tops.map { $0.id + $0.name + $0.color })|\(ShellSidebar.hidden.sorted())"
        guard key != lastKey else { return }
        lastKey = key
        backgroundColor = t.panel
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = t.dark ? 0.3 : 0.06
        layer.shadowRadius = 12
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        bottom.arrangedSubviews.forEach { $0.removeFromSuperview() }

        // Orbit · collapse · settings
        func iconButton(_ sym: String, _ label: String, _ id: String, on: Bool = false, _ act: @escaping () -> Void) -> UIButton {
            let b = UIButton(type: .system)
            b.setImage(UIImage(systemName: sym, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
            b.tintColor = on ? t.accentText : t.text2
            b.backgroundColor = on ? t.accentSoft : .clear
            b.layer.cornerRadius = 10
            b.accessibilityLabel = label
            b.accessibilityIdentifier = id
            b.addAction(UIAction { _ in act() }, for: .touchUpInside)
            b.widthAnchor.constraint(equalToConstant: 38).isActive = true
            b.heightAnchor.constraint(equalToConstant: 38).isActive = true
            return b
        }
        let mark = UIImageView(image: ShellSidebar.mark(t.accent))
        mark.widthAnchor.constraint(equalToConstant: 28).isActive = true
        mark.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let colB = iconButton(collapsed ? "sidebar.right" : "sidebar.left", collapsed ? "Expand sidebar" : "Collapse sidebar", "shell-collapse") { [weak self] in self?.onCollapse?() }
        let gear = iconButton("gearshape", "Settings", "shell-settings-button", on: current == "/settings") { [weak self] in self?.onPick?("/settings") }
        if collapsed {
            let head = UIStackView(arrangedSubviews: [mark, colB, gear])
            head.axis = .vertical
            head.alignment = .center
            head.spacing = 6
            stack.addArrangedSubview(head)
        } else {
            let name = UILabel()
            name.text = "Orbit"
            name.font = t.title(21)
            name.textColor = t.text
            let gap = UIView()
            gap.setContentHuggingPriority(.init(1), for: .horizontal)
            let head = UIStackView(arrangedSubviews: [mark, name, gap, colB, gear])
            head.spacing = 8
            head.alignment = .center
            head.isLayoutMarginsRelativeArrangement = true
            head.layoutMargins = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 0)
            stack.addArrangedSubview(head)
        }
        stack.setCustomSpacing(12, after: stack.arrangedSubviews.last!)

        // + Add to today (from anywhere) and search
        let add = shellButton(collapsed ? "" : "Add to today", symbol: "plus", theme: t, primary: true) { [weak self] in self?.askAddToday() }
        add.accessibilityLabel = "Add to today"
        add.accessibilityIdentifier = "shell-add-today"
        stack.addArrangedSubview(add)
        stack.setCustomSpacing(8, after: add)
        let search = row("Search", symbol: "magnifyingglass", on: false, t: t) { [weak self] in self?.onSearch?() }
        search.backgroundColor = t.hover
        search.accessibilityIdentifier = "shell-sidebar-search"
        stack.addArrangedSubview(search)
        stack.setCustomSpacing(6, after: search)

        for (g, items) in ShellSidebar.groups {
            let visible = items.filter { !ShellSidebar.hidden.contains($0.route) || $0.route == "/documents" || $0.route == "/" }
            guard !visible.isEmpty else { continue }
            stack.addArrangedSubview(collapsed ? divider(t) : header(g, t))
            for it in visible {
                let on = it.route == "/" ? current == "/" : (current == it.route || current.hasPrefix(it.route + "/")) && !(it.route == "/documents" && !folder.isEmpty)
                stack.addArrangedSubview(row(it.label, symbol: it.symbol, on: on, t: t) { [weak self] in self?.onPick?(it.route) })
                // the top folders, right under Notebooks
                if it.route == "/documents" && !collapsed {
                    for f in tops.prefix(12) {
                        let fon = current == "/documents" && folder == f.id
                        let r = row(f.name, symbol: "folder.fill", on: fon, t: t, indent: 22, small: true, tint: shellColor(f.color, t.text2)) { [weak self] in self?.onFolder?(f.id) }
                        r.accessibilityLabel = "Folder \(f.name)"
                        stack.addArrangedSubview(r)
                    }
                }
            }
        }
        if !open.isEmpty {
            stack.addArrangedSubview(collapsed ? divider(t) : header("Open notebooks", t))
            for (id, d) in open {
                let r = row(d.title, symbol: d.kind == "pdf" ? "doc.richtext" : "book.closed", on: false, t: t) { OrbitShell.command("openDoc", ["id": id]) }
                let x = UIButton(type: .system)
                x.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)), for: .normal)
                x.tintColor = t.text3
                x.accessibilityLabel = "Close \(d.title)"
                x.addAction(UIAction { _ in OrbitShell.command("closeOpen", ["id": id]) }, for: .touchUpInside)
                x.translatesAutoresizingMaskIntoConstraints = false
                x.isHidden = collapsed
                r.addSubview(x)
                NSLayoutConstraint.activate([x.trailingAnchor.constraint(equalTo: r.trailingAnchor, constant: -4), x.centerYAnchor.constraint(equalTo: r.centerYAnchor), x.widthAnchor.constraint(equalToConstant: 32), x.heightAnchor.constraint(equalToConstant: 32)])
                stack.addArrangedSubview(r)
            }
        }
        setNeedsLayout()
    }

    private func divider(_ t: ShellTheme) -> UIView {
        let v = UIView()
        let line = UIView()
        line.backgroundColor = t.separator
        line.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(line)
        NSLayoutConstraint.activate([v.heightAnchor.constraint(equalToConstant: 14), line.heightAnchor.constraint(equalToConstant: 1), line.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 10), line.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -10), line.centerYAnchor.constraint(equalTo: v.centerYAnchor)])
        return v
    }

    private func header(_ title: String, _ t: ShellTheme) -> UIView {
        let l = UILabel()
        l.text = title.uppercased()
        l.font = t.font(11, .semibold)
        l.textColor = t.text3
        let v = UIView()
        l.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(l)
        NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 12), l.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -4), v.heightAnchor.constraint(equalToConstant: 30)])
        return v
    }

    private func row(_ title: String, symbol: String, on: Bool, t: ShellTheme, indent: CGFloat = 0, small: Bool = false, tint: UIColor? = nil, action: @escaping () -> Void) -> UIControl {
        let b = UIControl()
        b.accessibilityLabel = title
        b.accessibilityTraits = on ? [.button, .selected] : .button
        b.isAccessibilityElement = true
        b.backgroundColor = on ? t.accentSoft : .clear
        b.layer.cornerRadius = t.rounded ? 20 : 10
        b.layer.cornerCurve = .continuous
        let i = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: small ? 13 : 16, weight: .medium)))
        i.tintColor = tint ?? (on ? t.accentText : t.text2)
        i.contentMode = .center
        let l = UILabel()
        l.text = title
        l.isHidden = collapsed
        l.font = t.font(small ? 14 : 15, on ? .semibold : .medium)
        l.textColor = on ? t.accentText : t.text
        l.lineBreakMode = .byTruncatingTail
        [i, l].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; $0.isUserInteractionEnabled = false; b.addSubview($0) }
        NSLayoutConstraint.activate([
            b.heightAnchor.constraint(equalToConstant: small ? 32 : 40),
            i.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: collapsed ? 16 : 10 + indent),
            i.centerYAnchor.constraint(equalTo: b.centerYAnchor),
            i.widthAnchor.constraint(equalToConstant: 24),
            l.leadingAnchor.constraint(equalTo: i.trailingAnchor, constant: 10),
            l.trailingAnchor.constraint(lessThanOrEqualTo: b.trailingAnchor, constant: -36),
            l.centerYAnchor.constraint(equalTo: b.centerYAnchor),
        ])
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return b
    }

    /// "Add to today": a task for today, from any screen
    private func askAddToday() {
        let a = UIAlertController(title: "Add to today", message: nil, preferredStyle: .alert)
        a.addTextField { f in
            f.placeholder = "A task for today"
            f.autocapitalizationType = .sentences
            f.accessibilityIdentifier = "add-today-field"
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Add", style: .default) { [weak a] _ in
            let t = (a?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { OrbitShell.command("addToday", ["title": t]) }
        })
        OrbitShell.root?.present(a)
    }

    static func mark(_ c: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28)).image { r in
            let g = r.cgContext
            g.setFillColor(c.cgColor)
            g.fillEllipse(in: CGRect(x: 8, y: 8, width: 12, height: 12))
            g.translateBy(x: 14, y: 14)
            g.rotate(by: -25 * .pi / 180)
            g.setStrokeColor(c.withAlphaComponent(0.8).cgColor)
            g.setLineWidth(1.8)
            g.strokeEllipse(in: CGRect(x: -12.5, y: -5.5, width: 25, height: 11))
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let top = safeAreaInsets.top + 14
        let inset: CGFloat = 12
        bottom.frame = .zero
        scroll.frame = CGRect(x: 0, y: top, width: bounds.width, height: bounds.height - top)
        let w = bounds.width - inset * 2
        let h = stack.systemLayoutSizeFitting(CGSize(width: w, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        stack.frame = CGRect(x: inset, y: 0, width: w, height: h)
        scroll.contentSize = CGSize(width: bounds.width, height: h + 24 + safeAreaInsets.bottom)
    }
}
