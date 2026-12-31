import UIKit

/// "Choose 3 notebooks to write in": covers and titles with ticks, after a plan has ended (SamutPlanEnd.swift)
final class SamutChooseController: UIViewController {
    private let list: [SamutPlan.Notebook]
    private var picked: Set<String>
    /// chosen before and not to be taken away yet
    private let fixed: Set<String>
    private var rows: [ChooseRow] = []
    private let count = UILabel()

    private var t: ShellTheme { OrbitShell.state.theme }
    private var accent: UIColor { t.paper ? (t.dark ? t.pInk : t.pDark) : t.accentText }

    static func show(from root: ShellRootView) {
        var top = root.host
        while let p = top?.presentedViewController, !p.isBeingDismissed { top = p }
        // (two taps, one sheet)
        if (top as? UINavigationController)?.viewControllers.first is SamutChooseController { return }
        let nav = UINavigationController(rootViewController: SamutChooseController())
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 560, height: 760)
        root.present(nav)
    }

    init() {
        list = SamutPlan.notebookList
        let chosen: Set<String> = SamutPlan.chosenAt == nil ? [] : Set(SamutPlan.kept(in: list))
        picked = chosen
        fixed = SamutPlan.nextChange == nil ? [] : chosen
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "plan-choose"
        view.backgroundColor = t.paper ? (t.dark ? UIColor(white: 0.13, alpha: 1) : UIColor(red: 0.98, green: 0.973, blue: 0.957, alpha: 1)) : .systemBackground
        let later = UIBarButtonItem(title: "Not now", primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        later.accessibilityIdentifier = "choose-later"
        navigationItem.leftBarButtonItem = later
        let done = UIBarButtonItem(title: "Done", primaryAction: UIAction { [weak self] _ in self?.finish() })
        done.accessibilityIdentifier = "choose-done"
        navigationItem.rightBarButtonItem = done

        let page = UIStackView()
        page.axis = .vertical
        page.spacing = 10
        let head = label("Choose \(SamutPlan.notebooks) notebooks to write in", t.paper ? t.paperTitle(30) : t.title(27), t.paper ? t.pInk : t.text)
        head.textAlignment = .center
        head.accessibilityTraits = .header
        page.addArrangedSubview(head)
        let why = label("Your plan has ended. The other notebooks stay here to read and export. Nothing is deleted.", t.font(15), t.text2)
        why.textAlignment = .center
        page.addArrangedSubview(why)
        let again = SamutPlan.nextChange.map { "You can swap a chosen one again on \(ShellDates.fmt($0, "d MMMM"))." } ?? "You can change your choice once every 30 days."
        let rule = label(again, t.font(13), t.text2)
        rule.textAlignment = .center
        page.addArrangedSubview(rule)
        count.font = t.font(14, .semibold)
        count.textColor = accent
        count.textAlignment = .center
        count.numberOfLines = 0
        page.addArrangedSubview(count)
        for n in list {
            let cover: UIImage? = n.doc.flatMap { OrbitShell.root?.notebooks.cover($0) }
            let row = ChooseRow(theme: t, accent: accent, title: n.title.isEmpty ? "Untitled" : n.title, cover: cover, board: n.doc == nil)
            let id = n.id
            row.addAction(UIAction { [weak self] _ in self?.tap(id) }, for: .touchUpInside)
            rows.append(row)
            page.addArrangedSubview(row)
        }
        var c = UIButton.Configuration.tinted()
        c.title = "See plans"
        c.cornerStyle = .large
        c.baseBackgroundColor = accent
        c.baseForegroundColor = accent
        let plans = UIButton(configuration: c, primaryAction: UIAction { [weak self] _ in self?.seePlans() })
        plans.accessibilityIdentifier = "choose-plans"
        plans.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        page.addArrangedSubview(plans)

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        page.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(page)
        let wide: NSLayoutConstraint = page.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -44)
        wide.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            page.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            page.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -28),
            page.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            page.widthAnchor.constraint(lessThanOrEqualToConstant: 520), wide,
        ])
        mark()
    }

    private func tap(_ id: String) {
        if picked.contains(id) {
            if fixed.contains(id) { return }
            picked.remove(id)
        } else if picked.count < SamutPlan.notebooks {
            picked.insert(id)
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            count.text = "Up to \(SamutPlan.notebooks). Untick one first."
            UIAccessibility.post(notification: .announcement, argument: count.text)
            return
        }
        mark()
    }

    private func mark() {
        for (row, n) in zip(rows, list) { row.mark(picked.contains(n.id), fixed: fixed.contains(n.id)) }
        count.text = "\(picked.count) of \(SamutPlan.notebooks) chosen"
        navigationItem.rightBarButtonItem?.isEnabled = !picked.isEmpty && picked.count <= SamutPlan.notebooks
    }

    private func finish() {
        // (in the list's order: the same choice is stored the same way)
        SamutPlan.choose(list.map { $0.id }.filter { picked.contains($0) })
        dismiss(animated: true)
    }

    private func seePlans() {
        let root = OrbitShell.root
        dismiss(animated: true) { if let r = root { SamutPlans.show(from: r) } }
    }

    private func label(_ s: String, _ f: UIFont, _ c: UIColor) -> UILabel {
        let l = UILabel()
        l.text = s
        l.font = UIFontMetrics.default.scaledFont(for: f)
        l.adjustsFontForContentSizeCategory = true
        l.textColor = c
        l.numberOfLines = 0
        return l
    }
}

/// one notebook: its cover, its name, a tick
private final class ChooseRow: UIControl {
    private let tick = UIImageView()
    private let t: ShellTheme, accent: UIColor

    init(theme: ShellTheme, accent: UIColor, title: String, cover: UIImage?, board: Bool) {
        t = theme
        self.accent = accent
        super.init(frame: .zero)
        layer.cornerRadius = t.radius
        layer.cornerCurve = .continuous
        let picture = UIImageView(image: cover ?? UIImage(systemName: board ? "rectangle.on.rectangle" : "book.closed"))
        picture.contentMode = cover == nil ? .center : .scaleAspectFill
        picture.tintColor = t.text2
        picture.clipsToBounds = true
        picture.layer.cornerRadius = 5
        picture.layer.borderWidth = 0.5
        picture.layer.borderColor = t.separator.cgColor
        picture.widthAnchor.constraint(equalToConstant: 44).isActive = true
        picture.heightAnchor.constraint(equalToConstant: 58).isActive = true
        let name = UILabel()
        name.text = title
        name.font = t.font(16, .semibold)
        name.textColor = t.text
        name.numberOfLines = 2
        tick.contentMode = .center
        tick.widthAnchor.constraint(equalToConstant: 28).isActive = true
        let all = UIStackView(arrangedSubviews: [picture, name, tick])
        all.spacing = 14
        all.alignment = .center
        all.isUserInteractionEnabled = false
        all.translatesAutoresizingMaskIntoConstraints = false
        addSubview(all)
        NSLayoutConstraint.activate([
            all.topAnchor.constraint(equalTo: topAnchor, constant: 8), all.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            all.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10), all.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
        ])
        isAccessibilityElement = true
        accessibilityLabel = title
        mark(false, fixed: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    func mark(_ on: Bool, fixed: Bool) {
        layer.borderWidth = on ? 2 : 1
        layer.borderColor = (on ? accent : t.separator).cgColor
        backgroundColor = on ? accent.withAlphaComponent(0.07) : .clear
        tick.image = UIImage(systemName: on ? "checkmark.circle.fill" : "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22))
        tick.tintColor = on ? accent : t.text3
        tick.alpha = fixed ? 0.5 : 1
        accessibilityTraits = on ? [.button, .selected] : .button
    }
}
