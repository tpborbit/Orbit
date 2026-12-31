import UIKit
import WebKit

/// The Study With Me player for the whole iPad app (home, planner, the native editor…: one player, one sound),
/// in its own see-through window. Translated from the web (StudyDock.tsx): drag it by the
/// handle, play / pause, sizes S / M / L, previous / next in the playlist, collapse (the sound keeps
/// playing), close. The video itself is YouTube's player on Orbit's website page (public/yt-embed.html),
/// the same one the apps use, because YouTube only plays through its own player.
final class StudyDockView: UIView, WKScriptMessageHandler {
    /// tells the web app: video-next / video-prev / video-close / video-collapse / video-size
    var send: (String, [String: Any]) -> Void = { _, _ in }
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
    private let head = UIStackView()
    /// the controls sit in a pill, like the toolbar's tools / colours / undo pills
    private let pill = UIView()
    private var dark: Bool { info["dark"] as? Bool ?? true }
    /// the toolbar's own look: same glass, tint, border, corner and height (52)
    static let barHeight: CGFloat = 40
    /// minimised: as tall as the header's pills (back · title, timer, zoom, pages)
    static let miniHeight: CGFloat = 38
    private let web: WKWebView
    private var current: String?
    /// a video is loaded (playing or paused)
    var hasVideo: Bool { current != nil }
    private(set) var playing = false { didSet { if playing != oldValue { NotificationCenter.default.post(name: OrbitStudy.turned, object: nil) } } }
    private var info: [String: Any] = [:]
    private var pos: CGPoint?
    /// where each video was left (seconds): closed and chosen again, or Orbit opened again, it goes on there
    private static var times: [String: Int] = (UserDefaults.standard.dictionary(forKey: "orbit-study-times") as? [String: Int]) ?? [:] {
        didSet { UserDefaults.standard.set(times, forKey: "orbit-study-times") }
    }
    /// the page of the video chosen now has answered (a time still on its way from the one before isn't this one's)
    private var heard = false
    /// the app's colour (Settings → theme)
    private var accent: UIColor { parseColor(info["accent"] as? String ?? "#ff5fa2") }
    static let widths: [String: CGFloat] = ["s": 300, "m": 420, "l": 620]

    init() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        // the page tells its parent what the player does; here the parent is the page itself: pass it on
        let relay = "window.addEventListener('message', function (e) { var m = e.data; if (m && m.source === 'orbit-yt' && m.type) { window.webkit.messageHandlers.orbitYT.postMessage({ type: m.type, data: m.data === undefined ? null : m.data }) } })"
        cfg.userContentController.addUserScript(WKUserScript(source: relay, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: .zero, configuration: cfg)
        super.init(frame: .zero)
        cfg.userContentController.add(WeakScriptHandler(self), name: "orbitYT")
        layer.cornerRadius = 24
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        clipsToBounds = true
        blur.frame = bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(blur)
        pill.layer.cornerRadius = 18
        pill.layer.cornerCurve = .continuous
        pill.layer.borderWidth = 0.5
        pill.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
        addSubview(pill)
        head.spacing = 2
        head.alignment = .center
        addSubview(head)
        applyLook()
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.layer.cornerRadius = 14 - 2
        web.clipsToBounds = true
        addSubview(web)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        head.addGestureRecognizer(pan)
        accessibilityLabel = "Study With Me player"
    }

    required init?(coder: NSCoder) { fatalError() }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any], let type = m["type"] as? String else { return }
        if type == "state" {
            let s = Int(num(m["data"], -1))
            playing = s == 1 || s == 3
            if s == 0, heard, let yt = current { StudyDockView.times[yt] = nil }
            if s == 0, info["hasNext"] as? Bool == true, info["last"] as? Bool != true { send("video-next", [:]) } // ended: the next one
            rebuildHead()
        } else if type == "ready" {
            heard = true
            // (the video left open last time waits for a tap: the web app says so)
            if info["autoplay"] as? Bool ?? true { command("play") }
        } else if type == "time", heard, let yt = current {
            StudyDockView.times[yt] = Int(num(m["data"], 0))
        }
    }

    /// this video is the one loaded
    func shows(_ yt: String) -> Bool { current == yt }

    /// tucked into the timer or folded to its bar: YouTube's rules don't let a video nobody can see
    /// play on, so it waits, and goes on when it's back
    private var away = false
    private var goOn = false
    private func waitWhenAway(_ now: Bool) {
        guard now != away else { return }
        if now { goOn = playing; if playing { command("pause") }; away = true } else { away = false; if goOn { command("play") } }
    }

    func command(_ c: String) {
        if away { goOn = c == "play"; if goOn { return } }
        web.evaluateJavaScript("window.postMessage({ source: 'orbit-yt', cmd: '\(c)' }, '*')", completionHandler: nil)
    }

    /// new player state from the web app (nil = closed)
    func update(_ d: [String: Any]?) {
        guard let d = d else { stopVideo(); return }
        // the video that was waiting has now been chosen by hand: play it
        let asked = info["autoplay"] as? Bool == false && d["autoplay"] as? Bool == true
        info = d
        applyLook()
        let left = StudyDockView.times[d["yt"] as? String ?? ""] ?? 0
        let from = left > 5 ? "&t=\(left)" : ""
        if let yt = d["yt"] as? String, yt != current, let origin = d["origin"] as? String,
           let url = URL(string: "\(origin)/yt-embed.html?v=\(yt.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? yt)\(from)") {
            current = yt
            heard = false
            playing = false
            web.load(URLRequest(url: url))
        } else if asked {
            command("play")
        }
        rebuildHead()
        place()
    }

    /// same glass and tint as the toolbar (follows light / dark)
    private func applyLook() {
        blur.effect = UIBlurEffect(style: dark ? .systemThinMaterialDark : .systemThinMaterialLight)
        // a little backing of its own: newer iPadOS made the glass nearly clear
        blur.contentView.backgroundColor = dark ? UIColor(red: 0.16, green: 0.1, blue: 0.15, alpha: 0.55) : UIColor(white: 1, alpha: 0.72)
        pill.backgroundColor = dark ? UIColor(white: 1, alpha: 0.08) : UIColor(white: 0, alpha: 0.05)
    }

    /// dark letters on the light glass, light on the dark one (white on light glass couldn't be read)
    private var ink: UIColor { dark ? UIColor(white: 0.97, alpha: 0.94) : UIColor(white: 0.12, alpha: 0.92) }

    private func button(_ sys: String, _ label: String, active: Bool = false, _ act: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: sys, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)), for: .normal)
        // toolbar colours: light icons; the playing state gets the app colour's soft highlight (like a chosen tool)
        b.tintColor = ink
        b.backgroundColor = active ? accent.withAlphaComponent(0.32) : .clear
        b.layer.cornerRadius = 15
        b.accessibilityLabel = label
        b.widthAnchor.constraint(equalToConstant: 30).isActive = true
        b.heightAnchor.constraint(equalToConstant: 30).isActive = true
        b.addAction(UIAction { _ in act() }, for: .touchUpInside)
        return b
    }

    /// the buttons drawn now are the ones for the study room's screen
    private var headOnStage = false
    private func rebuildHead() {
        head.arrangedSubviews.forEach { $0.removeFromSuperview() }
        // minimized (outside a notebook): one round button that brings the player back
        if OrbitStudy.minimized {
            head.addArrangedSubview(button("play.rectangle.fill", "Show the video player") { OrbitStudy.minimized = false })
            return
        }
        let grip = UIImageView(image: UIImage(systemName: "line.3.horizontal", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12)))
        grip.tintColor = ink.withAlphaComponent(0.55)
        grip.transform = CGAffineTransform(rotationAngle: .pi / 2)
        head.addArrangedSubview(grip)
        head.addArrangedSubview(button(playing ? "pause.fill" : "play.fill", playing ? "Pause video" : "Play video", active: playing) { [weak self] in
            guard let self = self else { return }
            self.command(self.playing ? "pause" : "play")
            if self.away, self.info["collapsed"] as? Bool ?? false { self.send("video-collapse", [:]) } // to play, it has to be seen
        })
        let t = UILabel()
        t.text = info["title"] as? String ?? "Study With Me"
        t.font = .systemFont(ofSize: 13, weight: .semibold)
        t.textColor = ink
        t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        head.addArrangedSubview(t)
        let collapsed = info["collapsed"] as? Bool ?? false
        // (on the study room's screen the room decides its size: nothing to choose or fold there)
        let onStage = OrbitStudy.stage != nil && !collapsed
        headOnStage = onStage
        if !collapsed, !onStage {
            let seg = UISegmentedControl(items: ["S", "M", "L"])
            seg.selectedSegmentIndex = ["s": 0, "m": 1, "l": 2][info["size"] as? String ?? "m"] ?? 1
            seg.selectedSegmentTintColor = accent.withAlphaComponent(0.32)
            seg.backgroundColor = .clear
            seg.setTitleTextAttributes([.foregroundColor: ink], for: .normal)
            seg.setTitleTextAttributes([.foregroundColor: ink], for: .selected)
            seg.accessibilityLabel = "Player size"
            seg.addAction(UIAction { [weak self] _ in self?.send("video-size", ["size": ["s", "m", "l"][seg.selectedSegmentIndex]]) }, for: .valueChanged)
            head.addArrangedSubview(seg)
        }
        if info["hasPrev"] as? Bool == true { head.addArrangedSubview(button("backward.end.fill", "Previous video") { [weak self] in self?.send("video-prev", [:]) }) }
        if info["hasNext"] as? Bool == true { head.addArrangedSubview(button("forward.end.fill", "Next video") { [weak self] in self?.send("video-next", [:]) }) }
        // minimize: it tucks into the focus timer button (the video waits there)
        head.addArrangedSubview(button("minus", "Minimize into the timer") { OrbitStudy.minimized = true })
        if !onStage { head.addArrangedSubview(button(collapsed ? "chevron.up" : "chevron.down", collapsed ? "Expand player" : "Collapse player") { [weak self] in self?.send("video-collapse", [:]) }) }
        head.addArrangedSubview(button("xmark", "Close player") { [weak self] in self?.send("video-close", [:]) })
    }

    /// size and place (kept on screen); collapsed: just the bar, the video waits
    func place() {
        guard let sup = superview else { return }
        alpha = OrbitStudy.covered ? 0 : 1
        isUserInteractionEnabled = !OrbitStudy.covered
        waitWhenAway(OrbitStudy.minimized || info["collapsed"] as? Bool ?? false)
        if OrbitStudy.minimized {
            // in a notebook: inside the timer button (nothing here); elsewhere: a small round button
            isHidden = EditorViewController.onScreen > 0
            let side: CGFloat = 46
            let vb = sup.bounds
            var o = pos ?? CGPoint(x: 12 + sup.safeAreaInsets.left, y: vb.height - sup.safeAreaInsets.bottom - 12 - side - 60)
            o.x = min(max(8, o.x), vb.width - side - 8)
            o.y = min(max(sup.safeAreaInsets.top + 8, o.y), vb.height - side - 8)
            frame = CGRect(origin: o, size: CGSize(width: side, height: side))
            layer.cornerRadius = side / 2
            pill.isHidden = true
            head.frame = CGRect(x: 8, y: 8, width: side - 16, height: side - 16)
            // the video stays loaded and waits
            web.frame = CGRect(x: 0, y: side, width: 1, height: 1)
            web.alpha = 0.01
            return
        }
        isHidden = false
        let collapsed = info["collapsed"] as? Bool ?? false
        let vb = sup.bounds
        let safe = sup.safeAreaInsets
        // Study with me on the Focus page: on the room's big screen, its buttons along the top edge
        if headOnStage != (OrbitStudy.stage != nil && !collapsed) { rebuildHead() }
        if let s = OrbitStudy.stage, !collapsed {
            frame = s
            layer.cornerRadius = 14
            pill.isHidden = true
            head.frame = CGRect(x: 8, y: 1, width: s.width - 16, height: 30)
            web.frame = CGRect(x: 5, y: 32, width: s.width - 10, height: s.height - 37)
            web.alpha = 1
            return
        }
        let w = min(collapsed ? 280 : StudyDockView.widths[info["size"] as? String ?? "m"] ?? 420, vb.width - 24)
        // a thin frame: 4 pt round the video
        let videoH = collapsed ? 0 : (w - 8) * 9 / 16
        let bar = collapsed ? StudyDockView.miniHeight : StudyDockView.barHeight
        layer.cornerRadius = collapsed ? 19 : 18
        let h = bar + videoH + (collapsed ? 0 : 4)
        var o = pos ?? CGPoint(x: 12 + safe.left, y: vb.height - safe.bottom - 12 - h - 60)
        o.x = min(max(8, o.x), vb.width - w - 8)
        o.y = min(max(safe.top + 8, o.y), vb.height - h - 8)
        frame = CGRect(origin: o, size: CGSize(width: w, height: h))
        // one colour all over, like the header pills: no box inside
        pill.isHidden = true
        head.frame = CGRect(x: 6, y: (bar - 30) / 2, width: w - 12, height: 30)
        // collapsed: keep the web view alive, waiting
        web.frame = collapsed ? CGRect(x: 4, y: bar, width: w - 8, height: 1) : CGRect(x: 4, y: bar, width: w - 8, height: videoH)
        web.alpha = collapsed ? 0.01 : 1
    }

    @objc private func drag(_ g: UIPanGestureRecognizer) {
        guard let sup = superview, OrbitStudy.stage == nil else { return }
        let t = g.translation(in: sup)
        g.setTranslation(.zero, in: sup)
        pos = CGPoint(x: frame.minX + t.x, y: frame.minY + t.y)
        place()
    }

    /// minimized or back
    func refresh() {
        rebuildHead()
        place()
    }

    /// closed: stop the sound, keep the player for the next video
    func stopVideo() {
        goOn = false
        OrbitStudy.minimized = false
        away = false
        current = nil
        playing = false
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil)
        superview?.window?.isHidden = true
    }
}

/// WKUserContentController keeps its handlers: don't let it keep the player alive
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}

/// the player's own window above the app (pets above it); only the player itself catches touches
final class StudyWindow: UIWindow {
    let dock = StudyDockView()
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !dock.isHidden, dock.superview != nil, dock.frame.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        dock.place()
    }
}

enum OrbitStudy {
    static var window: StudyWindow?
    /// the player tucked into the focus timer button (a notebook) or a small round button (elsewhere)
    static var minimized = false {
        didSet {
            guard minimized != oldValue else { return }
            window?.dock.refresh()
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }
    static let changed = Notification.Name("OrbitStudyChanged")
    /// it started or stopped playing
    static let turned = Notification.Name("OrbitStudyTurned")
    /// the Focus page's big screen, in the window (Shell/FocusRoom.swift stageVideo)
    static var stage: CGRect? { didSet { if stage != oldValue { window?.dock.place() } } }
    static weak var stageOwner: UIView?
    /// a list is open over the big screen: the video lets it be seen (its sound goes on)
    static var covered = false { didSet { if covered != oldValue { window?.dock.place() } } }
    /// play or pause what's loaded
    static func control(_ what: String) { window?.dock.command(what) }
    /// a video is loaded and tucked away
    static var tucked: Bool { minimized && (window?.dock.hasVideo ?? false) }
    static var send: (String, [String: Any]) -> Void = { _, _ in }

    /// the player's state from the web app (nil = closed)
    static func set(_ d: [String: Any]?) {
        guard let d = d else { window?.dock.update(nil); window?.isHidden = true; return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w: StudyWindow
        if let x = window { w = x } else {
            w = StudyWindow(windowScene: scene)
            w.windowLevel = .normal + 1
            w.backgroundColor = .clear
            let vc = UIViewController()
            vc.view.backgroundColor = .clear
            w.rootViewController = vc
            w.frame = scene.coordinateSpace.bounds
            vc.view.addSubview(w.dock)
            w.dock.send = { a, x in OrbitStudy.send(a, x) }
            window = w
        }
        w.isHidden = false
        w.dock.update(d)
    }
}
