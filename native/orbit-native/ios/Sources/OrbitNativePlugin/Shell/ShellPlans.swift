import UIKit

/// What the plans are and will cost. Payments are not built: nothing here charges, fetches a price or locks a feature.
enum SamutPlans {
    /// Off: no buy button and no Restore. Turning this on does nothing by itself; when the App Store purchases
    /// are written, their button and "Restore purchase" go on the plan screen.
    static let paymentsOn: Bool = false
    /// Nobody sees this page yet: Settings has no row for it (only the self test opens it). When payments start, it is
    /// for new people only. Whoever had an account by 26 December 2026 has Lifetime free and never sees it.
    static let yours: String = "Lifetime"

    static func show(from root: ShellRootView) {
        let nav = UINavigationController(rootViewController: ShellPlansController())
        nav.modalPresentationStyle = .formSheet
        root.present(nav)
    }
}

/// Settings › About & help › Your plan
final class ShellPlansController: UIViewController {
    private let cards = UIStackView()

    private var t: ShellTheme { OrbitShell.state.theme }
    private var accent: UIColor { t.paper ? (t.dark ? t.pInk : t.pDark) : t.accentText }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Your plan"
        view.accessibilityIdentifier = "plans"
        let paperSheet: UIColor = t.dark ? UIColor(white: 0.13, alpha: 1) : UIColor(red: 0.98, green: 0.973, blue: 0.957, alpha: 1)
        view.backgroundColor = t.paper ? paperSheet : UIColor.systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })

        let page = UIStackView()
        page.axis = .vertical
        page.spacing = 22

        let heading = label("Room for every notebook", t.paper ? t.paperTitle(32) : t.title(28), t.paper ? t.pInk : t.text)
        heading.accessibilityTraits = .header
        page.addArrangedSubview(heading)

        let gift = label("You have Lifetime. It's a gift for our testers.", t.font(16, .semibold), t.text)
        gift.accessibilityIdentifier = "plans-gift"
        page.addArrangedSubview(boxed(gift, fill: accent.withAlphaComponent(0.1), border: nil))

        let paid: [(String, String, String)] = [
            ("book.closed", "Unlimited notebooks", "As many as your courses need"),
            ("pencil", "My handwriting", "Typed text, in your own hand"),
            ("square.and.arrow.down", "Anki import", "Bring the decks you already have"),
            ("doc.text", "Handouts and practice sheets", "Made from your own pages"),
            ("square.grid.2x2", "Themes and widgets", "Make it look the way you like"),
        ]
        let list = UIStackView(arrangedSubviews: paid.map { row($0.0, $0.1, $0.2) })
        list.axis = .vertical
        list.spacing = 14
        page.addArrangedSubview(section("In every paid plan", list))

        let free = label("5 notebooks, planner, tasks, exams, focus, Study with me, basic cards, and sync and backup through your own iCloud, Google Drive or OneDrive.", t.font(14), t.text2)
        page.addArrangedSubview(section("Free", free))

        cards.axis = .horizontal
        cards.spacing = 12
        cards.distribution = .fillEqually
        cards.addArrangedSubview(card("Lifetime", price: "฿790", per: "once", line: "Notebooks sync through your own storage", small: "฿590 in the first 3 months", mine: true))
        cards.addArrangedSubview(card("Yearly", price: "฿499", per: "a year", line: "With 20 GB of Samut cloud", small: "7 days free, then ฿499 a year until cancelled", mine: false))
        cards.addArrangedSubview(card("Monthly", price: "฿59", per: "a month", line: "With 20 GB of Samut cloud", small: "Renews monthly until cancelled", mine: false))
        page.addArrangedSubview(section("Coming prices", cards))
        page.addArrangedSubview(label("Have Lifetime and want Samut cloud too? 20 GB is ฿299 a year.", t.font(14), t.text2))

        // (payments are off: no buy button and no Restore purchase; see SamutPlans.paymentsOn)

        let keep = UIStackView(arrangedSubviews: [
            label("Your notes always stay yours.", t.font(14, .semibold), t.text),
            label("If you stop paying, you can still open and export everything. Samut cloud keeps its copy for 90 days.", t.font(14), t.text2),
        ])
        keep.axis = .vertical
        keep.spacing = 3
        page.addArrangedSubview(boxed(keep, fill: .clear, border: t.separator))

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        page.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(page)
        // as wide as the window allows, up to what reads well
        let wide: NSLayoutConstraint = page.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -44)
        wide.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            page.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 18),
            page.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28),
            page.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            page.widthAnchor.constraint(lessThanOrEqualToConstant: 540),
            wide,
        ])
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // one under the other in a narrow window or with very large text
        let narrow: Bool = view.bounds.width < 480 || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let axis: NSLayoutConstraint.Axis = narrow ? .vertical : .horizontal
        if cards.axis != axis { cards.axis = axis }
    }

    /// text that grows with the iPad's text size
    private func label(_ text: String, _ font: UIFont, _ colour: UIColor) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = UIFontMetrics.default.scaledFont(for: font)
        l.adjustsFontForContentSizeCategory = true
        l.textColor = colour
        l.numberOfLines = 0
        return l
    }

    private func section(_ name: String, _ body: UIView) -> UIView {
        let head = label(name.uppercased(), t.font(11, .semibold), t.text2)
        head.accessibilityLabel = name
        head.accessibilityTraits = .header
        let s = UIStackView(arrangedSubviews: [head, body])
        s.axis = .vertical
        s.spacing = 10
        return s
    }

    private func boxed(_ body: UIView, fill: UIColor, border: UIColor?) -> UIView {
        let box = UIView()
        box.backgroundColor = fill
        box.layer.cornerRadius = t.radius
        box.layer.cornerCurve = .continuous
        if let b = border {
            box.layer.borderWidth = 1
            box.layer.borderColor = b.cgColor
        }
        body.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(body)
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: box.topAnchor, constant: 14), body.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -14),
            body.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16), body.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -16),
        ])
        return box
    }

    private func row(_ symbol: String, _ name: String, _ line: String) -> UIView {
        let iv = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .regular)))
        iv.tintColor = accent
        iv.contentMode = .center
        iv.widthAnchor.constraint(equalToConstant: 34).isActive = true
        iv.setContentHuggingPriority(.required, for: .vertical)
        let words = UIStackView(arrangedSubviews: [label(name, t.font(16, .semibold), t.text), label(line, t.font(13), t.text2)])
        words.axis = .vertical
        words.spacing = 2
        let r = UIStackView(arrangedSubviews: [iv, words])
        r.spacing = 12
        r.alignment = .center
        r.isAccessibilityElement = true
        r.accessibilityLabel = "\(name). \(line)"
        return r
    }

    /// a plan and its price (nothing to tap); yours is marked
    private func card(_ name: String, price: String, per: String, line: String, small: String, mine: Bool) -> UIView {
        let head = label(mine ? "\(name.uppercased())  ✓ YOURS" : name.uppercased(), t.font(11, .semibold), mine ? accent : t.text2)
        let amount = label(price, t.font(32, .bold), t.text)
        let words = UIStackView(arrangedSubviews: [
            head, amount,
            label(per, t.font(14), t.text2),
            label(line, t.font(14, .semibold), t.text),
            label(small, t.font(12), t.text2),
            // (takes the spare height when the other card is taller)
            UIView(),
        ])
        words.axis = .vertical
        words.spacing = 4
        let box = boxed(words, fill: mine ? accent.withAlphaComponent(0.08) : .clear, border: mine ? accent : t.separator)
        if mine { box.layer.borderWidth = 2 }
        box.isAccessibilityElement = true
        box.accessibilityIdentifier = "plans-\(name.lowercased())"
        box.accessibilityLabel = "\(name)\(mine ? ", yours" : ""). \(price) \(per). \(line). \(small)"
        return box
    }
}
