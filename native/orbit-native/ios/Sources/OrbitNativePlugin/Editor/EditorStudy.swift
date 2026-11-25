import UIKit
import WebKit

/// The Study With Me player over the native editor, translated from the web (StudyDock.tsx): drag it by the
/// handle, play / pause, sizes S / M / L, previous / next in the playlist, collapse (the sound keeps
/// playing), close. The video itself is YouTube's player on Orbit's website page (public/yt-embed.html),
/// the same one the apps use, because YouTube only plays through its own player.
final class StudyDockView: UIView, WKScriptMessageHandler {
    weak var host: EditorViewController?
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterialDark))
    private let head = UIStackView()
    private let web: WKWebView
    private var current: String?
    private var playing = false
    private var info: [String: Any] = [:]
    private var pos: CGPoint?
    static let widths: [String: CGFloat] = ["s": 300, "m": 420, "l": 620]

    init(host: EditorViewController) {
        self.host = host
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        // the page tells its parent what the player does; here the parent is the page itself: pass it on
        let relay = "window.addEventListener('message', function (e) { var m = e.data; if (m && m.source === 'orbit-yt' && m.type) { window.webkit.messageHandlers.orbitYT.postMessage({ type: m.type, data: m.data === undefined ? null : m.data }) } })"
        cfg.userContentController.addUserScript(WKUserScript(source: relay, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: .zero, configuration: cfg)
        super.init(frame: .zero)
        cfg.userContentController.add(WeakScriptHandler(self), name: "orbitYT")
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous
        clipsToBounds = true
        blur.frame = bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(blur)
        head.spacing = 4
        head.alignment = .center
        addSubview(head)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.layer.cornerRadius = 14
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
            if s == 0, info["hasNext"] as? Bool == true { host?.focusAction("video-next") } // ended: the next one
            rebuildHead()
        } else if type == "ready" {
            command("play")
        }
    }

    private func command(_ c: String) {
        web.evaluateJavaScript("window.postMessage({ source: 'orbit-yt', cmd: '\(c)' }, '*')", completionHandler: nil)
    }

    /// new player state from the web app (nil = closed)
    func update(_ d: [String: Any]?) {
        guard let d = d else { removeFromSuperview(); current = nil; return }
        info = d
        if let yt = d["yt"] as? String, yt != current, let origin = d["origin"] as? String,
           let url = URL(string: "\(origin)/yt-embed.html?v=\(yt.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? yt)") {
            current = yt
            playing = false
            web.load(URLRequest(url: url))
        }
        rebuildHead()
        place()
    }

    private func button(_ sys: String, _ label: String, _ act: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: sys, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal)
        b.tintColor = .white
        b.accessibilityLabel = label
        b.widthAnchor.constraint(equalToConstant: 32).isActive = true
        b.heightAnchor.constraint(equalToConstant: 32).isActive = true
        b.addAction(UIAction { _ in act() }, for: .touchUpInside)
        return b
    }

    private func rebuildHead() {
        head.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let grip = UIImageView(image: UIImage(systemName: "line.3.horizontal", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12)))
        grip.tintColor = UIColor(white: 1, alpha: 0.45)
        grip.transform = CGAffineTransform(rotationAngle: .pi / 2)
        head.addArrangedSubview(grip)
        head.addArrangedSubview(button(playing ? "pause.fill" : "play.fill", playing ? "Pause video" : "Play video") { [weak self] in
            guard let self = self else { return }
            self.command(self.playing ? "pause" : "play")
        })
        let t = UILabel()
        t.text = info["title"] as? String ?? "Study With Me"
        t.font = .systemFont(ofSize: 13, weight: .semibold)
        t.textColor = .white
        t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        head.addArrangedSubview(t)
        let collapsed = info["collapsed"] as? Bool ?? false
        if !collapsed {
            let seg = UISegmentedControl(items: ["S", "M", "L"])
            seg.selectedSegmentIndex = ["s": 0, "m": 1, "l": 2][info["size"] as? String ?? "m"] ?? 1
            seg.accessibilityLabel = "Player size"
            seg.addAction(UIAction { [weak self] _ in self?.host?.focusAction("video-size", ["size": ["s", "m", "l"][seg.selectedSegmentIndex]]) }, for: .valueChanged)
            head.addArrangedSubview(seg)
        }
        if info["hasPrev"] as? Bool == true { head.addArrangedSubview(button("backward.end.fill", "Previous video") { [weak self] in self?.host?.focusAction("video-prev") }) }
        if info["hasNext"] as? Bool == true { head.addArrangedSubview(button("forward.end.fill", "Next video") { [weak self] in self?.host?.focusAction("video-next") }) }
        head.addArrangedSubview(button(collapsed ? "chevron.up" : "chevron.down", collapsed ? "Expand player" : "Collapse player") { [weak self] in self?.host?.focusAction("video-collapse") })
        head.addArrangedSubview(button("xmark", "Close player") { [weak self] in self?.host?.focusAction("video-close") })
    }

    /// size and place (kept on screen); collapsed: just the bar, the video keeps playing out of sight
    func place() {
        guard let host = host else { return }
        let collapsed = info["collapsed"] as? Bool ?? false
        let vb = host.view.bounds
        let w = min(collapsed ? 280 : StudyDockView.widths[info["size"] as? String ?? "m"] ?? 420, vb.width - 24)
        let videoH = collapsed ? 0 : (w - 16) * 9 / 16
        let h = 44 + videoH + (collapsed ? 0 : 8)
        var o = pos ?? CGPoint(x: 12 + host.view.safeAreaInsets.left, y: vb.height - host.view.safeAreaInsets.bottom - 12 - h - (host.toolbarSide == "bottom" ? 62 : 0) - 48)
        o.x = min(max(8, o.x), vb.width - w - 8)
        o.y = min(max(host.view.safeAreaInsets.top + 8, o.y), vb.height - h - 8)
        frame = CGRect(origin: o, size: CGSize(width: w, height: h))
        head.frame = CGRect(x: 8, y: 6, width: w - 14, height: 32)
        // collapsed: keep the web view alive (sound) but out of sight
        web.frame = collapsed ? CGRect(x: 8, y: 44, width: w - 16, height: 1) : CGRect(x: 8, y: 44, width: w - 16, height: videoH)
        web.alpha = collapsed ? 0.01 : 1
        host.view.bringSubviewToFront(self)
    }

    @objc private func drag(_ g: UIPanGestureRecognizer) {
        guard let sup = superview else { return }
        let t = g.translation(in: sup)
        g.setTranslation(.zero, in: sup)
        pos = CGPoint(x: frame.minX + t.x, y: frame.minY + t.y)
        place()
    }

    func stop() {
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil)
        web.configuration.userContentController.removeScriptMessageHandler(forName: "orbitYT")
    }
}

/// WKUserContentController keeps its handlers: don't let it keep the player alive
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}

extension EditorViewController {
    func updateStudyDock() {
        let d = focusInfo["study"] as? [String: Any]
        if d == nil { studyDock?.update(nil); return }
        let dock: StudyDockView
        if let s = studyDock { dock = s } else {
            dock = StudyDockView(host: self)
            studyDock = dock
        }
        if dock.superview == nil { view.addSubview(dock) }
        dock.update(d)
        if petsView.superview != nil { view.bringSubviewToFront(petsView) }
    }
}
