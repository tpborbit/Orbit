import UIKit

/// One way of moving for all of Orbit: short springs, a small rise for what arrives, a fade for what leaves.
/// With Reduce Motion (the iPad's or Orbit's) things only fade.
enum OrbitMotion {
    static var reduced: Bool { UIAccessibility.isReduceMotionEnabled || OrbitShell.state.theme.reduceMotion }

    /// never blocks a tap: everything can be used while it settles
    static func spring(_ duration: Double = 0.38, damping: CGFloat = 0.86, _ run: @escaping () -> Void, done: (() -> Void)? = nil) {
        UIView.animate(withDuration: duration, delay: 0, usingSpringWithDamping: damping, initialSpringVelocity: 0.2,
                       options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut], animations: run) { _ in done?() }
    }

    static func fade(_ duration: Double = 0.18, _ run: @escaping () -> Void, done: (() -> Void)? = nil) {
        UIView.animate(withDuration: duration, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut], animations: run) { _ in done?() }
    }

    /// something arrives: it fades in and settles from a few points away
    static func arrive(_ v: UIView, dx: CGFloat = 0, dy: CGFloat = 12, scale: CGFloat = 1) {
        v.layer.removeAllAnimations()
        v.alpha = 0
        if !reduced { v.transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale) }
        fade(0.2) { v.alpha = 1 }
        if !reduced { spring { v.transform = .identity } }
    }

    /// something leaves: gone from use at once, faded out for the eye
    static func leave(_ v: UIView, dy: CGFloat = -6) {
        v.isUserInteractionEnabled = false
        v.accessibilityElementsHidden = true
        let t = v.transform
        fade(0.15, { v.alpha = 0; if !reduced { v.transform = t.translatedBy(x: 0, y: dy) } }, done: { v.removeFromSuperview() })
    }

    /// chosen: a small pop
    static func pop(_ v: UIView, from s: CGFloat = 0.86) {
        guard !reduced else { return }
        v.transform = CGAffineTransform(scaleX: s, y: s)
        spring(0.42, damping: 0.55) { v.transform = .identity }
    }

    /// a button that gives a little under the finger or Pencil
    static func press(_ b: UIControl, to s: CGFloat = 0.9) {
        b.addAction(UIAction { [weak b] _ in guard let b = b, !reduced else { return }; fade(0.08) { b.transform = CGAffineTransform(scaleX: s, y: s) } }, for: .touchDown)
        b.addAction(UIAction { [weak b] _ in guard let b = b, b.transform != .identity else { return }; spring(0.3, damping: 0.6) { b.transform = .identity } },
                    for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    }

    /// a tile under the finger
    static func highlight(_ v: UIView, _ on: Bool, to s: CGFloat = 0.965) {
        guard !reduced else { return }
        spring(on ? 0.16 : 0.32, damping: on ? 1 : 0.7) { v.transform = on ? CGAffineTransform(scaleX: s, y: s) : .identity }
    }
}

/// A notebook opens out of its cover and closes back into it.
enum OrbitZoom {
    private struct Source { let id: String; let rect: CGRect; let cover: UIView; let at: Date }
    private static var source: Source?
    private static weak var hold: UIView?

    /// a cover was tapped: it lifts at once, and the library stays behind it until the notebook is ready (at most 1.5 s;
    /// after that the usual loading page shows)
    static func tapped(_ id: String, cover v: UIView) {
        guard !OrbitMotion.reduced, let root = OrbitShell.root, !root.isHidden, let home = root.superview, v.bounds.width > 20,
              let back = root.snapshotView(afterScreenUpdates: false), let pic = v.snapshotView(afterScreenUpdates: false) else { return }
        clear()
        back.frame = root.frame
        let rect = v.convert(v.bounds, to: root)
        pic.frame = rect
        pic.layer.shadowColor = UIColor.black.cgColor
        pic.layer.shadowOpacity = 0.22
        pic.layer.shadowRadius = 14
        pic.layer.shadowOffset = CGSize(width: 0, height: 6)
        back.addSubview(pic)
        home.addSubview(back)
        hold = back
        source = Source(id: id, rect: v.convert(v.bounds, to: nil), cover: pic, at: Date())
        OrbitMotion.spring(0.3) { pic.transform = CGAffineTransform(scaleX: 1.05, y: 1.05) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak back] in
            guard let b = back, b.superview != nil else { return }
            source = nil
            OrbitMotion.leave(b, dy: 0)
        }
    }

    static func clear() { hold?.removeFromSuperview(); hold = nil; source = nil }

    /// the notebook is on screen: it grows from the cover
    static func opened(_ vc: UIViewController, id: String) {
        guard let s = source, s.id == id, Date().timeIntervalSince(s.at) < 3, !OrbitMotion.reduced, let win = vc.view.window else { clear(); return }
        let pic = s.cover
        // the library stays behind until the notebook has grown over it
        let back = hold
        hold = nil
        source = nil
        let v: UIView = vc.view
        let full = win.bounds
        let k = max(0.1, s.rect.width / max(1, full.width))
        v.alpha = 0
        v.transform = CGAffineTransform(translationX: s.rect.midX - full.midX, y: s.rect.midY - full.midY).scaledBy(x: k, y: k)
        pic.transform = .identity
        win.addSubview(pic)
        pic.frame = s.rect
        pic.isUserInteractionEnabled = false
        // the cover grows to where the page will be, and gives way to it
        let g = min(full.width * 0.94 / max(1, s.rect.width), full.height * 1.1 / max(1, s.rect.height))
        OrbitMotion.fade(0.22) { v.alpha = 1 }
        OrbitMotion.fade(0.26, { pic.alpha = 0 })
        OrbitMotion.spring(0.42, damping: 0.92, {
            v.transform = .identity
            pic.transform = CGAffineTransform(translationX: full.midX - s.rect.midX, y: full.midY - s.rect.midY).scaledBy(x: g, y: g)
        }, done: {
            pic.removeFromSuperview()
            back?.removeFromSuperview()
            v.transform = .identity
            v.alpha = 1
        })
    }

    /// back to the library: a picture of the notebook shrinks into its cover (or just fades back when it isn't in view)
    static func closing(_ vc: UIViewController, id: String) {
        clear()
        guard let win = vc.view.window, let snap = vc.view.snapshotView(afterScreenUpdates: false) else { return }
        snap.frame = win.bounds
        snap.isUserInteractionEnabled = false
        snap.clipsToBounds = true
        win.addSubview(snap)
        // the library shows a moment later: until then the notebook's picture stays, so nothing flashes in between
        func go(_ left: Int) {
            if left > 0, OrbitShell.root?.isHidden ?? false { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { go(left - 1) }; return }
            if OrbitMotion.reduced { OrbitMotion.leave(snap, dy: 0); return }
            let to = OrbitShell.root.flatMap { r in r.section == "notebooks" ? r.notebooks.coverRect(id) : nil }
            OrbitMotion.fade(0.24, { snap.alpha = 0 })
            OrbitMotion.spring(0.34, damping: 0.95, {
                if let r = to {
                    let k = r.width / max(1, win.bounds.width)
                    snap.transform = CGAffineTransform(translationX: r.midX - win.bounds.midX, y: r.midY - win.bounds.midY).scaledBy(x: k, y: k)
                } else { snap.transform = CGAffineTransform(scaleX: 0.93, y: 0.93) }
            }, done: { snap.removeFromSuperview() })
        }
        go(16)
    }
}

/// a row in Settings' left side: quiet, a tint while pressed
final class SettingsIndexRow: UIControl {
    var rest: UIColor = .clear { didSet { backgroundColor = rest } }
    var pressed: UIColor = .clear
    override var isHighlighted: Bool { didSet { let c = isHighlighted ? pressed : rest; OrbitMotion.fade(0.12) { self.backgroundColor = c } } }
}

/// Settings › About › What's new: the latest changes, newest first
enum OrbitNews {
    static let items: [(String, String, String)] = [
        ("cup.and.saucer", "Big rooms for Focus", "The café, the kitchen and the window view fill the screen. Prefer the tabs? Tap the arrows at the top."),
        ("menucard", "Order something", "Choose a drink or a cookie, its size, how sweet, and your name. Every finished session is a stamp, and stamps bring new things to the menu."),
        ("play.rectangle", "Study with me", "A new Focus room: your study video on the big screen. It starts, pauses and carries on with the timer."),
        ("eye.slash", "Hide a colour, test yourself", "In a notebook, ⋯ › Hide a colour. Everything in that colour is covered; tap a cover to look."),
        ("rectangle.on.rectangle", "Flash cards from your notes", "Circle a diagram with the lasso, cover its labels, and each label becomes a card."),
        ("character.cursor.ibeam", "Edit words in any handwriting", "Circle handwriting with the lasso, then ⋯ › Edit words. Orbit reads it, you check it, and it's written again in your hand."),
        ("calendar.badge.clock", "Exam plans that catch up", "Missed a study day? Its tasks move to the days left before the exam. Add your flash card decks to the plan too."),
        ("checkmark.shield", "Safer files", "Fixes for the study log, sync folders and backups, and for importing files with # or % in the name."),
        ("hare", "Quicker and tidier", "Less work behind the scenes, pages that fit Split View, and larger buttons."),
    ]

    static func show(from root: ShellRootView) {
        let t = OrbitShell.state.theme
        let vc = UIViewController()
        vc.title = "What's new"
        vc.view.backgroundColor = .systemBackground
        vc.view.accessibilityIdentifier = "whats-new"
        let list = UIStackView()
        list.axis = .vertical
        list.spacing = 20
        for (sym, head, text) in items {
            let iv = UIImageView(image: UIImage(systemName: sym, withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .medium)))
            iv.tintColor = t.paper ? t.pDark : t.accentText
            iv.contentMode = .center
            iv.widthAnchor.constraint(equalToConstant: 40).isActive = true
            let h = UILabel(), b = UILabel()
            h.text = head
            h.font = t.font(16, .semibold)
            b.text = text
            b.font = t.font(14)
            b.textColor = .secondaryLabel
            b.numberOfLines = 0
            let words = UIStackView(arrangedSubviews: [h, b])
            words.axis = .vertical
            words.spacing = 3
            let r = UIStackView(arrangedSubviews: [iv, words])
            r.spacing = 14
            r.alignment = .top
            list.addArrangedSubview(r)
        }
        let sc = UIScrollView()
        sc.translatesAutoresizingMaskIntoConstraints = false
        list.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(sc)
        sc.addSubview(list)
        NSLayoutConstraint.activate([
            sc.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor), sc.bottomAnchor.constraint(equalTo: vc.view.bottomAnchor),
            sc.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor), sc.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
            list.topAnchor.constraint(equalTo: sc.contentLayoutGuide.topAnchor, constant: 18), list.bottomAnchor.constraint(equalTo: sc.contentLayoutGuide.bottomAnchor, constant: -24),
            list.leadingAnchor.constraint(equalTo: sc.frameLayoutGuide.leadingAnchor, constant: 22), list.trailingAnchor.constraint(equalTo: sc.frameLayoutGuide.trailingAnchor, constant: -26),
        ])
        vc.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak vc] _ in vc?.dismiss(animated: true) })
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        root.present(nav)
    }
}
