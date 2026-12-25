import UIKit
import UserNotifications

/// Focus: the title, the gear, and the room you're in (FocusRoom.swift). The timer, sounds and records stay the web
/// app's (so they sync).
final class ShellFocus: ShellPage, FocusRoomHost {
    let stage = FocusRoomView(small: false)
    private var headKey = ""
    private var headBig = false
    private var big: Bool { FocusBig.on && bounds.height >= 640 && bounds.width >= 360 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.alwaysBounceVertical = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.addSubview(stage)
        stage.host = self
    }
    required init?(coder: NSCoder) { fatalError() }

    /// gone to another page: the video leaves the big screen at once
    override var isHidden: Bool { didSet { if isHidden != oldValue { stage.stageVideo() } } }

    /// (not rebuilt like the other pages: the frame stays and only what changed is drawn)
    override func apply(_ s: ShellState) {
        st = s
        let key = "\(t.dark)|\(t.style)|\(t.accent)|\(t.text)|\(t.pInk)|\(t.title(32).fontName)|\(Int(bounds.width))|\(FocusBig.on)"
        if key != headKey {
            headKey = key
            buildHeader()
        }
        stage.update(FocusInfo(shell: s))
        setNeedsLayout()
    }

    /// on a big room: leave, tabs back, settings
    private func bigHeader() -> UIView {
        func disc(_ symbol: String, _ words: String, _ act: @escaping (UIView) -> Void) -> UIButton {
            var c = UIButton.Configuration.filled()
            c.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
            c.cornerStyle = .capsule
            c.baseBackgroundColor = UIColor(white: 0.08, alpha: 0.62)
            c.baseForegroundColor = .white
            let b = UIButton(configuration: c)
            b.accessibilityLabel = words
            b.widthAnchor.constraint(equalToConstant: 44).isActive = true
            b.heightAnchor.constraint(equalToConstant: 44).isActive = true
            b.addAction(UIAction { [weak b] _ in if let v = b { act(v) } }, for: .touchUpInside)
            OrbitMotion.press(b)
            return b
        }
        let leave = disc("xmark", "Leave Focus") { [weak self] _ in if let r = self?.root { r.go(r.beforeFocus) } }
        leave.accessibilityIdentifier = "shell-focus-leave"
        let less = disc("arrow.down.right.and.arrow.up.left", "Show the tabs") { [weak self] _ in self?.fill(false) }
        let gear = disc("gearshape", "Focus settings") { [weak self] v in self?.stage.openSettings(from: v) }
        gear.accessibilityIdentifier = "shell-focus-settings"
        let h = UIStackView(arrangedSubviews: [leave, UIView(), less, gear])
        h.spacing = 10
        h.alignment = .center
        return h
    }

    private func fill(_ on: Bool) {
        FocusBig.on = on
        root?.apply(OrbitShell.state)
    }

    private func buildHeader() {
        headBig = big
        if headBig { stage.header = bigHeader(); return }
        var c = UIButton.Configuration.gray()
        c.image = UIImage(systemName: "gearshape", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))
        c.cornerStyle = .capsule
        c.baseBackgroundColor = t.hover
        c.baseForegroundColor = t.text
        let b = UIButton(configuration: c)
        b.accessibilityLabel = "Focus settings"
        b.accessibilityIdentifier = "shell-focus-settings"
        b.widthAnchor.constraint(equalToConstant: 42).isActive = true
        b.heightAnchor.constraint(equalToConstant: 42).isActive = true
        b.addAction(UIAction { [weak self, weak b] _ in if let b = b { self?.stage.openSettings(from: b) } }, for: .touchUpInside)
        // the title leaves no room for the floating pill here: it's never on this page
        let real = st
        st.focusStatus = "idle"
        var f = c
        f.image = UIImage(systemName: "arrow.up.left.and.arrow.down.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium))
        let more = UIButton(configuration: f)
        more.accessibilityLabel = "Full screen"
        more.widthAnchor.constraint(equalToConstant: 42).isActive = true
        more.heightAnchor.constraint(equalToConstant: 42).isActive = true
        more.addAction(UIAction { [weak self] _ in self?.fill(true) }, for: .touchUpInside)
        let h = header("Focus", nil, buttons: [more, b])
        st = real
        stage.header = h
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        guard w > 0 else { return }
        if headBig != big { buildHeader() }
        if big {
            stage.safe = safeAreaInsets
            stage.frame = bounds
            stage.setNeedsLayout()
            scroll.contentSize = bounds.size
            return
        }
        if let h = stage.header {
            let inner = w - max(28, (w - 1100) / 2) * 2
            stage.headerHeight = h.systemLayoutSizeFitting(CGSize(width: inner, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        }
        stage.headerTop = safeAreaInsets.top + 12
        let least = stage.leastHeight(w)
        stage.frame = CGRect(x: 0, y: 0, width: w, height: max(bounds.height - safeAreaInsets.bottom, least))
        stage.setNeedsLayout()
        scroll.contentSize = stage.frame.size
    }

    // MARK: the room's host

    func focusSend(_ action: String, _ extra: [String: Any]) {
        var d = extra
        d["action"] = action
        OrbitShell.command("focusDo", d)
    }
    var focusTheme: ShellTheme { st.theme }
    var focusPresenter: UIViewController? {
        var top = window?.rootViewController
        while let p = top?.presentedViewController, !p.isBeingDismissed { top = p }
        return top
    }
    func focusDay(_ day: String) -> [[String: Any]]? { FocusInfo.log(OrbitShell.state, day: day) }
    /// on a break: a few flashcards that are due (ShellCards.swift)
    private var dueDeck: ShellPage.CardDeck? { ShellPage.cardDecks(st.cards).first { $0.due > 0 } }
    var focusCards: String {
        let due = ShellPage.cardDecks(st.cards).reduce(0) { $0 + $1.due }
        return due == 0 ? "" : "\(due) flashcard\(due == 1 ? "" : "s") due: a quick review?"
    }
    func focusOpenCards() { if let d = dueDeck { openCardStudy(deck: d.name) } }
}

extension FocusInfo {
    /// the page's state, from what the shell already has
    init(shell s: ShellState) {
        var d: [String: Any] = [:]
        d["status"] = s.focusStatus
        d["mode"] = s.focusMode
        d["plannedMs"] = s.focusLink.num("planned")
        d["remainingMs"] = s.focusLeftMs
        d["at"] = s.focusAt
        d["focusCount"] = s.focusLink.num("focusCount")
        for k in ["taskId", "projectId", "note"] { d[k] = s.focusLink.str(k) }
        d["ambience"] = s.focusLink.strs("ambience")
        d["prefs"] = s.focusPrefs
        // today's tasks and the ones without a day; the chosen one always
        let today = ShellDates.key()
        let chosen = s.focusLink.str("taskId")
        d["tasks"] = s.tasks.filter { (x: [String: Any]) -> Bool in
            if x.str("id") == chosen { return x.str("status") != "done" }
            let due = x.str("dueDate")
            return x.str("status") != "done" && (due.isEmpty || due <= today)
        }
        d["projects"] = s.projects
        d["videos"] = s.videos
        d["todayLog"] = FocusInfo.log(s, day: today)
        self.init(d: d)
    }

    /// a day's sessions, newest first, with what each was for
    static func log(_ s: ShellState, day: String) -> [[String: Any]] {
        let rows = s.sessions.filter { $0.str("date") == day }.sorted { $0.num("startedAt") > $1.num("startedAt") }
        return rows.map { (x: [String: Any]) -> [String: Any] in
            var y = x
            let id = x.str("taskId")
            let task = id.isEmpty ? "" : s.tasks.first { $0.str("id") == id }?.str("title") ?? ""
            y["title"] = !task.isEmpty ? task : !x.str("note").isEmpty ? x.str("note") : x.str("subject")
            return y
        }
    }
}

/// while a session runs (whatever page or notebook is open): the screen stays on, the iPad tells you when it ends,
/// and a finished one keeps its cookie
enum FocusKeeper {
    static func update(_ s: ShellState) {
        CookieKinds.keep(s.sessions)
        StudyRoom.follow(s)
        // (Split View: any window's session counts)
        let awake = OrbitShell.instances.contains { (i: ShellInstance) -> Bool in
            let p = i.state
            return p.focusStatus == "running" && p.focusMode == "focus" && (p.focusPrefs["keepAwake"] as? Bool ?? true)
        }
        if UIApplication.shared.isIdleTimerDisabled != awake { UIApplication.shared.isIdleTimerDisabled = awake }
        FocusNotice.update(s)
    }
}

/// "Notification when a session ends", also with Orbit in the background or the iPad locked
enum FocusNotice {
    private static let id = "orbit-focus-end"
    private static var last = ""

    static func allow() { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in } }

    static func update(_ s: ShellState) {
        let wanted = s.focusStatus == "running" && s.focusPrefs.bool("notifications") && !FocusInfo(shell: s).noLimit
        let ends = s.focusAt + s.focusLeftMs
        // (the same end within a couple of seconds is the same session)
        let key = wanted ? "\(s.focusMode)|\(Int(ends / 2000))|\(s.focusPrefs.bool("sound"))" : ""
        guard key != last else { return }
        last = key
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: [id])
        let wait = ends / 1000 - Date().timeIntervalSince1970
        guard wanted, wait > 1 else { return }
        let n = UNMutableNotificationContent()
        let focus = s.focusMode == "focus"
        n.title = focus ? "Nicely done" : "Break over"
        n.body = focus ? "Your focus session is finished. Time for a break." : "Ready to focus again?"
        if s.focusPrefs.bool("sound") { n.sound = .default }
        c.add(UNNotificationRequest(identifier: id, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
    }
}

// MARK: self-test

extension FocusRoomView {
    /// goes through the three rooms, a picture of each, and says what moved (a session going on is never touched)
    func selfTestRooms(_ name: String, calm: Bool = false, done: @escaping (String) -> Void) {
        var places: [String: CGRect] = [:]
        var words: [String] = []
        var wrong: [String] = []
        let kinds = FocusRoomKind.allCases
        let before = phase
        func step(_ i: Int) {
            guard i < kinds.count else {
                FocusRoomKind.chosen = .timer
                update(info)
                done(wrong.joined(separator: ", "))
                return
            }
            go(to: kinds[i])
            setNeedsLayout()
            layoutIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                guard let self = self else { return }
                if calm { self.setCalm(true) }
                let now = self.places
                if i == 0 { places = now; words = self.buttonWords }
                else {
                    for k in now.keys.sorted() where now[k] != places[k] { wrong.append("\(kinds[i].rawValue) moved \(k)") }
                    if self.buttonWords.prefix(2) != words.prefix(2) { wrong.append("\(kinds[i].rawValue) says \(self.buttonWords)") }
                }
                if self.phase != before { wrong.append("\(kinds[i].rawValue) changed \(before) to \(self.phase)") }
                DispatchQueue.main.asyncAfter(deadline: .now() + (calm ? 0.8 : 0.1)) {
                    SelfTest.picture("focus-\(name)-\(kinds[i].rawValue)")
                    if calm { self.setCalm(false) }
                    step(i + 1)
                }
            }
        }
        // (a slow Mac is still opening the page: nothing is in its place yet)
        func ready(_ tries: Int) {
            if tries < 20, window == nil || bounds.width < 10 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { ready(tries + 1) }; return }
            DispatchQueue.main.asyncAfter(deadline: .now() + (name == "ready" ? 1.5 : 0)) { step(0) }
        }
        ready(0)
    }
}

extension EditorViewController {
    /// the notebook's panel, while a session runs: the same rule as on the page
    func focusPanelStep() {
        guard let room = focusPanel?.room else { SelfTest.log("focus panel rooms FAIL no panel"); return }
        // (within this step's three seconds: no pictures between)
        var first: [String: CGRect] = [:]
        var wrong: [String] = []
        for k in FocusRoomKind.allCases {
            room.go(to: k)
            room.setNeedsLayout()
            room.layoutIfNeeded()
            if first.isEmpty { first = room.places } else if room.places != first { wrong.append(k.rawValue) }
        }
        room.go(to: .cafe)
        SelfTest.picture("focus-panel-cafe")
        SelfTest.log(wrong.isEmpty && !first.isEmpty ? "focus panel rooms PASS" : "focus panel rooms FAIL moved in \(wrong)")
        room.go(to: .timer)
    }

    /// the Focus page: every room ready, running, paused, finished and on a break
    static func focusShellSteps() -> [(String, () -> Void)] {
        func room() -> FocusRoomView? { (OrbitShell.root?.pages["/focus"] as? ShellFocus)?.stage }
        func send(_ a: String, _ x: [String: Any] = [:]) {
            var d = x
            d["action"] = a
            OrbitShell.command("focusDo", d)
        }
        /// a state asked for, then checked in the three rooms
        func check(_ name: String, _ want: FocusPhase, calm: Bool = false) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard let r = room(), r.window != nil else { SelfTest.log("focus \(name) FAIL no page"); return }
                guard r.phase == want else { SelfTest.log("focus \(name) FAIL it is \(r.phase), \(OrbitShell.state.focusStatus) \(OrbitShell.state.focusMode)"); return }
                SelfTest.busy += 1
                r.selfTestRooms(name, calm: calm) { wrong in SelfTest.busy -= 1; SelfTest.log(wrong.isEmpty ? "focus \(name) PASS" : "focus \(name) FAIL \(wrong)") }
            }
        }
        return [
            ("native shell: focus rooms, ready", {
                guard let r = OrbitShell.root else { return }
                // the first-run tips may still be over the page
                r.window?.subviews.filter { $0 is TourView }.forEach { $0.removeFromSuperview() }
                FocusRoomKind.chosen = .timer
                send("mode", ["mode": "focus"])
                send("prefs", ["patch": ["focusMin": 25, "shortBreakMin": 5, "autoStartBreak": false]])
                r.go("/focus")
                check("ready", .ready)
            }),
            ("native shell: focus rooms, running", { room()?.tappedMain(); check("running", .running, calm: true) }),
            ("native shell: focus rooms, paused", { room()?.tappedMain(); check("paused", .paused) }),
            ("native shell: focus rooms, finished", {
                send("finish")
                check("finished", .finished)
            }),
            ("native shell: focus rooms, on a break", { room()?.tappedMain(); check("break", .onBreak) }),
            ("native shell: focus rooms, skip the break and end early", {
                room()?.tappedSecond()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let skipped = room()?.phase == .ready
                    room()?.tappedMain()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        let going = room()?.phase == .running
                        // under a minute: End doesn't ask
                        room()?.tappedSecond()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            let ended = room()?.phase == .ready && OrbitShell.state.focusMode == "focus"
                            SelfTest.log(skipped && going && ended ? "focus skip and end PASS" : "focus skip and end FAIL skipped=\(skipped) going=\(going) ended=\(ended)")
                            send("prefs", ["patch": ["autoStartBreak": true]])
                        }
                    }
                }
            }),
            ("native shell: order a drink", {
                FocusRoomKind.chosen = .cafe
                guard let r = room() else { return }
                r.update(r.info)
                let was = FocusOrder.number
                SelfTest.busy += 1
                r.openOrder()
                func top() -> UIViewController? { r.host?.focusPresenter }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    let sheet = top() as? FocusOrderController
                    SelfTest.picture("focus-order-drink")
                    sheet?.order()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        let going = r.phase == .running && FocusOrder.number == was + 1
                        SelfTest.picture("focus-order-running")
                        r.tappedSecond()
                        FocusRoomKind.chosen = .cookie
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            r.update(r.info)
                            r.openOrder()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                SelfTest.picture("focus-order-cookie")
                                let second = top() is FocusOrderController
                                if second { top()?.dismiss(animated: false) }
                                SelfTest.log(sheet != nil && going && second ? "focus order PASS" : "focus order FAIL sheet=\(sheet != nil) going=\(going) cookies=\(second)")
                                SelfTest.busy -= 1
                            }
                        }
                    }
                }
            }),
            ("native shell: study with me room", {
                FocusRoomKind.chosen = .video
                guard let r = room() else { return }
                SelfTest.busy += 1
                r.update(r.info)
                r.openStudy(settings: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    let nav = r.host?.focusPresenter as? UINavigationController
                    let open = nav?.topViewController is StudyRoomController
                    SelfTest.picture("focus-study-settings")
                    if open { nav?.dismiss(animated: false) }
                    let had = StudyRoom.videos.count
                    OrbitShell.command("addVideo", ["url": "https://www.youtube.com/watch?v=jfKfPfyJRdk"])
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                        let added = StudyRoom.videos.count > had
                        r.update(r.info)
                        r.tappedMain()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                            r.stageVideo()
                            let dock = OrbitStudy.window?.dock
                            let staged = OrbitStudy.stage != nil && dock?.hasVideo == true
                            let inside = OrbitStudy.stage.map { s in abs((dock?.frame.midX ?? 0) - s.midX) < 2 } ?? false
                            SelfTest.picture("focus-study-running")
                            SelfTest.log(open && added && staged && inside ? "focus study room PASS" : "focus study room FAIL settings=\(open) added=\(added) staged=\(staged) inside=\(inside)")
                            SelfTest.log("snap focus-study-video")
                            // (the workflow takes that picture from outside: the player is in a window of its own)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                                r.tappedSecond()
                                OrbitStudy.send("video-close", [:])
                                FocusRoomKind.chosen = .timer
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { r.update(r.info); r.stageVideo(); SelfTest.busy -= 1 }
                            }
                        }
                    }
                }
            }),
            ("native shell: focus with the tabs", {
                guard let r = OrbitShell.root else { return }
                FocusBig.on = false
                r.apply(OrbitShell.state)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let bars = !r.paperBar.isHidden || !r.sidebar.isHidden
                    SelfTest.picture("focus-with-tabs")
                    FocusBig.on = true
                    r.apply(OrbitShell.state)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        let gone = r.paperBar.isHidden && r.sidebar.isHidden
                        SelfTest.log(bars && gone ? "focus full screen PASS" : "focus full screen FAIL bars=\(bars) gone=\(gone)")
                    }
                }
            }),
            ("native shell: focus settings and list open", {
                guard let r = room() else { return }
                func shut() { r.host?.focusPresenter?.dismiss(animated: false) }
                func sheet() -> UIViewController? { (r.host?.focusPresenter as? UINavigationController)?.topViewController }
                r.openSettings(from: r.header ?? r)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let settings = sheet() is FocusSettingsController
                    SelfTest.picture("focus-settings")
                    if settings { shut() }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        r.openToday()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            let list = sheet() is FocusLogController
                            SelfTest.picture("focus-today")
                            if list { shut() }
                            SelfTest.log(settings && list ? "focus sheets PASS" : "focus sheets FAIL settings=\(settings) list=\(list)")
                        }
                    }
                }
            }),
        ]
    }
}
