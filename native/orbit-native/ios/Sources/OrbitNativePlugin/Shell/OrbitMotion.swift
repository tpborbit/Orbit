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
        ("square.and.arrow.down", "Imports open at once", "Import a file and its notebook opens straight away, telling you how far it is. Go back if you like, it goes on by itself."),
        ("character.book.closed", "Look up without internet", "Medicine from Wikipedia is inside Samut now, and your \(OrbitDevice.name)’s own Look Up opens by itself when you’re offline. Settings › Look Up offline."),
        ("rectangle.dashed", "Sharper washi tape", "Clear when you zoom in and in PDFs. Your own pictures keep far more detail, and My tapes shows on top of the tape panel."),
        ("arrow.triangle.2.circlepath", "Sync & backup in one place", "Settings › Sync & backup: choose iCloud, Google Drive or OneDrive once. One line tells you if everything is synced, and changes from your other \(OrbitDevice.name) come in by themselves."),
        ("underline", "Underlines your way", "The line shows its style while you draw. In Style, set how high the waves are and how close. Works on lines you drew before too."),
        ("hand.tap", "A walkthrough of the real app", "Pages open, the button lights up, you tap it. Settings › About & help › Walkthrough."),
        ("shuffle", "Flash cards your way", "Study options: random order, how many cards, answer first, only hard ones. And cards can fill the whole screen."),
        ("map", "Everything in one list", "All that Samut can do, in short chapters with pictures and search. Settings › About & help › Full list."),
        ("signature", "Your handwriting as you type", "In a text box, turn on My handwriting: your own letters appear with every key."),
        ("rectangle.stack", "Anki decks, ready to learn", "After an import, tap Start learning. If a file can’t be read, Samut says why."),
        ("bell", "Tasks that remind you", "Give a task a time and Samut tells you then. Settings › Reminders turns it off."),
        ("clock.arrow.circlepath", "Version history", "Hold a notebook, or its ⋯ menu: go back to an older version, or open it as a copy."),
        ("pencil.tip.crop.circle", "Squeeze for tools", "Squeeze an Apple Pencil Pro and the tools open by its tip."),
        ("book.closed", "Orbit is now Samut", "A new name and a new icon. It’s the same app, and everything you made is still here."),
        ("rectangle.on.rectangle.angled", "Flash cards from a PDF", "Import › PDF or zip: a table of words and meanings becomes cards. Newer Anki decks open too, with their covered pictures."),
        ("repeat", "Repeat on weekdays", "Hold a task, Repeat, Weekdays. Or type “gym every mon thu”."),
        ("square.grid.2x2", "Widgets", "Seven for the Home Screen, each in several sizes, and small ones for the Lock Screen. Tick tasks and start the focus timer right there. Hold the Home Screen, tap Edit, Add Widget, then Samut."),
        ("rectangle.on.rectangle", "Flash cards at your pace", "New cards come a few at a time, paced to your exam. Undo an answer, skip a card, and practise the ones you forgot."),
        ("book", "Where is this from?", "A card made from a notebook shows its page. Tap it on the answer side to go there."),
        ("text.below.photo", "Handouts from slides", "In a notebook, ⋯ › Make a handout. Your slides get smaller, with lines beside them for notes."),
        ("eye.slash", "Cover every tape", "Cover or reveal the tapes on every page at once, and export a practice sheet or an answer sheet."),
        ("list.bullet.indent", "A PDF's own contents", "When a PDF has chapters, they're a tab in the pages panel."),
        ("x.squareroot", "Symbols while typing", "The x² button in the text bar: raised and lowered letters, Greek, arrows and pharmacy signs."),
        ("play.rectangle", "Study with me", "Tap the big screen to play or pause. A video goes on where you left it."),
        ("lock.open", "Locked PDFs", "Samut asks for the password, and lecture slides that are protected against editing can be exported."),
        ("arrow.triangle.2.circlepath", "Safer sync", "Pages added on two devices are all kept, and one bad file no longer stops the rest."),
        ("hare", "Quicker and tidier", "Notebook covers show at once, less battery when idle, and pages that fit a narrow window."),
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
