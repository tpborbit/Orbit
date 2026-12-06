import UIKit

/// Focus: the timer (focus / short break / long break), start, pause, stop, what you're working on,
/// and today's sessions. The timer, sounds and records stay the web app's (so they sync).
final class ShellFocus: ShellPage {
    private var clock: Timer?
    private weak var timeLabel: UILabel?
    private weak var ring: ShellRing?
    private weak var oven: ShellOven?
    /// how the timer looks: the ring, or a cookie baking in an oven
    private var look: String {
        get { UserDefaults.standard.string(forKey: "orbit-focus-look") ?? "timer" }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-focus-look") }
    }

    override func apply(_ s: ShellState) {
        super.apply(s)
        clock?.invalidate()
        if s.focusStatus == "running" {
            clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        }
    }

    private func tick() {
        guard !isHidden else { return }
        let st = OrbitShell.state
        let secs = Int(st.focusLeft.rounded(.up))
        timeLabel?.text = secs >= 3600 ? String(format: "%d:%02d:%02d", secs / 3600, secs / 60 % 60, secs % 60) : String(format: "%02d:%02d", secs / 60, secs % 60)
        let planned = max(1, st.focusLink.num("planned"))
        ring?.progress = CGFloat(1 - st.focusLeft * 1000 / planned)
        ring?.setNeedsDisplay()
        oven?.progress = CGFloat(1 - st.focusLeft * 1000 / planned)
        oven?.setNeedsDisplay()
    }

    override func build() -> [UIView] {
        let today = ShellDates.key()
        let idle = st.focusStatus == "idle"
        let mode = st.focusMode
        var out: [UIView] = [header("Focus", nil, buttons: [button("Study With Me", symbol: "play.rectangle") { [weak self] in self?.root?.go("/study") }])]

        let modes = UISegmentedControl(items: ["Focus", "Short break", "Long break"])
        let keys = ["focus", "short_break", "long_break"]
        modes.selectedSegmentIndex = keys.firstIndex(of: mode) ?? 0
        modes.selectedSegmentTintColor = t.accent
        modes.setTitleTextAttributes([.foregroundColor: t.onAccent, .font: t.font(14, .semibold)], for: .selected)
        modes.setTitleTextAttributes([.foregroundColor: t.text, .font: t.font(14)], for: .normal)
        modes.isEnabled = idle
        modes.addAction(UIAction { _ in OrbitShell.command("focusMode", ["mode": keys[modes.selectedSegmentIndex]]) }, for: .valueChanged)

        let r = ShellRing()
        r.color = mode == "focus" ? t.accent : .systemGreen
        r.track = t.hover
        r.line = 16
        r.backgroundColor = .clear
        let planned = max(1, st.focusLink.num("planned"))
        r.progress = idle ? 0 : CGFloat(1 - st.focusLeft * 1000 / planned)
        ring = r
        let secs = Int(idle ? planned / 1000 : st.focusLeft.rounded(.up))
        let tl = label(String(format: "%02d:%02d", secs / 60, secs % 60), .monospacedDigitSystemFont(ofSize: 64, weight: .bold), t.text)
        tl.textAlignment = .center
        tl.accessibilityIdentifier = "shell-focus-time"
        timeLabel = tl
        let sub = label(st.focusStatus == "paused" ? "Paused" : mode == "focus" ? "Focus · session \(Int(st.focusLink.num("focusCount")) + 1)" : "Break", t.font(15, .medium), t.text2)
        sub.textAlignment = .center
        let baking = look == "cookie"
        let box = sized(UIView(), w: 300, h: baking ? 330 : 300)
        if baking {
            // the cookie bakes while you focus: pale dough → golden, chips and all
            let o = ShellOven()
            o.progress = idle ? 0 : r.progress
            o.breakTime = mode != "focus"
            o.backgroundColor = .clear
            o.frame = CGRect(x: 10, y: 0, width: 280, height: 230)
            o.accessibilityIdentifier = "shell-focus-oven"
            oven = o
            ring = nil
            [o, tl, sub].forEach { box.addSubview($0) }
            tl.font = .monospacedDigitSystemFont(ofSize: 48, weight: .bold)
            tl.frame = CGRect(x: 0, y: 238, width: 300, height: 56)
            sub.frame = CGRect(x: 0, y: 296, width: 300, height: 24)
        } else {
            oven = nil
            [r, tl, sub].forEach { box.addSubview($0) }
            r.frame = CGRect(x: 0, y: 0, width: 300, height: 300)
            tl.frame = CGRect(x: 0, y: 110, width: 300, height: 70)
            sub.frame = CGRect(x: 0, y: 180, width: 300, height: 24)
        }
        // the look: Timer · Cookie oven · Café (each its own mode)
        let looks = UISegmentedControl(items: ["Timer", "Cookie oven", "Café"])
        looks.selectedSegmentIndex = baking ? 1 : 0
        looks.accessibilityIdentifier = "shell-focus-look"
        looks.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            switch looks.selectedSegmentIndex {
            case 2:
                looks.selectedSegmentIndex = baking ? 1 : 0
                OrbitShell.command("cafe")
                self.root?.showWeb()
            case 1: self.look = "cookie"; self.refresh()
            default: self.look = "timer"; self.refresh()
            }
        }, for: .valueChanged)
        // ready-made lengths, or your own
        let fm = Int(st.focusPrefs.num("focusMin")), sm = Int(st.focusPrefs.num("shortBreakMin"))
        func preset(_ f: Int, _ b: Int) -> UIButton {
            var c = UIButton.Configuration.filled()
            let on = fm == f && sm == b
            c.title = "\(f) / \(b)"
            c.cornerStyle = .capsule
            c.baseBackgroundColor = on ? t.accent : t.hover
            c.baseForegroundColor = on ? t.onAccent : t.text
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = self.t.font(13, .semibold); return a }
            let x = UIButton(configuration: c)
            x.accessibilityLabel = "\(f) minutes focus, \(b) minutes break"
            x.accessibilityIdentifier = "shell-focus-preset-\(f)"
            x.isEnabled = idle
            x.addAction(UIAction { _ in OrbitShell.command("focusDurations", ["patch": ["focusMin": f, "shortBreakMin": b]]) }, for: .touchUpInside)
            return x
        }
        var cc = UIButton.Configuration.filled()
        let isCustom = !((fm == 25 && sm == 5) || (fm == 50 && sm == 10))
        cc.title = isCustom ? "\(fm) / \(sm) · Custom" : "Custom…"
        cc.cornerStyle = .capsule
        cc.baseBackgroundColor = isCustom ? t.accent : t.hover
        cc.baseForegroundColor = isCustom ? t.onAccent : t.text
        let custom = UIButton(configuration: cc)
        custom.accessibilityIdentifier = "shell-focus-custom"
        custom.isEnabled = idle
        custom.addAction(UIAction { [weak self] _ in self?.askCustom(fm, sm) }, for: .touchUpInside)
        let presets = row([spacer(), preset(25, 5), preset(50, 10), custom, spacer()], spacing: 8)

        let main = button(idle ? "Start" : st.focusStatus == "running" ? "Pause" : "Resume", symbol: st.focusStatus == "running" ? "pause.fill" : "play.fill", primary: true) {
            let s = OrbitShell.state.focusStatus
            OrbitShell.command(s == "idle" ? "focusStart" : s == "running" ? "focusPause" : "focusResume")
        }
        main.accessibilityIdentifier = "shell-focus-main"
        var controls: [UIView] = [main]
        if !idle { controls.append(button("Stop", symbol: "stop.fill") { OrbitShell.command("focusStop") }) }

        // what you're working on
        let taskId = st.focusLink.str("taskId")
        let current = st.tasks.first { $0.str("id") == taskId }?.str("title") ?? (st.focusLink.str("subject").isEmpty ? "Nothing chosen" : st.focusLink.str("subject"))
        let todays = st.tasks.filter { $0.str("status") != "done" && ($0.str("dueDate") == today || $0.str("dueDate").isEmpty) }.prefix(12)
        var pick = UIButton.Configuration.gray()
        pick.title = "Working on: \(current)"
        pick.image = UIImage(systemName: "chevron.up.chevron.down")
        pick.imagePlacement = .trailing
        pick.imagePadding = 6
        pick.baseForegroundColor = t.text
        pick.baseBackgroundColor = t.hover
        let pb = UIButton(configuration: pick)
        pb.showsMenuAsPrimaryAction = true
        pb.menu = UIMenu(children: [UIAction(title: "Nothing") { _ in OrbitShell.command("focusLink", ["taskId": "", "subject": ""]) }] + todays.map { x in
            UIAction(title: x.str("title"), state: x.str("id") == taskId ? .on : .off) { _ in OrbitShell.command("focusLink", ["taskId": x.str("id")]) }
        })
        let timerCard = card(nil, [looks, modes, row([spacer(), box, spacer()]), presets, row([spacer()] + controls + [spacer()], spacing: 12), row([spacer(), pb, spacer()])], padding: 20)

        // today's sessions
        let sessions = st.sessions.filter { $0.str("date") == today && $0.str("mode") == "focus" }.sorted { $0.num("startedAt") > $1.num("startedAt") }
        let total = sessions.reduce(0) { $0 + $1.num("elapsedMs") }
        var list: [UIView] = [row([label(ShellDates.minutes(total), t.font(28, .bold), t.text), label("focused today", t.font(14), t.text2), spacer()], align: .lastBaseline)]
        for x in sessions.prefix(10) {
            let s = Date(timeIntervalSince1970: x.num("startedAt") / 1000)
            let what = st.tasks.first { $0.str("id") == x.str("taskId") }?.str("title") ?? (x.str("subject").isEmpty ? "Focus" : x.str("subject"))
            list.append(row([label(ShellDates.fmt(s, "HH:mm"), .monospacedDigitSystemFont(ofSize: 13, weight: .medium), t.text2), label(what, t.font(14, .medium), t.text), spacer(), label(ShellDates.minutes(x.num("elapsedMs")), t.font(13), x.str("status") == "completed" ? t.accentText : t.text3)]))
        }
        if sessions.isEmpty { list.append(empty("No sessions yet today.")) }
        let baked = sessions.filter { $0.str("status") == "completed" }.count
        if look == "cookie" { list.insert(label(baked == 0 ? "No cookies baked yet today" : String(repeating: "🍪", count: min(baked, 12)) + "  \(baked) baked today", t.font(15, .medium), t.text), at: 1) }
        func lengthButton(_ title: String, _ key: String, _ opts: [Int]) -> UIView {
            let cur = Int(st.focusPrefs.num(key))
            let b = UIButton(type: .system)
            b.setTitle("\(title) \(cur)m", for: .normal)
            b.titleLabel?.font = t.font(12, .semibold)
            b.tintColor = t.text2
            b.accessibilityLabel = "\(title) length"
            b.menu = UIMenu(title: title, children: opts.map { m in UIAction(title: "\(m) minutes", state: m == cur ? .on : .off) { _ in OrbitShell.command("focusDurations", ["patch": [key: m]]) } })
            b.showsMenuAsPrimaryAction = true
            return b
        }
        list.append(row([lengthButton("Focus", "focusMin", [15, 20, 25, 30, 45, 50, 60, 90]), lengthButton("Short", "shortBreakMin", [3, 5, 10, 15]), lengthButton("Long", "longBreakMin", [10, 15, 20, 30]), spacer()], spacing: 8))
        // Café mode (the cosy café scene, sounds and cups): opens in place, under the sidebar or Paper's tabs
        let cafe = button("Café mode", symbol: "cup.and.saucer.fill") { [weak self] in
            OrbitShell.command("cafe")
            self?.root?.showWeb()
        }
        cafe.accessibilityIdentifier = "shell-cafe"
        list.append(cafe)
        list.append(button("More focus options (sounds, cups)", symbol: "slider.horizontal.3") { [weak self] in
            self?.root?.showWeb()
        })
        let sessCard = card("Today", list)
        sessCard.widthAnchor.constraint(equalToConstant: 320).isActive = true
        out.append(row([timerCard, sessCard], spacing: 14, align: .top))
        return out
    }

    /// your own focus and break lengths
    private func askCustom(_ f: Int, _ b: Int) {
        guard let vc = window?.rootViewController.map({ var v = $0; while let p = v.presentedViewController { v = p }; return v }) else { return }
        let a = UIAlertController(title: "Custom times", message: "Minutes of focus, then minutes of break.", preferredStyle: .alert)
        a.addTextField { $0.placeholder = "Focus minutes"; $0.text = "\(f)"; $0.keyboardType = .numberPad }
        a.addTextField { $0.placeholder = "Break minutes"; $0.text = "\(b)"; $0.keyboardType = .numberPad }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Set", style: .default) { _ in
            let nf = max(1, min(240, Int(a.textFields?[0].text ?? "") ?? f))
            let nb = max(1, min(120, Int(a.textFields?[1].text ?? "") ?? b))
            OrbitShell.command("focusDurations", ["patch": ["focusMin": nf, "shortBreakMin": nb]])
        })
        vc.present(a, animated: true)
    }
}

/// an oven with a window: the cookie inside bakes as the focus goes on (pale dough, spreading, golden, chips)
final class ShellOven: UIView {
    var progress: CGFloat = 0
    var breakTime = false
    override func draw(_ rect: CGRect) {
        let p = max(0, min(1, progress))
        let w = bounds.width, h = bounds.height
        // the oven
        let body = UIBezierPath(roundedRect: CGRect(x: 4, y: 4, width: w - 8, height: h - 8), cornerRadius: 22)
        UIColor(red: 0.86, green: 0.36, blue: 0.30, alpha: 1).setFill(); body.fill()
        // knobs
        for i in 0..<3 {
            let k = UIBezierPath(ovalIn: CGRect(x: 30 + CGFloat(i) * 34, y: 16, width: 20, height: 20))
            UIColor(white: 0.97, alpha: 1).setFill(); k.fill()
            let tick = UIBezierPath(); tick.move(to: CGPoint(x: 40 + CGFloat(i) * 34, y: 19)); tick.addLine(to: CGPoint(x: 40 + CGFloat(i) * 34, y: 26))
            UIColor(white: 0.3, alpha: 1).setStroke(); tick.lineWidth = 2; tick.stroke()
        }
        // the light: on while baking
        let light = UIBezierPath(ovalIn: CGRect(x: w - 44, y: 18, width: 14, height: 14))
        (p > 0 && p < 1 && !breakTime ? UIColor(red: 1, green: 0.82, blue: 0.3, alpha: 1) : UIColor(white: 0.55, alpha: 1)).setFill(); light.fill()
        // the window, glowing warmer as it heats
        let win = CGRect(x: 24, y: 48, width: w - 48, height: h - 72)
        let glass = UIBezierPath(roundedRect: win, cornerRadius: 14)
        UIColor(red: 0.16 + 0.25 * p, green: 0.11 + 0.10 * p, blue: 0.09, alpha: 1).setFill(); glass.fill()
        UIColor(white: 0.95, alpha: 1).setStroke(); glass.lineWidth = 4; glass.stroke()
        // the tray
        let trayY = win.maxY - 26
        let tray = UIBezierPath(roundedRect: CGRect(x: win.minX + 14, y: trayY, width: win.width - 28, height: 6), cornerRadius: 3)
        UIColor(white: 0.7, alpha: 1).setFill(); tray.fill()
        // the cookie: grows a little, pale → golden brown
        let r = 30 + 12 * p
        let c = CGPoint(x: win.midX, y: trayY - r * 0.42)
        let dough = UIColor(red: 0.96 - 0.18 * p, green: 0.88 - 0.30 * p, blue: 0.70 - 0.42 * p, alpha: 1)
        let cookie = UIBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r * 0.45, width: r * 2, height: r * 0.9))
        dough.setFill(); cookie.fill()
        // chips appear as it bakes
        let chips: [(CGFloat, CGFloat)] = [(-0.45, -0.1), (0.2, -0.2), (0.5, 0.1), (-0.1, 0.15), (-0.6, 0.15), (0.35, 0.25)]
        for (i, ch) in chips.enumerated() where p > CGFloat(i) / CGFloat(chips.count + 1) {
            let d = UIBezierPath(ovalIn: CGRect(x: c.x + ch.0 * r - 4, y: c.y + ch.1 * r * 0.45 * 2 - 3, width: 8, height: 6))
            UIColor(red: 0.30, green: 0.17, blue: 0.10, alpha: 1).setFill(); d.fill()
        }
        // heat waves while baking; a sparkle when it's done
        if p > 0.02 && p < 1 && !breakTime {
            UIColor(red: 1, green: 0.75, blue: 0.4, alpha: 0.55).setStroke()
            for i in 0..<3 {
                let x = c.x - 24 + CGFloat(i) * 24
                let wave = UIBezierPath()
                wave.move(to: CGPoint(x: x, y: c.y - r * 0.6))
                wave.addCurve(to: CGPoint(x: x, y: c.y - r * 0.6 - 30), controlPoint1: CGPoint(x: x + 8, y: c.y - r * 0.6 - 10), controlPoint2: CGPoint(x: x - 8, y: c.y - r * 0.6 - 20))
                wave.lineWidth = 2.5; wave.lineCapStyle = .round; wave.stroke()
            }
        }
        if p >= 0.999 || breakTime {
            let a: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 16, weight: .bold), .foregroundColor: UIColor(white: 1, alpha: 0.92)]
            let t = (breakTime ? "Cooling down ☕︎" : "Baked! 🍪") as NSString
            let sz = t.size(withAttributes: a)
            t.draw(at: CGPoint(x: win.midX - sz.width / 2, y: win.minY + 12), withAttributes: a)
        }
    }
}
