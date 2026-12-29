import UIKit
import Capacitor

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
    private var email = ""
    private var password = ""

    private let scroll = UIScrollView()
    private let column = UIStackView()
    private let card = UIView()
    private let cardStack = UIStackView()
    private let logo = UIImageView()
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak g, weak host] in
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
        logo.layer.cornerRadius = 18
        logo.layer.cornerCurve = .continuous
        logo.clipsToBounds = true
        if let url = Bundle.main.url(forResource: "icon-192", withExtension: "png", subdirectory: "public"), let img = UIImage(contentsOfFile: url.path) {
            logo.image = img
        } else {
            logo.image = UIImage(systemName: "circle.circle.fill")
        }
        logo.widthAnchor.constraint(equalToConstant: 72).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 72).isActive = true
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        cardStack.axis = .vertical
        cardStack.spacing = 12
        cardStack.isLayoutMarginsRelativeArrangement = true
        cardStack.layoutMargins = UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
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
            endEditing(true)
            guard superview != nil else { return }
            UIView.animate(withDuration: t.reduceMotion ? 0 : 0.22, animations: { self.alpha = 0 }) { _ in self.removeFromSuperview(); self.alpha = 1 }
            return
        }
        let wasHidden = kind == "none"
        let sameScreen = k == kind && !wasHidden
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
        card.backgroundColor = t.dark ? UIColor(white: 1, alpha: 0.06) : UIColor(white: 1, alpha: 0.72)
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        cardStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        messageLabel = nil
        primaryButton = nil
        buttons = []

        column.addArrangedSubview(logo)
        column.setCustomSpacing(14, after: logo)
        let name = label("Samut", t.title(28), t.text)
        column.addArrangedSubview(name)
        if kind == "boot" {
            column.addArrangedSubview(spinner)
            spinner.color = t.text3
            spinner.stopAnimating()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if self?.kind == "boot" { self?.spinner.startAnimating() } }
            setNeedsLayout()
            return
        }
        let sub = label("Your notebooks, planner and tasks — on every device.", t.font(14), t.text2, lines: 0)
        sub.textAlignment = .center
        column.addArrangedSubview(sub)
        column.setCustomSpacing(20, after: sub)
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
        if !online { cardStack.addArrangedSubview(label("You’re offline. Connect to the internet to sign in.", t.font(13), .systemRed, lines: 0)) }
        cardStack.addArrangedSubview(label("Sign in to Samut", t.font(17, .semibold), t.text))
        cardStack.addArrangedSubview(label("Use your account, or create one — it keeps your notebooks on all your devices.", t.font(13), t.text2, lines: 0))
        let providers = state["providers"] as? [String] ?? []
        if !providers.isEmpty {
            if providers.contains("apple") { cardStack.addArrangedSubview(button("Continue with Apple", symbol: "apple.logo", style: .plain) { [weak self] in self?.act("apple") }) }
            if providers.contains("google") { cardStack.addArrangedSubview(button("Continue with Google", symbol: "g.circle", style: .plain) { [weak self] in self?.act("google") }) }
            cardStack.addArrangedSubview(label("OR WITH EMAIL", t.font(11, .medium), t.text3))
        }
        let seg = UISegmentedControl(items: ["Sign in", "Create account", "Email me a link"])
        seg.selectedSegmentIndex = ["signin", "signup", "link"].firstIndex(of: mode) ?? 0
        seg.addAction(UIAction { [weak self, weak seg] _ in
            guard let self = self, let seg = seg else { return }
            self.mode = ["signin", "signup", "link"][seg.selectedSegmentIndex]
            self.state["msg"] = nil
            self.rebuild()
        }, for: .valueChanged)
        cardStack.addArrangedSubview(seg)
        if mode == "signup" {
            cardStack.addArrangedSubview(label("Samut is invite-only. After you create an account, the admin gets a request and you can start once it’s approved.", t.font(12), t.text2, lines: 0))
        }
        let em = field("you@example.com", secure: false)
        em.text = email
        em.keyboardType = .emailAddress
        em.textContentType = .username
        em.autocapitalizationType = .none
        em.autocorrectionType = .no
        em.accessibilityIdentifier = "gate-email"
        em.addAction(UIAction { [weak self, weak em] _ in self?.email = em?.text ?? "" }, for: .editingChanged)
        cardStack.addArrangedSubview(em)
        if mode != "link" {
            let pw = field(mode == "signup" ? "Choose a password (8+ characters)" : "Password", secure: true)
            pw.text = password
            pw.textContentType = mode == "signup" ? .newPassword : .password
            pw.accessibilityIdentifier = "gate-password"
            pw.addAction(UIAction { [weak self, weak pw] _ in self?.password = pw?.text ?? "" }, for: .editingChanged)
            cardStack.addArrangedSubview(pw)
            em.returnKeyType = .next
            pw.returnKeyType = .go
        } else { em.returnKeyType = .send }
        addMessage()
        let row = UIStackView()
        row.spacing = 14
        row.alignment = .center
        let go = button(mode == "signin" ? "Sign in" : mode == "signup" ? "Create account" : "Send link", style: .primary) { [weak self] in self?.submit() }
        primaryButton = go
        row.addArrangedSubview(go)
        if mode == "signin" {
            let forgot = UIButton(type: .system)
            forgot.setTitle("Forgot password?", for: .normal)
            forgot.titleLabel?.font = t.font(13)
            forgot.tintColor = primary
            forgot.addAction(UIAction { [weak self] _ in self?.forgot() }, for: .touchUpInside)
            buttons.append(forgot)
            row.addArrangedSubview(forgot)
        }
        row.addArrangedSubview(UIView())
        cardStack.addArrangedSubview(row)
        if state["canSkip"] as? Bool ?? false {
            let line = UIView()
            line.backgroundColor = t.separator
            line.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
            cardStack.addArrangedSubview(line)
            cardStack.addArrangedSubview(button("Use Samut without an account", style: .plain) { [weak self] in self?.act("noAccount") })
            cardStack.addArrangedSubview(label("Everything stays on this \(OrbitDevice.name). You can sign in later.", t.font(12), t.text2, lines: 0))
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
        let head = UIStackView(arrangedSubviews: [UIImageView(image: UIImage(systemName: denied ? "xmark.circle" : "clock")), label(denied ? "Access not approved" : "Waiting for approval", t.font(17, .semibold), t.text)])
        head.spacing = 8
        (head.arrangedSubviews[0] as? UIImageView)?.tintColor = denied ? .systemRed : primary
        cardStack.addArrangedSubview(head)
        cardStack.addArrangedSubview(label(denied ? "The admin didn’t approve \(mail) for Samut. If you think this is a mistake, contact them directly."
                                           : "Samut is invite-only. We’ve sent your request for \(mail) to the admin. You can start as soon as it’s approved — this page checks automatically.", t.font(14), t.text2, lines: 0))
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
        cardStack.addArrangedSubview(label("Samut couldn’t start", t.font(17, .semibold), t.text))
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

    private func act(_ action: String, _ extra: [String: Any] = [:]) {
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
            if mode == "link" { return act("link", ["email": email]) }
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
