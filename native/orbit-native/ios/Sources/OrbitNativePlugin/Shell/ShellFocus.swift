import UIKit

/// Focus: the timer (focus / short break / long break), start, pause, stop, what you're working on,
/// and today's sessions. The timer, sounds and records stay the web app's (so they sync).
final class ShellFocus: ShellPage {
    private var clock: Timer?
    private weak var timeLabel: UILabel?
    private weak var ring: ShellRing?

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
        let box = sized(UIView(), w: 300, h: 300)
        [r, tl, sub].forEach { box.addSubview($0) }
        r.frame = CGRect(x: 0, y: 0, width: 300, height: 300)
        tl.frame = CGRect(x: 0, y: 110, width: 300, height: 70)
        sub.frame = CGRect(x: 0, y: 180, width: 300, height: 24)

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
        let timerCard = card(nil, [modes, row([spacer(), box, spacer()]), row([spacer()] + controls + [spacer()], spacing: 12), row([spacer(), pb, spacer()])], padding: 20)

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
        let cafe = button("Café mode", symbol: "cup.and.saucer.fill", primary: true) { [weak self] in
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
}
