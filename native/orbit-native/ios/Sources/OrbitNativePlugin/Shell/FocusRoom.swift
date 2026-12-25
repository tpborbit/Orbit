import UIKit

/*
 * The focus rooms: one frame for the Timer, the Cookie oven and the Café, on the Focus page (ShellFocus.swift) and in
 * a notebook's focus panel (Editor/EditorFocus.swift). The round window, the time, what you're working on, the length,
 * the buttons, the gear and the rooms are always in the same places; another room changes only the picture and the soft
 * light behind it. The web app's timer stays in charge (sessions, links, settings): this shows it and sends the taps.
 */

/// the timer as the web app last told it, counting on locally between updates
struct FocusInfo {
    let d: [String: Any]
    private static var now: Double { Date().timeIntervalSince1970 * 1000 }
    /// "No limit" sessions are planned as four hours (stores/focus.ts UNLIMITED_MS)
    static let noLimitMs: Double = 4 * 60 * 60_000

    var status: String { d["status"] as? String ?? "idle" }
    var mode: String { d["mode"] as? String ?? "focus" }
    var planned: Double { max(1, num(d["plannedMs"], 1)) }
    var prefs: [String: Any] { d["prefs"] as? [String: Any] ?? [:] }
    var focusMin: Int { Int(num(prefs["focusMin"], 25)) }
    var noLimit: Bool { mode == "focus" && status != "idle" && planned == FocusInfo.noLimitMs && focusMin != 240 }

    private var since: Double { status == "running" ? max(0, FocusInfo.now - num(d["at"], FocusInfo.now)) : 0 }
    var left: Double { max(0, num(d["remainingMs"]) - since) }
    /// time spent in this session (pauses left out)
    var elapsed: Double { status == "idle" ? 0 : max(0, planned - left) }
    /// the clock's text: down to zero, or up from it when there's no limit
    var clock: String { FocusText.clock(noLimit ? floor(elapsed / 1000) * 1000 : left) }
    /// 0…1 for the pictures (no limit: a cup that takes two hours)
    var progress: Double {
        guard status != "idle" else { return 0 }
        return noLimit ? min(0.95, elapsed / (120 * 60_000)) : min(1, elapsed / planned)
    }

    var tasks: [[String: Any]] { d["tasks"] as? [[String: Any]] ?? [] }
    var projects: [[String: Any]] { d["projects"] as? [[String: Any]] ?? [] }
    var videos: [[String: Any]] { d["videos"] as? [[String: Any]] ?? [] }
    var sounds: [String] { d["ambience"] as? [String] ?? [] }
    var taskId: String { d["taskId"] as? String ?? "" }
    var projectId: String { d["projectId"] as? String ?? "" }
    var note: String { d["note"] as? String ?? "" }
    var today: [[String: Any]] { (d["todayLog"] as? [[String: Any]] ?? []).filter { $0.str("mode") == "focus" } }

    /// the last focus session that ran to its end
    var lastDone: [String: Any]? {
        today.filter { $0.str("status") == "completed" }.max { $0.num("endedAt") < $1.num("endedAt") }
    }
    /// where the session is now; `seen`: the finish that was already answered
    func phase(seen: String) -> FocusPhase {
        if mode == "focus" { return status == "running" ? .running : status == "paused" ? .paused : .ready }
        let ago = lastDone.map { FocusInfo.now - $0.num("endedAt") } ?? .infinity
        let fresh = lastDone != nil && lastDone?.str("id") != seen
        switch status {
        case "idle": return fresh && ago < 45 * 60_000 ? .finished : .ready
        // the break began by itself: the finish shows first, for a moment
        case "running": return fresh && ago < 20_000 && elapsed < 20_000 ? .finished : .onBreak
        default: return .breakPaused
        }
    }
    /// how long the next break is
    var breakMin: Int {
        if mode == "long_break" { return Int(num(prefs["longBreakMin"], 15)) }
        return Int(num(prefs["shortBreakMin"], 5))
    }
}

protocol FocusRoomHost: AnyObject {
    /// a button's action for the web app's timer (features/nativeShell/nativeFocus.ts)
    func focusSend(_ action: String, _ extra: [String: Any])
    var focusTheme: ShellTheme { get }
    var focusPresenter: UIViewController? { get }
    /// a day's sessions, newest first (nil: asked for, they come with the next state)
    func focusDay(_ day: String) -> [[String: Any]]?
    /// flashcards waiting, for a break ("" when there are none), and opening them
    var focusCards: String { get }
    func focusOpenCards()
}

// MARK: the frame

final class FocusRoomView: UIView, UIGestureRecognizerDelegate {
    weak var host: FocusRoomHost?
    private(set) var info = FocusInfo(d: [:])
    private(set) var phase = FocusPhase.ready
    /// the title and the gear (made by the page or the panel, the same in every room)
    var header: UIView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let h = header { insertSubview(h, belowSubview: rooms); h.alpha = calm ? 0 : 1 }
            setNeedsLayout()
        }
    }
    var headerTop: CGFloat = 12
    var headerHeight: CGFloat = 50
    /// in a notebook: the same frame, smaller
    let small: Bool

    /// the room fills the page behind everything (FocusBig.swift); never in a notebook's panel
    var fills: Bool { !small && FocusBig.on && bounds.height >= 640 && bounds.width >= 360 }
    /// the edges of the screen the controls keep away from
    var safe = UIEdgeInsets.zero
    private let backdrop = UIImageView()
    private var backdropKey = ""
    private let panel = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let roomsBack = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let glow = FocusGlow()
    private let rooms = FocusRoomSwitch()
    let scene = FocusSceneView()
    private let corners = [FocusCornerButton(), FocusCornerButton()]
    private let time = UILabel()
    private let work = FocusMenuButton(type: .system)
    private let line = FocusMenuButton(type: .system)
    private let main = UIButton(configuration: .filled())
    private let second = UIButton(configuration: .gray())
    private let todayLine = UIButton(type: .system)

    private var clock: Timer?
    private var hide: Timer?
    private(set) var calm = false
    private var sprinkles: CGFloat = 0
    /// the finish that was answered (Start break, One more): it doesn't come back
    private static var seen = ""
    /// your own words for this session, for One more
    private static var words = ""
    private static let noLimitKey = "orbit-focus-nolimit"
    private var noLimit: Bool {
        get { UserDefaults.standard.bool(forKey: FocusRoomView.noLimitKey) }
        set { UserDefaults.standard.set(newValue, forKey: FocusRoomView.noLimitKey) }
    }
    private var menuKey = ""
    /// a list or question that's open over it
    private weak var opened: UIViewController?
    private var shownOnce = false
    private var waitUntil: Date?
    private var own: ShellTheme { host?.focusTheme ?? ShellTheme() }
    /// on a big room everything is light on dark glass, whatever the theme
    private var t: ShellTheme {
        var th = own
        guard fills else { return th }
        th.dark = true
        th.bg = UIColor(white: 0.1, alpha: 1)
        th.text = .white
        th.text2 = UIColor(white: 1, alpha: 0.84)
        th.text3 = UIColor(white: 1, alpha: 0.7)
        th.panel = UIColor(white: 0.17, alpha: 1)
        th.accent = .white
        th.onAccent = UIColor(white: 0.1, alpha: 1)
        return th
    }

    init(small: Bool) {
        self.small = small
        super.init(frame: .zero)
        accessibilityIdentifier = "shell-focus-room"
        glow.isUserInteractionEnabled = false
        backdrop.contentMode = .scaleAspectFill
        backdrop.clipsToBounds = true
        for v in [panel, roomsBack] {
            v.isUserInteractionEnabled = false
            v.clipsToBounds = true
            v.layer.cornerCurve = .continuous
            // a little of its own: white words stay readable over a bright room
            v.contentView.backgroundColor = UIColor(white: 0.05, alpha: 0.42)
        }
        for v in [backdrop, glow, scene, panel, roomsBack, rooms, corners[0], corners[1], time, work, line, main, second, todayLine] as [UIView] { addSubview(v) }
        time.textAlignment = .center
        time.adjustsFontSizeToFitWidth = true
        time.minimumScaleFactor = 0.5
        time.accessibilityIdentifier = "shell-focus-time"
        time.accessibilityTraits = .updatesFrequently
        work.accessibilityIdentifier = "shell-focus-work"
        line.accessibilityIdentifier = "shell-focus-length"
        main.accessibilityIdentifier = "shell-focus-main"
        second.accessibilityIdentifier = "shell-focus-second"
        todayLine.accessibilityIdentifier = "shell-focus-today"
        corners[0].accessibilityIdentifier = "shell-focus-extra-1"
        corners[1].accessibilityIdentifier = "shell-focus-extra-2"
        rooms.onPick = { [weak self] k in self?.go(to: k) }
        scene.onTap = { [weak self] in self?.tappedScene() }
        work.addAction(UIAction { [weak self] _ in self?.tappedWork() }, for: .touchUpInside)
        line.addAction(UIAction { [weak self] _ in self?.tappedLine() }, for: .touchUpInside)
        main.addAction(UIAction { [weak self] _ in self?.tappedMain() }, for: .touchUpInside)
        second.addAction(UIAction { [weak self] _ in self?.tappedSecond() }, for: .touchUpInside)
        todayLine.addAction(UIAction { [weak self] _ in self?.openToday() }, for: .touchUpInside)
        corners[0].addAction(UIAction { [weak self] _ in self?.tappedFirst() }, for: .touchUpInside)
        corners[1].addAction(UIAction { [weak self] _ in self?.tappedTray() }, for: .touchUpInside)
        for b in [work, line, corners[0], corners[1]] as [FocusMenuButton] { b.onMenu = { [weak self] open in self?.menuOpen = open; self?.stageVideo() } }
        NotificationCenter.default.addObserver(self, selector: #selector(pictureCame), name: FocusBig.ready, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: FocusThumbs.ready, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: OrbitStudy.turned, object: nil)
        for b in [main, second] { OrbitMotion.press(b, to: 0.96) }
        for b in [corners[0], corners[1], work, line, todayLine] as [UIControl] {
            b.addAction(UIAction { [weak self] _ in self?.stayAwake(12) }, for: [.menuActionTriggered, .touchDown])
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(voiceOver), name: UIAccessibility.voiceOverStatusDidChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { clock?.invalidate(); hide?.invalidate() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        clock?.invalidate()
        clock = nil
        guard window != nil else { hide?.invalidate(); stageVideo(); return }
        let c = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(c, forMode: .common)
        clock = c
        refresh()
    }

    @objc private func refresh() { update(info) }
    @objc private func voiceOver() { setCalm(false); stayAwake() }

    // MARK: state

    /// new state from the web app
    func update(_ i: FocusInfo) {
        info = i
        if i.mode == "focus", i.status != "idle" { FocusRoomView.words = i.note }
        let was = phase
        let to = i.phase(seen: FocusRoomView.seen)
        // the timer stops a moment before its session is in the list: wait for it, so the finish shows and not Ready
        if shownOnce, was == .running, i.mode != "focus", to != .finished {
            let until = waitUntil ?? Date().addingTimeInterval(0.8)
            waitUntil = until
            if Date() < until { return }
        }
        waitUntil = nil
        phase = to
        if !phase.isBreak && phase != .finished { sprinkles = 0 }
        draw(changed: was != phase && shownOnce)
        if was != phase || !shownOnce {
            setCalm(false)
            stayAwake()
            if phase == .finished, was == .running, shownOnce { celebrate() }
        }
        shownOnce = true
    }

    private func tick() {
        stageVideo()
        guard window != nil, !isHiddenNow else { return }
        showBackdrop()
        if info.phase(seen: FocusRoomView.seen) != phase { update(info); return }
        guard info.status == "running" else { return }
        showTime()
        if phase == .finished { showLine() }
        scene.show(sceneState, theme: t, fade: false)
    }

    /// (another page is in front)
    private var isHiddenNow: Bool {
        var v: UIView? = self
        while let x = v { if x.isHidden { return true }; v = x.superview }
        return false
    }

    /// the finish, the room's own way: the picture settles in, and the cookie lands on the tray
    private func celebrate() {
        OrbitMotion.pop(scene, from: 0.965)
        UIAccessibility.post(notification: .announcement, argument: "Nicely done. " + (line.accessibilityLabel ?? ""))
        guard FocusRoomKind.chosen == .cookie else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in if let b = self?.corners[1] { OrbitMotion.pop(b) } }
    }

    var sceneState: FocusSceneState {
        var s = FocusSceneState()
        s.room = FocusRoomKind.chosen
        s.phase = phase
        // the dial moves every second; the pictures only when you could see it
        let p = CGFloat(info.progress)
        let step: CGFloat = (p * 400).rounded() / 400
        if phase != .ready { s.progress = s.room == .timer ? p : step }
        s.cookie = CookieKinds.chosen
        s.sprinkles = sprinkles
        if phase == .finished || phase.isBreak, FocusOrder.topping == 1 { s.sprinkles = max(0.75, sprinkles) }
        // the same cookie from the oven to the plate (the count goes up when it's done)
        let count = Int(num(info.d["focusCount"])) - (info.mode == "focus" ? 0 : 1)
        s.seed = count * 31 + 7
        s.drink = Cafe.drink
        s.name = Cafe.name.trimmingCharacters(in: .whitespaces)
        s.rain = info.sounds.contains("rain")
        s.fire = info.sounds.contains("fire")
        s.hour = Calendar.current.component(.hour, from: Date())
        s.video = StudyRoom.chosen?.str("videoId") ?? ""
        s.pictured = s.room == .video && FocusThumbs.kept(s.video) != nil
        s.playing = s.room == .video && OrbitStudy.window?.dock.hasVideo == true && OrbitStudy.window?.dock.playing == true
        return s
    }

    /// everything on screen for this state (the frames never depend on the room)
    private func draw(changed: Bool) {
        let th = t
        let room = FocusRoomKind.chosen
        rooms.apply(room, theme: th, video: sceneState.video)
        rooms.isHidden = false
        scene.show(sceneState, theme: th, fade: changed)
        scene.accessibilityLabel = sceneWords
        scene.accessibilityIdentifier = room == .timer ? "shell-focus-ring" : room == .cookie ? "shell-focus-oven" : room == .cafe ? "cafe" : "study-room"
        glow.show(room.glow(th).withAlphaComponent(th.dark ? 0.17 : 0.13))
        time.textColor = th.text
        showTime()
        showWork(th)
        showLine()
        showButtons(th)
        showToday(th)
        showCorners(room, th)
        buildMenus()
        glow.isHidden = fills
        showBackdrop()
        stageVideo()
        setNeedsLayout()
    }

    private var sceneWords: String {
        switch FocusRoomKind.chosen {
        case .timer: return phase == .finished ? "Timer, the ring is complete" : "Timer, \(Int(info.progress * 100)) percent done"
        case .cookie:
            if phase == .finished { return "Your cookie is out of the oven" }
            if phase.isBreak { return sprinkles > 0 ? "Your cookie, decorated" : "Your cookie is cooling. Tap to decorate it" }
            let p = info.progress
            return "Cookie oven: " + (p > 0.75 ? "turning well done" : p > 0.4 ? "golden edges" : p > 0.05 ? "spreading" : "raw dough")
        case .video: return "Study with me: " + (StudyRoom.chosen?.str("title") ?? "no video yet")
        case .cafe:
            let empty = phase == .finished || phase.isBreak
            return "Café: \(Cafe.label(Cafe.drink)), " + (empty ? "finished" : "\(Int((1 - info.progress) * 100)) percent left")
        }
    }

    private func showTime() {
        let th = t
        if phase == .finished {
            time.font = th.paper ? th.paperTitle(small ? 38 : 48) : th.title(small ? 34 : 42)
            time.text = "Nicely done"
            time.accessibilityLabel = "Nicely done"
            return
        }
        let size: CGFloat = small ? 60 : min(84, max(60, bounds.width * 0.16))
        var f = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .light)
        if th.rounded, let d = f.fontDescriptor.withDesign(.rounded) { f = UIFont(descriptor: d, size: size) }
        time.font = f
        // before starting: the length you chose
        time.text = phase == .ready ? FocusText.clock(noLimit ? 0 : Double(info.focusMin) * 60_000) : info.clock
        time.accessibilityLabel = (time.text ?? "") + (phase == .ready || info.noLimit ? "" : " left")
    }

    /// a quiet line of text you can tap, with a small arrow when it opens something
    private func quiet(_ b: UIButton, _ text: String, font: UIFont, color: UIColor, symbol: String? = nil, leading: Bool = false) {
        var c = UIButton.Configuration.plain()
        var a = AttributedString(text)
        a.font = font
        a.foregroundColor = color
        c.attributedTitle = a
        c.titleLineBreakMode = .byTruncatingTail
        if let s = symbol {
            c.image = UIImage(systemName: s, withConfiguration: UIImage.SymbolConfiguration(pointSize: font.pointSize * (leading ? 0.95 : 0.65), weight: .semibold))
            c.imagePlacement = leading ? .leading : .trailing
            c.imagePadding = 6
        }
        c.baseForegroundColor = color
        c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 14)
        UIView.performWithoutAnimation {
            b.configuration = c
            b.layoutIfNeeded()
        }
    }

    private var taskTitle: String { info.tasks.first { $0.str("id") == info.taskId }?.str("title") ?? "" }
    private var workTitle: String {
        if !taskTitle.isEmpty { return taskTitle }
        if !info.note.isEmpty { return info.note }
        if phase == .finished, let l = lastTitle { return l }
        return info.projects.first { $0.str("id") == info.projectId }?.str("name") ?? ""
    }
    private var lastTitle: String? { info.lastDone.map { $0.str("title") }.flatMap { $0.isEmpty || $0 == "Focus" ? nil : $0 } }

    private func showWork(_ th: ShellTheme) {
        let f = th.font(small ? 16 : 18, .semibold)
        let open = phase == .ready || phase == .finished && !taskTitle.isEmpty
        work.isUserInteractionEnabled = open
        work.accessibilityTraits = open ? .button : .staticText
        if phase.isBreak {
            quiet(work, info.mode == "long_break" ? "Long break" : "Break", font: f, color: th.text)
            work.accessibilityLabel = info.mode == "long_break" ? "Long break" : "Break"
        } else if phase == .finished {
            if taskTitle.isEmpty { quiet(work, workTitle, font: f, color: th.text) }
            else { quiet(work, taskTitle, font: f, color: th.text, symbol: "circle", leading: true) }
            work.accessibilityLabel = taskTitle.isEmpty ? workTitle : "Mark \(taskTitle) done"
        } else {
            let what = workTitle
            let ready = phase == .ready
            let shown = what.isEmpty ? (ready ? "What are you working on?" : "Focus") : what
            quiet(work, shown, font: f, color: what.isEmpty && ready ? th.text2 : th.text, symbol: ready ? "chevron.down" : nil)
            work.accessibilityLabel = what.isEmpty ? shown : "Working on \(what)"
        }
    }

    private func showLine() {
        let th = t
        let f = th.font(small ? 14 : 15, .medium)
        var words = "", arrow = false
        switch phase {
        case .ready:
            words = noLimit ? "No limit" : "\(info.focusMin) min  ·  \(Int(num(info.prefs["shortBreakMin"], 5))) min break"
            arrow = true
        case .running:
            words = orders ? FocusOrder.ticket(FocusRoomKind.chosen) : FocusRoomKind.chosen == .video ? StudyRoom.chosen?.str("title") ?? "" : ""
        case .paused, .breakPaused: words = "Paused"
        case .finished:
            let did = ShellDates.minutes(max(60_000, info.lastDone?.num("elapsedMs") ?? 0))
            words = info.status == "running" ? "\(did)  ·  your break has started, \(info.clock)" : "\(did)  ·  a \(info.breakMin) min break is next"
            if orders, let g = FocusOrder.newGift { words = "New on the menu: \(g)" }
        case .onBreak:
            let cards = host?.focusCards ?? ""
            words = cards.isEmpty ? "Look up, stretch, drink some water" : cards
            arrow = !cards.isEmpty
        }
        quiet(line, words, font: f, color: th.text2, symbol: arrow ? (phase == .ready ? "chevron.down" : "chevron.right") : nil)
        line.isUserInteractionEnabled = arrow
        line.isAccessibilityElement = !words.isEmpty
        line.accessibilityTraits = arrow ? .button : .staticText
        line.accessibilityLabel = phase == .ready ? "Length: " + words : words
    }

    private func style(_ b: UIButton, _ title: String, fill: UIColor, ink: UIColor, size: CGFloat) {
        var c = b.configuration ?? .filled()
        var a = AttributedString(title)
        a.font = t.font(size, .semibold)
        c.attributedTitle = a
        c.titleLineBreakMode = .byTruncatingTail
        c.cornerStyle = .capsule
        c.baseBackgroundColor = fill
        c.baseForegroundColor = ink
        c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
        UIView.performWithoutAnimation {
            b.configuration = c
            b.accessibilityLabel = title
            b.layoutIfNeeded()
        }
    }

    private func showButtons(_ th: ShellTheme) {
        var first = "Start", other = ""
        switch phase {
        case .ready: break
        case .running: first = "Pause"; other = "End"
        case .paused: first = "Resume"; other = "End"
        case .finished: first = "Start break"; other = "One more"
        case .onBreak: first = "Pause"; other = "Skip break"
        case .breakPaused: first = "Resume"; other = "Skip break"
        }
        style(main, first, fill: th.accent, ink: th.onAccent, size: 17)
        style(second, other, fill: th.text.withAlphaComponent(0.08), ink: th.text, size: 16)
        second.isHidden = other.isEmpty
    }

    private func showToday(_ th: ShellTheme) {
        let ms = info.today.reduce(0) { $0 + $1.num("elapsedMs") }
        let n = info.today.count
        var words = n == 0 ? "No sessions yet today" : "\(ShellDates.minutes(ms)) today  ·  \(n) session\(n == 1 ? "" : "s")"
        let streak = FocusOrder.streak(OrbitShell.state.sessions)
        if streak > 1 { words += "  ·  \(streak) days in a row" }
        quiet(todayLine, words, font: th.font(14), color: th.text2)
        todayLine.accessibilityLabel = words
        todayLine.accessibilityHint = "Shows the list"
    }

    private func showCorners(_ room: FocusRoomKind, _ th: ShellTheme) {
        let items: [(String, String)]
        switch room {
        case .timer: items = [("circle.circle", "Colour")]
        case .cookie:
            let n = info.today.count
            items = [("circle.grid.2x1.fill", "Order"), ("tray", n == 0 ? "Tray" : "Tray · \(n)")]
        case .video: items = [("play.rectangle.on.rectangle", "Video"), ("slider.horizontal.3", "Settings")]
        case .cafe: items = [("cup.and.saucer", "Order"), (info.sounds.isEmpty ? "speaker.slash" : "speaker.wave.2", "Sound")]
        }
        for (i, b) in corners.enumerated() {
            guard i < items.count else { b.isHidden = true; continue }
            b.isHidden = false
            let picture = i == 0 && orders ? FocusOrder.picture(room, FocusOrder.chosen(room), size: 32) : nil
            b.show(items[i].0, items[i].1, picture: picture, theme: th)
        }
        corners[0].accessibilityLabel = room == .timer ? "Ring colour" : room == .cookie ? "Order a cookie" : room == .cafe ? "Order a drink" : "Choose the video"
        corners[1].accessibilityLabel = room == .cookie ? "Today's tray, \(info.today.count) cookie\(info.today.count == 1 ? "" : "s")" : room == .cafe ? "Café sounds" : "Study with me settings"
    }

    // MARK: places

    /// the least height the frame needs at this width (the page scrolls below that)
    func leastHeight(_ w: CGFloat) -> CGFloat { rest(short: !small && w >= 640) + min(200, w - 110) }

    /// the heights of everything but the picture
    private func rest(short: Bool) -> CGFloat {
        let title = headerTop + (short ? max(headerHeight, 78) : headerHeight)
        let above = title + (short ? 8 : small ? 98 : 112)
        let below: CGFloat = small ? 268 : 306
        return above + below
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return }
        defer { stageVideo() }
        if filled != fills { filled = fills; draw(changed: false) }
        if fills { layoutBig(w, h); return }
        scene.big = nil
        for v in [backdrop, panel, roomsBack] as [UIView] { v.isHidden = true }
        // low and wide (landscape): the rooms sit beside the title
        let short = !small && h < 860 && w >= 640
        let d = max(150, min(small ? 420 : 560, w - 110, h - rest(short: short)))
        let spare = max(0, h - rest(short: short) - d)
        let cx = w / 2
        let pad: CGFloat = small ? 22 : max(28, (w - 1100) / 2)
        header?.frame = CGRect(x: pad, y: headerTop, width: w - pad * 2, height: headerHeight)
        var y = headerTop + headerHeight
        let rw = min(348, w - 24)
        if short { rooms.frame = CGRect(x: cx - rw / 2, y: headerTop + max(0, (headerHeight - 78) / 2), width: rw, height: 78); y = max(y, rooms.frame.maxY) + 8 }
        else {
            y += (small ? 10 : 18) + min(24, spare * 0.15)
            rooms.frame = CGRect(x: cx - rw / 2, y: y, width: rw, height: 78)
            y += 78 + (small ? 10 : 16)
        }
        y += min(40, spare * 0.25)
        place(scene, CGRect(x: cx - d / 2, y: y, width: d, height: d))
        glow.frame = CGRect(x: 0, y: 0, width: w, height: h)
        glow.middle = CGPoint(x: cx, y: y + d / 2)
        glow.reach = d * 0.95
        for (i, b) in corners.enumerated() {
            let x = i == 0 ? cx - d / 2 : cx + d / 2
            place(b, CGRect(x: x - 32, y: y + d - 64, width: 64, height: 66))
        }
        y += d + (small ? 10 : 16)
        let th: CGFloat = small ? 68 : 90
        time.frame = CGRect(x: 16, y: y, width: w - 32, height: th)
        y += th
        let tw = min(w - 32, 560)
        work.frame = CGRect(x: cx - tw / 2, y: y, width: tw, height: 34)
        y += 34
        line.frame = CGRect(x: cx - tw / 2, y: y, width: tw, height: 32)
        y += 32 + (small ? 10 : 16)
        // Start alone is in the middle; a second button joins it on the right
        let k: CGFloat = w < 380 ? 0.86 : 1
        let mw = 190 * k, sw = 134 * k, gap: CGFloat = 12
        let x0 = second.isHidden ? cx - mw / 2 : cx - (mw + gap + sw) / 2
        place(main, CGRect(x: x0, y: y, width: mw, height: 54))
        place(second, CGRect(x: x0 + mw + gap, y: y, width: sw, height: 54))
        todayLine.frame = CGRect(x: cx - tw / 2, y: h - (small ? 46 : 52), width: tw, height: 36)
        showTimeSize()
    }

    /// drawn for the big room (or not)
    private var filled = false
    /// the picture's line, from the top of the page
    private var base: CGFloat = 0
    /// what's between the rooms at the top and the panel at the bottom
    private var middle = CGRect.zero

    /// the room fills the page: the rooms at the top, everything you need in one panel at the bottom
    private func layoutBig(_ w: CGFloat, _ h: CGFloat) {
        let cx = w / 2
        for v in [backdrop, panel, roomsBack] as [UIView] { v.isHidden = false }
        let top = safe.top + 10
        header?.frame = CGRect(x: 20, y: top, width: w - 40, height: 44)
        let rw = min(348, w - 40)
        // beside the round buttons when there's room, else under them
        let ry = w >= 640 ? top : top + 52
        rooms.frame = CGRect(x: cx - rw / 2, y: ry + 9, width: rw, height: 78)
        roomsBack.frame = CGRect(x: cx - rw / 2 - 10, y: ry, width: rw + 20, height: 94)
        roomsBack.layer.cornerRadius = 30
        let pw = min(600, w - 24), ph: CGFloat = 258
        let p = CGRect(x: cx - pw / 2, y: h - max(safe.bottom, 8) - 10 - ph, width: pw, height: ph)
        panel.frame = p
        panel.layer.cornerRadius = 34
        base = (p.minY - 30).rounded()
        FocusBig.place(base: base)
        let u = min(w, h) / 1000
        let from = roomsBack.frame.maxY + 12
        let mw = min(w - 12, max(760 * u, 560))
        middle = CGRect(x: cx - mw / 2, y: from, width: mw, height: base - from)
        // (a little under the line: shadows and saucers)
        place(scene, CGRect(x: middle.minX, y: from, width: mw, height: base - from + 26))
        scene.big = (foot: base - from, page: CGSize(width: w, height: h))
        backdrop.frame = CGRect(x: 0, y: 0, width: w, height: h)
        var y = p.minY + 8
        let side: CGFloat = pw < 420 ? 84 : 112
        time.frame = CGRect(x: p.minX + side, y: y, width: pw - side * 2, height: 82)
        for (i, b) in corners.enumerated() {
            let x = i == 0 ? p.minX + side / 2 : p.maxX - side / 2
            place(b, CGRect(x: x - 32, y: y + 14, width: 64, height: 66))
        }
        y += 82
        work.frame = CGRect(x: p.minX + 16, y: y, width: pw - 32, height: 32)
        y += 32
        line.frame = CGRect(x: p.minX + 16, y: y, width: pw - 32, height: 30)
        y += 38
        let k: CGFloat = pw < 380 ? 0.86 : 1
        let bw = 190 * k, sw = 134 * k, gap: CGFloat = 12
        let x0 = second.isHidden ? cx - bw / 2 : cx - (bw + gap + sw) / 2
        place(main, CGRect(x: x0, y: y, width: bw, height: 52))
        place(second, CGRect(x: x0 + bw + gap, y: y, width: sw, height: 52))
        y += 56
        todayLine.frame = CGRect(x: p.minX + 16, y: y, width: pw - 32, height: 34)
        showTimeSize()
        showBackdrop()
    }

    /// the room's picture for this page, this hour and this weather
    private func showBackdrop() {
        guard fills, base > 0, window != nil else { return }
        let room = FocusRoomKind.chosen
        let hour = Calendar.current.component(.hour, from: Date())
        let got = FocusBig.picture(room, size: bounds.size, base: base, hour: hour, rain: info.sounds.contains("rain"))
        guard got.key != backdropKey || (backdrop.image == nil && got.image != nil) else { return }
        guard let img = got.image else {
            // still being drawn: the room's colour, only when there's nothing yet
            if backdrop.image == nil { backdrop.backgroundColor = FocusBig.tint(room, hour: hour) }
            return
        }
        backdropKey = got.key
        if backdrop.image == nil || OrbitMotion.reduced { backdrop.image = img; return }
        UIView.transition(with: backdrop, duration: 0.4, options: [.transitionCrossDissolve, .allowUserInteraction], animations: { self.backdrop.image = img })
    }
    @objc private func pictureCame() { showBackdrop() }

    // MARK: the video on the big screen

    private var menuOpen = false
    /// the player sits on the study's screen while you're there; anywhere else it's the small one you can move
    func stageVideo() {
        let here = window != nil && !isHiddenNow && fills && FocusRoomKind.chosen == .video && StudyRoom.onStage
        guard here else {
            if OrbitStudy.stageOwner === self { OrbitStudy.stageOwner = nil; OrbitStudy.stage = nil; OrbitStudy.covered = false }
            return
        }
        OrbitStudy.stageOwner = self
        var r = FocusBig.screenRect(in: CGRect(origin: .zero, size: scene.bounds.size), foot: middle.height)
        r = r.offsetBy(dx: scene.center.x - scene.bounds.width / 2, dy: scene.center.y - scene.bounds.height / 2)
        // its bar goes over the screen's top edge
        r = CGRect(x: r.minX, y: r.minY - 30, width: r.width, height: r.height + 30)
        OrbitStudy.stage = convert(r, to: nil)
        var top = window?.rootViewController
        while let p = top?.presentedViewController, !p.isBeingDismissed { top = p }
        // a list or a sheet is open: it must not be under the video
        OrbitStudy.covered = menuOpen || top !== window?.rootViewController
    }

    /// (bounds and centre: it may be under a finger, a little smaller)
    private func place(_ v: UIView, _ r: CGRect) {
        v.bounds.size = r.size
        v.center = CGPoint(x: r.midX, y: r.midY)
    }

    private var sizedFor: CGFloat = 0
    private func showTimeSize() {
        guard sizedFor != bounds.width else { return }
        sizedFor = bounds.width
        showTime()
    }

    /// where the shared controls are (the self-test checks that no room moves them)
    var places: [String: CGRect] {
        var out: [String: CGRect] = ["rooms": rooms.frame, "time": time.frame, "work": work.frame, "length": line.frame, "today": todayLine.frame]
        for (k, v) in [("scene", scene), ("main", main), ("second", second), ("extra 1", corners[0]), ("extra 2", corners[1])] as [(String, UIView)] {
            out[k] = CGRect(x: v.center.x - v.bounds.width / 2, y: v.center.y - v.bounds.height / 2, width: v.bounds.width, height: v.bounds.height)
        }
        if let h = header { out["title and gear"] = h.frame }
        return out.mapValues { $0.integral }
    }
    /// the words on the shared buttons
    var buttonWords: [String] { [main.accessibilityLabel ?? "", second.isHidden ? "" : second.accessibilityLabel ?? "", line.accessibilityLabel ?? ""] }

    // MARK: calm

    /// while it runs, only the picture, the time and what you're working on stay
    func setCalm(_ on: Bool) {
        let want = on && phase == .running && !UIAccessibility.isVoiceOverRunning
        guard want != calm else { return }
        calm = want
        var all: [UIView] = [rooms, corners[0], corners[1], line, main, second, todayLine, panel, roomsBack]
        for l in [time, work] as [UIView] {
            l.layer.shadowColor = UIColor.black.cgColor
            l.layer.shadowRadius = 8
            l.layer.shadowOffset = .zero
            l.layer.shadowOpacity = want && fills ? 0.75 : 0
        }
        if let h = header { all.append(h) }
        OrbitMotion.fade(want ? 0.6 : 0.2, { for v in all { v.alpha = want ? 0 : 1 } })
        for v in all { v.isUserInteractionEnabled = !want }
        if !want { showLine(); work.isUserInteractionEnabled = phase == .ready }
    }

    /// the controls stay a few seconds more
    private func stayAwake(_ s: Double = 4.5) {
        hide?.invalidate()
        guard phase == .running else { return }
        hide = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            // a list is open: wait for it
            if self.opened?.presentingViewController != nil { self.stayAwake(); return }
            self.setCalm(true)
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var v = touch.view
        while let x = v, x !== self { if x is UIControl { return false }; v = x.superview }
        return true
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        // the study's screen: play or pause the video, whatever the timer is doing
        if FocusRoomKind.chosen == .video, scene.frame.contains(g.location(in: self)), !calm { toggleVideo(); stayAwake(); return }
        if scene.frame.contains(g.location(in: self)), phase.isBreak { tappedScene() }
        if phase == .ready, scene.frame.contains(g.location(in: self)) { tappedFirst(); return }
        guard phase == .running else { return }
        if calm { setCalm(false); stayAwake() } else { setCalm(true) }
    }

    // MARK: taps

    private func send(_ action: String, _ extra: [String: Any] = [:]) { host?.focusSend(action, extra) }

    /// another room: only the picture (and its light) changes, in place; a session goes on
    func go(to room: FocusRoomKind) {
        guard room != FocusRoomKind.chosen else { return }
        FocusRoomKind.chosen = room
        draw(changed: true)
        stayAwake()
    }

    /// the café and the kitchen take orders
    private var orders: Bool { FocusRoomKind.chosen == .cafe || FocusRoomKind.chosen == .cookie }

    private func tappedFirst() {
        if orders { openOrder() } else if FocusRoomKind.chosen == .video { openStudy(settings: false) }
    }

    func openOrder() {
        let room = FocusRoomKind.chosen
        guard orders, let from = host?.focusPresenter else { return }
        stayAwake()
        let rest = Int(num(info.prefs["shortBreakMin"], 5))
        let ready = phase == .ready
        let c = FocusOrderController(room: room, theme: own, focus: info.focusMin, rest: rest, noLimit: noLimit) { [weak self] o in
            guard let self = self else { return }
            self.noLimit = o.noLimit
            // in the middle of a session: the new one is for the next time
            if ready { self.start(["focusMin": o.focus, "shortBreakMin": o.rest]) } else { self.send("prefs", ["patch": ["focusMin": o.focus, "shortBreakMin": o.rest]]) }
            self.draw(changed: true)
        }
        opened = c
        from.present(c, animated: true)
    }

    func openStudy(settings: Bool) {
        stayAwake()
        let c = StudyRoomController(settings: settings, changed: { [weak self] in
            self?.draw(changed: false)
            self?.stageVideo()
        }, play: { [weak self] id in
            // while it runs (or something is already playing) the choice plays at once
            guard let self = self, !id.isEmpty else { return }
            if self.phase == .running || OrbitStudy.window?.dock.hasVideo == true { self.send("video", ["videoId": id, "queue": StudyRoom.queue]) }
        })
        open(UINavigationController(rootViewController: c), from: corners[settings ? 1 : 0])
    }

    private func tappedScene() {
        guard phase.isBreak, FocusRoomKind.chosen == .cookie else { return }
        sprinkles = min(1, sprinkles + 0.25)
        scene.show(sceneState, theme: t, fade: true)
        scene.accessibilityLabel = sceneWords
    }

    private func start(_ length: [String: Any]? = nil) {
        var x: [String: Any] = ["mode": "focus", "noLimit": noLimit]
        if let l = length { x["patch"] = l }
        if orders { FocusOrder.place(FocusRoomKind.chosen) }
        StudyRoom.follows = FocusRoomKind.chosen == .video
        if StudyRoom.follows, StudyRoom.starts { playVideo() }
        if FocusRoomKind.chosen == .cafe { x["drink"] = Cafe.drink; x["name"] = Cafe.name }
        if phase == .finished, info.taskId.isEmpty, !FocusRoomView.words.isEmpty { x["note"] = FocusRoomView.words }
        answered()
        send("start", x)
    }

    /// your video plays: the one already there carries on, another one opens
    private func playVideo() {
        guard let v = StudyRoom.chosen else { return }
        StudyRoom.follows = true
        // (another one chosen meanwhile has already opened; in a playlist the later ones carry on too)
        if OrbitStudy.window?.dock.hasVideo == true { OrbitStudy.control("play") }
        else { send("video", ["videoId": v.str("id"), "queue": StudyRoom.queue]) }
    }

    /// ▶ or ❚❚ on the study's screen (no video yet: choose one)
    func toggleVideo() {
        guard StudyRoom.chosen != nil else { openStudy(settings: false); return }
        let dock = OrbitStudy.window?.dock
        if dock?.hasVideo == true, dock?.playing == true { OrbitStudy.control("pause") } else { playVideo() }
    }

    private func answered() { if let l = info.lastDone { FocusRoomView.seen = l.str("id") } }

    func tappedMain() {
        switch phase {
        case .ready: start()
        case .running, .onBreak: send("pause")
        case .paused, .breakPaused:
            send("resume")
            // a session begun in another room: the video joins in here too
            if phase == .paused, FocusRoomKind.chosen == .video, StudyRoom.starts { playVideo() }
        case .finished:
            let begun = info.status == "running"
            answered()
            // it may have begun by itself already
            if begun { update(info) } else { send("start", ["mode": "break"]) }
        }
    }

    func tappedSecond() {
        switch phase {
        case .ready: break
        case .finished: start()
        case .onBreak, .breakPaused: answered(); send("mode", ["mode": "focus"])
        case .running, .paused: end()
        }
    }

    /// End: a session without a limit is done when you say so; ending early asks once, after the first minute
    private func end() {
        let spent = info.elapsed
        if info.noLimit, spent > 60_000 { send("finish"); return }
        guard spent > 60_000, let from = host?.focusPresenter else { send("reset"); return }
        let a = UIAlertController(title: "End this session?", message: "The \(ShellDates.minutes(spent)) so far are kept.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Keep going", style: .cancel))
        a.addAction(UIAlertAction(title: "End", style: .destructive) { [weak self] _ in self?.send("reset") })
        from.present(a, animated: true)
    }

    private func tappedWork() {
        guard phase == .finished, !info.taskId.isEmpty, !taskTitle.isEmpty else { return }
        send("task-done", ["id": info.taskId])
        quiet(work, taskTitle, font: t.font(small ? 16 : 18, .semibold), color: t.text2, symbol: "checkmark.circle.fill", leading: true)
        work.isUserInteractionEnabled = false
        work.accessibilityLabel = taskTitle + ", done"
        OrbitMotion.pop(work, from: 0.96)
    }

    private func tappedLine() { if phase == .onBreak { host?.focusOpenCards() } }

    private func tappedTray() {
        if FocusRoomKind.chosen == .video { openStudy(settings: true); return }
        guard FocusRoomKind.chosen == .cookie else { return }
        let kinds = CookieKinds.baked
        var cookies: [(kind: String, done: Bool)] = []
        for x in info.today.reversed() {
            let kind = kinds[x.str("id")] ?? CookieKinds.chosen
            cookies.append((kind: kind, done: x.str("status") == "completed"))
        }
        open(FocusTrayController(cookies, theme: own), from: corners[1])
    }

    func openToday() {
        guard let h = host else { return }
        open(UINavigationController(rootViewController: FocusLogController(host: h)), from: todayLine)
    }

    func openSettings(from: UIView) {
        guard let h = host else { return }
        stayAwake()
        open(UINavigationController(rootViewController: FocusSettingsController(host: h, info: info)), from: from)
    }

    /// a small popover from what was tapped (a sheet in a narrow window)
    private func open(_ vc: UIViewController, from v: UIView) {
        guard let p = host?.focusPresenter else { return }
        vc.modalPresentationStyle = .popover
        vc.overrideUserInterfaceStyle = own.dark ? .dark : .light
        vc.view.tintColor = own.accentText
        // solid: on clear glass the clock's hand and ring ran through the words
        vc.popoverPresentationController?.backgroundColor = .systemGroupedBackground
        vc.view.backgroundColor = .systemGroupedBackground
        vc.popoverPresentationController?.sourceView = v
        vc.popoverPresentationController?.sourceRect = v.bounds
        opened = vc
        p.present(vc, animated: true)
    }

    private func ask(_ title: String, _ message: String?, _ fields: [(String, String, Bool)], _ ok: String, _ done: @escaping ([String]) -> Void) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        for f in fields {
            a.addTextField { x in
                x.placeholder = f.0
                x.text = f.1
                x.accessibilityLabel = f.0
                if f.2 { x.keyboardType = .numberPad }
            }
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: ok, style: .default) { [weak a] _ in done((a?.textFields ?? []).map { $0.text ?? "" }) })
        opened = a
        host?.focusPresenter?.present(a, animated: true)
    }

    // MARK: the small lists

    /// made again only when something in them changed (one that's open isn't closed by a tick)
    private func buildMenus() {
        let room = FocusRoomKind.chosen
        let taskKey = info.tasks.map { $0.str("id") + $0.str("title") }.joined(separator: ",")
        let more = "\(info.projects.count)|\(info.videos.count)|\(info.projectId)|\(info.taskId)|\(info.note)"
        let lengths = "\(info.focusMin)|\(num(info.prefs["shortBreakMin"]))|\(noLimit)|\(info.mode)"
        let extras = "\(FocusDial.chosen)|\(CookieKinds.chosen)|\(Cafe.drink)|\(Cafe.name)|\(Cafe.volume)|\(info.sounds)"
        let key = [room.rawValue, "\(phase)", taskKey, more, lengths, extras].joined(separator: "~")
        guard key != menuKey else { return }
        menuKey = key
        let ready = phase == .ready
        work.menu = ready ? workMenu() : nil
        work.showsMenuAsPrimaryAction = ready
        line.menu = ready ? lengthMenu() : nil
        line.showsMenuAsPrimaryAction = ready
        corners[0].menu = room == .timer ? colourMenu() : nil
        corners[0].showsMenuAsPrimaryAction = room == .timer
        corners[1].menu = room == .cafe ? soundMenu() : nil
        corners[1].showsMenuAsPrimaryAction = room == .cafe
    }

    func lengthMenu() -> UIMenu {
        let f = info.focusMin, b = Int(num(info.prefs["shortBreakMin"], 5))
        func set(_ x: Int, _ y: Int) -> UIAction {
            let on = !noLimit && f == x && b == y
            return UIAction(title: "\(x) min", subtitle: "\(y) min break", identifier: UIAction.Identifier("shell-focus-preset-\(x)"), state: on ? .on : .off) { [weak self] _ in self?.setLength(x, y) }
        }
        let known = (f == 25 && b == 5) || (f == 50 && b == 10)
        let ownTitle: String = known ? "Your own…" : "\(f) min, your own…"
        let ownWords: String? = known ? nil : "\(b) min break"
        let ownState: UIMenuElement.State = known || noLimit ? .off : .on
        let own = UIAction(title: ownTitle, subtitle: ownWords, identifier: UIAction.Identifier("shell-focus-custom"), state: ownState) { [weak self] _ in self?.askLength() }
        let free = UIAction(title: "No limit", subtitle: "Counts up until you end it", state: noLimit ? .on : .off) { [weak self] _ in
            self?.noLimit = true
            self?.draw(changed: false)
        }
        let rest = UIAction(title: "Take a break now", image: UIImage(systemName: "leaf")) { [weak self] _ in
            self?.answered()
            self?.send("start", ["mode": "break"])
        }
        return UIMenu(children: [set(25, 5), set(50, 10), own, free, UIMenu(options: .displayInline, children: [rest])])
    }

    private func setLength(_ f: Int, _ b: Int) {
        noLimit = false
        send("prefs", ["patch": ["focusMin": f, "shortBreakMin": b]])
        draw(changed: false)
    }

    private func askLength() {
        let b = Int(num(info.prefs["shortBreakMin"], 5))
        ask("Your own length", "Minutes of focus, then minutes of break.", [("Focus minutes", "\(info.focusMin)", true), ("Break minutes", "\(b)", true)], "Set") { [weak self] v in
            guard let self = self, v.count == 2 else { return }
            let nf = max(1, min(180, Int(v[0]) ?? self.info.focusMin))
            let nb = max(1, min(120, Int(v[1]) ?? b))
            self.setLength(nf, nb)
        }
    }

    private func workMenu() -> UIMenu {
        let none = UIAction(title: "Nothing in particular", state: workTitle.isEmpty ? .on : .off) { [weak self] _ in self?.send("link", ["taskId": ""]) }
        let own = UIAction(title: "In your own words…", image: UIImage(systemName: "pencil")) { [weak self] _ in
            guard let self = self else { return }
            self.ask("What are you working on?", nil, [("Finish chapter 3 notes…", self.info.note, false)], "Set") { [weak self] v in self?.send("link", ["note": v.first ?? ""]) }
        }
        let tasks: [UIMenuElement] = info.tasks.prefix(12).map { (x: [String: Any]) -> UIMenuElement in
            let id = x.str("id")
            return UIAction(title: x.str("title"), state: id == info.taskId ? .on : .off) { [weak self] _ in self?.send("link", ["taskId": id]) }
        }
        var out: [UIMenuElement] = [none, own]
        if !tasks.isEmpty { out.append(UIMenu(title: "Your tasks", options: .displayInline, children: tasks)) }
        if !info.projects.isEmpty {
            let list: [UIMenuElement] = info.projects.prefix(20).map { (x: [String: Any]) -> UIMenuElement in
                let id = x.str("id")
                return UIAction(title: x.str("name"), state: id == info.projectId ? .on : .off) { [weak self] _ in self?.send("link", ["projectId": id]) }
            }
            let off = UIAction(title: "No project", state: info.projectId.isEmpty ? .on : .off) { [weak self] _ in self?.send("link", ["projectId": ""]) }
            out.append(UIMenu(title: "Project", image: UIImage(systemName: "folder"), children: [off] + list))
        }
        return UIMenu(children: out)
    }

    private func colourMenu() -> UIMenu {
        let dot = UIImage(systemName: "circle.fill")
        let own = UIAction(title: "Theme colour", image: dot?.withTintColor(t.accent, renderingMode: .alwaysOriginal), state: FocusDial.chosen.isEmpty ? .on : .off) { [weak self] _ in self?.setColour("") }
        let list: [UIMenuElement] = FocusDial.colors.map { c -> UIMenuElement in
            let name = c.name
            return UIAction(title: name, image: dot?.withTintColor(FocusScenes.hx(c.hex), renderingMode: .alwaysOriginal), state: FocusDial.chosen == name ? .on : .off) { [weak self] _ in self?.setColour(name) }
        }
        return UIMenu(title: "Ring colour", children: [own] + list)
    }

    private func setColour(_ name: String) {
        FocusDial.chosen = name
        scene.setNeedsDisplay()
        rooms.redraw()
        draw(changed: true)
    }

    private func soundMenu() -> UIMenu {
        let on = info.sounds
        let list: [UIMenuElement] = Cafe.sounds.map { s -> UIMenuElement in
            let id = s.id
            let playing = on.contains(id)
            return UIAction(title: s.label, image: UIImage(systemName: s.symbol), state: playing ? .on : .off) { [weak self] _ in self?.send("ambience", ["k": id, "vol": playing ? 0 : Cafe.volume]) }
        }
        let levels: [UIMenuElement] = ([("Quiet", 0.25), ("Medium", 0.6), ("Loud", 1)] as [(String, Double)]).map { l -> UIMenuElement in
            let v = l.1
            return UIAction(title: l.0, state: abs(Cafe.volume - v) < 0.18 ? .on : .off) { [weak self] _ in
                Cafe.volume = v
                for k in on { self?.send("ambience", ["k": k, "vol": v]) }
                self?.buildMenus()
            }
        }
        return UIMenu(title: "Café sounds", children: list + [UIMenu(title: "Volume", image: UIImage(systemName: "speaker.wave.2"), children: levels)])
    }
}

// MARK: pieces of the frame

/// the soft light behind the window, in the room's own warmth
final class FocusGlow: UIView {
    private let g = CAGradientLayer()
    var middle = CGPoint.zero { didSet { setNeedsLayout() } }
    var reach: CGFloat = 200 { didSet { setNeedsLayout() } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        g.type = .radial
        g.startPoint = CGPoint(x: 0.5, y: 0.5)
        g.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(g)
    }
    required init?(coder: NSCoder) { fatalError() }
    func show(_ c: UIColor) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.32)
        g.colors = [c.cgColor, c.withAlphaComponent(0).cgColor]
        CATransaction.commit()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        g.frame = CGRect(x: middle.x - reach, y: middle.y - reach, width: reach * 2, height: reach * 2)
        CATransaction.commit()
    }
}

/// Timer · Cookie oven · Café: three little windows with their names
final class FocusRoomSwitch: UIView {
    var onPick: ((FocusRoomKind) -> Void)?
    private var tiles: [FocusRoomKind: FocusRoomTile] = [:]
    private var drawnFor = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "shell-focus-look"
        accessibilityLabel = "Rooms"
        accessibilityContainerType = .semanticGroup
        for k in FocusRoomKind.allCases {
            let b = FocusRoomTile()
            b.name.text = k.title
            b.accessibilityLabel = k.title
            b.accessibilityIdentifier = "shell-focus-room-\(k.rawValue)"
            b.addAction(UIAction { [weak self] _ in self?.onPick?(k) }, for: .touchUpInside)
            OrbitMotion.press(b, to: 0.94)
            addSubview(b)
            tiles[k] = b
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func redraw() { drawnFor = "" }

    func apply(_ on: FocusRoomKind, theme t: ShellTheme, video: String) {
        let hour = Calendar.current.component(.hour, from: Date())
        let key = "\(t.dark)\(t.accent)\(t.text)\(t.bg)\(hour)\(FocusDial.chosen)\(video)\(FocusThumbs.kept(video) != nil)"
        let fresh = key != drawnFor
        drawnFor = key
        for (k, b) in tiles {
            if fresh {
                var s = FocusSceneState()
                s.room = k
                s.phase = .running
                s.progress = k == .cookie ? 0.6 : 0.3
                s.hour = hour
                s.video = video
                b.picture.image = FocusScenes.image(s, size: 48, theme: t)
            }
            b.show(k == on, theme: t)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width / CGFloat(FocusRoomKind.allCases.count)
        for (i, k) in FocusRoomKind.allCases.enumerated() {
            guard let b = tiles[k] else { continue }
            b.bounds.size = CGSize(width: w, height: bounds.height)
            b.center = CGPoint(x: w * (CGFloat(i) + 0.5), y: bounds.midY)
        }
    }
}

final class FocusRoomTile: UIControl {
    let picture = UIImageView()
    let name = UILabel()
    private let ring = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        name.textAlignment = .center
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.8
        ring.layer.borderWidth = 2.5
        ring.layer.cornerRadius = 28
        for v in [ring, picture, name] as [UIView] { v.isUserInteractionEnabled = false; addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ on: Bool, theme t: ShellTheme) {
        ring.layer.borderColor = (on ? t.accent : .clear).cgColor
        picture.alpha = on ? 1 : 0.7
        name.font = t.font(12, on ? .semibold : .medium)
        name.textColor = on ? t.text : t.text2
        accessibilityTraits = on ? [.button, .selected] : .button
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        ring.frame = CGRect(x: bounds.midX - 28, y: 0, width: 56, height: 56)
        picture.frame = CGRect(x: bounds.midX - 24, y: 4, width: 48, height: 48)
        name.frame = CGRect(x: -2, y: 59, width: bounds.width + 4, height: 18)
    }
}

/// a button that says when its list opens
class FocusMenuButton: UIButton {
    /// its list opened or closed (the video on the big screen makes way for it)
    var onMenu: ((Bool) -> Void)?
    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration, animator: UIContextMenuInteractionAnimating?) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        onMenu?(true)
    }
    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration, animator: UIContextMenuInteractionAnimating?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        onMenu?(false)
    }
}

/// a room's own small button, at a lower corner of the window: a round picture with its name
final class FocusCornerButton: FocusMenuButton {
    private let disc = UIView()
    private let symbol = UIImageView()
    private let name = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        disc.layer.cornerRadius = 22
        disc.layer.shadowOpacity = 0.10
        disc.layer.shadowRadius = 5
        disc.layer.shadowOffset = CGSize(width: 0, height: 1)
        symbol.contentMode = .center
        name.textAlignment = .center
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.8
        for v in [disc, symbol, name] as [UIView] { v.isUserInteractionEnabled = false; addSubview(v) }
        OrbitMotion.press(self, to: 0.94)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ sym: String, _ text: String, picture: UIImage?, theme t: ShellTheme) {
        disc.backgroundColor = t.paper ? (t.dark ? UIColor(white: 0.2, alpha: 1) : .white) : t.panel.withAlphaComponent(1)
        symbol.tintColor = t.text
        symbol.image = picture ?? UIImage(systemName: sym, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))
        name.text = text
        name.font = t.font(12, .medium)
        name.textColor = t.text2
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        disc.frame = CGRect(x: bounds.midX - 22, y: 0, width: 44, height: 44)
        symbol.frame = disc.frame
        name.frame = CGRect(x: -4, y: 47, width: bounds.width + 8, height: 18)
    }
}

// MARK: what opens from it

/// today's cookies on their tray
final class FocusTrayController: UIViewController {
    private let cookies: [(kind: String, done: Bool)]
    private let theme: ShellTheme

    init(_ cookies: [(kind: String, done: Bool)], theme: ShellTheme) {
        self.cookies = cookies
        self.theme = theme
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = CGSize(width: 320, height: min(560, CookieTrayView.height(cookies.count, width: 288) + 84))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let title = UILabel()
        title.text = "Today's tray"
        title.font = theme.title(18)
        let words = UILabel()
        let n = cookies.filter { $0.done }.count
        words.text = cookies.isEmpty ? "Finish a session and its cookie lands here." : n == cookies.count ? "\(n) well done" : "\(n) well done, \(cookies.count - n) stopped early"
        words.font = theme.font(14)
        words.textColor = .secondaryLabel
        words.numberOfLines = 0
        let tray = CookieTrayView()
        tray.cookies = cookies
        tray.heightAnchor.constraint(equalToConstant: CookieTrayView.height(cookies.count, width: 288)).isActive = true
        let col = UIStackView(arrangedSubviews: [title, words, tray])
        col.axis = .vertical
        col.spacing = 4
        col.setCustomSpacing(12, after: words)
        let sc = UIScrollView()
        sc.translatesAutoresizingMaskIntoConstraints = false
        col.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(sc)
        sc.addSubview(col)
        NSLayoutConstraint.activate([
            sc.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), sc.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sc.leadingAnchor.constraint(equalTo: view.leadingAnchor), sc.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            col.topAnchor.constraint(equalTo: sc.contentLayoutGuide.topAnchor, constant: 16), col.bottomAnchor.constraint(equalTo: sc.contentLayoutGuide.bottomAnchor, constant: -14),
            col.centerXAnchor.constraint(equalTo: sc.frameLayoutGuide.centerXAnchor), col.widthAnchor.constraint(equalToConstant: 288),
        ])
    }
}

/// a day's sessions, with the days before it
final class FocusLogController: UITableViewController {
    private weak var host: FocusRoomHost?
    private var day = ShellDates.key()
    private var rows: [[String: Any]] = []
    private var waiting: Timer?

    init(host: FocusRoomHost) {
        self.host = host
        super.init(style: .insetGrouped)
        preferredContentSize = CGSize(width: 380, height: 440)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.accessibilityIdentifier = "shell-focus-log"
        tableView.allowsSelection = false
        load()
        // a notebook asks the web app for the day; new sessions show too
        waiting = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.load() }
    }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); waiting?.invalidate() }

    private var isToday: Bool { day == ShellDates.key() }

    private func load() {
        guard let list = host?.focusDay(day) else { return }
        let fresh = list.filter { $0.str("mode") == "focus" }
        let ids: [String] = fresh.map { $0.str("id") }
        let had: [String] = rows.map { $0.str("id") }
        let same = title != nil && ids == had
        rows = fresh
        title = isToday ? "Today" : ShellDates.date(day).map { ShellDates.fmt($0, "EEE d MMM") } ?? day
        let before = UIBarButtonItem(image: UIImage(systemName: "chevron.left"), primaryAction: UIAction { [weak self] _ in self?.move(-1) })
        before.accessibilityLabel = "The day before"
        let after = UIBarButtonItem(image: UIImage(systemName: "chevron.right"), primaryAction: UIAction { [weak self] _ in self?.move(1) })
        after.accessibilityLabel = "The day after"
        after.isEnabled = !isToday
        if !same || navigationItem.leftBarButtonItem == nil {
            navigationItem.leftBarButtonItem = before
            navigationItem.rightBarButtonItem = after
            tableView.reloadData()
        }
    }

    private func move(_ d: Int) {
        guard let from = ShellDates.date(day), let to = Calendar.current.date(byAdding: .day, value: d, to: from) else { return }
        day = ShellDates.key(to)
        title = nil
        load()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { max(1, rows.count) }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard !rows.isEmpty else { return nil }
        let ms = rows.reduce(0) { $0 + $1.num("elapsedMs") }
        return "\(ShellDates.minutes(ms)) of focus"
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var c = cell.defaultContentConfiguration()
        guard indexPath.row < rows.count else {
            c.text = isToday ? "No sessions yet today." : "No sessions on this day."
            c.textProperties.color = .secondaryLabel
            cell.contentConfiguration = c
            return cell
        }
        let x = rows[indexPath.row]
        let at = Date(timeIntervalSince1970: x.num("startedAt") / 1000)
        let early = x.str("status") != "completed"
        c.text = x.str("title").isEmpty ? "Focus" : x.str("title")
        c.secondaryText = ShellDates.fmt(at, "HH:mm") + (early ? " · ended early" : "")
        c.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = c
        let len = UILabel()
        len.text = ShellDates.minutes(x.num("elapsedMs"))
        len.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        len.textColor = early ? .secondaryLabel : .label
        len.sizeToFit()
        cell.accessoryView = len
        return cell
    }
}

/// the gear: how sessions follow each other, sounds, and the long break
final class FocusSettingsController: UITableViewController {
    private weak var host: FocusRoomHost?
    private var p: [String: Any]
    private let switches: [(key: String, title: String, on: Bool)] = [
        ("autoStartBreak", "Start the break by itself", true), ("autoStartNext", "Start the next session by itself", false),
        ("sound", "Sound when a session ends", true), ("notifications", "Notification when a session ends", false),
        ("keepAwake", "Keep the screen on while it runs", true),
    ]

    init(host: FocusRoomHost, info: FocusInfo) {
        self.host = host
        p = info.prefs
        super.init(style: .insetGrouped)
        title = "Focus settings"
        preferredContentSize = CGSize(width: 400, height: 500)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.accessibilityIdentifier = "shell-focus-settings-sheet"
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
    }

    private func set(_ key: String, _ v: Any) {
        p[key] = v
        host?.focusSend("prefs", ["patch": [key: v]])
        if key == "notifications", v as? Bool == true { FocusNotice.allow() }
        // (a switch shows its own change)
        if !(v is Bool) { tableView.reloadData() }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 3 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? switches.count : section == 1 ? 2 : 1 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { section == 1 ? "Long break" : nil }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.selectionStyle = .none
        var c = cell.defaultContentConfiguration()
        switch (indexPath.section, indexPath.row) {
        case (0, let i):
            let s = switches[i]
            c.text = s.title
            let sw = UISwitch()
            sw.isOn = p[s.key] as? Bool ?? s.on
            sw.onTintColor = host?.focusTheme.accent
            sw.accessibilityLabel = s.title
            sw.accessibilityIdentifier = "focus-setting-\(s.key)"
            sw.addAction(UIAction { [weak self, weak sw] _ in self?.set(s.key, sw?.isOn ?? s.on) }, for: .valueChanged)
            cell.accessoryView = sw
        case (1, 0):
            c.text = "After"
            cell.accessoryView = picker("sessionsBeforeLong", 4, [2, 3, 4, 5, 6], "sessions")
        case (1, _):
            c.text = "Length"
            cell.accessoryView = picker("longBreakMin", 15, [10, 15, 20, 25, 30], "min")
        default:
            c.text = "Full-screen rooms"
            c.secondaryText = "On the Focus page"
            let sw = UISwitch()
            sw.isOn = FocusBig.on
            sw.onTintColor = host?.focusTheme.accent
            sw.accessibilityLabel = "Full-screen rooms"
            sw.addAction(UIAction { [weak self, weak sw] _ in
                let on = sw?.isOn ?? true
                self?.dismiss(animated: true) { FocusBig.on = on; OrbitShell.root?.apply(OrbitShell.state) }
            }, for: .valueChanged)
            cell.accessoryView = sw
        }
        cell.contentConfiguration = c
        return cell
    }

    private func menuButton(_ title: String, _ menu: UIMenu) -> UIView {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 16)
        b.menu = menu
        b.showsMenuAsPrimaryAction = true
        b.sizeToFit()
        return b
    }

    private func picker(_ key: String, _ def: Double, _ options: [Int], _ unit: String) -> UIView {
        let now = Int(num(p[key], def))
        let list: [UIMenuElement] = options.map { n -> UIMenuElement in UIAction(title: "\(n) \(unit)", state: n == now ? .on : .off) { [weak self] _ in self?.set(key, n) } }
        return menuButton("\(now) \(unit)", UIMenu(children: list))
    }
}
