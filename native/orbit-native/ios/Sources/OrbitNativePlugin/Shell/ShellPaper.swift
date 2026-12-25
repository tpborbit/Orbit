import UIKit

/// Paper's planner layout: the top of the screen, like a paper planner's folder tabs. On the left: + Add to today,
/// Search, Insights, Settings, More (and the focus pill after them); on the right, the section tabs in your palette's
/// colours (Notebooks · Today · Planner · Tasks · Focus · Study With Me). The tab you're on stands taller and joins the page.
final class ShellPaperBar: UIView, UIScrollViewDelegate {
    weak var root: ShellRootView?
    private let left = UIStackView()
    private let tabs = UIStackView()
    /// the tabs scroll sideways when they don't fit (portrait, Split View)
    private let tabScroll = UIScrollView()
    /// around them: the tabs fade out at a side where there are more, instead of being cut through a word
    private let tabBox = UIView()
    private let fade = CAGradientLayer()
    /// what the tabs were last moved into view for (your own scrolling stays until the page or the width changes)
    private var placed = ""
    private var lastKey = ""
    private var drawn: (state: ShellState, current: String)?
    /// a narrow window: 1 = ＋ without its words, 2 = Insights and Settings move into ⋯ too
    private var tight: Int { bounds.width <= 0 || bounds.width >= 820 ? 0 : bounds.width >= 520 ? 1 : 2 }
    private var drawnTight = 0
    /// where the left buttons end (the focus pill sits after them)
    var leftEnd: CGFloat { left.frame.maxX }

    override init(frame: CGRect) {
        super.init(frame: frame)
        left.spacing = 6
        left.alignment = .center
        tabs.spacing = 4
        tabs.alignment = .bottom
        addSubview(left)
        addSubview(tabBox)
        tabBox.addSubview(tabScroll)
        tabScroll.addSubview(tabs)
        tabScroll.delegate = self
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        tabBox.layer.mask = fade
        tabScroll.showsHorizontalScrollIndicator = false
        tabScroll.alwaysBounceHorizontal = true
        accessibilityIdentifier = "paper-bar"
    }
    required init?(coder: NSCoder) { fatalError() }

    private static let sections: [(String, String)] = [
        ("Notebooks", "/documents"), ("Today", "/"), ("Planner", "/planner"), ("Tasks", "/tasks"), ("Focus", "/focus"), ("Study With Me", "/study"),
    ]

    func apply(_ s: ShellState, current: String) {
        let t = s.theme
        drawn = (s, current)
        drawnTight = tight
        let key = "\(tight)|\(current)|\(t.dark)|\(t.pDark)|\(t.pMid)|\(t.pLight)|\(t.pSand)|\(t.accent)|\(ShellSidebar.hidden.sorted())"
        guard key != lastKey else { return }
        lastKey = key
        left.arrangedSubviews.forEach { $0.removeFromSuperview() }
        tabs.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let ink = t.dark ? UIColor(white: 0.92, alpha: 1) : UIColor(red: 0.23, green: 0.18, blue: 0.15, alpha: 1)
        let chip = t.dark ? UIColor(white: 0.2, alpha: 1) : UIColor(red: 0.89, green: 0.875, blue: 0.843, alpha: 1)

        // + ADD TO TODAY
        var c = UIButton.Configuration.filled()
        c.attributedTitle = AttributedString(tight > 0 ? "+" : "+  ADD TO TODAY", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .kern: 1.4]))
        c.baseBackgroundColor = t.accent
        c.baseForegroundColor = t.onAccent
        c.background.cornerRadius = 7
        c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        let add = ShellHitButton(configuration: c)
        add.accessibilityLabel = "Add to today"
        add.accessibilityIdentifier = "shell-add-today"
        add.addAction(UIAction { [weak self] _ in self?.root?.sidebar.askAddToday() }, for: .touchUpInside)
        left.addArrangedSubview(add)

        func square(_ sym: String, _ label: String, on: Bool = false, press: Bool = true, _ act: @escaping () -> Void) -> UIButton {
            let b = ShellHitButton(frame: .zero)
            if press { OrbitMotion.press(b) }
            b.setImage(UIImage(systemName: sym, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)), for: .normal)
            b.tintColor = on ? t.onAccent : ink.withAlphaComponent(0.8)
            b.backgroundColor = on ? t.accent : chip
            b.layer.cornerRadius = 8
            b.accessibilityLabel = label
            b.addAction(UIAction { _ in act() }, for: .touchUpInside)
            b.widthAnchor.constraint(equalToConstant: 34).isActive = true
            b.heightAnchor.constraint(equalToConstant: 34).isActive = true
            return b
        }
        left.addArrangedSubview(square("magnifyingglass", "Search") { [weak self] in
            self?.root?.go("/documents")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.root?.notebooks.focusSearch() }
        })
        var folded: [UIMenuElement] = []
        if tight < 2 {
            left.addArrangedSubview(square("chart.bar", "Insights", on: current == "/analytics") { [weak self] in self?.root?.go("/analytics") })
            left.addArrangedSubview(square("gearshape", "Settings", on: current == "/settings") { [weak self] in self?.root?.go("/settings") })
        } else {
            folded.append(UIAction(title: "Insights", image: UIImage(systemName: "chart.bar")) { [weak self] _ in self?.root?.go("/analytics") })
            folded.append(UIAction(title: "Settings", image: UIImage(systemName: "gearshape")) { [weak self] _ in self?.root?.go("/settings") })
        }
        // (a menu button: no press motion, it would stay small while the menu is open)
        let more = square("ellipsis", "More", press: false) {}
        let places: [UIMenuElement] = [
            UIAction(title: "My Workspace", image: UIImage(systemName: "square.grid.2x2")) { [weak self] _ in self?.root?.go("/workspace") },
            UIAction(title: "Projects", image: UIImage(systemName: "folder")) { [weak self] _ in self?.root?.go("/projects") },
            UIAction(title: "Recycle Bin", image: UIImage(systemName: "trash")) { [weak self] _ in self?.root?.go("/trash") },
        ]
        let books: [UIMenuElement] = s.open.compactMap { id in s.doc(id).map { d in UIAction(title: d.title, image: UIImage(systemName: "book.closed")) { _ in OrbitShell.command("openDoc", ["id": id]) } } }
        more.menu = UIMenu(children: folded + places + books)
        more.showsMenuAsPrimaryAction = true
        left.addArrangedSubview(more)

        // the folder tabs, in the palette's colours
        let light = UIColor(red: 0.96, green: 0.94, blue: 0.9, alpha: 1)
        let page = t.dark ? UIColor(white: 0.13, alpha: 1) : UIColor(red: 0.98, green: 0.973, blue: 0.957, alpha: 1)
        let colours: [String: (UIColor, UIColor)] = [
            "/documents": (t.dark ? UIColor(white: 0.24, alpha: 1) : UIColor(red: 0.94, green: 0.925, blue: 0.894, alpha: 1), ink),
            "/": (t.pMid, t.pDark),
            "/planner": (t.pDark, light),
            "/tasks": (t.pSand, UIColor(red: 0.23, green: 0.18, blue: 0.15, alpha: 1)),
            "/focus": (UIColor(red: 0.847, green: 0.812, blue: 0.769, alpha: 1), UIColor(red: 0.23, green: 0.18, blue: 0.15, alpha: 1)),
            "/study": (t.pLight, t.pDark),
        ]
        for (name, route) in ShellPaperBar.sections where route == "/documents" || route == "/" || !ShellSidebar.hidden.contains(route) {
            let on = route == "/" ? current == "/" : current == route || current.hasPrefix(route + "/") || (route == "/tasks" && current == "/projects")
            let (bg, fg) = colours[route] ?? (chip, ink)
            let b = ShellHitButton(frame: .zero)
            b.setAttributedTitle(NSAttributedString(string: name.uppercased(), attributes: [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .kern: 1.6, .foregroundColor: on && route == "/documents" ? ink : fg]), for: .normal)
            b.backgroundColor = on && route == "/documents" ? page : bg
            b.layer.cornerRadius = 9
            b.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            b.contentEdgeInsets = UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 18)
            b.heightAnchor.constraint(equalToConstant: on ? 40 : 31).isActive = true
            b.accessibilityLabel = name
            b.accessibilityTraits = on ? [.button, .selected] : .button
            b.accessibilityIdentifier = "paper-tab-\(name)"
            b.addAction(UIAction { [weak self] _ in
                if route == "/documents" && current == "/documents" { self?.root?.notebooks.open(folder: "") }
                self?.root?.go(route)
            }, for: .touchUpInside)
            tabs.addArrangedSubview(b)
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let d = drawn, tight != drawnTight { apply(d.state, current: d.current) }
        let top = safeAreaInsets.top
        let ls = left.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        left.frame = CGRect(x: 20 + windowControlsInset, y: top + 12, width: ls.width, height: 36)
        let ts = tabs.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        // after the buttons and the focus pill; when they don't all fit, the tabs scroll sideways
        let pillW: CGFloat = (root?.pill.isHidden ?? true) ? 0 : (root?.pill.bounds.width ?? 0) + 10
        let x0 = left.frame.maxX + 16 + pillW
        let room = max(120, bounds.width - x0 - 12)
        let vw = min(ts.width, room)
        tabBox.frame = CGRect(x: bounds.width - vw - 12, y: bounds.height - 40, width: vw, height: 40)
        tabScroll.frame = tabBox.bounds
        tabs.frame = CGRect(x: 0, y: 0, width: ts.width, height: 40)
        tabScroll.contentSize = CGSize(width: ts.width, height: 40)
        // the tab you're on, in the middle of what fits (the new tabs need their places first: without them a narrow
        // window stayed at Notebooks whatever page it showed)
        let place = "\(lastKey)|\(Int(vw))|\(Int(ts.width))"
        if place != placed {
            placed = place
            tabs.layoutIfNeeded()
            if let on = tabs.arrangedSubviews.first(where: { $0.accessibilityTraits.contains(.selected) }) {
                let far: CGFloat = max(0, ts.width - vw)
                let x: CGFloat = min(far, max(0, on.frame.midX - vw / 2))
                tabScroll.setContentOffset(CGPoint(x: x, y: 0), animated: false)
            }
        }
        drawFade()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { drawFade() }

    private func drawFade() {
        let w = tabBox.bounds.width
        guard w > 0 else { return }
        let more: CGFloat = tabScroll.contentSize.width - w - tabScroll.contentOffset.x
        let solid = UIColor.black.cgColor, none = UIColor.clear.cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = tabBox.bounds
        fade.colors = [tabScroll.contentOffset.x > 1 ? none : solid, solid, solid, more > 1 ? none : solid]
        let edge = NSNumber(value: Double(min(0.3, 22 / w)))
        fade.locations = [0, edge, NSNumber(value: 1 - edge.doubleValue), 1]
        CATransaction.commit()
    }
}
