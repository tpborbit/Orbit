import UIKit

// The focus pill in the notebook's bar and the panel it opens (the rooms themselves: Shell/FocusRoom.swift).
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
        let a = NSMutableAttributedString(string: timing ? info.clock + "  " : "Video  ", attributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .semibold), .foregroundColor: chromeInk])
        if timing { a.append(NSAttributedString(string: info.status == "paused" ? "Paused" : (FocusText.modeLabel[info.mode] ?? ""), attributes: [.font: UIFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: chromeInk.withAlphaComponent(0.7)])) }
        // the player tucked in here: tap for the video or the timer
        if tucked {
            pill.menu = UIMenu(children: [
                UIAction(title: "Show the video player", image: UIImage(systemName: "play.rectangle")) { _ in OrbitStudy.minimized = false },
                UIAction(title: "Focus", image: UIImage(systemName: "timer")) { [weak self] _ in self?.openFocusPanel() },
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

    func openFocusPanel(room: FocusRoomKind? = nil) {
        if let p = focusPanel { if let k = room { p.room.go(to: k) }; return }
        if let k = room { FocusRoomKind.chosen = k }
        let p = FocusPanelController(editor: self)
        focusPanel = p
        present(p, animated: true)
        SamutWalk.arrived("notefocus")
    }

    func focusAction(_ action: String, _ extra: [String: Any] = [:]) {
        var c: [String: Any] = ["cmd": "focus", "action": action]
        extra.forEach { c[$0.key] = $0.value }
        onCommand?(c)
    }
}

// MARK: the focus panel

/// a notebook's focus panel: the same rooms and the same frame as the Focus page, smaller
final class FocusPanelController: UIViewController, FocusRoomHost {
    weak var editor: EditorViewController?
    let room = FocusRoomView(small: true)

    init(editor: EditorViewController) {
        self.editor = editor
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .formSheet
        preferredContentSize = CGSize(width: 560, height: 740)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        let th = focusTheme
        overrideUserInterfaceStyle = th.dark ? .dark : .light
        view.backgroundColor = th.bg.withAlphaComponent(1)
        view.accessibilityIdentifier = "focus-panel"
        let title = UILabel()
        title.text = "Focus"
        title.font = th.paper ? th.paperTitle(30) : th.title(24)
        title.textColor = th.paper ? th.pInk : th.text
        let gear = round("gearshape", "Focus settings", th)
        gear.accessibilityIdentifier = "shell-focus-settings"
        gear.addAction(UIAction { [weak self, weak gear] _ in if let g = gear { self?.room.openSettings(from: g) } }, for: .touchUpInside)
        let close = round("xmark", "Close", th)
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        let head = UIStackView(arrangedSubviews: [title, UIView(), gear, close])
        head.spacing = 10
        head.alignment = .center
        room.host = self
        room.header = head
        room.headerHeight = 44
        room.headerTop = 16
        view.addSubview(room)
        update()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        room.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: view.bounds.height - view.safeAreaInsets.bottom)
    }

    private func round(_ symbol: String, _ label: String, _ th: ShellTheme) -> UIButton {
        var c = UIButton.Configuration.gray()
        c.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        c.cornerStyle = .capsule
        c.baseBackgroundColor = th.text.withAlphaComponent(0.07)
        c.baseForegroundColor = th.text
        let b = UIButton(configuration: c)
        b.accessibilityLabel = label
        b.widthAnchor.constraint(equalToConstant: 40).isActive = true
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        return b
    }

    /// new state from the web app
    func update() { room.update(FocusInfo(d: editor?.focusInfo ?? [:])) }

    // the room's host
    func focusSend(_ action: String, _ extra: [String: Any]) { editor?.focusAction(action, extra) }
    /// Orbit's look, like the page (a notebook opened without it yet: the bars' colour and light or dark)
    var focusTheme: ShellTheme {
        var th = OrbitShell.state.theme
        if OrbitShell.state.raw.isEmpty, let e = editor {
            th.dark = e.config.darkUI
            th.bg = th.dark ? UIColor(white: 0.11, alpha: 1) : UIColor(white: 0.96, alpha: 1)
            th.panel = th.dark ? UIColor(white: 0.18, alpha: 1) : .white
            th.text = th.dark ? .white : UIColor(white: 0.11, alpha: 1)
            th.text2 = th.text.withAlphaComponent(0.64)
            th.accent = e.accent
            th.accentText = e.accent
            th.onAccent = EditorViewController.isLight(e.accent) ? .black : .white
        }
        return th
    }
    var focusPresenter: UIViewController? {
        var top: UIViewController = self
        while let p = top.presentedViewController, !p.isBeingDismissed { top = p }
        return top
    }
    func focusDay(_ day: String) -> [[String: Any]]? {
        let d = editor?.focusInfo ?? [:]
        if d["today"] as? String == day { return d["todayLog"] as? [[String: Any]] }
        if d["logDay"] as? String == day { return d["log"] as? [[String: Any]] }
        if asked != day { asked = day; editor?.focusAction("log-day", ["day": day]) }
        return nil
    }
    private var asked = ""
    var focusCards: String { "" }
    func focusOpenCards() {}
}
