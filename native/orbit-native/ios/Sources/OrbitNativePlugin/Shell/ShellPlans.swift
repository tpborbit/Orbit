import SafariServices
import StoreKit
import UIKit

enum SamutPlans {
    static let site = "https://orbit-app-pb-e2c0.vercel.app"
    static var terms: URL { URL(string: site + "/terms.html")! }
    static var privacy: URL { URL(string: site + "/privacy.html")! }

    /// the plans, about the thing that was tapped (.plan: from Settings)
    static func show(from root: ShellRootView, about: SamutPlan.Thing = .plan) {
        var top = root.host
        while let p = top?.presentedViewController, !p.isBeingDismissed { top = p }
        // (two taps, one sheet)
        if (top as? UINavigationController)?.viewControllers.first is ShellPlansController { return }
        let nav = UINavigationController(rootViewController: ShellPlansController(about: about))
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 560, height: 760)
        root.present(nav)
    }
}

/// What a plan costs and gives, with one button. Yearly is chosen first. Everything about renewing is said beside the
/// button (the App Store's rule, and fair).
final class ShellPlansController: UIViewController {
    private let about: SamutPlan.Thing
    private let page = UIStackView()
    private var chosen = SamutStore.Item.yearly
    private var cards: [SamutStore.Item: PlanCard] = [:]
    private let go = UIButton(configuration: .filled())
    private let fine = UILabel()
    private let note = UILabel()
    private var trial = 0
    private var busy = false

    private var t: ShellTheme { OrbitShell.state.theme }
    private var accent: UIColor { t.paper ? (t.dark ? t.pInk : t.pDark) : t.accentText }

    init(about: SamutPlan.Thing) { self.about = about; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "plans"
        view.backgroundColor = t.paper ? (t.dark ? UIColor(white: 0.13, alpha: 1) : UIColor(red: 0.98, green: 0.973, blue: 0.957, alpha: 1)) : .systemBackground
        let done = UIBarButtonItem(title: about == .plan ? "Done" : "Not now", primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        done.accessibilityIdentifier = "plans-close"
        navigationItem.leftBarButtonItem = done
        page.axis = .vertical
        page.spacing = 18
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
        NotificationCenter.default.addObserver(self, selector: #selector(redraw), name: SamutStore.changed, object: nil)
        redraw()
        Task { [weak self] in
            await SamutStore.shared.loadProducts()
            let days = await SamutStore.shared.trialDays(.yearly)
            self?.trial = days
            self?.redraw()
        }
    }

    /// has everything already: nothing to sell, except room in the cloud to an owner of Lifetime
    private var owns: Bool { SamutPlan.paying || (SamutPlan.tester && !SamutPlan.tryFree) }

    @objc private func redraw() {
        page.arrangedSubviews.forEach { $0.removeFromSuperview() }
        cards = [:]
        let icon = UIImageView(image: UIImage(systemName: about.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .regular)))
        icon.tintColor = accent
        icon.contentMode = .center
        icon.heightAnchor.constraint(equalToConstant: 42).isActive = true
        page.addArrangedSubview(icon)
        page.setCustomSpacing(8, after: icon)
        let head = label(about.title, t.paper ? t.paperTitle(30) : t.title(27), t.paper ? t.pInk : t.text, centre: true)
        head.accessibilityTraits = .header
        head.accessibilityIdentifier = "plans-title"
        page.addArrangedSubview(head)
        page.setCustomSpacing(6, after: head)
        page.addArrangedSubview(label(owns ? "You have \(SamutPlan.name)." : about.why, t.font(15), t.text2, centre: true))
        // Samut cloud ran out: how long the notebooks there are kept
        if let until = SamutCloudEnd.keptUntil, until > Date() {
            let l = label("Your notebooks in Samut cloud are kept until \(ShellDates.fmt(until, "d MMMM yyyy")).", t.font(13), t.text2, centre: true)
            l.accessibilityIdentifier = "plans-cloud-kept"
            page.addArrangedSubview(l)
        }
        if SamutPlan.writingLimited && SamutPlan.notebookList.count > SamutPlan.notebooks {
            let b = plain("Choose notebooks") { [weak self] in
                let root = OrbitShell.root
                self?.dismiss(animated: true) { if let r = root { SamutChooseController.show(from: r) } }
            }
            b.accessibilityIdentifier = "plans-choose"
            page.addArrangedSubview(b)
        }

        if owns { yours() } else { offer() }

        let links = UIStackView()
        links.distribution = .fillEqually
        for (name, id, run) in [("Restore purchase", "plans-restore", { [weak self] in self?.restore() }), ("Terms", "plans-terms", { [weak self] in self?.open(SamutPlans.terms) }),
                                ("Privacy", "plans-privacy", { [weak self] in self?.open(SamutPlans.privacy) })] as [(String, String, () -> Void)] {
            let b = UIButton(type: .system)
            b.setTitle(name, for: .normal)
            b.titleLabel?.font = t.font(13)
            b.tintColor = t.text2
            b.accessibilityIdentifier = id
            b.addAction(UIAction { _ in run() }, for: .touchUpInside)
            links.addArrangedSubview(b)
        }
        page.addArrangedSubview(links)
        if OrbitShell.state.account.bool("admin") || SamutPlan.tester || SamutPlan.tryFree { page.addArrangedSubview(tryIt()) }
    }

    private func offer() {
        for (i, name, per, line) in [(SamutStore.Item.yearly, "Yearly", "a year", "Everything, and 20 GB in Samut’s cloud"),
                                     (.monthly, "Monthly", "a month", "Everything, and 20 GB in Samut’s cloud"),
                                     (.lifetime, "Lifetime", "once", "Everything. Notebooks sync by your own iCloud")] {
            let c = PlanCard(theme: t, accent: accent)
            c.set(name: name, price: SamutStore.shared.price(i), per: per, line: line, badge: i == .yearly && trial > 0 ? "\(trial) days free" : nil)
            c.accessibilityIdentifier = "plans-" + name.lowercased()
            c.addAction(UIAction { [weak self] _ in self?.chosen = i; self?.mark() }, for: .touchUpInside)
            cards[i] = c
            page.addArrangedSubview(c)
            page.setCustomSpacing(10, after: c)
        }
        note.numberOfLines = 0
        note.font = t.font(14)
        note.textAlignment = .center
        note.isHidden = true
        page.addArrangedSubview(note)
        button()
        fine.numberOfLines = 0
        fine.font = t.font(12)
        fine.textColor = t.text2
        fine.textAlignment = .center
        page.addArrangedSubview(fine)
        page.setCustomSpacing(8, after: go)
        mark()
        let rows: [(String, String)] = [("books.vertical", "Unlimited notebooks and pages"), ("signature", "My handwriting, also as a font for other apps"), ("eye.slash", "Handouts and practice sheets"), ("rectangle.on.rectangle.angled", "All your Anki decks"),
                                        ("text.quote", "Long recordings, written out"), ("cup.and.saucer", "Cookie oven and Café"), ("square.grid.2x2", "Every pet, widget and your own tapes")]
        let list = UIStackView(arrangedSubviews: rows.map { row($0.0, $0.1) })
        list.axis = .vertical
        list.spacing = 9
        page.addArrangedSubview(boxed(list))
        page.addArrangedSubview(label("If you stop, everything you wrote stays yours to open and export.", t.font(13), t.text2, centre: true))
    }

    private func yours() {
        let own = SamutStore.owned
        if own.contains(.yearly) || own.contains(.monthly) {
            let b = plain("Manage or cancel") { [weak self] in self?.manage() }
            b.accessibilityIdentifier = "plans-manage"
            page.addArrangedSubview(b)
            return
        }
        if own.contains(.cloud) {
            page.addArrangedSubview(label("With 20 GB in Samut’s cloud.", t.font(14), t.text2, centre: true))
            page.addArrangedSubview(plain("Manage or cancel") { [weak self] in self?.manage() })
            return
        }
        guard own.contains(.lifetime) else {
            page.addArrangedSubview(label("It’s a thank-you for testing Samut, with a year of 20 GB in its cloud.", t.font(14), t.text2, centre: true))
            return
        }
        // Lifetime, without the cloud
        let c = PlanCard(theme: t, accent: accent)
        c.set(name: "Samut cloud", price: SamutStore.shared.price(.cloud), per: "a year", line: "20 GB, for your notebooks on every device", badge: nil)
        c.isUserInteractionEnabled = false
        chosen = .cloud
        cards[.cloud] = c
        page.addArrangedSubview(c)
        note.numberOfLines = 0
        note.font = t.font(14)
        note.textAlignment = .center
        note.isHidden = true
        page.addArrangedSubview(note)
        button()
        fine.numberOfLines = 0
        fine.font = t.font(12)
        fine.textColor = t.text2
        fine.textAlignment = .center
        page.addArrangedSubview(fine)
        mark()
    }

    private func button() {
        go.configuration?.cornerStyle = .large
        go.configuration?.baseBackgroundColor = accent
        go.configuration?.baseForegroundColor = t.paper && t.dark ? UIColor(white: 0.1, alpha: 1) : .white
        go.accessibilityIdentifier = "plans-buy"
        go.removeTarget(nil, action: nil, for: .allEvents)
        go.addTarget(self, action: #selector(buy), for: .touchUpInside)
        if go.constraints.isEmpty { go.heightAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true }
        page.addArrangedSubview(go)
    }

    /// what is chosen, and exactly what will be charged
    private func mark() {
        cards.forEach { $1.isSelected = $0 == chosen }
        let price = SamutStore.shared.price(chosen)
        var title = "", words = ""
        switch chosen {
        case .yearly:
            title = trial > 0 ? "Start \(trial) days free" : "Get Yearly"
            words = (trial > 0 ? "\(trial) days free, then \(price) a year. " : "\(price) a year. ") + "Renews by itself until you cancel, at the latest 24 hours before it ends, in Settings › Apple Account › Subscriptions."
        case .monthly:
            title = "Get Monthly"
            words = "\(price) a month. Renews by itself until you cancel, at the latest 24 hours before it ends, in Settings › Apple Account › Subscriptions."
        case .lifetime:
            title = "Get Lifetime"
            words = "\(price), paid once. No subscription."
        case .cloud:
            title = "Add Samut cloud"
            words = "\(price) a year. Renews by itself until you cancel, at the latest 24 hours before it ends, in Settings › Apple Account › Subscriptions."
        }
        go.configuration?.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: t.font(17, .semibold)]))
        fine.text = words
    }

    private func say(_ s: String, bad: Bool = false) {
        note.text = s
        note.textColor = bad ? .systemRed : accent
        note.isHidden = s.isEmpty
        if !s.isEmpty { UIAccessibility.post(notification: .announcement, argument: s) }
    }

    private func working(_ on: Bool) {
        busy = on
        go.configuration?.showsActivityIndicator = on
        go.isEnabled = !on
        isModalInPresentation = on
    }

    @objc private func buy() {
        guard !busy else { return }
        working(true)
        say("")
        let item = chosen
        Task { [weak self] in
            let r = await SamutStore.shared.buy(item)
            guard let self = self else { return }
            self.working(false)
            switch r {
            case .bought: self.dismiss(animated: true) { OrbitShell.root?.toast("Thank you! Everything is open.") }
            case .waiting: self.say("Waiting for approval. It opens by itself when the App Store says yes.")
            case .cancelled: break
            case .failed(let why): self.say(why, bad: true)
            }
        }
    }

    private func restore() {
        guard !busy else { return }
        working(true)
        Task { [weak self] in
            let any = await SamutStore.shared.restore()
            guard let self = self else { return }
            self.working(false)
            if any { self.redraw(); OrbitShell.root?.toast("Your plan is back") } else {
                let a = UIAlertController(title: "Nothing to restore", message: "No plan was found for the Apple Account of this \(OrbitDevice.name). If you bought one with another Apple Account, sign in to that one in the Settings app first.", preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(a, animated: true)
            }
        }
    }

    private func manage() {
        guard let s = view.window?.windowScene else { return }
        Task { try? await AppStore.showManageSubscriptions(in: s); await SamutStore.shared.refresh() }
    }

    private func open(_ u: URL) { present(SFSafariViewController(url: u), animated: true) }

    /// for the owner and testers: how it is for someone new (only on this device)
    private func tryIt() -> UIView {
        let sw = UISwitch()
        sw.isOn = SamutPlan.tryFree
        sw.onTintColor = accent
        sw.accessibilityIdentifier = "plans-try-free"
        sw.accessibilityLabel = "Try as a Free user"
        sw.addAction(UIAction { [weak sw] _ in SamutPlan.forgetTries(); SamutPlan.forgetChoice(); SamutPlan.tryFree = sw?.isOn ?? false }, for: .valueChanged)
        let words = UIStackView(arrangedSubviews: [label("Try as a Free user", t.font(15, .semibold), t.text), label("Only on this \(OrbitDevice.name). Your notes stay as they are.", t.font(12), t.text2)])
        words.axis = .vertical
        words.spacing = 2
        let r = UIStackView(arrangedSubviews: [words, sw])
        r.alignment = .center
        r.spacing = 12
        return boxed(r)
    }

    // MARK: pieces

    private func label(_ s: String, _ f: UIFont, _ c: UIColor, centre: Bool = false) -> UILabel {
        let l = UILabel()
        l.text = s
        l.font = UIFontMetrics.default.scaledFont(for: f)
        l.adjustsFontForContentSizeCategory = true
        l.textColor = c
        l.numberOfLines = 0
        l.textAlignment = centre ? .center : .natural
        return l
    }

    private func plain(_ s: String, _ run: @escaping () -> Void) -> UIButton {
        var c = UIButton.Configuration.tinted()
        c.title = s
        c.cornerStyle = .large
        c.baseBackgroundColor = accent
        c.baseForegroundColor = accent
        let b = UIButton(configuration: c, primaryAction: UIAction { _ in run() })
        b.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        return b
    }

    private func row(_ symbol: String, _ words: String) -> UIView {
        let iv = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)))
        iv.tintColor = accent
        iv.contentMode = .center
        iv.widthAnchor.constraint(equalToConstant: 28).isActive = true
        let r = UIStackView(arrangedSubviews: [iv, label(words, t.font(15), t.text)])
        r.spacing = 10
        r.alignment = .center
        return r
    }

    private func boxed(_ body: UIView) -> UIView {
        let box = UIView()
        box.layer.cornerRadius = t.radius
        box.layer.cornerCurve = .continuous
        box.layer.borderWidth = 1
        box.layer.borderColor = t.separator.cgColor
        body.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(body)
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: box.topAnchor, constant: 14), body.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -14),
            body.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16), body.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -16),
        ])
        return box
    }
}

/// one plan: tap to choose it
private final class PlanCard: UIControl {
    private let ring = UIImageView(), name = UILabel(), line = UILabel(), price = UILabel(), per = UILabel(), badge = UILabel()
    private let t: ShellTheme, accent: UIColor

    init(theme: ShellTheme, accent: UIColor) {
        t = theme
        self.accent = accent
        super.init(frame: .zero)
        layer.cornerRadius = t.radius
        layer.cornerCurve = .continuous
        name.font = t.font(17, .semibold)
        line.font = t.font(13)
        line.numberOfLines = 0
        price.font = t.font(20, .bold)
        per.font = t.font(12)
        badge.font = t.font(12, .semibold)
        name.textColor = t.text
        price.textColor = t.text
        line.textColor = t.text2
        per.textColor = t.text2
        badge.textColor = accent
        price.textAlignment = .right
        per.textAlignment = .right
        let top = UIStackView(arrangedSubviews: [name, badge, UIView()])
        top.spacing = 8
        let words = UIStackView(arrangedSubviews: [top, line])
        words.axis = .vertical
        words.spacing = 2
        let cost = UIStackView(arrangedSubviews: [price, per])
        cost.axis = .vertical
        [price, per].forEach { $0.setContentCompressionResistancePriority(.required, for: .horizontal); $0.setContentHuggingPriority(.defaultHigh, for: .horizontal) }
        ring.widthAnchor.constraint(equalToConstant: 24).isActive = true
        ring.contentMode = .center
        let all = UIStackView(arrangedSubviews: [ring, words, cost])
        all.spacing = 12
        all.alignment = .center
        all.isUserInteractionEnabled = false
        all.translatesAutoresizingMaskIntoConstraints = false
        addSubview(all)
        NSLayoutConstraint.activate([
            all.topAnchor.constraint(equalTo: topAnchor, constant: 13), all.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -13),
            all.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), all.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])
        isAccessibilityElement = true
        look()
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(name n: String, price p: String, per w: String, line l: String, badge b: String?) {
        name.text = n
        price.text = p
        per.text = w
        line.text = l
        badge.text = b
        badge.isHidden = b == nil
        accessibilityLabel = [n, b ?? "", "\(p) \(w)", l].filter { !$0.isEmpty }.joined(separator: ". ")
    }

    override var isSelected: Bool { didSet { look() } }
    private func look() {
        layer.borderWidth = isSelected ? 2 : 1
        layer.borderColor = (isSelected ? accent : t.separator).cgColor
        backgroundColor = isSelected ? accent.withAlphaComponent(0.07) : .clear
        ring.image = UIImage(systemName: isSelected ? "checkmark.circle.fill" : "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20))
        ring.tintColor = isSelected ? accent : t.text3
        accessibilityTraits = isSelected ? [.button, .selected] : .button
    }
}
