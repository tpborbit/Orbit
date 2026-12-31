import AuthenticationServices
import Capacitor
import UIKit

/// What you see from the moment Orbit opens until your page is up: a native start screen (no white page or
/// "Loading…" while the web engine starts underneath), and the native sign-in, new-password, waiting-for-approval
/// and which-notebooks screens. The web app only says which one to show (`gate`) and does the work asked of it.
final class ShellGate: UIView, UITextFieldDelegate {
    /// one per window
    private static var gates: [ObjectIdentifier: ShellGate] = [:]
    static func gate(for host: UIViewController) -> ShellGate {
        let k = ObjectIdentifier(host)
        if let g = gates[k] { return g }
        let g = ShellGate()
        g.host = host
        gates[k] = g
        return g
    }

    var send: (([String: Any]) -> Void)?
    weak var host: UIViewController?
    private var kind = "boot"
    private var state: [String: Any] = [:]
    /// your form (kept while the web app answers)
    private var mode = "signin"
    /// the email and password fields are open
    private var withPassword = false
    private var email = ""
    private var password = ""

    private let scroll = UIScrollView()
    private let column = UIStackView()
    private let card = GateSheet()
    private let cardStack = UIStackView()
    private let logo = UIImageView()
    private var logoWidth: NSLayoutConstraint?
    /// a picture that comes with the web part
    static func picture(_ name: String) -> UIImage? {
        Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "public").flatMap { UIImage(contentsOfFile: $0.path) }
    }
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var t = ShellGate.cachedTheme()

    // MARK: theme (the last one used, until settings are read)

    static func remember(theme: [String: Any]) {
        if let d = try? JSONSerialization.data(withJSONObject: theme) { UserDefaults.standard.set(d, forKey: "orbit-gate-theme") }
    }
    static func cachedTheme() -> ShellTheme {
        if let d = UserDefaults.standard.data(forKey: "orbit-gate-theme"), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { return ShellTheme(j) }
        var t = ShellTheme()
        // first launch: Paper (Orbit's main look)
        t.style = "paper"
        t.dark = UITraitCollection.current.userInterfaceStyle == .dark
        if t.dark { t.text = UIColor(white: 0.95, alpha: 1); t.text2 = UIColor(white: 0.95, alpha: 0.64); t.text3 = UIColor(white: 0.95, alpha: 0.42); t.panel = UIColor(white: 0.14, alpha: 1) }
        return t
    }
    private var bgColor: UIColor {
        t.paper ? (t.dark ? UIColor(white: 0.09, alpha: 1) : UIColor(red: 0.914, green: 0.898, blue: 0.867, alpha: 1)) : t.bg
    }
    private var primary: UIColor { t.paper ? (t.dark ? t.pLight : t.pDark) : t.accent }
    private var onPrimary: UIColor { t.paper ? (t.dark ? UIColor(white: 0.1, alpha: 1) : .white) : t.onAccent }

    // MARK: on screen

    /// over everything in this window from the start
    static func show(in host: UIViewController) {
        let g = gate(for: host)
        guard g.superview == nil, g.kind != "none" else { return }
        g.frame = host.view.bounds
        g.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.addSubview(g)
        g.rebuild()
        // never stuck here: if the web app doesn't answer, there is a way to try again (what is under it is only the old
        // web layout: never shown while the native pages aren't there)
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak g, weak host] in
            guard let g = g, g.kind == "boot" else { return }
            let there = OrbitShell.instance(for: host)?.root != nil
            g.apply(there ? ["kind": "none"] : ["kind": "error", "error": "It is taking longer than usual. Your notes are safe on this \(OrbitDevice.name)."])
        }
    }

    /// stays on top of the native layout added later
    func keepOnTop() { superview?.bringSubviewToFront(self) }

    init() {
        super.init(frame: .zero)
        accessibilityIdentifier = "orbit-gate"
        scroll.alwaysBounceVertical = false
        scroll.keyboardDismissMode = .interactive
        addSubview(scroll)
        column.axis = .vertical
        column.alignment = .center
        column.spacing = 10
        scroll.addSubview(column)
        logo.contentMode = .scaleAspectFit
        // the books of the app's icon, as a sticker
        logo.image = ShellGate.picture("samut-books") ?? UIImage(systemName: "books.vertical.fill")
        logo.transform = CGAffineTransform(rotationAngle: -0.05)
        logo.layer.shadowColor = UIColor.black.cgColor
        logo.layer.shadowOpacity = 0.18
        logo.layer.shadowRadius = 5
        logo.layer.shadowOffset = CGSize(width: 0, height: 3)
        logoWidth = logo.widthAnchor.constraint(equalToConstant: 170)
        logoWidth?.isActive = true
        logo.heightAnchor.constraint(equalTo: logo.widthAnchor, multiplier: 0.8).isActive = true
        cardStack.axis = .vertical
        cardStack.spacing = 12
        cardStack.isLayoutMarginsRelativeArrangement = true
        cardStack.layoutMargins = UIEdgeInsets(top: 34, left: 30, bottom: 28, right: 30)
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(cardStack)
        NSLayoutConstraint.activate([
            cardStack.topAnchor.constraint(equalTo: card.topAnchor), cardStack.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            cardStack.leadingAnchor.constraint(equalTo: card.leadingAnchor), cardStack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        // a moment's wait shows it's working (not right away: most starts are quicker than that)
        spinner.hidesWhenStopped = true
        NotificationCenter.default.addObserver(self, selector: #selector(keyboard(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func keyboard(_ n: Notification) {
        guard let f = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue, window != nil else { return }
        let local = convert(f, from: nil)
        scroll.contentInset.bottom = max(0, bounds.maxY - local.minY)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
        let w = min(460, bounds.width - 40)
        let size = column.systemLayoutSizeFitting(CGSize(width: w, height: UIView.layoutFittingCompressedSize.height), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        let visible = bounds.height - scroll.contentInset.bottom - safeAreaInsets.top - safeAreaInsets.bottom
        let top = max(24, (visible - size.height) / 2) + safeAreaInsets.top
        column.frame = CGRect(x: (bounds.width - w) / 2, y: top, width: w, height: size.height)
        scroll.contentSize = CGSize(width: bounds.width, height: top + size.height + 24)
    }

    // MARK: from the web app

    /// { kind: boot | signin | recovery | waiting | denied | choose | error | none, email, providers, msg {ok,text}, busy, error, online, theme }
    func apply(_ d: [String: Any]) {
        let k = d["kind"] as? String ?? "boot"
        if let th = d["theme"] as? [String: Any] { t = ShellTheme(th); ShellGate.remember(theme: th) }
        if k == "none" {
            kind = k
            if let way = way, !["noAccount", "signOut", "check"].contains(way) {
                UserDefaults.standard.set(true, forKey: "samut-signed-in-once")
                registering = false
            }
            way = nil
            endEditing(true)
            guard superview != nil else { return }
            UIView.animate(withDuration: t.reduceMotion ? 0 : 0.22, animations: { self.alpha = 0 }) { _ in self.removeFromSuperview(); self.alpha = 1 }
            return
        }
        let wasHidden = kind == "none"
        // (the server has said by now which buttons there are: Google's was missing until the next start)
        let sameWays = k != "signin" || (state["providers"] as? [String] ?? []) == (d["providers"] as? [String] ?? [])
        let sameScreen = k == kind && !wasHidden && sameWays
        kind = k
        state = d
        if let e = d["email"] as? String, !e.isEmpty, email.isEmpty { email = e }
        if wasHidden, let host = host { ShellGate.show(in: host) }
        // same screen (an answer came in): only the message and the busy state change, your typing stays
        if sameScreen, let msg = messageLabel {
            updateMessage(msg)
            updateBusy()
            return
        }
        rebuild()
    }

    // MARK: building

    private var messageLabel: UILabel?
    private var primaryButton: UIButton?
    private var buttons: [UIButton] = []

    private func rebuild() {
        backgroundColor = bgColor
        card.look(dark: t.dark, tape: t.paper ? t.pLight : t.accent)
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        cardStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        messageLabel = nil
        primaryButton = nil
        buttons = []

        let signin = kind == "signin"
        logoWidth?.constant = kind == "boot" ? 170 : signin ? 190 : 120
        let name = label("Samut", t.title(signin ? 36 : 28), t.text)
        if kind == "boot" {
            column.addArrangedSubview(logo)
            column.setCustomSpacing(18, after: logo)
            column.addArrangedSubview(name)
            column.addArrangedSubview(spinner)
            spinner.color = t.text3
            spinner.stopAnimating()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if self?.kind == "boot" { self?.spinner.startAnimating() } }
            setNeedsLayout()
            return
        }
        // one sheet of paper: the sticker, the name, then what is asked
        let head = UIStackView(arrangedSubviews: [logo, name])
        head.axis = .vertical
        head.alignment = .center
        head.spacing = 12
        cardStack.addArrangedSubview(head)
        cardStack.setCustomSpacing(signin ? 4 : 16, after: head)
        column.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true

        switch kind {
        case "signin": buildSignIn()
        case "recovery": buildRecovery()
        case "waiting", "denied": buildWaiting()
        case "choose": buildChoose()
        default: buildError()
        }
        updateBusy()
        setNeedsLayout()
    }

    private func buildSignIn() {
        let online = state["online"] as? Bool ?? true
        let ways = state["providers"] as? [String] ?? []
        // two clear pages: a new account, or the one you have
        let new = registering && !ways.isEmpty
        if !ways.isEmpty {
            let seg = UISegmentedControl(items: ["Create account", "Sign in"])
            seg.selectedSegmentIndex = new ? 0 : 1
            seg.accessibilityIdentifier = "gate-new-or-back"
            seg.setTitleTextAttributes([.font: t.font(14, .semibold), .foregroundColor: t.text], for: .normal)
            seg.heightAnchor.constraint(equalToConstant: 38).isActive = true
            seg.addAction(UIAction { [weak self, weak seg] _ in
                self?.registering = seg?.selectedSegmentIndex == 0
                self?.withPassword = false
                self?.state["msg"] = nil
                self?.rebuild()
            }, for: .valueChanged)
            if let above = cardStack.arrangedSubviews.last { cardStack.setCustomSpacing(18, after: above) }
            cardStack.addArrangedSubview(seg)
            cardStack.setCustomSpacing(18, after: seg)
        }
        let line = label(new ? "Make your free account" : withPassword || ways.isEmpty ? "Sign in with your email" : "Welcome back", t.font(15), t.text2, lines: 0)
        line.textAlignment = .center
        cardStack.addArrangedSubview(line)
        cardStack.setCustomSpacing(22, after: line)
        if new {
            let list = UIStackView()
            list.axis = .vertical
            list.spacing = 10
            for (icon, words) in [("checkmark.circle", "Tasks, planner and cards on all your devices"), ("icloud", "Notebooks sync through your iCloud"), ("lock", "No new password and no ads")] {
                let i = UIImageView(image: UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)))
                i.tintColor = primary
                i.contentMode = .center
                i.widthAnchor.constraint(equalToConstant: 24).isActive = true
                let row = UIStackView(arrangedSubviews: [i, label(words, t.font(14), t.text, lines: 0)])
                row.spacing = 8
                row.alignment = .center
                list.addArrangedSubview(row)
            }
            cardStack.setCustomSpacing(12, after: line)
            cardStack.addArrangedSubview(list)
            cardStack.setCustomSpacing(20, after: list)
        }
        if !online {
            let off = label("You’re offline. Connect to the internet to sign in.", t.font(13), .systemRed, lines: 0)
            off.textAlignment = .center
            cardStack.addArrangedSubview(off)
        }
        let providers = state["providers"] as? [String] ?? []
        if providers.contains("apple") {
            // (Apple's own button: its look is a rule of the App Store)
            let b = ASAuthorizationAppleIDButton(authorizationButtonType: .continue, authorizationButtonStyle: t.dark ? .white : .black)
            b.cornerRadius = 12
            b.heightAnchor.constraint(equalToConstant: 48).isActive = true
            b.accessibilityIdentifier = "gate-apple"
            b.addAction(UIAction { [weak self] _ in if !(self?.state["busy"] as? Bool ?? false) { self?.act("apple") } }, for: .touchUpInside)
            cardStack.addArrangedSubview(b)
        }
        if providers.contains("google") {
            let b = button("Continue with Google", style: .plain) { [weak self] in self?.act("google") }
            // (Google's own rules: its coloured letter, on white, as tall as Apple's button)
            b.configuration?.image = ShellGate.picture("google-g").map { g in
                UIGraphicsImageRenderer(size: CGSize(width: 18, height: 18)).image { _ in g.draw(in: CGRect(x: 0, y: 0, width: 18, height: 18)) }.withRenderingMode(.alwaysOriginal)
            }
            b.configuration?.imagePadding = 8
            b.configuration?.baseBackgroundColor = .white
            b.configuration?.background.backgroundColor = .white
            b.configuration?.baseForegroundColor = UIColor(white: 0.12, alpha: 1)
            b.configuration?.background.strokeColor = UIColor(white: 0, alpha: 0.22)
            b.configuration?.background.strokeWidth = 1
            b.configuration?.cornerStyle = .fixed
            b.configuration?.background.cornerRadius = 12
            b.heightAnchor.constraint(equalToConstant: 48).isActive = true
            b.accessibilityIdentifier = "gate-google"
            cardStack.addArrangedSubview(b)
        }
        if new {
            addMessage()
            cardStack.addArrangedSubview(agreement())
            addSkip()
            return
        }
        // a password is for the accounts that have one (a new account comes with Apple or Google: no email to wait for)
        if !providers.isEmpty && !withPassword {
            addMessage()
            let other = UIButton(type: .system)
            other.setTitle("Sign in with a password", for: .normal)
            other.titleLabel?.font = t.font(14)
            other.tintColor = t.text2
            other.accessibilityIdentifier = "gate-password-way"
            other.addAction(UIAction { [weak self] _ in self?.withPassword = true; self?.state["msg"] = nil; self?.rebuild() }, for: .touchUpInside)
            buttons.append(other)
            cardStack.addArrangedSubview(other)
            addSkip()
            return
        }
        mode = "signin"
        let em = field("you@example.com", secure: false)
        em.text = email
        em.keyboardType = .emailAddress
        em.textContentType = .username
        em.autocapitalizationType = .none
        em.autocorrectionType = .no
        em.accessibilityIdentifier = "gate-email"
        em.addAction(UIAction { [weak self, weak em] _ in self?.email = em?.text ?? "" }, for: .editingChanged)
        cardStack.addArrangedSubview(em)
        do {
            let pw = field("Password", secure: true)
            pw.text = password
            pw.textContentType = .password
            pw.accessibilityIdentifier = "gate-password"
            pw.addAction(UIAction { [weak self, weak pw] _ in self?.password = pw?.text ?? "" }, for: .editingChanged)
            cardStack.addArrangedSubview(pw)
            em.returnKeyType = .next
            pw.returnKeyType = .go
        }
        addMessage()
        let go = button("Sign in", style: .primary) { [weak self] in self?.submit() }
        go.heightAnchor.constraint(equalToConstant: 48).isActive = true
        primaryButton = go
        cardStack.addArrangedSubview(go)
        func small(_ title: String, _ id: String, _ tap: @escaping () -> Void) -> UIButton {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = t.font(14)
            b.tintColor = primary
            b.accessibilityIdentifier = id
            b.addAction(UIAction { _ in tap() }, for: .touchUpInside)
            buttons.append(b)
            return b
        }
        let row = UIStackView()
        row.distribution = .equalSpacing
        row.addArrangedSubview(small("Forgot password?", "gate-forgot") { [weak self] in self?.forgot() })
        if !providers.isEmpty {
            row.addArrangedSubview(small("Use Apple or Google", "gate-other-ways") { [weak self] in self?.withPassword = false; self?.state["msg"] = nil; self?.rebuild() })
        }
        cardStack.addArrangedSubview(row)
        addSkip()
    }

    /// "Create account" is shown first until this iPad has signed in once
    private lazy var registering = !UserDefaults.standard.bool(forKey: "samut-signed-in-once") && email.isEmpty

    private func agreement() -> UIView {
        let v = UITextView()
        v.isEditable = false
        v.isScrollEnabled = false
        v.backgroundColor = .clear
        v.textContainerInset = .zero
        let mid = NSMutableParagraphStyle()
        mid.alignment = .center
        let s = NSMutableAttributedString(string: "By creating an account you agree to the Terms and Privacy.", attributes: [.font: t.font(12), .foregroundColor: t.text2, .paragraphStyle: mid])
        for (word, page) in [("Terms", "terms"), ("Privacy", "privacy")] {
            s.addAttribute(.link, value: "https://orbit-app-pb-e2c0.vercel.app/\(page).html", range: (s.string as NSString).range(of: word))
        }
        v.attributedText = s
        v.linkTextAttributes = [.foregroundColor: primary, .underlineStyle: NSUnderlineStyle.single.rawValue]
        v.accessibilityIdentifier = "gate-agreement"
        return v
    }

    private func addSkip() {
        if state["canSkip"] as? Bool ?? false {
            let skip = UIButton(type: .system)
            skip.setTitle("Not now", for: .normal)
            skip.titleLabel?.font = t.font(16, .semibold)
            skip.tintColor = primary
            skip.accessibilityIdentifier = "gate-skip"
            skip.addAction(UIAction { [weak self] _ in self?.act("noAccount") }, for: .touchUpInside)
            buttons.append(skip)
            cardStack.addArrangedSubview(skip)
            let why = label("No account needed to write. Notes stay on this \(OrbitDevice.name).", t.font(12), t.text3, lines: 0)
            why.textAlignment = .center
            cardStack.addArrangedSubview(why)
        }
    }

    private func buildRecovery() {
        cardStack.addArrangedSubview(label("Set a new password", t.font(17, .semibold), t.text))
        let pw = field("New password (8+ characters)", secure: true)
        pw.textContentType = .newPassword
        pw.returnKeyType = .done
        pw.addAction(UIAction { [weak self, weak pw] _ in self?.password = pw?.text ?? "" }, for: .editingChanged)
        cardStack.addArrangedSubview(pw)
        addMessage()
        let go = button("Save password", style: .primary) { [weak self] in self?.submit() }
        primaryButton = go
        cardStack.addArrangedSubview(go)
    }

    private func buildWaiting() {
        let denied = kind == "denied"
        let mail = (state["email"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "this account"
        let head = UIStackView(arrangedSubviews: [UIImageView(image: UIImage(systemName: denied ? "xmark.circle" : "clock")), label(denied ? "Access not approved" : "Almost ready", t.font(17, .semibold), t.text)])
        head.spacing = 8
        (head.arrangedSubviews[0] as? UIImageView)?.tintColor = denied ? .systemRed : primary
        cardStack.addArrangedSubview(head)
        cardStack.addArrangedSubview(label(denied ? "The admin didn’t approve \(mail) for Samut. If you think this is a mistake, contact them directly."
                                           : "Your account \(mail) is almost ready. This page checks by itself and opens Samut as soon as it is.", t.font(14), t.text2, lines: 0))
        addMessage()
        let row = UIStackView()
        row.spacing = 10
        if !denied {
            let check = button("Check again", symbol: "arrow.clockwise", style: .primary) { [weak self] in self?.act("check") }
            primaryButton = check
            row.addArrangedSubview(check)
        }
        row.addArrangedSubview(button("Sign out", symbol: "rectangle.portrait.and.arrow.right", style: .plain) { [weak self] in self?.act("signOut") })
        row.addArrangedSubview(UIView())
        cardStack.addArrangedSubview(row)
    }

    private func buildChoose() {
        let mail = state["email"] as? String ?? ""
        cardStack.addArrangedSubview(label("Welcome, \(mail)", t.font(17, .semibold), t.text, lines: 0))
        cardStack.addArrangedSubview(label("This \(OrbitDevice.name) has notebooks from a different account. What should happen to them?", t.font(14), t.text2, lines: 0))
        addMessage()
        let add = button("Add them to this account", style: .primary) { [weak self] in self?.act("upload") }
        primaryButton = add
        cardStack.addArrangedSubview(add)
        cardStack.addArrangedSubview(button("Start empty on this \(OrbitDevice.name)", style: .plain) { [weak self] in self?.confirmFresh() })
        cardStack.addArrangedSubview(button("Use a different account", symbol: "rectangle.portrait.and.arrow.right", style: .plain) { [weak self] in self?.act("signOut") })
    }

    private func buildError() {
        cardStack.addArrangedSubview(label("Samut is slow to open", t.font(17, .semibold), t.text))
        cardStack.addArrangedSubview(label(state["error"] as? String ?? "Something went wrong.", t.font(13), t.text2, lines: 0))
        let again = button("Try again", symbol: "arrow.clockwise", style: .primary) { [weak self] in self?.act("reload") }
        primaryButton = again
        cardStack.addArrangedSubview(again)
    }

    // MARK: pieces

    private func label(_ s: String, _ f: UIFont, _ c: UIColor, lines: Int = 1) -> UILabel {
        let l = UILabel()
        l.text = s
        l.font = f
        l.textColor = c
        l.numberOfLines = lines
        return l
    }

    private func field(_ placeholder: String, secure: Bool) -> UITextField {
        let f = UITextField()
        f.isSecureTextEntry = secure
        f.font = t.font(16)
        f.textColor = t.text
        f.tintColor = primary
        f.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: t.text3])
        f.backgroundColor = t.dark ? UIColor(white: 1, alpha: 0.08) : UIColor(white: 0, alpha: 0.05)
        f.layer.cornerRadius = 12
        f.layer.cornerCurve = .continuous
        f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        f.leftViewMode = .always
        f.heightAnchor.constraint(equalToConstant: 46).isActive = true
        f.delegate = self
        f.accessibilityLabel = placeholder
        return f
    }

    private enum Style { case primary, plain }
    private func button(_ title: String, symbol: String? = nil, style: Style, _ run: @escaping () -> Void) -> UIButton {
        var c = style == .primary ? UIButton.Configuration.filled() : UIButton.Configuration.tinted()
        c.title = title
        c.cornerStyle = .large
        c.baseBackgroundColor = style == .primary ? primary : (t.dark ? UIColor(white: 1, alpha: 0.1) : UIColor(white: 0, alpha: 0.06))
        c.baseForegroundColor = style == .primary ? onPrimary : t.text
        c.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
        if let s = symbol { c.image = UIImage(systemName: s); c.imagePadding = 8 }
        c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [f = t.font(15, .semibold)] a in var a = a; a.font = f; return a }
        let b = UIButton(configuration: c)
        b.accessibilityLabel = title
        b.addAction(UIAction { _ in run() }, for: .touchUpInside)
        buttons.append(b)
        return b
    }

    private func addMessage() {
        let m = label("", t.font(13), t.text2, lines: 0)
        m.accessibilityIdentifier = "gate-message"
        messageLabel = m
        cardStack.addArrangedSubview(m)
        updateMessage(m)
    }

    private func updateMessage(_ m: UILabel) {
        let msg = state["msg"] as? [String: Any]
        m.text = msg?["text"] as? String
        m.textColor = (msg?["ok"] as? Bool ?? false) ? primary : .systemRed
        m.isHidden = (m.text ?? "").isEmpty
        setNeedsLayout()
    }

    private func updateBusy() {
        let busy = state["busy"] as? Bool ?? false
        buttons.forEach { $0.isEnabled = !busy }
        if let b = primaryButton {
            b.configuration?.showsActivityIndicator = busy
        }
    }

    // MARK: actions (done by the web app, which answers with the next screen or a message)

    private func say(_ text: String, ok: Bool = false) {
        state["msg"] = ["ok": ok, "text": text]
        if let m = messageLabel { updateMessage(m) }
    }

    /// what was tapped last
    private var way: String?

    private func act(_ action: String, _ extra: [String: Any] = [:]) {
        way = action
        endEditing(true)
        state["busy"] = true
        state["msg"] = nil
        if let m = messageLabel { updateMessage(m) }
        updateBusy()
        var d = extra
        d["action"] = action
        // (the web app may be what doesn't answer: loaded again from here)
        if action == "reload", let web = (host as? CAPBridgeViewController)?.webView { kind = "boot"; rebuild(); web.reload(); return }
        send?(d)
    }

    private var validEmail: Bool {
        email.trimmingCharacters(in: .whitespaces).range(of: #"^\S+@\S+\.\S+$"#, options: .regularExpression) != nil
    }

    private func submit() {
        switch kind {
        case "recovery":
            guard password.count >= 8 else { return say("Use at least 8 characters.") }
            act("newPassword", ["password": password])
        case "signin":
            guard validEmail else { return say("Enter a valid email address.") }
            guard password.count >= 8 else { return say("Use at least 8 characters for the password.") }
            act(mode, ["email": email, "password": password])
        default:
            primaryButton?.sendActions(for: .touchUpInside)
        }
    }

    private func forgot() {
        guard validEmail else { return say("Enter your email first.") }
        act("reset", ["email": email])
    }

    private func confirmFresh() {
        let a = UIAlertController(title: "Remove them from this \(OrbitDevice.name)?", message: "They stay in the other account’s cloud. This \(OrbitDevice.name) then shows only this account’s notebooks.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Remove from \(OrbitDevice.name)", style: .destructive) { [weak self] _ in self?.act("fresh") })
        window?.rootViewController?.present(a, animated: true)
    }

    func textFieldShouldReturn(_ f: UITextField) -> Bool {
        if f.returnKeyType == .next, let i = cardStack.arrangedSubviews.firstIndex(of: f),
           let next = cardStack.arrangedSubviews[(i + 1)...].first(where: { $0 is UITextField }) {
            next.becomeFirstResponder()
            return false
        }
        submit()
        return false
    }
}

/// A sheet of Samut's ruled paper, held by a strip of tape
private final class GateSheet: UIView {
    private let tape = TapeStrip()
    private var line = UIColor.clear

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 8
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowRadius = 22
        layer.shadowOffset = CGSize(width: 0, height: 10)
        contentMode = .redraw
        isOpaque = false
        addSubview(tape)
    }
    required init?(coder: NSCoder) { fatalError() }

    func look(dark: Bool, tape c: UIColor) {
        backgroundColor = dark ? UIColor(white: 0.145, alpha: 1) : UIColor(red: 0.996, green: 0.988, blue: 0.969, alpha: 1)
        line = dark ? UIColor(white: 1, alpha: 0.03) : UIColor(red: 0.30, green: 0.42, blue: 0.58, alpha: 0.055)
        layer.shadowOpacity = dark ? 0.5 : 0.16
        tape.colour = c
        setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 8).cgPath
        tape.transform = .identity
        tape.frame = CGRect(x: bounds.midX - 62, y: -15, width: 124, height: 30)
        tape.transform = CGAffineTransform(rotationAngle: -0.035)
    }

    override func draw(_ r: CGRect) {
        line.setFill()
        var y: CGFloat = 44
        while y < bounds.height - 14 { UIRectFillUsingBlendMode(CGRect(x: 0, y: y, width: bounds.width, height: 1), .normal); y += 30 }
    }

    private final class TapeStrip: UIView {
        var colour = UIColor.gray { didSet { setNeedsDisplay() } }
        override init(frame: CGRect) { super.init(frame: frame); isOpaque = false; backgroundColor = .clear; isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { fatalError() }
        override func draw(_ r: CGRect) {
            // torn ends, soft stripes
            let p = UIBezierPath(), n = 5, h = bounds.height, w = bounds.width
            p.move(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: w, y: 0))
            for i in 1...n * 2 { p.addLine(to: CGPoint(x: i % 2 == 1 ? w - 4 : w, y: h * CGFloat(i) / CGFloat(n * 2))) }
            for i in 0..<n * 2 { p.addLine(to: CGPoint(x: i % 2 == 1 ? 4 : 0, y: h * CGFloat(n * 2 - i) / CGFloat(n * 2))) }
            p.close()
            colour.withAlphaComponent(0.78).setFill()
            p.fill()
            p.addClip()
            UIColor(white: 1, alpha: 0.28).setStroke()
            var x: CGFloat = -h
            while x < w { let s = UIBezierPath(); s.lineWidth = 4; s.move(to: CGPoint(x: x, y: h)); s.addLine(to: CGPoint(x: x + h, y: 0)); s.stroke(); x += 13 }
        }
    }
}
