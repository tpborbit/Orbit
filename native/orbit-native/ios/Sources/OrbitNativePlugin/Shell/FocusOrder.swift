import UIKit

/// Ordering in the café and the kitchen: what you'd like, how big (that's how long you focus), how sweet or with what
/// on top, and your name. Every finished session is a stamp; stamps put new things on the menu.
enum FocusOrder {
    struct Item { let id: String; let name: String; let note: String; let unlockAt: Int }
    struct Size { let name: String; let focus: Int; let rest: Int }
    static let sizes: [Size] = [Size(name: "Small", focus: 25, rest: 5), Size(name: "Regular", focus: 50, rest: 10), Size(name: "Large", focus: 75, rest: 15)]
    static let sweetness = ["No sugar", "25%", "50%", "100%"]
    static let toppings = ["Plain", "Sprinkles"]

    static func menu(_ room: FocusRoomKind) -> [Item] {
        if room == .cookie { return CookieKinds.all.map { Item(id: $0.id, name: $0.name, note: "", unlockAt: $0.unlockAt) } }
        return Cafe.drinks.map { Item(id: $0.id, name: $0.label, note: $0.note, unlockAt: Cafe.unlock[$0.id] ?? 0) }
    }
    static func picture(_ room: FocusRoomKind, _ id: String, size: CGFloat, open: Bool = true) -> UIImage {
        room == .cookie ? CookieKinds.image(id, p: open ? 1 : 0, size: size) : CafeCup.image(id, size: size)
    }
    static func chosen(_ room: FocusRoomKind) -> String { room == .cookie ? CookieKinds.chosen : Cafe.drink }
    static func choose(_ room: FocusRoomKind, _ id: String) { if room == .cookie { CookieKinds.chosen = id } else { Cafe.drink = id } }

    private static let d = UserDefaults.standard
    static var sweet: Int {
        get { min(sweetness.count - 1, d.object(forKey: "orbit-order-sweet") as? Int ?? 2) }
        set { d.set(newValue, forKey: "orbit-order-sweet") }
    }
    static var topping: Int {
        get { min(toppings.count - 1, d.integer(forKey: "orbit-order-topping")) }
        set { d.set(newValue, forKey: "orbit-order-topping") }
    }
    /// your orders so far
    static var number: Int { d.integer(forKey: "orbit-order-number") }
    /// the ticket of the order being made: "Order 12 · Thai tea, 25% sweet"
    static func ticket(_ room: FocusRoomKind) -> String { d.string(forKey: "orbit-order-ticket-\(room.rawValue)") ?? "" }

    /// every start in the café or the kitchen is an order (Start alone: the same as last time)
    static func place(_ room: FocusRoomKind) {
        let n = number + 1
        d.set(n, forKey: "orbit-order-number")
        d.set("Order \(n)  ·  \(words(room))", forKey: "orbit-order-ticket-\(room.rawValue)")
    }
    static func words(_ room: FocusRoomKind) -> String {
        let id = chosen(room)
        let name = menu(room).first { $0.id == id }?.name ?? ""
        if room == .cookie { return topping == 0 ? name : "\(name) with \(toppings[topping].lowercased())" }
        let s = sweet
        return s == 0 ? "\(name), no sugar" : "\(name), \(sweetness[s]) sweet"
    }

    static var stamps: Int { CookieKinds.total(OrbitShell.state.sessions) }
    /// what the next stamp brings, in both rooms
    private static var gifts: [(name: String, at: Int)] {
        var out: [(name: String, at: Int)] = []
        for i in menu(.cafe) + menu(.cookie) where i.unlockAt > 0 { out.append((name: i.name, at: i.unlockAt)) }
        return out.sorted { $0.at < $1.at }
    }
    static var nextGift: (name: String, more: Int)? {
        let n = stamps
        return gifts.first { $0.at > n }.map { (name: $0.name, more: $0.at - n) }
    }
    /// the stamp just earned put this on the menu
    static var newGift: String? {
        let n = stamps
        let l = gifts.filter { $0.at == n }.map { $0.name }
        return l.isEmpty ? nil : l.joined(separator: " and ")
    }
    /// how often you've had each one
    static func had(_ room: FocusRoomKind) -> [String: Int] {
        var out: [String: Int] = [:]
        if room == .cookie { for k in CookieKinds.baked.values { out[k, default: 0] += 1 } }
        else {
            for x in OrbitShell.state.sessions where x.str("status") == "completed" {
                let id = x.str("drink")
                if !id.isEmpty { out[id, default: 0] += 1 }
            }
        }
        return out
    }
    /// days in a row with a finished session, today or up to yesterday
    static func streak(_ sessions: [[String: Any]]) -> Int {
        var days = Set<String>()
        for x in sessions where x.str("mode") == "focus" && x.str("status") == "completed" { days.insert(x.str("date")) }
        let cal = Calendar.current
        var day = Date()
        if !days.contains(ShellDates.key(day)) { day = cal.date(byAdding: .day, value: -1, to: day) ?? day }
        var n = 0
        while days.contains(ShellDates.key(day)) {
            n += 1
            day = cal.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return n
    }
}

/// the counter: the menu, the size, the extras and the stamp card
final class FocusOrderController: UIViewController {
    struct Order { let noLimit: Bool; let focus: Int; let rest: Int }
    private let room: FocusRoomKind
    private let theme: ShellTheme
    private let place: (Order) -> Void
    private var pick: String
    private var size: Int // 0…2 the sizes, 3 no limit, 4 your own
    private let own: (focus: Int, rest: Int)
    private let column = UIStackView()
    private var tiles: [String: FocusOrderTile] = [:]
    private let button = UIButton(configuration: .filled())
    private let ticket = UILabel()
    private let name = UITextField()

    init(room: FocusRoomKind, theme: ShellTheme, focus: Int, rest: Int, noLimit: Bool, place: @escaping (Order) -> Void) {
        self.room = room
        self.theme = theme
        self.place = place
        pick = FocusOrder.chosen(room)
        own = (focus: focus, rest: rest)
        let known = FocusOrder.sizes.firstIndex { $0.focus == focus && $0.rest == rest }
        size = noLimit ? 3 : known ?? 4
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .formSheet
        preferredContentSize = CGSize(width: 600, height: room == .cookie ? 680 : 860)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func label(_ text: String, _ font: UIFont, _ color: UIColor) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = font
        l.textColor = color
        l.numberOfLines = 0
        return l
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = theme.dark ? .dark : .light
        view.backgroundColor = theme.bg.withAlphaComponent(1)
        view.accessibilityIdentifier = "focus-order"
        let ink = theme.paper ? theme.pInk : theme.text
        let title = label(room == .cookie ? "What shall we bake?" : "What can we get you?", theme.paper ? theme.paperTitle(28) : theme.title(24), theme.dark ? theme.text : ink)
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        close.tintColor = theme.text2.withAlphaComponent(0.5)
        close.accessibilityLabel = "Close"
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        close.setContentHuggingPriority(.required, for: .horizontal)
        let head = UIStackView(arrangedSubviews: [title, close])
        head.alignment = .center

        column.axis = .vertical
        column.spacing = 10
        column.addArrangedSubview(head)
        column.addArrangedSubview(grid())
        column.addArrangedSubview(heading("Size, and how long you focus"))
        column.addArrangedSubview(sizes())
        if room == .cookie {
            column.addArrangedSubview(heading("On top"))
            column.addArrangedSubview(choice(FocusOrder.toppings, FocusOrder.topping) { FocusOrder.topping = $0 })
        } else {
            column.addArrangedSubview(heading("Sweetness"))
            column.addArrangedSubview(choice(FocusOrder.sweetness, FocusOrder.sweet) { FocusOrder.sweet = $0 })
            column.addArrangedSubview(heading("Name on the cup"))
            name.text = Cafe.name
            name.placeholder = "Your name"
            name.borderStyle = .roundedRect
            name.font = theme.font(16)
            name.returnKeyType = .done
            name.addAction(UIAction { [weak self] _ in self?.show() }, for: .editingChanged)
            name.addAction(UIAction { [weak self] _ in self?.name.resignFirstResponder() }, for: .primaryActionTriggered)
            name.heightAnchor.constraint(equalToConstant: 42).isActive = true
            column.addArrangedSubview(name)
        }
        column.addArrangedSubview(stampCard())

        ticket.font = theme.font(14, .medium)
        ticket.textColor = theme.text2
        ticket.textAlignment = .center
        ticket.numberOfLines = 2
        button.accessibilityIdentifier = "focus-order-place"
        button.addAction(UIAction { [weak self] _ in self?.order() }, for: .touchUpInside)
        button.heightAnchor.constraint(equalToConstant: 54).isActive = true
        OrbitMotion.press(button, to: 0.97)
        let bottom = UIStackView(arrangedSubviews: [ticket, button])
        bottom.axis = .vertical
        bottom.spacing = 8

        let sc = UIScrollView()
        sc.keyboardDismissMode = .interactive
        for v in [sc, bottom] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        column.translatesAutoresizingMaskIntoConstraints = false
        sc.addSubview(column)
        NSLayoutConstraint.activate([
            sc.topAnchor.constraint(equalTo: view.topAnchor), sc.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sc.trailingAnchor.constraint(equalTo: view.trailingAnchor), sc.bottomAnchor.constraint(equalTo: bottom.topAnchor, constant: -8),
            column.topAnchor.constraint(equalTo: sc.contentLayoutGuide.topAnchor, constant: 22), column.bottomAnchor.constraint(equalTo: sc.contentLayoutGuide.bottomAnchor, constant: -10),
            column.leadingAnchor.constraint(equalTo: sc.frameLayoutGuide.leadingAnchor, constant: 24), column.trailingAnchor.constraint(equalTo: sc.frameLayoutGuide.trailingAnchor, constant: -24),
            bottom.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24), bottom.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            bottom.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -18),
        ])
        show()
    }

    private func heading(_ s: String) -> UIView {
        let l = label(s, theme.font(14, .semibold), theme.text2)
        return l
    }

    private func grid() -> UIView {
        let items = FocusOrder.menu(room)
        let had = FocusOrder.had(room), stamps = FocusOrder.stamps
        let across = 4
        let g = UIStackView()
        g.axis = .vertical
        g.spacing = 10
        var i = 0
        while i < items.count {
            let r = UIStackView()
            r.spacing = 10
            r.distribution = .fillEqually
            for k in i..<(i + across) {
                guard k < items.count else { r.addArrangedSubview(UIView()); continue }
                let x = items[k]
                let open = stamps >= x.unlockAt
                let n = had[x.id] ?? 0
                let more = x.unlockAt - stamps
                let words = !open ? "\(more) more stamp\(more == 1 ? "" : "s")" : n > 0 ? "Had \(n)×" : x.note.isEmpty ? "New to you" : x.note
                let tile = FocusOrderTile(picture: FocusOrder.picture(room, x.id, size: 72, open: open), name: x.name, words: words, open: open, theme: theme)
                tile.accessibilityIdentifier = "focus-order-\(x.id)"
                tile.addAction(UIAction { [weak self] _ in
                    self?.pick = x.id
                    self?.show()
                }, for: .touchUpInside)
                tiles[x.id] = tile
                r.addArrangedSubview(tile)
            }
            g.addArrangedSubview(r)
            i += across
        }
        return g
    }

    private func choice(_ items: [String], _ now: Int, _ set: @escaping (Int) -> Void) -> UIView {
        let s = UISegmentedControl(items: items)
        s.selectedSegmentIndex = now
        s.heightAnchor.constraint(equalToConstant: 38).isActive = true
        s.setTitleTextAttributes([.font: theme.font(14, .medium)], for: .normal)
        s.addAction(UIAction { [weak self, weak s] _ in
            set(s?.selectedSegmentIndex ?? now)
            self?.show()
        }, for: .valueChanged)
        return s
    }

    private func sizes() -> UIView {
        var items = FocusOrder.sizes.map { "\($0.name) · \($0.focus) min" }
        items.append("No limit")
        if size == 4 { items.append("Yours · \(own.focus) min") }
        return choice(items, size) { [weak self] i in self?.size = i }
    }

    /// ten places; what the next ones bring
    private func stampCard() -> UIView {
        let n = FocusOrder.stamps
        let filled = n == 0 ? 0 : (n - 1) % 10 + 1
        let dots = UIStackView()
        dots.spacing = 8
        dots.distribution = .equalSpacing
        for i in 0..<10 {
            let v = UIImageView(image: UIImage(systemName: i < filled ? (room == .cookie ? "heart.circle.fill" : "cup.and.saucer.fill") : "circle.dashed", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)))
            v.tintColor = i < filled ? FocusScenes.hx(0xC9693F) : theme.text2.withAlphaComponent(0.35)
            v.contentMode = .center
            v.widthAnchor.constraint(equalToConstant: 32).isActive = true
            v.heightAnchor.constraint(equalToConstant: 28).isActive = true
            dots.addArrangedSubview(v)
        }
        var words = n == 0 ? "Finish a session to get your first stamp." : "\(n) stamp\(n == 1 ? "" : "s") so far."
        if let g = FocusOrder.nextGift { words += " \(g.name) in \(g.more) more." }
        let l = label(words, theme.font(14), theme.text2)
        let col = UIStackView(arrangedSubviews: [label("Stamp card", theme.font(14, .semibold), theme.text), dots, l])
        col.axis = .vertical
        col.spacing = 8
        col.isLayoutMarginsRelativeArrangement = true
        col.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)
        col.backgroundColor = theme.text.withAlphaComponent(0.05)
        col.layer.cornerRadius = 14
        col.isAccessibilityElement = true
        col.accessibilityLabel = "Stamp card. " + words
        return col
    }

    private var minutes: (focus: Int, rest: Int) {
        if size < FocusOrder.sizes.count { return (focus: FocusOrder.sizes[size].focus, rest: FocusOrder.sizes[size].rest) }
        return own
    }

    private func show() {
        for (id, t) in tiles { t.choose(id == pick) }
        FocusOrder.choose(room, pick)
        let who = (name.text ?? "").trimmingCharacters(in: .whitespaces)
        ticket.text = "Order \(FocusOrder.number + 1)  ·  \(FocusOrder.words(room))" + (who.isEmpty || room == .cookie ? "" : "  ·  for \(who)")
        var c = button.configuration ?? .filled()
        var a = AttributedString(size == 3 ? "Order and start" : "Order and start  ·  \(minutes.focus) min")
        a.font = theme.font(17, .semibold)
        c.attributedTitle = a
        c.cornerStyle = .capsule
        c.baseBackgroundColor = theme.accent
        c.baseForegroundColor = theme.onAccent
        button.configuration = c
    }

    func order() {
        if room == .cafe { Cafe.name = (name.text ?? "").trimmingCharacters(in: .whitespaces) }
        let o = Order(noLimit: size == 3, focus: minutes.focus, rest: minutes.rest)
        let done = place
        dismiss(animated: true) { done(o) }
    }
}

/// one thing on the menu
final class FocusOrderTile: UIControl {
    private let theme: ShellTheme

    init(picture: UIImage, name: String, words: String, open: Bool, theme: ShellTheme) {
        self.theme = theme
        super.init(frame: .zero)
        let iv = UIImageView(image: picture)
        iv.contentMode = .scaleAspectFit
        iv.heightAnchor.constraint(equalToConstant: 72).isActive = true
        let n = UILabel()
        n.text = name
        n.font = theme.font(14, .semibold)
        n.textColor = theme.text
        n.textAlignment = .center
        n.adjustsFontSizeToFitWidth = true
        n.minimumScaleFactor = 0.75
        let w = UILabel()
        w.text = words
        w.font = theme.font(12)
        w.textColor = theme.text2
        w.textAlignment = .center
        w.adjustsFontSizeToFitWidth = true
        w.minimumScaleFactor = 0.8
        let s = UIStackView(arrangedSubviews: [iv, n, w])
        s.axis = .vertical
        s.spacing = 2
        s.isUserInteractionEnabled = false
        s.translatesAutoresizingMaskIntoConstraints = false
        addSubview(s)
        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: topAnchor, constant: 8), s.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
            s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6), s.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
        ])
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        layer.borderWidth = 2
        isEnabled = open
        alpha = open ? 1 : 0.5
        isAccessibilityElement = true
        accessibilityTraits = open ? .button : [.button, .notEnabled]
        accessibilityLabel = "\(name), \(words)"
        OrbitMotion.press(self, to: 0.95)
        choose(false)
    }
    required init?(coder: NSCoder) { fatalError() }

    func choose(_ on: Bool) {
        backgroundColor = on ? theme.accentSoft : theme.text.withAlphaComponent(0.05)
        layer.borderColor = (on ? theme.accent : .clear).cgColor
        if isEnabled { accessibilityTraits = on ? [.button, .selected] : .button }
    }
}
