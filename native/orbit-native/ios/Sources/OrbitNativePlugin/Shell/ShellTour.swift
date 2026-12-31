import UIKit

/// First-run tour: a few short tips for the gestures that can't be seen. Someone new gets the walkthrough
/// (SamutWalk) by itself; these are only in Settings › About & help.
enum OrbitTour {
    static let tips: [(icon: String, title: String, body: String)] = [
        ("hand.tap", "Two-finger tap to undo", "Tap the page with two fingers to undo. Three fingers to redo."),
        ("scribble.variable", "Hold to make a shape", "Draw a line or circle and keep \(OrbitDevice.phone ? "your finger" : "the Pencil") down — it snaps to a perfect shape. Keep holding to turn and stretch it."),
        ("pencil.tip.crop.circle", "Tap a tool again for options", "Tap the pen, eraser or select tool a second time for its colours, sizes and settings."),
        OrbitDevice.phone ? ("hand.draw", "Read, then write", "With the hand, one finger moves the page. Tap the pen to write; then two fingers move the page.") : ("hand.point.up.left", "A finger tap selects", "Tap a shaped line, a picture or a text box with your finger to select it, while the Pencil keeps writing."),
        ("character.cursor.ibeam", "Text: tap, then tap again", "Tap a text box once to move or size it. Tap it again to type."),
        ("ruler", "Turn the ruler with two fingers", "Open the ruler from the toolbar, then twist it with two fingers. It shows cm and inches at your page's size."),
        ("plusminus.circle", "Answers go on the page", "In the calculator, To page puts the answer, the working or a graph onto your page."),
        ("map", "There’s much more", "The walkthrough shows you round, page by page, and Full list has everything Samut can do. Both are in Settings › About & help."),
    ]
    static let version = 8
    private static var key: String { "orbit-tour-seen" }

    /// once, a few seconds after Orbit is on screen
    static func showIfNew(in v: UIView) {
        let seen = UserDefaults.standard.integer(forKey: key)
        guard seen < version else { return }
        func tryShow(_ left: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak v] in
                guard let v = v, v.window != nil, UserDefaults.standard.integer(forKey: key) < version else { return }
                // a notebook (or a sheet) is open on top: wait for it to close, then show
                if v.window?.rootViewController?.presentedViewController != nil, left > 0 { tryShow(left - 1); return }
                // still on the start screen (signing in), or the pages aren't up yet
                if v.subviews.contains(where: { $0 is ShellGate }) || OrbitShell.root?.window == nil, left > 0 { tryShow(left - 1); return }
                // someone new gets the walkthrough instead of the tips
                if seen == 0, SamutWalk.startIfNew() { UserDefaults.standard.set(version, forKey: key); return }
                // (who has notebooks already isn't stopped by a card: the tips are in Settings › About & help)
                UserDefaults.standard.set(version, forKey: key)
            }
        }
        tryShow(150)
    }

    /// closed and counted as seen (the self-test's pictures show the pages, not the card)
    static func dismiss(in v: UIView) {
        UserDefaults.standard.set(version, forKey: key)
        (v.window ?? v).subviews.filter { $0 is TourView }.forEach { $0.removeFromSuperview() }
    }

    static func show(in v: UIView, from first: Int = 0) {
        let host = v.window ?? v
        // one already open (maybe left behind a notebook that opened over it): bring it forward
        if let open = host.subviews.first(where: { $0 is TourView }) { host.bringSubviewToFront(open); return }
        let t = TourView(start: min(first, tips.count - 1))
        t.frame = host.bounds
        t.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(t)
        UserDefaults.standard.set(version, forKey: key)
    }
}

final class TourView: UIView {
    private var i: Int
    private let card = UIView()
    private let icon = UIImageView()
    private let step = UILabel()
    private let heading = UILabel()
    private let body = UILabel()
    private let back = UIButton(configuration: .gray())
    private let nextButton = UIButton(configuration: .borderedProminent())
    private let dots = UIPageControl()

    init(start: Int) {
        i = start
        super.init(frame: .zero)
        backgroundColor = UIColor.black.withAlphaComponent(0.35)
        card.backgroundColor = .systemBackground
        card.layer.cornerRadius = 22
        card.layer.shadowOpacity = 0.25; card.layer.shadowRadius = 24; card.layer.shadowOffset = CGSize(width: 0, height: 8)
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        let welcome = UILabel()
        welcome.text = "Welcome to Samut"
        welcome.font = .systemFont(ofSize: 13, weight: .semibold); welcome.textColor = .secondaryLabel
        step.font = .systemFont(ofSize: 13); step.textColor = .secondaryLabel
        icon.contentMode = .scaleAspectFit
        icon.tintColor = .tintColor
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 54, weight: .light)
        heading.font = .systemFont(ofSize: 22, weight: .bold); heading.numberOfLines = 0; heading.textAlignment = .center
        body.font = .systemFont(ofSize: 16); body.numberOfLines = 0; body.textAlignment = .center; body.textColor = .secondaryLabel
        dots.numberOfPages = OrbitTour.tips.count
        dots.currentPageIndicatorTintColor = .tintColor; dots.pageIndicatorTintColor = .systemGray4
        dots.isUserInteractionEnabled = false
        let skip = UIButton(configuration: .plain())
        skip.setTitle("Skip tour", for: .normal)
        skip.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchUpInside)
        back.setTitle("Back", for: .normal)
        back.addAction(UIAction { [weak self] _ in self?.move(-1) }, for: .touchUpInside)
        nextButton.addAction(UIAction { [weak self] _ in self?.move(1) }, for: .touchUpInside)
        let top = UIStackView(arrangedSubviews: [welcome, UIView(), step])
        let buttons = UIStackView(arrangedSubviews: [skip, UIView(), back, nextButton])
        buttons.spacing = 8
        let stack = UIStackView(arrangedSubviews: [top, icon, heading, body, dots, buttons])
        stack.axis = .vertical; stack.spacing = 14
        stack.setCustomSpacing(20, after: icon)
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.centerYAnchor.constraint(equalTo: centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: 420),
            card.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -32),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18),
            icon.heightAnchor.constraint(equalToConstant: 84),
        ])
        if let w = card.constraints.first(where: { $0.firstAttribute == .width && $0.relation == .equal }) { w.priority = .defaultHigh }
        let tap = UITapGestureRecognizer(target: self, action: #selector(outside(_:)))
        addGestureRecognizer(tap)
        show()
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func outside(_ g: UITapGestureRecognizer) {
        if !card.frame.contains(g.location(in: self)) { close() }
    }

    private func show() {
        let t = OrbitTour.tips[i]
        step.text = "Tip \(i + 1) of \(OrbitTour.tips.count)"
        UIView.transition(with: card, duration: 0.2, options: .transitionCrossDissolve) {
            self.icon.image = UIImage(systemName: t.icon) ?? UIImage(systemName: "sparkles")
            self.heading.text = t.title
            self.body.text = t.body
        }
        dots.currentPage = i
        back.isHidden = i == 0
        nextButton.setTitle(i == OrbitTour.tips.count - 1 ? "Done" : "Next", for: .normal)
    }

    private func move(_ d: Int) {
        let n = i + d
        if n >= OrbitTour.tips.count { close(); return }
        i = max(0, n)
        show()
    }

    private func close() {
        UIView.animate(withDuration: 0.2, animations: { self.alpha = 0 }) { _ in self.removeFromSuperview() }
    }
}
