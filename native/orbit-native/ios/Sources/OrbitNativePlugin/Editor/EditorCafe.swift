import UIKit

// Café mode, translated from the web (CafeMode.tsx). The artwork is the web's own drawings (art.tsx) as
// pictures; the timer, sessions, sounds and music stay the web app's.

/// who the Café works for: a notebook's focus panel, or the Focus page (Shell/ShellCafe.swift)
protocol CafeHost: AnyObject {
    /// { action: start | finish | did-it | next | break | leave | ambience | room | cup, … }
    func cafeSend(_ d: [String: Any])
    /// the timer: pause | resume | reset | video
    func cafeFocus(_ action: String, _ extra: [String: Any])
    var cafeAccent: UIColor { get }
    var cafeAccentSoft: UIColor { get }
    var cafePresenter: UIViewController? { get }
}

extension EditorViewController: CafeHost {
    func cafeSend(_ d: [String: Any]) { var x = d; x["cmd"] = "cafe"; onCommand?(x) }
    func cafeFocus(_ action: String, _ extra: [String: Any]) { focusAction(action, extra) }
    var cafeAccent: UIColor { accent }
    var cafeAccentSoft: UIColor { accentSoft }
    var cafePresenter: UIViewController? { focusPanel }
}

enum Cafe {
    static let drinks: [(id: String, label: String, note: String)] = [("americano", "Americano", "bold & simple"), ("matcha", "Matcha", "calm & green"), ("cappuccino", "Cappuccino", "foamy classic"),
                                                                       ("latte", "Latte", "smooth & milky"), ("mocha", "Mocha", "chocolatey"), ("blacktea", "Black Tea", "warm & clear")]
    static let sizes: [(id: String, label: String, minutes: Int)] = [("tall", "Tall", 25), ("grande", "Grande", 45), ("venti", "Venti", 60), ("unlimited", "Unlimited", 0)]
    static let unlimitedMs = 4.0 * 60 * 60_000
    static func label(_ id: String) -> String { drinks.first { $0.id == id }?.label ?? id }
    static func sizeLabel(_ id: String) -> String { sizes.first { $0.id == id }?.label ?? id }
    static func minutes(_ id: String) -> Int { sizes.first { $0.id == id }?.minutes ?? 0 }
    /// CafeMode.tsx cupFill: unlimited cups drain over ~2 hours, never quite empty
    static func fill(planned: Double, elapsed: Double) -> Double {
        planned >= unlimitedMs ? max(0.1, 1 - elapsed / (120 * 60_000)) : max(0, 1 - elapsed / max(1, planned))
    }
    static var volume: Double {
        get { (UserDefaults.standard.object(forKey: "orbit-cafe-volume") as? Double) ?? 0.6 }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-cafe-volume") }
    }
}

final class CafeView: UIView {
    weak var host: CafeHost?
    private let room = UIImageView()
    private let people = UIImageView()
    private let content = UIView()
    private var roomKey = ""
    private var stateKey = ""
    static var cups: [String: UIImage] = [:]
    private var asked = Set<String>()
    private var cupViews: [(UIImageView, String, Double, String?, CGFloat, Bool)] = [] // view, drink, fill, name, size, steam
    private var timeLabel: UILabel?
    private var info = FocusInfo(d: [:])
    // the order being made
    private var step = "welcome"
    private var drink: String?
    private var size: String?
    private var name = UserDefaults.standard.string(forKey: "orbit-cafe-name") ?? ""
    private var intent = ""
    private var taskId = ""
    private var answered: String?

    init(host: CafeHost) {
        self.host = host
        super.init(frame: .zero)
        layer.cornerRadius = 28
        clipsToBounds = true
        backgroundColor = UIColor(red: 0.25, green: 0.18, blue: 0.13, alpha: 1)
        room.contentMode = .scaleAspectFill
        people.contentMode = .scaleAspectFill
        for v in [room, people, content] { v.frame = bounds; v.autoresizingMask = [.flexibleWidth, .flexibleHeight]; addSubview(v) }
        accessibilityIdentifier = "cafe"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        askRoom()
    }

    private var rainOn: Bool { (info.d["ambience"] as? [String] ?? []).contains("rain") }

    /// the room for this size, time of day and rain
    private func askRoom() {
        guard bounds.width > 10 else { return }
        let hour = Calendar.current.component(.hour, from: Date())
        let key = "\(Int(bounds.width))x\(Int(bounds.height))-\(hour)-\(rainOn)"
        guard key != roomKey else { return }
        roomKey = key
        host?.cafeSend(["action": "room", "w": Double(bounds.width), "h": Double(bounds.height)])
    }

    func setRoom(_ d: [String: Any]) {
        if let b = d["room"] as? String, let data = Data(base64Encoded: b) { room.image = UIImage(data: data) }
        if let b = d["people"] as? String, let data = Data(base64Encoded: b) { people.image = UIImage(data: data) }
    }

    /// a cup picture, from cache or asked from the web app (fills are rounded to 1/40 so it isn't asked every second)
    private func cupImage(_ drink: String, fill: Double, name: String?, size: CGFloat) -> UIImage? {
        let f = (fill * 40).rounded() / 40
        let key = "\(drink)|\(f)|\(name ?? "")|\(Int(size))"
        if let i = CafeView.cups[key] { return i }
        if !asked.contains(key) {
            asked.insert(key)
            host?.cafeSend(["action": "cup", "drink": drink, "fill": f, "name": name ?? "", "cupSize": Double(size), "key": key])
        }
        // meanwhile the nearest one we have
        return CafeView.cups.first { $0.key.hasPrefix("\(drink)|") && $0.key.hasSuffix("|\(name ?? "")|\(Int(size))") }?.value
    }

    func setCup(_ d: [String: Any]) {
        guard let key = d["key"] as? String, let b = d["png"] as? String, let data = Data(base64Encoded: b), let img = UIImage(data: data) else { return }
        CafeView.cups[key] = img
        refreshCups()
    }

    private func refreshCups() {
        for c in cupViews { if let i = cupImage(c.1, fill: c.2, name: c.3, size: c.4) { c.0.image = i } }
    }

    private func cupView(_ drink: String, fill: Double, name: String? = nil, size: CGFloat, steam: Bool = false) -> UIView {
        let v = UIImageView(image: cupImage(drink, fill: fill, name: name, size: size))
        v.contentMode = .scaleAspectFit
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: size).isActive = true
        v.heightAnchor.constraint(equalToConstant: size * 150 / 120).isActive = true
        cupViews.append((v, drink, fill, name, size, steam))
        if steam { addSteam(to: v, size: size) }
        return v
    }

    /// steam rising from the cup (the web animates it with CSS)
    private func addSteam(to v: UIView, size: CGFloat) {
        for i in 0..<3 {
            let s = CAShapeLayer()
            let x = size * (0.38 + CGFloat(i) * 0.12)
            let p = UIBezierPath()
            p.move(to: CGPoint(x: x, y: size * 0.18))
            p.addCurve(to: CGPoint(x: x, y: -size * 0.12), controlPoint1: CGPoint(x: x - 8, y: size * 0.08), controlPoint2: CGPoint(x: x + 8, y: -size * 0.02))
            s.path = p.cgPath
            s.strokeColor = UIColor(white: 1, alpha: 0.7).cgColor
            s.fillColor = nil
            s.lineWidth = max(2, size / 40)
            s.lineCap = .round
            s.opacity = 0
            v.layer.addSublayer(s)
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = [0, 0.8, 0]
            a.duration = 2.6
            a.beginTime = CACurrentMediaTime() + Double(i) * 0.8
            a.repeatCount = .infinity
            let m = CABasicAnimation(keyPath: "transform.translation.y")
            m.fromValue = 6
            m.toValue = -10
            m.duration = 2.6
            m.beginTime = a.beginTime
            m.repeatCount = .infinity
            s.add(a, forKey: "o")
            s.add(m, forKey: "m")
        }
    }

    // MARK: state

    func update(_ i: FocusInfo) {
        info = i
        askRoom()
        let cafe = i.d["cafe"] as? [String: Any]
        let sid = i.d["sessionId"] as? String
        let last = i.d["cafeLast"] as? [String: Any]
        let lastDone = last?["status"] as? String == "completed"
        let cafeSid = cafe?["sessionId"] as? String
        let inSession = cafe != nil && sid != nil && sid == cafeSid && i.status != "idle"
        let onBreak = cafe != nil && i.mode != "focus" && i.status != "idle" && lastDone
        let done = cafe != nil && !inSession && lastDone && (i.d["cafeAcked"] as? String) != cafeSid
        let other = !inSession && !onBreak && i.status != "idle"
        let state = inSession ? "session" : done ? "done" : onBreak ? "break" : other ? "busy" : "order"
        people.alpha = inSession ? 1 : 0.6
        let key = [state, step, drink ?? "", size ?? "", i.status, i.mode, cafeSid ?? "", (i.d["ambience"] as? [String] ?? []).joined(), answered ?? "", "\(i.d["cafeTask"] != nil)"].joined(separator: "|")
        if key != stateKey {
            stateKey = key
            content.subviews.forEach { $0.removeFromSuperview() }
            cupViews = []
            timeLabel = nil
            if state == "order" && cafe != nil && step == "welcome" && drink == nil {
                // an earlier order: start from its ticket, like the web
                drink = cafe?["drink"] as? String
                size = cafe?["size"] as? String
                step = "ticket"
            }
            switch state {
            case "session": buildSession(cafe ?? [:])
            case "break": buildBreak(cafe ?? [:])
            case "done": buildDone(cafe ?? [:])
            case "busy": panel([title("A timer is already running"), text("Finish or stop it in the Timer tab, then come back for a drink.", center: true)], center: true)
            default: buildOrder()
            }
        }
        tick(i)
    }

    func tick(_ i: FocusInfo) {
        info = i
        guard let t = timeLabel else { return }
        let el = num(i.d["elapsedMs"]) + (i.status == "running" ? Date().timeIntervalSince1970 * 1000 - num(i.d["at"]) : 0)
        let unlimited = i.planned >= Cafe.unlimitedMs
        t.text = unlimited && i.mode == "focus" ? FocusText.clock(el) : FocusText.clock(i.left)
        if i.mode == "focus", let c = cupViews.first {
            let f = Cafe.fill(planned: i.planned, elapsed: el)
            cupViews[0] = (c.0, c.1, f, c.3, c.4, c.5)
            if let img = cupImage(c.1, fill: f, name: c.3, size: c.4) { c.0.image = img }
        }
    }

    // MARK: pieces

    private func title(_ t: String, size: CGFloat = 22) -> UILabel {
        let l = UILabel()
        l.text = t
        l.font = .systemFont(ofSize: size, weight: .semibold)
        l.numberOfLines = 0
        return l
    }

    private func text(_ t: String, size: CGFloat = 15, center: Bool = false, color: UIColor = .secondaryLabel) -> UILabel {
        let l = UILabel()
        l.text = t
        l.font = .systemFont(ofSize: size)
        l.textColor = color
        l.numberOfLines = 0
        if center { l.textAlignment = .center }
        return l
    }

    private func button(_ t: String, primary: Bool = false, icon: String? = nil, small: Bool = false, _ act: @escaping () -> Void) -> UIButton {
        var c: UIButton.Configuration = primary ? .filled() : .gray()
        c.title = t
        c.cornerStyle = .capsule
        if primary, let a = host?.cafeAccent { c.baseBackgroundColor = a }
        if let i = icon { c.image = UIImage(systemName: i); c.imagePadding = 6 }
        if small { c.buttonSize = .small; c.titleLineBreakMode = .byClipping }
        let b = UIButton(configuration: c)
        // one line, never squeezed: the control bar scrolls instead
        if small { b.titleLabel?.numberOfLines = 1; b.setContentCompressionResistancePriority(.required, for: .horizontal) }
        b.addAction(UIAction { _ in act() }, for: .touchUpInside)
        if !small { b.heightAnchor.constraint(greaterThanOrEqualToConstant: 46).isActive = true }
        return b
    }

    /// a glass card in the middle of the room
    private func panel(_ views: [UIView], wide: Bool = false, center: Bool = false) {
        let card = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        card.layer.cornerRadius = 26
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(card)
        let sc = UIScrollView()
        sc.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(sc)
        let st = UIStackView(arrangedSubviews: views)
        st.axis = .vertical
        st.spacing = 12
        st.alignment = center ? .center : .fill
        st.translatesAutoresizingMaskIntoConstraints = false
        sc.addSubview(st)
        let h = st.heightAnchor.constraint(equalTo: sc.heightAnchor); h.priority = .defaultLow
        let ch = card.heightAnchor.constraint(equalTo: st.heightAnchor, constant: 48); ch.priority = .defaultHigh
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: content.centerXAnchor), card.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: wide ? 600 : 440), card.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -32),
            card.heightAnchor.constraint(lessThanOrEqualTo: content.heightAnchor, constant: -32), ch,
            sc.topAnchor.constraint(equalTo: card.contentView.topAnchor), sc.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor),
            sc.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor), sc.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor),
            st.topAnchor.constraint(equalTo: sc.contentLayoutGuide.topAnchor, constant: 24), st.bottomAnchor.constraint(equalTo: sc.contentLayoutGuide.bottomAnchor, constant: -24),
            st.leadingAnchor.constraint(equalTo: sc.frameLayoutGuide.leadingAnchor, constant: 24), st.trailingAnchor.constraint(equalTo: sc.frameLayoutGuide.trailingAnchor, constant: -24), h,
        ])
        card.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        card.alpha = 0
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0) { card.transform = .identity; card.alpha = 1 }
    }

    private func headed(_ t: String, back: String) -> UIView {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        b.accessibilityLabel = "Back"
        b.addAction(UIAction { [weak self] _ in self?.go(back) }, for: .touchUpInside)
        let r = UIStackView(arrangedSubviews: [b, title(t), UIView()])
        r.spacing = 8
        r.alignment = .center
        return r
    }

    private func go(_ s: String) {
        step = s
        stateKey = ""
        update(info)
    }

    private func grid(_ items: [UIView], columns: Int) -> UIView {
        let g = UIStackView()
        g.axis = .vertical
        g.spacing = 10
        var i = 0
        while i < items.count {
            let r = UIStackView(arrangedSubviews: Array(items[i..<min(items.count, i + columns)]))
            r.spacing = 10
            r.distribution = .fillEqually
            while r.arrangedSubviews.count < columns { r.addArrangedSubview(UIView()) }
            g.addArrangedSubview(r)
            i += columns
        }
        return g
    }

    private func choice(_ views: [UIView], on: Bool, _ act: @escaping () -> Void) -> UIView {
        let s = UIStackView(arrangedSubviews: views)
        s.axis = .vertical
        s.alignment = .center
        s.spacing = 2
        s.isLayoutMarginsRelativeArrangement = true
        s.layoutMargins = UIEdgeInsets(top: 8, left: 6, bottom: 10, right: 6)
        s.layer.cornerRadius = 18
        s.layer.borderWidth = 2
        s.layer.borderColor = (on ? (host?.cafeAccent ?? .systemBlue) : .clear).cgColor
        s.backgroundColor = on ? host?.cafeAccentSoft : UIColor.tertiarySystemFill
        if on { s.transform = CGAffineTransform(scaleX: 1.03, y: 1.03) }
        s.isUserInteractionEnabled = true
        s.addGestureRecognizer(UITapGestureRecognizer(target: CafeTap.shared, action: #selector(CafeTap.tapped(_:))))
        CafeTap.shared.actions[ObjectIdentifier(s)] = act
        return s
    }

    // MARK: order (welcome → drink → size → ticket)

    private func buildOrder() {
        guard let host = host else { return }
        switch step {
        case "drink":
            let items = Cafe.drinks.map { d in
                choice([cupView(d.id, fill: 1, size: 76), title(d.label, size: 15), text(d.note, size: 12)], on: drink == d.id) { [weak self] in self?.drink = d.id; self?.go("drink") }
            }
            let next = button(drink == nil ? "Choose a drink first" : "Next", primary: true) { [weak self] in self?.go("size") }
            next.isEnabled = drink != nil
            panel([headed("What would you like to drink?", back: "welcome"), grid(items, columns: 3), next], wide: true)
        case "size":
            guard let d = drink else { go("drink"); return }
            let items = Cafe.sizes.enumerated().map { i, z in
                choice([cupView(d, fill: 1, size: [56, 70, 84, 84][i]), title(z.label, size: 15), text(z.minutes > 0 ? "\(z.minutes) min" : "until you’re done", size: 12)], on: size == z.id) { [weak self] in self?.size = z.id; self?.go("size") }
            }
            let next = button(size == nil ? "Choose a size first" : "Next", primary: true) { [weak self] in self?.go("ticket") }
            next.isEnabled = size != nil
            panel([headed("What size?", back: "drink"), grid(items, columns: 4), next], wide: true)
        case "ticket":
            guard let d = drink, let z = size else { go("drink"); return }
            panel([headed("Your order", back: "size"), ticket(d, z, host), button("Start sipping", primary: true, icon: "cup.and.saucer.fill") { [weak self] in self?.start() }])
        default:
            let tip = text("Tip: turn your sound on for café ambience.", size: 12, center: true, color: .tertiaryLabel)
            let b = button("Order a drink", primary: true) { [weak self] in self?.go("drink") }
            b.widthAnchor.constraint(equalToConstant: 224).isActive = true
            panel([cupView("latte", fill: 1, size: 96, steam: true), title("Ready to lock in?", size: 28), text("Order a drink, say what you’ll do, and focus until your cup is empty.", center: true), b, tip], center: true)
        }
    }

    private func ticket(_ d: String, _ z: String, _ host: CafeHost) -> UIView {
        let paper = UIStackView()
        paper.axis = .vertical
        paper.spacing = 8
        paper.isLayoutMarginsRelativeArrangement = true
        paper.layoutMargins = UIEdgeInsets(top: 14, left: 16, bottom: 16, right: 16)
        paper.backgroundColor = UIColor(red: 1, green: 0.99, blue: 0.97, alpha: 1)
        paper.layer.cornerRadius = 14
        paper.layer.shadowColor = UIColor.black.cgColor
        paper.layer.shadowOpacity = 0.12
        paper.layer.shadowRadius = 9
        paper.layer.shadowOffset = CGSize(width: 0, height: 6)
        paper.transform = CGAffineTransform(rotationAngle: -0.6 * .pi / 180)
        paper.overrideUserInterfaceStyle = .light
        let ink = UIColor(white: 0.17, alpha: 1)
        let order = Int(num((info.d["cafe"] as? [String: Any])?["orderNo"], 400))
        let headL = UILabel(); headL.text = "ORBIT CAFÉ"; headL.font = .monospacedSystemFont(ofSize: 12, weight: .regular); headL.textColor = ink.withAlphaComponent(0.6)
        let headR = UILabel(); headR.text = String(format: "ORDER #%03d", (order % 999) + 1); headR.font = headL.font; headR.textColor = headL.textColor
        paper.addArrangedSubview(UIStackView(arrangedSubviews: [headL, UIView(), headR]))
        let what = title("\(Cafe.sizeLabel(z)) \(Cafe.label(d))", size: 16); what.textColor = ink
        let mins = Cafe.minutes(z)
        let how = text(mins > 0 ? "\(mins) minutes of focus" : "no time limit — finish when you’re done", size: 13, color: ink.withAlphaComponent(0.55))
        let info = UIStackView(arrangedSubviews: [what, how]); info.axis = .vertical
        let change = UIButton(type: .system); change.setTitle("Change", for: .normal); change.addAction(UIAction { [weak self] _ in self?.go("drink") }, for: .touchUpInside)
        let row = UIStackView(arrangedSubviews: [cupView(d, fill: 1, size: 54), info, UIView(), change]); row.spacing = 12; row.alignment = .center
        paper.addArrangedSubview(row)
        func caption(_ t: String) -> UILabel { let l = UILabel(); l.text = t.uppercased(); l.font = .systemFont(ofSize: 12, weight: .semibold); l.textColor = ink.withAlphaComponent(0.5); return l }
        paper.addArrangedSubview(caption("Name on the cup"))
        let nameField = UITextField()
        nameField.placeholder = "your name"
        nameField.text = name
        nameField.font = .systemFont(ofSize: 17)
        nameField.textColor = ink
        nameField.accessibilityLabel = "Name on the cup"
        nameField.addAction(UIAction { [weak self, weak nameField] _ in self?.name = nameField?.text ?? "" }, for: .editingChanged)
        paper.addArrangedSubview(nameField)
        paper.addArrangedSubview(caption("I will…"))
        let intentField = UITextField()
        intentField.placeholder = "finish chapter 3 notes…"
        intentField.text = intent
        intentField.font = UIFont(name: "Noteworthy-Light", size: 17) ?? .systemFont(ofSize: 17)
        intentField.textColor = ink
        intentField.accessibilityLabel = "I will"
        intentField.addAction(UIAction { [weak self, weak intentField] _ in self?.intent = intentField?.text ?? "" }, for: .editingChanged)
        paper.addArrangedSubview(intentField)
        let tasks = self.info.d["tasks"] as? [[String: Any]] ?? []
        if !tasks.isEmpty {
            var c = UIButton.Configuration.bordered()
            c.title = tasks.first { $0["id"] as? String == taskId }?["title"] as? String ?? "Link to an Orbit task (optional)"
            c.baseForegroundColor = ink
            let pick = UIButton(configuration: c)
            pick.showsMenuAsPrimaryAction = true
            pick.contentHorizontalAlignment = .leading
            pick.menu = UIMenu(children: [UIAction(title: "No task") { [weak self] _ in self?.taskId = ""; self?.go("ticket") }] + tasks.map { x in
                UIAction(title: x["title"] as? String ?? "") { [weak self] _ in
                    guard let self = self else { return }
                    self.taskId = x["id"] as? String ?? ""
                    if self.intent.trimmingCharacters(in: .whitespaces).isEmpty { self.intent = x["title"] as? String ?? "" }
                    self.go("ticket")
                }
            })
            paper.addArrangedSubview(pick)
        }
        return paper
    }

    private func start() {
        guard let d = drink, let z = size else { return }
        UserDefaults.standard.set(name.trimmingCharacters(in: .whitespaces), forKey: "orbit-cafe-name")
        host?.cafeSend(["action": "start", "drink": d, "size": z, "name": name, "intent": intent, "taskId": taskId])
        answered = nil
    }

    // MARK: session / break / done

    private func clockBox(_ label: String, sub: String? = nil) {
        let l = UILabel(); l.text = label.uppercased(); l.font = .systemFont(ofSize: 12, weight: .semibold); l.textColor = .secondaryLabel
        let t = UILabel(); t.font = .monospacedDigitSystemFont(ofSize: 60, weight: .light); t.textAlignment = .center
        timeLabel = t
        var views: [UIView] = [l, t]
        if let s = sub { views.append(text(s, size: 13, center: true)) }
        let st = UIStackView(arrangedSubviews: views); st.axis = .vertical; st.alignment = .center
        let box = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        box.layer.cornerRadius = 22; box.clipsToBounds = true
        box.translatesAutoresizingMaskIntoConstraints = false
        st.translatesAutoresizingMaskIntoConstraints = false
        box.contentView.addSubview(st)
        content.addSubview(box)
        NSLayoutConstraint.activate([
            st.topAnchor.constraint(equalTo: box.contentView.topAnchor, constant: 12), st.bottomAnchor.constraint(equalTo: box.contentView.bottomAnchor, constant: -12),
            st.leadingAnchor.constraint(equalTo: box.contentView.leadingAnchor, constant: 24), st.trailingAnchor.constraint(equalTo: box.contentView.trailingAnchor, constant: -24),
            box.centerXAnchor.constraint(equalTo: content.centerXAnchor), box.topAnchor.constraint(equalTo: content.topAnchor, constant: 30),
        ])
    }

    private func table(_ views: [UIView]) {
        let r = UIStackView(arrangedSubviews: views)
        r.spacing = 24
        r.alignment = .bottom
        r.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(r)
        NSLayoutConstraint.activate([r.centerXAnchor.constraint(equalTo: content.centerXAnchor), r.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -84)])
    }

    private func buildSession(_ cafe: [String: Any]) {
        let running = info.status == "running"
        let unlimited = info.planned >= Cafe.unlimitedMs
        clockBox(running ? (unlimited ? "sipping · no time limit" : "sipping") : "paused")
        let nm = (cafe["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        var v: [UIView] = [cupView(cafe["drink"] as? String ?? "latte", fill: 1, name: nm, size: 150, steam: running)]
        if let i = cafe["intent"] as? String, !i.isEmpty { v.append(note(i)) }
        table(v)
        controls(breakMode: false)
    }

    private func note(_ t: String) -> UIView {
        let cap = UILabel(); cap.text = "I WILL…"; cap.font = .systemFont(ofSize: 11); cap.textColor = UIColor(red: 0.23, green: 0.2, blue: 0.13, alpha: 0.6)
        let body = UILabel(); body.text = t; body.numberOfLines = 0; body.font = UIFont(name: "Noteworthy-Light", size: 16) ?? .systemFont(ofSize: 16); body.textColor = UIColor(red: 0.23, green: 0.2, blue: 0.13, alpha: 1)
        let s = UIStackView(arrangedSubviews: [cap, body]); s.axis = .vertical
        s.isLayoutMarginsRelativeArrangement = true; s.layoutMargins = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        s.backgroundColor = UIColor(red: 1, green: 0.97, blue: 0.72, alpha: 1); s.layer.cornerRadius = 6
        s.layer.shadowOpacity = 0.18; s.layer.shadowRadius = 10; s.layer.shadowOffset = CGSize(width: 0, height: 8)
        s.transform = CGAffineTransform(rotationAngle: 2 * .pi / 180)
        s.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
        let w = UIView(); w.addSubview(s); s.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([s.topAnchor.constraint(equalTo: w.topAnchor), s.leadingAnchor.constraint(equalTo: w.leadingAnchor), s.trailingAnchor.constraint(equalTo: w.trailingAnchor), s.bottomAnchor.constraint(equalTo: w.bottomAnchor, constant: -24)])
        return w
    }

    private func buildBreak(_ cafe: [String: Any]) {
        clockBox(info.status == "running" ? "break time" : "break paused", sub: "Stretch, drink some water, look out the window.")
        table([cupView(cafe["drink"] as? String ?? "latte", fill: 0, size: 150)])
        controls(breakMode: true)
    }

    private func controls(breakMode: Bool) {
        guard let host = host else { return }
        var items: [UIView] = []
        if info.status == "running" {
            items.append(button("Pause", icon: "pause.fill", small: true) { host.cafeFocus("pause", [:]) })
        } else {
            items.append(button("Resume", icon: "play.fill", small: true) { host.cafeFocus("resume", [:]) })
        }
        if !breakMode { items.append(button("I’m done", primary: true, icon: "cup.and.saucer.fill", small: true) { host.cafeSend(["action": "finish"]) }) }
        items.append(button(breakMode ? "Skip break" : "Stop", icon: "stop.fill", small: true) { [weak self] in
            if breakMode { host.cafeFocus("reset", [:]); return }
            let a = UIAlertController(title: "Leave without finishing?", message: "Time so far is still saved in your focus log (if over 30 seconds).", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            a.addAction(UIAlertAction(title: "Leave", style: .destructive) { _ in host.cafeFocus("reset", [:]) })
            // present from the top-most screen (the Focus panel is itself shown over the editor; presenting
            // from the editor did nothing, so Stop seemed not to work)
            var top = self?.window?.rootViewController
            while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
            top?.present(a, animated: true)
        })
        let sep = UIView(); sep.backgroundColor = .separator; sep.widthAnchor.constraint(equalToConstant: 1).isActive = true; sep.heightAnchor.constraint(equalToConstant: 24).isActive = true
        items.append(sep)
        let on = info.d["ambience"] as? [String] ?? []
        for (k, label, icon) in [("cafe", "Café", "cup.and.saucer"), ("rain", "Rain", "cloud.rain"), ("fire", "Fire", "flame")] {
            let b = button(label, icon: icon, small: true) { host.cafeSend(["action": "ambience", "k": k, "vol": on.contains(k) ? 0 : Cafe.volume]) }
            if on.contains(k) { b.configuration?.baseBackgroundColor = host.cafeAccentSoft }
            b.accessibilityTraits = on.contains(k) ? [.button, .selected] : .button
            items.append(b)
        }
        let vol = UISlider()
        vol.minimumValue = 0.05
        vol.maximumValue = 1
        vol.value = Float(Cafe.volume)
        vol.accessibilityLabel = "Ambience volume"
        vol.widthAnchor.constraint(equalToConstant: 90).isActive = true
        vol.setContentCompressionResistancePriority(.required, for: .horizontal)
        vol.addAction(UIAction { _ in
            Cafe.volume = Double(vol.value)
            for k in on { host.cafeSend(["action": "ambience", "k": k, "vol": Double(vol.value)]) }
        }, for: .valueChanged)
        items.append(vol)
        items.append(button("Music", icon: "music.note", small: true) { [weak self] in self?.pickMusic() })
        let bar = UIStackView(arrangedSubviews: items)
        bar.spacing = 4
        bar.alignment = .center
        let box = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        box.layer.cornerRadius = 20; box.clipsToBounds = true
        let sc = UIScrollView(); sc.showsHorizontalScrollIndicator = false
        box.translatesAutoresizingMaskIntoConstraints = false; sc.translatesAutoresizingMaskIntoConstraints = false; bar.translatesAutoresizingMaskIntoConstraints = false
        sc.addSubview(bar); box.contentView.addSubview(sc); content.addSubview(box)
        let bw = box.widthAnchor.constraint(equalTo: bar.widthAnchor, constant: 12); bw.priority = .defaultHigh
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: sc.contentLayoutGuide.leadingAnchor, constant: 6), bar.trailingAnchor.constraint(equalTo: sc.contentLayoutGuide.trailingAnchor, constant: -6),
            bar.topAnchor.constraint(equalTo: sc.contentLayoutGuide.topAnchor, constant: 6), bar.bottomAnchor.constraint(equalTo: sc.contentLayoutGuide.bottomAnchor, constant: -6),
            bar.heightAnchor.constraint(equalTo: sc.frameLayoutGuide.heightAnchor, constant: -12),
            sc.topAnchor.constraint(equalTo: box.contentView.topAnchor), sc.bottomAnchor.constraint(equalTo: box.contentView.bottomAnchor),
            sc.leadingAnchor.constraint(equalTo: box.contentView.leadingAnchor), sc.trailingAnchor.constraint(equalTo: box.contentView.trailingAnchor),
            box.heightAnchor.constraint(equalToConstant: 52), bw, box.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -24),
            box.centerXAnchor.constraint(equalTo: content.centerXAnchor), box.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
        ])
    }

    private func pickMusic() {
        guard let host = host else { return }
        let vids = info.d["videos"] as? [[String: Any]] ?? []
        let a = UIAlertController(title: "Play music from Study With Me", message: vids.isEmpty ? "Add a lo-fi or jazz video in Study With Me first." : nil, preferredStyle: .actionSheet)
        for v in vids.prefix(30) { a.addAction(UIAlertAction(title: v["title"] as? String ?? "Video", style: .default) { _ in host.cafeFocus("video", ["videoId": v["id"] as? String ?? ""]) }) }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.popoverPresentationController?.sourceView = self
        a.popoverPresentationController?.sourceRect = CGRect(x: bounds.midX, y: bounds.maxY - 40, width: 1, height: 1)
        host.cafePresenter?.present(a, animated: true)
    }

    private func buildDone(_ cafe: [String: Any]) {
        guard let host = host else { return }
        let d = cafe["drink"] as? String ?? "latte", z = cafe["size"] as? String ?? "tall"
        let nm = cafe["name"] as? String ?? ""
        let last = info.d["cafeLast"] as? [String: Any]
        let task = info.d["cafeTask"] as? [String: Any]
        var v: [UIView] = [cupView(d, fill: 0, size: 80), title(nm.isEmpty ? "Good job!" : "Good job, \(nm)!", size: 26),
                           text("You focused for \(FocusText.minutes(num(last?["elapsedMs"]) / 60000)) with a \(Cafe.sizeLabel(z).lowercased()) \(Cafe.label(d).lowercased()).", center: true)]
        if let i = cafe["intent"] as? String, !i.isEmpty {
            let box = UIStackView()
            box.axis = .vertical
            box.spacing = 6
            box.isLayoutMarginsRelativeArrangement = true
            box.layoutMargins = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
            box.backgroundColor = .tertiarySystemFill
            box.layer.cornerRadius = 14
            let cap = UILabel(); cap.text = "You said you will…"; cap.font = .systemFont(ofSize: 12, weight: .semibold); cap.textColor = .secondaryLabel
            box.addArrangedSubview(cap)
            box.addArrangedSubview(text(i, color: .label))
            if answered == nil {
                let yes = button(task != nil ? "Done — tick the task" : "Yes, done!", primary: true, small: true) { [weak self] in
                    self?.answered = "yes"
                    if task != nil { host.cafeSend(["action": "did-it"]) }
                    self?.go(self?.step ?? "welcome")
                }
                let no = button("Not yet", small: true) { [weak self] in self?.answered = "no"; self?.go(self?.step ?? "welcome") }
                let r = UIStackView(arrangedSubviews: [yes, no]); r.spacing = 8; r.distribution = .fillEqually
                box.addArrangedSubview(r)
            } else {
                box.addArrangedSubview(text(answered == "yes" ? (task != nil ? "✓ Task marked as done." : "✓ Nice work.") : "No problem — order another cup and keep going.", size: 13))
            }
            box.widthAnchor.constraint(equalToConstant: 380).isActive = true
            v.append(box)
        }
        let breakReady = info.mode != "focus"
        let next = button("Next cuppa", primary: true) { [weak self] in
            self?.answered = nil
            self?.step = "ticket"
            host.cafeSend(["action": "next"])
        }
        var btns: [UIView] = [next]
        if breakReady { btns.append(button("Take a break first") { host.cafeSend(["action": "break"]) }) }
        btns.append(button("Leave the café") { [weak self] in self?.step = "welcome"; self?.drink = nil; self?.size = nil; host.cafeSend(["action": "leave"]) })
        let col = UIStackView(arrangedSubviews: btns); col.axis = .vertical; col.spacing = 8
        col.widthAnchor.constraint(equalToConstant: 380).isActive = true
        v.append(col)
        panel(v, center: true)
    }
}

/// taps on the drink / size tiles
final class CafeTap: NSObject {
    static let shared = CafeTap()
    var actions: [ObjectIdentifier: () -> Void] = [:]
    @objc func tapped(_ g: UITapGestureRecognizer) {
        guard let v = g.view else { return }
        actions[ObjectIdentifier(v)]?()
    }
}

extension FocusPanelController {
    var cafeView: CafeView? { cafeBox.arrangedSubviews.first as? CafeView }

    func buildCafe() {
        guard let host = host else { return }
        if cafeView == nil {
            let v = CafeView(host: host)
            v.heightAnchor.constraint(equalToConstant: 640).isActive = true
            cafeBox.addArrangedSubview(v)
        }
        cafeView?.update(FocusInfo(d: host.focusInfo))
    }
}
