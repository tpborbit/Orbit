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
        ("Review", [("/analytics", "Insights", "chart.bar")]),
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
    /// a notebook's first page, for the open notebooks
    var coverFor: ((ShellDoc) -> UIImage?)?
    /// folded-up groups, and whether the folders under Notebooks show (this iPad)
    static var closed: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "orbit-shell-closed") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "orbit-shell-closed") }
    }
    private func toggle(_ k: String) {
        var c = ShellSidebar.closed
        if c.contains(k) { c.remove(k) } else { c.insert(k) }
        ShellSidebar.closed = c
        lastKey = ""
        onRedraw?()
    }
    var onRedraw: (() -> Void)?
    var onSearch: (() -> Void)?

    func apply(_ s: ShellState, current: String, folder: String = "") {
        let t = s.theme
        let open = s.open.compactMap { id in s.doc(id).map { (id, $0) } }
        let ids = Set(s.folders.map { $0.id })
        let tops = s.folders.filter { $0.parentId.isEmpty || !ids.contains($0.parentId) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let key = "\(collapsed)|\(current)|\(folder)|\(t.dark)|\(t.style)|\(t.accent)|\(t.serif)|\(open.map { $0.0 + $0.1.title })|\(tops.map { $0.id + $0.name + $0.color })|\(ShellSidebar.hidden.sorted())|\(ShellSidebar.closed.sorted())|\(open.map { $0.1.updatedAt })"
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
            let b = ShellHitButton(frame: .zero)
            OrbitMotion.press(b)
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
            name.text = "Samut"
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

        // search (Add to today lives on Today, the Planner and the focus pill's page)
        let search = row("Search", symbol: "magnifyingglass", on: false, t: t) { [weak self] in self?.onSearch?() }
        search.rest = t.hover
        search.pressed = t.separator
        search.accessibilityIdentifier = "shell-sidebar-search"
        stack.addArrangedSubview(search)
        stack.setCustomSpacing(6, after: search)

        for (g, items) in ShellSidebar.groups {
            let visible = items.filter { !ShellSidebar.hidden.contains($0.route) || $0.route == "/documents" || $0.route == "/" }
            guard !visible.isEmpty else { continue }
            let shut = ShellSidebar.closed.contains(g) && !collapsed
            stack.addArrangedSubview(collapsed ? divider(t) : header(g, t, open: !shut) { [weak self] in self?.toggle(g) })
            if shut { continue }
            for it in visible {
                let on = it.route == "/" ? current == "/" : (current == it.route || current.hasPrefix(it.route + "/")) && !(it.route == "/documents" && !folder.isEmpty)
                let r = row(it.label, symbol: it.symbol, on: on, t: t) { [weak self] in self?.onPick?(it.route) }
                if it.route == "/documents" { r.addInteraction(ShellFolderDrop(folderId: "", name: "Notebooks")) }
                stack.addArrangedSubview(r)
                // Notebooks: its folders drop down (the arrow folds them away)
                if it.route == "/documents" && !collapsed && !tops.isEmpty {
                    let showing = !ShellSidebar.closed.contains("folders")
                    let chev = ShellHitButton(frame: .zero)
                    chev.setImage(UIImage(systemName: showing ? "chevron.down" : "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)), for: .normal)
                    chev.tintColor = t.text3
                    chev.accessibilityLabel = showing ? "Hide folders" : "Show folders"
                    chev.accessibilityIdentifier = "shell-folders-toggle"
                    chev.addAction(UIAction { [weak self] _ in self?.toggle("folders") }, for: .touchUpInside)
                    chev.translatesAutoresizingMaskIntoConstraints = false
                    r.addSubview(chev)
                    NSLayoutConstraint.activate([chev.trailingAnchor.constraint(equalTo: r.trailingAnchor, constant: -2), chev.centerYAnchor.constraint(equalTo: r.centerYAnchor), chev.widthAnchor.constraint(equalToConstant: 36), chev.heightAnchor.constraint(equalToConstant: 36)])
                    if showing {
                        for f in tops.prefix(12) {
                            let fon = current == "/documents" && folder == f.id
                            let fr = row(f.name, symbol: "folder.fill", on: fon, t: t, indent: 22, small: true, tint: shellColor(f.color, t.text2)) { [weak self] in self?.onFolder?(f.id) }
                            fr.accessibilityLabel = "Folder \(f.name)"
                            fr.addInteraction(ShellFolderDrop(folderId: f.id, name: f.name))
                            stack.addArrangedSubview(fr)
                        }
                    }
                }
            }
        }
        // the open notebooks: always in view at the bottom (no scrolling to find them), each with its first page
        if !open.isEmpty {
            if !collapsed { bottom.addArrangedSubview(header("Open notebooks", t)) } else { bottom.addArrangedSubview(divider(t)) }
            for (id, d) in open.prefix(6) {
                let r = row(d.title, symbol: d.kind == "pdf" ? "doc.richtext" : "book.closed", on: false, t: t) { OrbitShell.command("openDoc", ["id": id]) }
                if let img = coverFor?(d), let icon = r.subviews.compactMap({ $0 as? UIImageView }).first {
                    icon.image = img
                    icon.contentMode = .scaleAspectFit
                    icon.layer.cornerRadius = 3
                    icon.layer.borderWidth = 0.5
                    icon.layer.borderColor = t.separator.cgColor
                    icon.clipsToBounds = true
                    icon.heightAnchor.constraint(equalToConstant: 30).isActive = true
                }
                let x = ShellHitButton(frame: .zero)
                x.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)), for: .normal)
                x.tintColor = t.text3
                x.accessibilityLabel = "Close \(d.title)"
                x.addAction(UIAction { _ in OrbitShell.command("closeOpen", ["id": id]) }, for: .touchUpInside)
                x.translatesAutoresizingMaskIntoConstraints = false
                x.isHidden = collapsed
                r.addSubview(x)
                NSLayoutConstraint.activate([x.trailingAnchor.constraint(equalTo: r.trailingAnchor, constant: -4), x.centerYAnchor.constraint(equalTo: r.centerYAnchor), x.widthAnchor.constraint(equalToConstant: 32), x.heightAnchor.constraint(equalToConstant: 32)])
                bottom.addArrangedSubview(r)
            }
            if open.count > 6 {
                let more = row("\(open.count - 6) more open", symbol: "ellipsis", on: false, t: t, small: true) { [weak self] in self?.onPick?("/documents") }
                bottom.addArrangedSubview(more)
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

    /// a group's title; with a fold action it's a dropdown (tap to hide or show the group)
    private func header(_ title: String, _ t: ShellTheme, open: Bool = true, fold: (() -> Void)? = nil) -> UIView {
        let l = UILabel()
        l.text = title.uppercased()
        l.font = t.font(11, .semibold)
        l.textColor = t.text2
        let v = UIControl()
        l.translatesAutoresizingMaskIntoConstraints = false
        l.isUserInteractionEnabled = false
        v.addSubview(l)
        NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 12), l.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -4), v.heightAnchor.constraint(equalToConstant: 34)])
        if let fold = fold {
            let c = UIImageView(image: UIImage(systemName: open ? "chevron.down" : "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)))
            c.tintColor = t.text3
            c.translatesAutoresizingMaskIntoConstraints = false
            v.addSubview(c)
            NSLayoutConstraint.activate([c.leadingAnchor.constraint(equalTo: l.trailingAnchor, constant: 6), c.centerYAnchor.constraint(equalTo: l.centerYAnchor)])
            v.addAction(UIAction { _ in fold() }, for: .touchUpInside)
            v.isAccessibilityElement = true
            v.accessibilityLabel = "\(title), \(open ? "shown" : "hidden")"
            v.accessibilityTraits = .button
        }
        return v
    }

    private func row(_ title: String, symbol: String, on: Bool, t: ShellTheme, indent: CGFloat = 0, small: Bool = false, tint: UIColor? = nil, action: @escaping () -> Void) -> SettingsIndexRow {
        let b = SettingsIndexRow()
        b.accessibilityLabel = title
        b.accessibilityTraits = on ? [.button, .selected] : .button
        b.isAccessibilityElement = true
        b.rest = on ? t.accentSoft : .clear
        b.pressed = on ? t.accentSoft.withAlphaComponent(0.6) : t.hover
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
            b.heightAnchor.constraint(equalToConstant: small ? 40 : 42),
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
    func askAddToday() {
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

    /// the tabbed notebook of the app icon, its cover in the theme's colour
    static func mark(_ c: UIColor) -> UIImage {
        let cream = UIColor(red: 1, green: 0.973, blue: 0.918, alpha: 1)
        let tabs: [UIColor] = [
            UIColor(red: 0.949, green: 0.757, blue: 0.306, alpha: 1),
            UIColor(red: 0.310, green: 0.647, blue: 0.545, alpha: 1),
            UIColor(red: 0.933, green: 0.455, blue: 0.345, alpha: 1),
        ]
        return UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28)).image { _ in
            for (i, tab) in tabs.enumerated() {
                tab.setFill()
                UIBezierPath(roundedRect: CGRect(x: 21, y: 4.5 + CGFloat(i) * 6.6, width: 6, height: 5.8), cornerRadius: 1.6).fill()
            }
            c.setFill()
            UIBezierPath(roundedRect: CGRect(x: 4, y: 1.5, width: 12, height: 25), cornerRadius: 0.8).fill()
            UIBezierPath(roundedRect: CGRect(x: 10, y: 1.5, width: 14.5, height: 25), cornerRadius: 2.8).fill()
            for i in 0 ..< 4 {
                let y: CGFloat = 5 + CGFloat(i) * 6
                cream.setFill()
                UIBezierPath(ovalIn: CGRect(x: 5.4, y: y - 1.1, width: 2.2, height: 2.2)).fill()
                c.setFill()
                UIBezierPath(roundedRect: CGRect(x: 1, y: y - 0.8, width: 5.4, height: 1.6), cornerRadius: 0.8).fill()
            }
            cream.setFill()
            UIBezierPath(roundedRect: CGRect(x: 10.5, y: 5.5, width: 10.5, height: 5.8), cornerRadius: 1.4).fill()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let top = safeAreaInsets.top + 14
        let inset: CGFloat = 12
        let bh = bottom.arrangedSubviews.isEmpty ? 0 : bottom.systemLayoutSizeFitting(CGSize(width: bounds.width - inset * 2, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        bottom.frame = CGRect(x: inset, y: bounds.height - safeAreaInsets.bottom - 10 - bh, width: bounds.width - inset * 2, height: bh)
        scroll.frame = CGRect(x: 0, y: top, width: bounds.width, height: bottom.frame.minY - top - 6)
        let w = bounds.width - inset * 2
        let h = stack.systemLayoutSizeFitting(CGSize(width: w, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        stack.frame = CGRect(x: inset, y: 0, width: w, height: h)
        scroll.contentSize = CGSize(width: bounds.width, height: h + 16)
    }
}
