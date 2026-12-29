import UIKit

/// iPhone: the sections along the bottom, where the thumb is (the iPad has the sidebar, or Paper's folder tabs).
/// Four places and More: everything else, Settings and the open notebooks.
final class ShellPhoneBar: UIView {
    weak var root: ShellRootView?
    private let row = UIStackView()
    private let line = UIView()
    private var lastKey = ""
    static let height: CGFloat = 52

    private static let first: [(route: String, label: String, symbol: String, on: String)] = [
        ("/documents", "Notebooks", "books.vertical", "books.vertical.fill"),
        ("/", "Today", "sun.max", "sun.max.fill"),
        ("/planner", "Planner", "calendar", "calendar"),
        ("/tasks", "Tasks", "checklist", "checklist"),
    ]
    private static let rest: [(route: String, label: String, symbol: String)] = [
        ("/focus", "Focus", "timer"), ("/study", "Study With Me", "play.rectangle"), ("/workspace", "My Workspace", "square.grid.2x2"),
        ("/projects", "Projects", "folder"), ("/analytics", "Insights", "chart.bar"), ("/trash", "Recycle Bin", "trash"),
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "phone-bar"
        row.distribution = .fillEqually
        addSubview(row)
        addSubview(line)
    }
    required init?(coder: NSCoder) { fatalError() }

    func apply(_ s: ShellState, current: String) {
        let t = s.theme
        let key = "\(current)|\(t.dark)|\(t.style)|\(t.accent)|\(t.pDark)|\(t.panel)|\(ShellSidebar.hidden.sorted())|\(s.open)"
        guard key != lastKey else { return }
        lastKey = key
        backgroundColor = t.paper ? (t.dark ? UIColor(white: 0.12, alpha: 1) : UIColor(red: 0.95, green: 0.937, blue: 0.91, alpha: 1)) : t.panel
        line.backgroundColor = t.separator
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let ink: UIColor = t.paper ? (t.dark ? t.pLight : t.pDark) : t.accentText
        func item(_ label: String, _ symbol: String, on: Bool) -> UIButton {
            var c = UIButton.Configuration.plain()
            c.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
            c.imagePlacement = .top
            c.imagePadding = 3
            c.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 0, bottom: 3, trailing: 0)
            c.attributedTitle = AttributedString(label, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 10.5, weight: on ? .semibold : .medium)]))
            c.titleLineBreakMode = .byTruncatingTail
            c.baseForegroundColor = on ? ink : t.text2
            let b = UIButton(configuration: c)
            b.accessibilityLabel = label
            b.accessibilityTraits = on ? [.button, .selected] : .button
            b.accessibilityIdentifier = "phone-tab-\(label)"
            return b
        }
        var known = false
        for p in ShellPhoneBar.first where p.route == "/documents" || p.route == "/" || !ShellSidebar.hidden.contains(p.route) {
            let on = current == p.route
            if on { known = true }
            let b = item(p.label, on ? p.on : p.symbol, on: on)
            b.addAction(UIAction { [weak self] _ in
                if p.route == "/documents", current == "/documents" { self?.root?.notebooks.open(folder: "") }
                self?.root?.go(p.route)
            }, for: .touchUpInside)
            row.addArrangedSubview(b)
        }
        let more = item("More", known ? "ellipsis.circle" : "ellipsis.circle.fill", on: !known)
        let places: [UIMenuElement] = ShellPhoneBar.rest.filter { !ShellSidebar.hidden.contains($0.route) }.map { p in
            UIAction(title: p.label, image: UIImage(systemName: p.symbol), state: current == p.route ? .on : .off) { [weak self] _ in self?.root?.go(p.route) }
        }
        let find = UIAction(title: "Search", image: UIImage(systemName: "magnifyingglass")) { [weak self] _ in
            self?.root?.go("/documents")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.root?.notebooks.focusSearch() }
        }
        let gear = UIAction(title: "Settings", image: UIImage(systemName: "gearshape"), state: current == "/settings" ? .on : .off) { [weak self] _ in self?.root?.go("/settings") }
        let books: [UIMenuElement] = s.open.prefix(6).compactMap { id in s.doc(id).map { d in UIAction(title: d.title, image: UIImage(systemName: "book.closed")) { _ in OrbitShell.command("openDoc", ["id": id]) } } }
        var parts: [UIMenuElement] = [UIMenu(options: .displayInline, children: [find, gear]), UIMenu(options: .displayInline, children: places)]
        if !books.isEmpty { parts.append(UIMenu(title: "Open notebooks", options: .displayInline, children: books)) }
        more.menu = UIMenu(children: parts)
        more.showsMenuAsPrimaryAction = true
        row.addArrangedSubview(more)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = min(bounds.width - safeAreaInsets.left - safeAreaInsets.right, 620)
        row.frame = CGRect(x: (bounds.width - w) / 2, y: 0, width: w, height: ShellPhoneBar.height)
        line.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 0.5)
    }
}
