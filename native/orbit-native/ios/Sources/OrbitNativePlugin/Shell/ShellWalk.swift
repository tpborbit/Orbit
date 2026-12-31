import UIKit

/// The walkthrough: Samut opens each real page, the page goes dark, the button that matters lights up and you tap it.
/// A short main tour (about two minutes), then each page offers its own small one the first time you're there.
/// Thai or English, like the iPad. What the steps say and look for is in ShellWalkSteps.swift.
struct WalkStep {
    let id: String
    let title: String
    let body: String
    /// the thing to light up, in the window's own points; nil: it isn't on screen (now)
    var find: () -> CGRect?
    /// the person did it: on to the next step. nil: only something to read (Next)
    var done: (() -> Bool)?
    /// where this step happens (runs as it starts; also when the one before was passed with Next)
    var before: () -> Void = {}
    /// what a person would do here (Next does it when the steps after need it; the self-test does it too)
    var act: (() -> Void)?
    /// nothing to do or see here on this iPad
    var skip: () -> Bool = { false }
    /// no light, a card in the middle (hello and goodbye)
    var plain = false
    /// worth waiting for (a page still opening); others are passed over when they aren't there
    var patient = false
    /// the button's words instead of Next
    var nextWord: String?
}

struct WalkTour {
    let id: String
    let title: String
    let line: String
    let symbol: String
    let steps: () -> [WalkStep]
}

enum SamutWalk {
    /// (self-test) this language, whatever the iPad's is
    static var pretendThai: Bool?
    static var thai: Bool { pretendThai ?? (Locale.preferredLanguages.first ?? "en").hasPrefix("th") }
    static func say(_ en: String, _ th: String) -> String { thai ? th : en }

    private static let store = UserDefaults.standard
    /// tours read to the end
    static var seen: Set<String> {
        get { Set(store.stringArray(forKey: "samut-walk-seen") ?? []) }
        set { store.set(Array(newValue).sorted(), forKey: "samut-walk-seen") }
    }
    /// pages whose small tour was offered already
    private static var offered: Set<String> {
        get { Set(store.stringArray(forKey: "samut-walk-offered") ?? []) }
        set { store.set(Array(newValue).sorted(), forKey: "samut-walk-offered") }
    }
    /// someone who just started with Samut: only they are offered tours without asking
    static var fresh: Bool {
        get { store.bool(forKey: "samut-walk-new") }
        set { store.set(newValue, forKey: "samut-walk-new") }
    }

    private(set) static var window: WalkWindow?
    static var running: Bool { window?.walk.tour != nil }

    static func tour(_ id: String) -> WalkTour? { tours.first { $0.id == id } }

    static func start(_ id: String) {
        guard let t = tour(id), let scene = OrbitShell.root?.window?.windowScene else { return }
        stop()
        ShellOfferBar.close()
        let w = WalkWindow(windowScene: scene)
        w.windowLevel = .normal + 3
        w.backgroundColor = .clear
        w.rootViewController = WalkRootController(w.walk)
        w.frame = scene.coordinateSpace.bounds
        w.isHidden = false
        window = w
        SelfTest.log("walk \(id) starts")
        w.walk.begin(t)
    }

    /// the notebook a tour was started from: back to it afterwards
    private static var comeBack: String?

    /// ⋯ › Show me how, in a notebook: the tours about writing and its tools
    static func menu(from e: EditorViewController) -> UIMenu {
        let own = tours.filter { inNotebook.contains($0.id) }
        return UIMenu(title: say("Show me how", "สอนวิธีใช้"), image: UIImage(systemName: "questionmark.circle"), children: own.map { t in
            UIAction(title: t.title, image: UIImage(systemName: t.symbol)) { [weak e] _ in
                comeBack = e?.config.title == practice ? nil : e?.config.docId
                start(t.id)
            }
        })
    }

    /// the tour is over: the notebook you were in, again
    static func goBack() {
        guard let id = comeBack else { return }
        comeBack = nil
        guard editor?.config.docId != id else { return }
        be("/documents") { OrbitShell.command("openDoc", ["id": id]) }
    }

    /// `only`: this one, if it is still the one on screen (another tour may have started while it faded)
    static func stop(_ only: WalkView? = nil) {
        if let o = only, window?.walk !== o { return }
        window?.walk.end()
        window?.isHidden = true
        window = nil
    }

    /// from Settings: whatever is open closes first
    static func startFromSettings(_ id: String) {
        guard let host = OrbitShell.root?.host else { return }
        if host.presentedViewController != nil { host.dismiss(animated: true) { start(id) } } else { start(id) }
    }

    /// first time in Samut (called with the first-run tips): the main tour. False: this person knows Samut already
    static func startIfNew() -> Bool {
        guard !SelfTest.on, seen.isEmpty, OrbitShell.state.docs.count <= 3 else { return false }
        fresh = true
        start("main")
        return true
    }

    /// a page came on screen: someone new is offered its small tour, once
    static func arrived(_ id: String) {
        guard fresh, !running, !SelfTest.on, tour(id) != nil, !offered.contains(id), !seen.contains(id) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            let page = here()
            guard !running, !offered.contains(id), page == id || (page == "editor" && inNotebook.contains(id)), let t = tour(id) else { return }
            offered.insert(id)
            ShellOfferBar.show(t)
        }
    }

    /// the page on show, by its tour's name
    static func here() -> String {
        guard let r = OrbitShell.root else { return "" }
        if ShellNotebooks.openEditor() != nil { return "editor" }
        if r.host?.presentedViewController != nil { return "" }
        switch r.section {
        case "/": return "today"
        case "notebooks", "/tasks", "/planner", "/focus", "/study": return r.section.replacingOccurrences(of: "/", with: "")
        default: return ""
        }
    }

    /// the list in Settings: every tour, with a tick when you've been through it
    static func list(from root: ShellRootView) {
        let nav = UINavigationController(rootViewController: ShellWalkList(style: .insetGrouped))
        nav.modalPresentationStyle = .formSheet
        root.present(nav)
    }

    /// a menu left open is shut (the next step would be under it)
    static func shutMenus() {
        func shut(_ v: UIView) {
            (v as? UIControl)?.contextMenuInteraction?.dismissMenu()
            v.subviews.forEach { shut($0) }
        }
        if let w = appWindow { shut(w) }
    }

    // MARK: finding things on the page

    private static var appWindow: UIWindow? { OrbitShell.root?.window }

    /// the view with this identifier (or these words for VoiceOver), the one in front first
    static func view(_ key: String) -> UIView? {
        guard let w = appWindow else { return nil }
        return look(w, key)
    }

    private static func look(_ v: UIView, _ key: String) -> UIView? {
        if v.isHidden || v.alpha < 0.05 { return nil }
        for s in v.subviews.reversed() { if let f = look(s, key) { return f } }
        guard v.bounds.width > 1, v.bounds.height > 1 else { return nil }
        if v.accessibilityIdentifier == key { return v }
        guard v is UIControl else { return nil }
        if let l = v.accessibilityLabel, l == key || l.hasPrefix(key + " (") { return v }
        // (a button's own words)
        if let b = v as? UIButton {
            if let c = b.configuration, c.title == key || c.attributedTitle.map({ String($0.characters) }) == key { return v }
        }
        return nil
    }

    static func within(_ root: UIView, _ key: String) -> UIView? { look(root, key) }

    /// the part of a view you can see, in the window's points
    static func rect(_ v: UIView?) -> CGRect? {
        guard let v = v, let w = v.window else { return nil }
        var r = v.convert(v.bounds, to: w)
        var up = v.superview
        while let s = up {
            if s is UIScrollView { r = r.intersection(s.convert(s.bounds, to: w)) }
            if r.isNull { return nil }
            up = s.superview
        }
        r = r.intersection(w.bounds)
        return r.isNull || r.width < 8 || r.height < 8 ? nil : r
    }

    /// a finder that remembers what it found while it is still there
    static func at(_ keys: String...) -> () -> CGRect? {
        weak var last: UIView?
        return {
            if let v = last, v.window != nil, !hiddenNow(v) { return rect(v) ?? fetch(v) }
            for k in keys { if let v = view(k) { last = v; return rect(v) ?? fetch(v) } }
            return nil
        }
    }

    private static var fetched = Date.distantPast
    /// it's there, but scrolled away (a small screen, a toolbar made again): bring it back, now and then
    static func fetch(_ v: UIView) -> CGRect? {
        if Date().timeIntervalSince(fetched) > 0.8 { fetched = Date(); bring(v) }
        return nil
    }

    private static func hiddenNow(_ v: UIView) -> Bool {
        var x: UIView? = v
        while let y = x { if y.isHidden || y.alpha < 0.05 { return true }; x = y.superview }
        return false
    }

    /// scrolled into view, with room around it for the card
    static func bring(_ key: String) { if let v = view(key) { bring(v) } }

    static func bring(_ v: UIView) {
        var up = v.superview
        while let s = up {
            if let sc = s as? UIScrollView {
                let r = v.convert(v.bounds, to: sc)
                let inset = sc.adjustedContentInset
                var o = sc.contentOffset
                if sc.contentSize.height > sc.bounds.height + 1 {
                    // room above and below for the card
                    let far: CGFloat = max(-inset.top, sc.contentSize.height + inset.bottom - sc.bounds.height)
                    o.y = min(max(r.midY - sc.bounds.height * 0.42, -inset.top), far)
                }
                if sc.contentSize.width > sc.bounds.width + 1 {
                    let far: CGFloat = max(-inset.left, sc.contentSize.width + inset.right - sc.bounds.width)
                    o.x = min(max(r.midX - sc.bounds.width / 2, -inset.left), far)
                }
                if abs(o.x - sc.contentOffset.x) > 1 || abs(o.y - sc.contentOffset.y) > 1 { sc.setContentOffset(o, animated: true) }
            }
            up = s.superview
        }
    }
}

/// over everything in Samut; outside the lit part (and the card) touches stop here
final class WalkWindow: UIWindow {
    let walk = WalkView()
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        walk.hitTest(convert(point, to: walk), with: event)
    }
}

final class WalkRootController: UIViewController {
    private let walk: WalkView
    init(_ w: WalkView) { walk = w; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() { view = walk }
    override var prefersHomeIndicatorAutoHidden: Bool { false }
}

final class WalkView: UIView {
    private(set) var tour: WalkTour?
    private var steps: [WalkStep] = []
    private(set) var index = -1
    private let dim = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let card = UIView()
    private let bar = UIProgressView(progressViewStyle: .default)
    private let heading = UILabel()
    private let words = UILabel()
    private let hint = UILabel()
    private let skipButton = UIButton(type: .system)
    private let nextButton = UIButton(configuration: .filled())
    private var hole: CGRect?
    private var timer: Timer?
    private var since = Date()
    private var advancing = false
    private var keyboard: CGFloat = 0
    /// (self-test) steps shown with their light on, and steps passed because the thing wasn't there
    private(set) var lit: [String] = []
    private(set) var passed: [String] = []

    var step: WalkStep? { steps.indices.contains(index) ? steps[index] : nil }

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        dim.fillRule = .evenOdd
        dim.fillColor = UIColor(red: 0.1, green: 0.08, blue: 0.06, alpha: 0.56).cgColor
        dim.opacity = 0
        ring.fillColor = UIColor.clear.cgColor
        ring.lineWidth = 3.5
        ring.opacity = 0
        layer.addSublayer(dim)
        layer.addSublayer(ring)
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        card.layer.shadowOpacity = 0.28
        card.layer.shadowRadius = 26
        card.layer.shadowOffset = CGSize(width: 0, height: 10)
        card.accessibilityIdentifier = "walk-card"
        card.alpha = 0
        addSubview(card)
        heading.numberOfLines = 0
        words.numberOfLines = 0
        hint.adjustsFontSizeToFitWidth = true
        hint.minimumScaleFactor = 0.7
        skipButton.accessibilityIdentifier = "walk-skip"
        skipButton.titleLabel?.font = .systemFont(ofSize: 15)
        skipButton.addAction(UIAction { [weak self] _ in self?.leave() }, for: .touchUpInside)
        nextButton.accessibilityIdentifier = "walk-next"
        nextButton.configuration?.cornerStyle = .capsule
        nextButton.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 18, bottom: 9, trailing: 18)
        nextButton.addAction(UIAction { [weak self] _ in self?.tappedNext() }, for: .touchUpInside)
        for b in [skipButton, nextButton] as [UIView] {
            b.setContentHuggingPriority(.required, for: .horizontal)
            b.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        let gap = UIView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = UIStackView(arrangedSubviews: [skipButton, gap, hint, nextButton])
        row.alignment = .center
        row.spacing = 12
        let col = UIStackView(arrangedSubviews: [bar, heading, words, row])
        col.axis = .vertical
        col.spacing = 6
        col.setCustomSpacing(14, after: bar)
        col.setCustomSpacing(16, after: words)
        col.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(col)
        NSLayoutConstraint.activate([
            col.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            col.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
            col.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            col.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func keyboardMoved(_ n: Notification) {
        guard let f = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else { return }
        keyboard = max(0, bounds.height - f.minY)
        setNeedsLayout()
    }

    // MARK: going through it

    func begin(_ t: WalkTour) {
        tour = t
        steps = t.steps()
        index = -1
        timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in self?.look() }
        if let x = timer { RunLoop.main.add(x, forMode: .common) }
        go()
    }

    func end() {
        timer?.invalidate()
        timer = nil
        tour = nil
    }

    private func go() {
        advancing = false
        index += 1
        while steps.indices.contains(index), steps[index].skip() { passed.append(steps[index].id); index += 1 }
        guard let s = step else { finish(); return }
        since = Date()
        hole = nil
        SamutWalk.shutMenus()
        s.before()
        draw(s)
        SelfTest.log("walk step \(s.id)")
        setNeedsLayout()
        UIAccessibility.post(notification: .screenChanged, argument: heading)
    }

    private func finish() {
        if let t = tour { SamutWalk.seen.insert(t.id) }
        leave()
    }

    /// Skip tour, or the end
    private func leave() {
        // (left on purpose: the main tour isn't pushed again)
        if let t = tour { SamutWalk.seen.insert(t.id) }
        SamutWalk.shutMenus()
        end()
        OrbitMotion.fade(0.2, { self.alpha = 0 }, done: { SamutWalk.stop(self); SamutWalk.goBack() })
    }

    func tappedNext() {
        guard let s = step, !advancing else { return }
        // passed by: what the next steps need is done for you
        if let d = s.done, !d() { s.act?() }
        go()
    }

    private func look() {
        guard let s = step, !advancing else { return }
        if let d = s.done, d() { well(); return }
        let r = s.plain ? nil : s.find()
        if let r = r {
            let big = r.insetBy(dx: -7, dy: -6).intersection(bounds.insetBy(dx: 3, dy: 3))
            if let h = hole, abs(h.minX - big.minX) < 1, abs(h.minY - big.minY) < 1, abs(h.width - big.width) < 1, abs(h.height - big.height) < 1 { return }
            if hole == nil { lit.append(s.id) }
            hole = big
            layoutAll(animated: true)
        } else if hole != nil {
            hole = nil
            layoutAll(animated: true)
        } else if !s.plain, !s.patient, Date().timeIntervalSince(since) > 2.5 {
            // it isn't on this screen (a narrow window, a tool you took off the toolbar): on without it
            passed.append(s.id)
            go()
        }
    }

    /// done: a short "yes", then on
    private func well() {
        advancing = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        hint.attributedText = NSAttributedString(string: "✓ " + SamutWalk.say("Nice", "เยี่ยม"), attributes: [.font: UIFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: UIColor.systemGreen])
        hint.isHidden = false
        OrbitMotion.pop(hint)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
            guard let self = self, self.tour != nil else { return }
            self.go()
        }
    }

    // MARK: drawing

    private func draw(_ s: WalkStep) {
        let t = OrbitShell.state.theme
        overrideUserInterfaceStyle = t.dark ? .dark : .light
        let main: UIColor = t.paper ? (t.dark ? t.pInk : t.pDark) : t.accent
        let onMain: UIColor = t.paper ? (t.dark ? UIColor(white: 0.1, alpha: 1) : .white) : t.onAccent
        card.backgroundColor = t.dark ? UIColor(white: 0.16, alpha: 1) : UIColor(red: 0.99, green: 0.985, blue: 0.97, alpha: 1)
        ring.strokeColor = (t.paper ? t.accent : main).cgColor
        bar.progressTintColor = t.paper ? t.accent : main
        bar.trackTintColor = t.dark ? UIColor(white: 0.3, alpha: 1) : UIColor(white: 0.88, alpha: 1)
        bar.setProgress(Float(index + 1) / Float(max(1, steps.count)), animated: !OrbitMotion.reduced)
        heading.text = s.title
        heading.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: 20, weight: .bold), maximumPointSize: 30)
        heading.textColor = t.dark ? UIColor(white: 0.96, alpha: 1) : UIColor(white: 0.13, alpha: 1)
        words.attributedText = WalkView.bold(s.body, t)
        let doing = s.done != nil
        hint.isHidden = !doing
        let tone: UIColor = t.paper ? t.accent : t.accentText
        let mark = NSTextAttachment()
        mark.image = UIImage(systemName: "hand.tap.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))?.withTintColor(tone, renderingMode: .alwaysOriginal)
        let line = NSMutableAttributedString(attachment: mark)
        line.append(NSAttributedString(string: " " + SamutWalk.say("Your turn", "ลองเลย"), attributes: [.font: UIFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: tone]))
        hint.attributedText = line
        var c = nextButton.configuration ?? .filled()
        c.title = s.nextWord ?? (index == steps.count - 1 ? SamutWalk.say("Done", "เสร็จแล้ว") : SamutWalk.say("Next", "ถัดไป"))
        c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = .systemFont(ofSize: 15, weight: .semibold); return a }
        // something to do: Next steps back, the lit button is what to tap
        c.baseBackgroundColor = doing ? (t.dark ? UIColor(white: 0.27, alpha: 1) : UIColor(red: 0.925, green: 0.9, blue: 0.86, alpha: 1)) : main
        c.baseForegroundColor = doing ? heading.textColor : onMain
        nextButton.configuration = c
        skipButton.setTitle(s.plain && index == 0 ? SamutWalk.say("Not now", "ไว้ก่อน") : SamutWalk.say("Skip tour", "ข้ามทัวร์"), for: .normal)
        skipButton.tintColor = .secondaryLabel
        skipButton.isHidden = index == steps.count - 1
    }

    /// **words** in bold, the rest plain
    private static func bold(_ s: String, _ t: ShellTheme) -> NSAttributedString {
        let ink: UIColor = t.dark ? UIColor(white: 0.96, alpha: 1) : UIColor(white: 0.13, alpha: 1)
        let soft: UIColor = t.dark ? UIColor(white: 0.78, alpha: 1) : UIColor(white: 0.33, alpha: 1)
        let metrics = UIFontMetrics(forTextStyle: .body)
        let out = NSMutableAttributedString()
        for (i, part) in s.components(separatedBy: "**").enumerated() {
            let strong = i % 2 == 1
            let f: UIFont = metrics.scaledFont(for: .systemFont(ofSize: 16, weight: strong ? .semibold : .regular), maximumPointSize: 24)
            out.append(NSAttributedString(string: part, attributes: [.font: f, .foregroundColor: strong ? ink : soft]))
        }
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 3
        out.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: out.length))
        return out
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutAll(animated: false)
    }

    private func layoutAll(animated: Bool) {
        guard bounds.width > 0, let s = step else { return }
        let move = animated && !OrbitMotion.reduced
        // the dark, with the light cut out of it
        let whole = UIBezierPath(rect: bounds)
        let shown = hole
        if let h = shown {
            let round: CGFloat = min(16, h.height / 2)
            let cut = UIBezierPath(roundedRect: h, cornerRadius: round)
            whole.append(cut)
            ring.path = cut.cgPath
        }
        dim.frame = bounds
        ring.frame = bounds
        dim.path = whole.cgPath
        CATransaction.begin()
        CATransaction.setAnimationDuration(move ? 0.25 : 0)
        // (nothing lit: the page is free to use, so nobody is ever stuck behind the dark)
        dim.opacity = shown != nil || s.plain ? 1 : 0
        ring.opacity = shown != nil ? 1 : 0
        CATransaction.commit()
        if shown != nil, ring.animation(forKey: "beat") == nil, !OrbitMotion.reduced {
            let a = CABasicAnimation(keyPath: "lineWidth")
            a.fromValue = 3
            a.toValue = 6.5
            a.duration = 0.75
            a.autoreverses = true
            a.repeatCount = .infinity
            a.isRemovedOnCompletion = false
            ring.add(a, forKey: "beat")
        }

        let safe = bounds.inset(by: UIEdgeInsets(top: max(14, safeAreaInsets.top + 6), left: 14, bottom: max(14, safeAreaInsets.bottom, keyboard) + 8, right: 14))
        let w: CGFloat = min(384, safe.width)
        let size = CGSize(width: w, height: ceil(card.systemLayoutSizeFitting(CGSize(width: w, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height))
        let to = place(size, in: safe, s)
        let first = card.alpha == 0
        let put: () -> Void = {
            self.card.bounds.size = to.size
            self.card.center = CGPoint(x: to.midX, y: to.midY)
            self.card.layoutIfNeeded()
        }
        if first { UIView.performWithoutAnimation(put) } else if move { OrbitMotion.spring(0.36, damping: 0.9, put) } else { put() }
        if first { OrbitMotion.arrive(card, dy: 14) }
    }

    /// beside the light, never over it when there's room
    private func place(_ z: CGSize, in safe: CGRect, _ s: WalkStep) -> CGRect {
        func fit(_ x: CGFloat, _ y: CGFloat) -> CGRect {
            CGRect(x: min(max(x, safe.minX), max(safe.minX, safe.maxX - z.width)), y: min(max(y, safe.minY), max(safe.minY, safe.maxY - z.height)), width: z.width, height: z.height)
        }
        if s.plain { return fit(safe.midX - z.width / 2, safe.midY - z.height / 2) }
        guard let h = hole else { return fit(safe.midX - z.width / 2, safe.maxY - z.height) }
        let g: CGFloat = 16
        if h.maxY + g + z.height <= safe.maxY { return fit(h.midX - z.width / 2, h.maxY + g) }
        if h.minY - g - z.height >= safe.minY { return fit(h.midX - z.width / 2, h.minY - g - z.height) }
        if h.maxX + g + z.width <= safe.maxX { return fit(h.maxX + g, h.midY - z.height / 2) }
        if h.minX - g - z.width >= safe.minX { return fit(h.minX - g - z.width, h.midY - z.height / 2) }
        // something big is lit: at the end with more room
        return h.minY - safe.minY > safe.maxY - h.maxY ? fit(h.midX - z.width / 2, safe.minY) : fit(h.midX - z.width / 2, safe.maxY - z.height)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard tour != nil, let s = step else { return nil }
        if card.alpha > 0.05, card.frame.contains(point) { return card.hitTest(convert(point, to: card), with: event) ?? card }
        if s.plain { return self }
        guard let h = hole else { return nil }
        // your turn: the lit part works as always. Something to read: only the card answers
        return h.contains(point) && s.done != nil ? nil : self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // tapped in the dark: the card nods
        guard let p = touches.first?.location(in: self), !card.frame.contains(p) else { return }
        OrbitMotion.pop(card, from: 0.97)
    }
}

/// "New here? A short tour of Planner": at the bottom of a page the first time someone new opens it
final class ShellOfferBar: UIView {
    private static weak var shown: ShellOfferBar?

    static func show(_ t: WalkTour) {
        guard let w = OrbitShell.root?.window else { return }
        close()
        let b = ShellOfferBar(t)
        b.translatesAutoresizingMaskIntoConstraints = false
        w.addSubview(b)
        NSLayoutConstraint.activate([
            b.centerXAnchor.constraint(equalTo: w.centerXAnchor),
            b.bottomAnchor.constraint(equalTo: w.safeAreaLayoutGuide.bottomAnchor, constant: -18),
            b.widthAnchor.constraint(lessThanOrEqualTo: w.widthAnchor, constant: -28),
        ])
        w.layoutIfNeeded()
        shown = b
        OrbitMotion.arrive(b, dy: 24)
        DispatchQueue.main.asyncAfter(deadline: .now() + 14) { [weak b] in if let x = b, x.superview != nil { OrbitMotion.leave(x, dy: 12) } }
    }

    static func close() { if let b = shown { b.removeFromSuperview() }; shown = nil }

    private init(_ tour: WalkTour) {
        super.init(frame: .zero)
        let t = OrbitShell.state.theme
        accessibilityIdentifier = "walk-offer"
        overrideUserInterfaceStyle = t.dark ? .dark : .light
        backgroundColor = t.dark ? UIColor(white: 0.18, alpha: 1) : UIColor(red: 0.99, green: 0.985, blue: 0.97, alpha: 1)
        layer.cornerRadius = 24
        layer.cornerCurve = .continuous
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 18
        layer.shadowOffset = CGSize(width: 0, height: 6)
        let l = UILabel()
        l.text = SamutWalk.say("New here? See how \(tour.title) works", "เพิ่งใช้ครั้งแรก? ดูวิธีใช้ \(tour.title)")
        l.font = .systemFont(ofSize: 15, weight: .medium)
        l.adjustsFontSizeToFitWidth = true
        l.minimumScaleFactor = 0.7
        var c = UIButton.Configuration.filled()
        c.title = SamutWalk.say("Show me", "ดูเลย")
        c.cornerStyle = .capsule
        c.buttonSize = .small
        c.baseBackgroundColor = t.paper ? (t.dark ? t.pInk : t.pDark) : t.accent
        c.baseForegroundColor = t.paper ? (t.dark ? UIColor(white: 0.1, alpha: 1) : .white) : t.onAccent
        let yes = UIButton(configuration: c)
        yes.accessibilityIdentifier = "walk-offer-yes"
        yes.addAction(UIAction { _ in SamutWalk.start(tour.id) }, for: .touchUpInside)
        var n = UIButton.Configuration.plain()
        n.image = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        n.baseForegroundColor = .secondaryLabel
        let no = UIButton(configuration: n)
        no.accessibilityLabel = SamutWalk.say("No thanks", "ไม่เป็นไร")
        no.addAction(UIAction { [weak self] _ in if let s = self { OrbitMotion.leave(s, dy: 12) } }, for: .touchUpInside)
        for b in [yes, no] { b.setContentCompressionResistancePriority(.required, for: .horizontal) }
        let r = UIStackView(arrangedSubviews: [l, yes, no])
        r.alignment = .center
        r.spacing = 10
        r.setCustomSpacing(2, after: yes)
        r.translatesAutoresizingMaskIntoConstraints = false
        addSubview(r)
        NSLayoutConstraint.activate([
            r.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            r.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            r.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 50),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Settings › About & help › Walkthrough
final class ShellWalkList: UITableViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = SamutWalk.say("Walkthrough", "ทัวร์พาใช้แอป")
        view.accessibilityIdentifier = "walk-list"
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { s == 0 ? 1 : max(0, SamutWalk.tours.count - 1) }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? { s == 0 ? nil : SamutWalk.say("One page at a time", "ทีละหน้า") }
    override func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? {
        s == 0 ? SamutWalk.say("Samut opens the real pages and you tap the real buttons.", "Samut จะเปิดหน้าจริง แล้วให้คุณแตะปุ่มจริง") : nil
    }

    private func tour(_ ip: IndexPath) -> WalkTour { SamutWalk.tours[ip.section == 0 ? 0 : ip.row + 1] }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: ip)
        let w = tour(ip)
        var conf = UIListContentConfiguration.subtitleCell()
        conf.text = w.title
        conf.secondaryText = w.line
        conf.secondaryTextProperties.color = .secondaryLabel
        conf.image = UIImage(systemName: w.symbol)
        conf.imageProperties.reservedLayoutSize = CGSize(width: 32, height: 28)
        c.contentConfiguration = conf
        c.accessoryType = SamutWalk.seen.contains(w.id) ? .checkmark : .disclosureIndicator
        c.accessibilityIdentifier = "walk-\(w.id)"
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        SamutWalk.startFromSettings(tour(ip).id)
    }
}
