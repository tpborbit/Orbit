import UIKit

// The Focus page and the focus pill, translated from the web (FocusPage.tsx, AppShell FocusPill).
// The web app's timer stays in charge (sessions, links, prefs): this shows its state and sends its actions.

enum FocusText {
    static let modeColor: [String: UIColor] = ["focus": UIColor(red: 0.04, green: 0.52, blue: 1, alpha: 1),
                                               "short_break": UIColor(red: 0.2, green: 0.78, blue: 0.35, alpha: 1),
                                               "long_break": UIColor(red: 0.19, green: 0.69, blue: 0.78, alpha: 1)]
    static let modeLabel = ["focus": "Focus", "short_break": "Short break", "long_break": "Long break"]

    /// util.ts formatClock: m:ss or h:mm:ss
    static func clock(_ ms: Double) -> String {
        let s = max(0, Int((ms / 1000).rounded(.up)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// util.ts formatMinutes: 45m / 1h 20m
    static func minutes(_ m: Double) -> String {
        let r = Int(m.rounded())
        return r >= 60 ? "\(r / 60)h \(r % 60)m" : "\(r)m"
    }

    static let dayFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f }()
    static let dayLabel: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE d MMM"; return f }()
    static let hm: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
}

/// the running timer, counting down locally between updates from the web app
struct FocusInfo {
    let d: [String: Any]
    var status: String { d["status"] as? String ?? "idle" }
    var mode: String { d["mode"] as? String ?? "focus" }
    var planned: Double { num(d["plannedMs"], 1) }
    var left: Double {
        let r = num(d["remainingMs"]), at = num(d["at"], Date().timeIntervalSince1970 * 1000)
        return status == "running" ? max(0, r - (Date().timeIntervalSince1970 * 1000 - at)) : r
    }
    var progress: Double { planned > 0 ? min(1, max(0, (planned - left) / planned)) : 0 }
    var prefs: [String: Any] { d["prefs"] as? [String: Any] ?? [:] }
}

// MARK: the pill (a running session, anywhere in the editor)

extension EditorViewController {
    /// the running timer in the top bar, left of the zoom controls (like the web's header pill); tap: Focus
    func updateFocusPill() {
        let info = FocusInfo(d: focusInfo)
        let right = chrome.headerRight
        // the header may have been rebuilt: then make the pill again
        if let p = focusPill, !p.isDescendant(of: right) { focusPill = nil }
        // the Study With Me player minimized into it: the button shows even without a timer
        let tucked = OrbitStudy.tucked
        guard tucked || (!focusInfo.isEmpty && info.status != "idle") else {
            if let p = focusPill {
                var v: UIView? = p
                while let x = v, !(x is UIVisualEffectView) { v = x.superview }
                v?.removeFromSuperview()
                focusPill = nil
                view.setNeedsLayout()
            }
            return
        }
        let pill: UIButton
        if let p = focusPill { pill = p } else {
            var c = UIButton.Configuration.plain()
            c.imagePadding = 8
            c.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 12)
            pill = UIButton(configuration: c)
            pill.accessibilityLabel = "Open focus timer"
            pill.addAction(UIAction { [weak self] _ in self?.openFocusPanel() }, for: .touchUpInside)
            pill.heightAnchor.constraint(equalToConstant: 32).isActive = true
            let wrap = pillWrap(pill)
            right.insertArrangedSubview(wrap, at: 0)
            focusPill = pill
        }
        // the theme's own colour (a break keeps its calmer one)
        let color = info.mode == "focus" || !(info.status != "idle") ? accent : FocusText.modeColor["short_break"]!
        let timing = !focusInfo.isEmpty && info.status != "idle"
        let a = NSMutableAttributedString(string: timing ? FocusText.clock(info.left) + "  " : "Video  ", attributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .semibold), .foregroundColor: chromeInk])
        if timing { a.append(NSAttributedString(string: info.status == "paused" ? "Paused" : (FocusText.modeLabel[info.mode] ?? ""), attributes: [.font: UIFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: chromeInk.withAlphaComponent(0.7)])) }
        // the player tucked in here: tap for the video or the timer
        if tucked {
            pill.menu = UIMenu(children: [
                UIAction(title: "Show the video player", image: UIImage(systemName: "play.rectangle")) { _ in OrbitStudy.minimized = false },
                UIAction(title: "Focus timer & Café", image: UIImage(systemName: "timer")) { [weak self] _ in self?.openFocusPanel() },
            ])
            pill.showsMenuAsPrimaryAction = true
        } else {
            pill.menu = nil
            pill.showsMenuAsPrimaryAction = false
        }
        // only a new pill or a wider / narrower label needs the header laid out again (never every tick:
        // this runs from the 1 s timer, and laying out from here in a loop froze the app)
        // split view: just the timer icon (tap still opens Focus)
        let shown = compactWidth ? NSAttributedString() : a
        let grew = pill.configuration?.attributedTitle.map { NSAttributedString($0).length } != shown.length || pill.configuration?.image == nil
        pill.configuration?.attributedTitle = shown.length == 0 ? nil : AttributedString(shown)
        pill.configuration?.image = tucked
            ? UIImage(systemName: "play.rectangle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))?.withTintColor(color, renderingMode: .alwaysOriginal)
            : icon("timer", size: 15)?.withTintColor(color, renderingMode: .alwaysOriginal)
        if grew { view.setNeedsLayout() }
    }

    /// a glass pill like the header's others
    private func pillWrap(_ b: UIView) -> UIView {
        let g = glass(19)
        g.layer.cornerRadius = 19
        g.clipsToBounds = true
        b.translatesAutoresizingMaskIntoConstraints = false
        g.contentView.addSubview(b)
        NSLayoutConstraint.activate([
            b.leadingAnchor.constraint(equalTo: g.contentView.leadingAnchor, constant: 4), b.trailingAnchor.constraint(equalTo: g.contentView.trailingAnchor, constant: -4),
            b.centerYAnchor.constraint(equalTo: g.contentView.centerYAnchor), g.heightAnchor.constraint(equalToConstant: 38),
        ])
        return g
    }

    func openFocusPanel(tab: Int? = nil) {
        if let p = focusPanel { if let t = tab { p.select(t) }; return }
        let p = FocusPanelController(host: self)
        if let t = tab { p.initialTab = t }
        focusPanel = p
        present(p, animated: true)
    }

    func focusAction(_ action: String, _ extra: [String: Any] = [:]) {
        var c: [String: Any] = ["cmd": "focus", "action": action]
        extra.forEach { c[$0.key] = $0.value }
        onCommand?(c)
    }
}

// MARK: the Focus page

final class FocusPanelController: UIViewController {
    weak var host: EditorViewController?
    var initialTab = FocusPanelController.lastTab
    static var lastTab: Int { get { UserDefaults.standard.integer(forKey: "orbit-focus-tab") } set { UserDefaults.standard.set(newValue, forKey: "orbit-focus-tab") } }
    private let tabs = UISegmentedControl(items: ["Timer", "☕ Café"])
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let timerCard = UIStackView()
    private let modeSeg = UISegmentedControl(items: ["Focus", "Short break", "Long break"])
    private let lookSeg = UISegmentedControl(items: ["Timer", "🍪 Cookie oven"])
    private let kitchen = CookieKitchenView()

    /// ring or oven
    private func applyLook() {
        let cookie = lookSeg.selectedSegmentIndex == 1
        ringView.isHidden = cookie
        kitchen.isHidden = !cookie
        if cookie { kitchen.kind = CookieKinds.chosen }
        updateClock()
    }
    private let ring = CAShapeLayer()
    private let ringTrack = CAShapeLayer()
    private let ringView = UIView()
    private let modeLabel = UILabel()
    private let clock = UILabel()
    private let sub = UILabel()
    private let buttons = UIStackView()
    private let taskButton = UIButton(configuration: .gray())
    private let projectButton = UIButton(configuration: .gray())
    private let lockNote = UILabel()
    private let presetSeg = UISegmentedControl(items: ["25 / 5", "50 / 10", "Custom"])
    private let presetNote = UILabel()
    private let logHeader = UILabel()
    private let logStats = UIStackView()
    private let logList = UIStackView()
    private var tick: Timer?
    let cafeBox = UIStackView()
    private var info: FocusInfo { FocusInfo(d: host?.focusInfo ?? [:]) }

    init(host: EditorViewController) {
        self.host = host
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let host = host else { return }
        overrideUserInterfaceStyle = host.config.darkUI ? .dark : .unspecified
        view.backgroundColor = .systemGroupedBackground
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -30),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -22),
        ])
        // header: Focus · Study With Me · settings · close
        let title = UILabel()
        title.text = "Focus"
        title.font = .systemFont(ofSize: 28, weight: .bold)
        var sw = UIButton.Configuration.gray()
        sw.title = "Study With Me"
        sw.image = UIImage(systemName: "film")
        sw.imagePadding = 6
        sw.cornerStyle = .capsule
        let study = UIButton(configuration: sw)
        study.addAction(UIAction { [weak self] _ in self?.pickVideo() }, for: .touchUpInside)
        let settings = iconButton("gearshape", "Timer settings") { [weak self] in self?.openSettings() }
        let close = iconButton("xmark", "Close") { [weak self] in self?.dismiss(animated: true) }
        let head = UIStackView(arrangedSubviews: [title, UIView(), study, settings, close])
        head.spacing = 8
        head.alignment = .center
        stack.addArrangedSubview(head)
        tabs.selectedSegmentIndex = initialTab
        tabs.addAction(UIAction { [weak self] _ in self?.select(self?.tabs.selectedSegmentIndex ?? 0) }, for: .valueChanged)
        stack.addArrangedSubview(tabs)
        buildTimer()
        cafeBox.axis = .vertical
        cafeBox.spacing = 14
        stack.addArrangedSubview(cafeBox)
        buildPresetsAndLog()
        select(initialTab)
        update()
        tick = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.updateClock() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        tick?.invalidate()
    }

    func select(_ t: Int) {
        tabs.selectedSegmentIndex = t
        FocusPanelController.lastTab = t
        timerCard.isHidden = t != 0
        cafeBox.isHidden = t != 1
        if t == 1 { buildCafe() }
    }

    private func iconButton(_ sys: String, _ label: String, _ act: @escaping () -> Void) -> UIButton {
        var c = UIButton.Configuration.gray()
        c.image = UIImage(systemName: sys)
        c.cornerStyle = .capsule
        let b = UIButton(configuration: c)
        b.accessibilityLabel = label
        b.widthAnchor.constraint(equalToConstant: 40).isActive = true
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        b.addAction(UIAction { _ in act() }, for: .touchUpInside)
        return b
    }

    func card(_ views: [UIView], spacing: CGFloat = 12) -> UIStackView {
        let s = UIStackView(arrangedSubviews: views)
        s.axis = .vertical
        s.spacing = spacing
        s.isLayoutMarginsRelativeArrangement = true
        s.layoutMargins = UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        s.backgroundColor = .secondarySystemGroupedBackground
        s.layer.cornerRadius = 20
        return s
    }

    func sectionTitle(_ t: String) -> UILabel {
        let l = UILabel()
        l.text = t
        l.font = .systemFont(ofSize: 17, weight: .semibold)
        return l
    }

    private func buildTimer() {
        modeSeg.addAction(UIAction { [weak self] _ in
            let m = ["focus", "short_break", "long_break"][self?.modeSeg.selectedSegmentIndex ?? 0]
            self?.host?.focusAction("mode", ["mode": m])
        }, for: .valueChanged)
        ringView.translatesAutoresizingMaskIntoConstraints = false
        ringView.heightAnchor.constraint(equalToConstant: 300).isActive = true
        for (l, w) in [(ringTrack, 14.0), (ring, 14.0)] {
            l.fillColor = nil
            l.lineWidth = CGFloat(w)
            l.lineCap = .round
            ringView.layer.addSublayer(l)
        }
        ringTrack.strokeColor = UIColor.systemFill.cgColor
        modeLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        clock.font = .monospacedDigitSystemFont(ofSize: 68, weight: .light)
        sub.font = .systemFont(ofSize: 13)
        sub.textColor = .secondaryLabel
        let center = UIStackView(arrangedSubviews: [modeLabel, clock, sub])
        center.axis = .vertical
        center.alignment = .center
        center.spacing = 4
        center.translatesAutoresizingMaskIntoConstraints = false
        ringView.addSubview(center)
        NSLayoutConstraint.activate([center.centerXAnchor.constraint(equalTo: ringView.centerXAnchor), center.centerYAnchor.constraint(equalTo: ringView.centerYAnchor)])
        buttons.spacing = 12
        buttons.alignment = .center
        for b in [taskButton, projectButton] {
            b.showsMenuAsPrimaryAction = true
            b.configuration?.cornerStyle = .large
            b.contentHorizontalAlignment = .leading
        }
        lockNote.font = .systemFont(ofSize: 12)
        lockNote.textColor = .tertiaryLabel
        lockNote.numberOfLines = 0
        lockNote.text = "Links are fixed for a running session so time is recorded against the right task."
        let wl = label("Working on"), pl = label("Project / subject")
        let links = UIStackView(arrangedSubviews: [UIStackView(arrangedSubviews: [wl, taskButton]), UIStackView(arrangedSubviews: [pl, projectButton])])
        links.arrangedSubviews.forEach { ($0 as? UIStackView)?.axis = .vertical; ($0 as? UIStackView)?.spacing = 4 }
        links.spacing = 12
        links.distribution = .fillEqually
        // the look: the ring, or the cookie oven (same choice as the Focus page)
        lookSeg.selectedSegmentIndex = UserDefaults.standard.string(forKey: "orbit-focus-look") == "cookie" ? 1 : 0
        lookSeg.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            UserDefaults.standard.set(self.lookSeg.selectedSegmentIndex == 1 ? "cookie" : "timer", forKey: "orbit-focus-look")
            self.applyLook()
        }, for: .valueChanged)
        kitchen.translatesAutoresizingMaskIntoConstraints = false
        kitchen.heightAnchor.constraint(equalToConstant: 300).isActive = true
        kitchen.onCookieTap = { [weak self] in
            guard let self = self, self.kitchen.breakTime else { return }
            self.kitchen.sprinkles = min(1, self.kitchen.sprinkles + 0.25)
        }
        let c = card([lookSeg, modeSeg, ringView, kitchen, buttons, links, lockNote], spacing: 16)
        applyLook()
        c.alignment = .fill
        timerCard.addArrangedSubview(c)
        timerCard.axis = .vertical
        stack.addArrangedSubview(timerCard)
    }

    private func label(_ t: String) -> UILabel {
        let l = UILabel()
        l.text = t
        l.font = .systemFont(ofSize: 12, weight: .semibold)
        l.textColor = .secondaryLabel
        return l
    }

    private func buildPresetsAndLog() {
        presetSeg.addAction(UIAction { [weak self] _ in
            let p = ["25/5", "50/10", "custom"][self?.presetSeg.selectedSegmentIndex ?? 0]
            self?.host?.focusAction("preset", ["preset": p])
        }, for: .valueChanged)
        presetNote.font = .systemFont(ofSize: 12)
        presetNote.textColor = .secondaryLabel
        presetNote.numberOfLines = 0
        stack.addArrangedSubview(sectionTitle("Presets"))
        stack.addArrangedSubview(card([presetSeg, presetNote], spacing: 8))
        let prev = iconButton("chevron.left", "Previous day") { [weak self] in self?.shiftDay(-1) }
        let next = iconButton("chevron.right", "Next day") { [weak self] in self?.shiftDay(1) }
        next.tag = 9
        logHeader.font = .systemFont(ofSize: 13, weight: .medium)
        logHeader.textAlignment = .center
        logHeader.widthAnchor.constraint(equalToConstant: 100).isActive = true
        let head = UIStackView(arrangedSubviews: [sectionTitle("Focus log"), UIView(), prev, logHeader, next])
        head.alignment = .center
        stack.addArrangedSubview(head)
        logStats.distribution = .fillEqually
        logList.axis = .vertical
        logList.spacing = 2
        stack.addArrangedSubview(card([logStats, logList], spacing: 10))
        let foot = UILabel()
        foot.text = "The timer is calculated from timestamps, so it stays accurate when you switch apps or reload."
        foot.font = .systemFont(ofSize: 12)
        foot.textColor = .tertiaryLabel
        foot.numberOfLines = 0
        foot.textAlignment = .center
        stack.addArrangedSubview(foot)
        logHeader.superview?.viewWithTag(9)?.accessibilityLabel = "Next day"
    }

    private func shiftDay(_ d: Int) {
        let day = info.d["logDay"] as? String ?? FocusText.dayFormat.string(from: Date())
        guard let date = FocusText.dayFormat.date(from: day), let n = Calendar.current.date(byAdding: .day, value: d, to: date) else { return }
        let s = FocusText.dayFormat.string(from: n)
        if s > (info.d["today"] as? String ?? s) { return }
        host?.focusAction("log-day", ["day": s])
    }

    /// new state from the web app
    func update() {
        let i = info
        let t = ["focus": 0, "short_break": 1, "long_break": 2][i.mode] ?? 0
        modeSeg.selectedSegmentIndex = t
        let color = FocusText.modeColor[i.mode] ?? .systemBlue
        ring.strokeColor = color.cgColor
        modeLabel.textColor = color
        modeLabel.text = (i.status == "paused" ? "Paused" : FocusText.modeLabel[i.mode] ?? "").uppercased()
        let before = Int(num(i.prefs["sessionsBeforeLong"], 4))
        sub.text = i.mode == "focus" ? "Session \(Int(num(i.d["focusCount"])) + 1) · long break after \(before)" : "Rest your eyes"
        // buttons: reset · start / pause / resume · skip
        buttons.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let reset = iconButton("arrow.counterclockwise", "Reset") { [weak self] in self?.host?.focusAction("reset") }
        reset.isEnabled = i.status != "idle"
        var pc = UIButton.Configuration.filled()
        pc.cornerStyle = .capsule
        pc.baseBackgroundColor = host?.accent
        pc.title = i.status == "running" ? "Pause" : i.status == "paused" ? "Resume" : "Start"
        pc.image = UIImage(systemName: i.status == "running" ? "pause.fill" : "play.fill")
        pc.imagePadding = 8
        let main = UIButton(configuration: pc)
        main.widthAnchor.constraint(equalToConstant: 160).isActive = true
        main.heightAnchor.constraint(equalToConstant: 50).isActive = true
        main.addAction(UIAction { [weak self] _ in self?.host?.focusAction(i.status == "running" ? "pause" : i.status == "paused" ? "resume" : "start") }, for: .touchUpInside)
        let skip = iconButton("forward.end.fill", "Skip to next mode") { [weak self] in self?.host?.focusAction("skip") }
        [UIView(), reset, main, skip, UIView()].forEach { buttons.addArrangedSubview($0) }
        // working on / project (fixed while a session runs)
        let locked = i.status != "idle"
        let tasks = i.d["tasks"] as? [[String: Any]] ?? []
        let projects = i.d["projects"] as? [[String: Any]] ?? []
        let taskId = i.d["taskId"] as? String, projectId = i.d["projectId"] as? String
        taskButton.configuration?.title = tasks.first { $0["id"] as? String == taskId }?["title"] as? String ?? "No task"
        projectButton.configuration?.title = projects.first { $0["id"] as? String == projectId }.map { "\($0["icon"] as? String ?? "") \($0["name"] as? String ?? "")" } ?? "None"
        taskButton.isEnabled = !locked
        projectButton.isEnabled = !locked
        taskButton.menu = UIMenu(children: [UIAction(title: "No task", state: taskId == nil ? .on : .off) { [weak self] _ in self?.host?.focusAction("link", ["taskId": ""]) }]
            + tasks.map { x in UIAction(title: x["title"] as? String ?? "", state: x["id"] as? String == taskId ? .on : .off) { [weak self] _ in self?.host?.focusAction("link", ["taskId": x["id"] as? String ?? ""]) } })
        projectButton.menu = UIMenu(children: [UIAction(title: "None", state: projectId == nil ? .on : .off) { [weak self] _ in self?.host?.focusAction("link", ["projectId": ""]) }]
            + projects.map { x in UIAction(title: "\(x["icon"] as? String ?? "") \(x["name"] as? String ?? "")", state: x["id"] as? String == projectId ? .on : .off) { [weak self] _ in self?.host?.focusAction("link", ["projectId": x["id"] as? String ?? ""]) } })
        lockNote.isHidden = !locked
        // presets
        let p = i.prefs
        presetSeg.selectedSegmentIndex = ["25/5": 0, "50/10": 1][p["preset"] as? String ?? "custom"] ?? 2
        presetNote.text = "Focus \(Int(num(p["focusMin"], 25)))m · short break \(Int(num(p["shortBreakMin"], 5)))m · long break \(Int(num(p["longBreakMin"], 15)))m every \(before)"
        // log
        let day = i.d["logDay"] as? String ?? ""
        let today = i.d["today"] as? String ?? ""
        logHeader.text = day == today ? "Today" : FocusText.dayFormat.date(from: day).map { FocusText.dayLabel.string(from: $0) } ?? day
        let log = i.d["log"] as? [[String: Any]] ?? []
        let focusRows = log.filter { $0["mode"] as? String == "focus" }
        let mins = focusRows.reduce(0.0) { $0 + num($1["elapsedMs"]) } / 60000
        let done = focusRows.filter { $0["status"] as? String == "completed" }.count
        logStats.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (big, small) in [(FocusText.minutes(mins), "focused"), ("\(done)", "sessions completed")] {
            let b = UILabel(); b.text = big; b.font = .monospacedDigitSystemFont(ofSize: 26, weight: .semibold)
            let s = UILabel(); s.text = small; s.font = .systemFont(ofSize: 12); s.textColor = .secondaryLabel
            let v = UIStackView(arrangedSubviews: [b, s]); v.axis = .vertical
            logStats.addArrangedSubview(v)
        }
        logList.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if log.isEmpty {
            let l = UILabel(); l.text = "No sessions recorded."; l.font = .systemFont(ofSize: 13); l.textColor = .secondaryLabel; l.textAlignment = .center
            logList.addArrangedSubview(l)
        }
        for x in log {
            let dot = UIView(); dot.backgroundColor = FocusText.modeColor[x["mode"] as? String ?? ""] ?? .gray; dot.layer.cornerRadius = 4
            dot.widthAnchor.constraint(equalToConstant: 8).isActive = true; dot.heightAnchor.constraint(equalToConstant: 8).isActive = true
            let time = UILabel(); time.text = FocusText.hm.string(from: Date(timeIntervalSince1970: num(x["startedAt"]) / 1000)); time.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular); time.textColor = .secondaryLabel
            time.widthAnchor.constraint(equalToConstant: 48).isActive = true
            let name = UILabel(); name.text = (x["title"] as? String ?? "") + ((x["cafe"] as? Bool ?? false) ? " ☕" : ""); name.font = .systemFont(ofSize: 13)
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let len = UILabel(); len.text = FocusText.minutes(num(x["elapsedMs"]) / 60000); len.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            let ok = x["status"] as? String == "completed"
            let st = UILabel(); st.text = ok ? "✓" : "stopped"; st.font = .systemFont(ofSize: 11); st.textColor = ok ? .systemGreen : .tertiaryLabel
            let r = UIStackView(arrangedSubviews: [dot, time, name, UIView(), len, st]); r.spacing = 10; r.alignment = .center
            r.heightAnchor.constraint(equalToConstant: 30).isActive = true
            logList.addArrangedSubview(r)
        }
        updateClock()
        if tabs.selectedSegmentIndex == 1 { buildCafe() }
    }

    func updateClock() {
        let i = info
        clock.text = FocusText.clock(i.left)
        if !kitchen.isHidden {
            kitchen.running = i.status == "running"
            kitchen.breakTime = i.mode != "focus"
            kitchen.progress = i.status == "idle" ? 0 : CGFloat(i.progress)
            kitchen.timeText = FocusText.clock(i.left)
            if !kitchen.breakTime { kitchen.sprinkles = 0 }
        }
        let b = ringView.bounds
        guard b.width > 0 else { return }
        let side = min(b.width, b.height) - 20
        let path = UIBezierPath(arcCenter: CGPoint(x: b.midX, y: b.midY), radius: side / 2, startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true)
        for l in [ring, ringTrack] { l.frame = b; l.path = path.cgPath }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.26)
        ring.strokeEnd = CGFloat(i.progress)
        CATransaction.commit()
        cafeTick()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateClock()
    }

    private func pickVideo() {
        let vids = info.d["videos"] as? [[String: Any]] ?? []
        let a = UIAlertController(title: "Play a Study With Me video", message: vids.isEmpty ? "Add videos in Study With Me first." : nil, preferredStyle: .actionSheet)
        for v in vids.prefix(30) {
            a.addAction(UIAlertAction(title: v["title"] as? String ?? "Video", style: .default) { [weak self] _ in self?.host?.focusAction("video", ["videoId": v["id"] as? String ?? ""]) })
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.popoverPresentationController?.sourceView = view
        a.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.width - 200, y: 40, width: 1, height: 1)
        present(a, animated: true)
    }

    private func openSettings() {
        guard let host = host else { return }
        present(FocusSettingsController(host: host, prefs: info.prefs, timerIdle: info.status == "idle"), animated: true)
    }

    // the Café tab (EditorCafe.swift)
    func cafeTick() { cafeView?.tick(info) }
}

/// FocusPage.tsx FocusSettingsDialog
final class FocusSettingsController: OrbitSheet {
    private var p: [String: Any]
    private let idle: Bool
    private var fields: [String: UILabel] = [:]

    init(host: EditorViewController, prefs: [String: Any], timerIdle: Bool) {
        p = prefs
        idle = timerIdle
        super.init(host: host, title: "Timer settings")
        preferredContentSize = CGSize(width: 480, height: 560)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        for (k, label, lo, hi) in [("focusMin", "Focus (min)", 1.0, 240.0), ("shortBreakMin", "Short break (min)", 1, 60), ("longBreakMin", "Long break (min)", 1, 120), ("sessionsBeforeLong", "Sessions before long break", 1, 12)] {
            let v = UILabel()
            v.font = .monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
            v.text = "\(Int(num(p[k], lo)))"
            v.widthAnchor.constraint(equalToConstant: 44).isActive = true
            v.textAlignment = .right
            fields[k] = v
            let st = UIStepper()
            st.minimumValue = lo
            st.maximumValue = hi
            st.value = num(p[k], lo)
            st.addAction(UIAction { [weak self] _ in
                guard let self = self else { return }
                self.p[k] = Int(st.value)
                v.text = "\(Int(st.value))"
                if k != "sessionsBeforeLong" && k != "longBreakMin" { self.p["preset"] = "custom" }
            }, for: .valueChanged)
            let l = UILabel()
            l.text = label
            let r = UIStackView(arrangedSubviews: [l, UIView(), v, st])
            r.spacing = 12
            r.alignment = .center
            stack.addArrangedSubview(r)
        }
        for (k, label) in [("autoStartNext", "Start the next session automatically"), ("sound", "Play a chime when a session ends"), ("notifications", "Show a notification")] {
            let sw = UISwitch()
            sw.isOn = p[k] as? Bool ?? false
            sw.addAction(UIAction { [weak self] _ in self?.p[k] = sw.isOn }, for: .valueChanged)
            let l = UILabel()
            l.text = label
            l.numberOfLines = 0
            let r = UIStackView(arrangedSubviews: [l, UIView(), sw])
            r.alignment = .center
            stack.addArrangedSubview(r)
        }
        footer.addArrangedSubview(button("Cancel") { [weak self] in self?.dismiss(animated: true) })
        footer.addArrangedSubview(button("Save", primary: true) { [weak self] in
            guard let self = self else { return }
            self.host?.focusAction("prefs", ["prefs": self.p])
            if !self.idle { self.host?.showToast("New durations apply from the next session.") }
            self.dismiss(animated: true)
        })
    }
}
