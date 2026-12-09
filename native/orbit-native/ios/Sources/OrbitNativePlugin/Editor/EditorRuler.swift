import UIKit

/// The ruler (tools row › Ruler), like Apple Notes: a see-through straight edge on the screen.
/// One finger drags it, two fingers turn it (the angle shows on it, and it settles on 0°, 45°, 90°… when close).
/// Pen, pencil and highlighter strokes started along either long edge are kept perfectly straight on that edge.
final class RulerView: UIView {
    static let thickness: CGFloat = 96
    var angle: CGFloat = 0 { didSet { transform = CGAffineTransform(rotationAngle: angle); label.text = degrees } }
    private let label = UILabel()
    private let dark: Bool

    init(length: CGFloat, dark: Bool) {
        self.dark = dark
        super.init(frame: CGRect(x: 0, y: 0, width: length, height: RulerView.thickness))
        isOpaque = false
        isUserInteractionEnabled = false // its moves are the editor's finger gestures, so the Pencil writes through it
        backgroundColor = .clear
        label.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        label.textColor = dark ? .white : UIColor(white: 0.15, alpha: 1)
        label.textAlignment = .center
        label.frame = CGRect(x: length / 2 - 40, y: RulerView.thickness / 2 - 11, width: 80, height: 22)
        addSubview(label)
        label.text = degrees
        accessibilityLabel = "Ruler"
    }

    required init?(coder: NSCoder) { fatalError() }

    private var degrees: String {
        var d = Int((angle * 180 / .pi).rounded()) % 180
        if d < 0 { d += 180 }
        return "\(d)°"
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let body = UIBezierPath(roundedRect: r, cornerRadius: 10)
        (dark ? UIColor(white: 0.18, alpha: 0.72) : UIColor(white: 1, alpha: 0.72)).setFill()
        body.fill()
        (dark ? UIColor(white: 1, alpha: 0.35) : UIColor(white: 0, alpha: 0.28)).setStroke()
        body.lineWidth = 1
        body.stroke()
        // marks along both long edges: short every 10, long every 50
        c.setStrokeColor((dark ? UIColor(white: 1, alpha: 0.6) : UIColor(white: 0, alpha: 0.5)).cgColor)
        c.setLineWidth(1)
        var x: CGFloat = 10
        while x < bounds.width - 4 {
            let long = Int(x) % 50 == 0
            let h: CGFloat = long ? 16 : 8
            c.move(to: CGPoint(x: x, y: 0)); c.addLine(to: CGPoint(x: x, y: h))
            c.move(to: CGPoint(x: x, y: bounds.height)); c.addLine(to: CGPoint(x: x, y: bounds.height - h))
            x += 10
        }
        c.strokePath()
    }

    /// a straight-edge line for a stroke starting at p (in the editor's coordinates): the long edge it's beside,
    /// as a point on it and its direction — or nil when p isn't along an edge
    func edge(near p: CGPoint, in host: UIView) -> (point: CGPoint, dir: CGPoint)? {
        let c = host.convert(CGPoint(x: bounds.midX, y: bounds.midY), from: self)
        let d = CGPoint(x: cos(angle), y: sin(angle))
        let n = CGPoint(x: -sin(angle), y: cos(angle))
        let v = CGPoint(x: p.x - c.x, y: p.y - c.y)
        let across = v.x * n.x + v.y * n.y, along = v.x * d.x + v.y * d.y
        let half = RulerView.thickness / 2
        guard abs(along) < bounds.width / 2, abs(across) > half - 10, abs(across) < half + 30 else { return nil }
        let s: CGFloat = across < 0 ? -1 : 1
        return (CGPoint(x: c.x + n.x * s * half, y: c.y + n.y * s * half), d)
    }

    /// is p (in the editor's coordinates) on the ruler itself?
    func covers(_ p: CGPoint, in host: UIView) -> Bool {
        bounds.insetBy(dx: 0, dy: -6).contains(convert(p, from: host))
    }
}

/// the ruler's finger gestures: they only start on the ruler, and win over scrolling and zooming there
final class RulerGestures: NSObject, UIGestureRecognizerDelegate {
    weak var host: EditorViewController?
    init(_ host: EditorViewController) { self.host = host }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let h = host, let r = h.ruler else { return false }
        return r.covers(g.location(in: h.view), in: h.view)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool {
        o.delegate === self
    }
}

extension EditorViewController {
    /// show or put away the ruler
    func toggleRuler() {
        if let r = ruler {
            UIView.animate(withDuration: 0.15) { r.alpha = 0 } completion: { _ in r.removeFromSuperview() }
            ruler = nil
        } else {
            let length = max(view.bounds.width, view.bounds.height) * 1.6
            let r = RulerView(length: length, dark: config.darkUI)
            r.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            r.angle = rulerAngle
            r.alpha = 0
            view.insertSubview(r, aboveSubview: scroll)
            UIView.animate(withDuration: 0.15) { r.alpha = 1 }
            ruler = r
            installRulerGestures()
        }
        rebuildTools()
    }

    private func installRulerGestures() {
        guard rulerGestures == nil else { return }
        let d = RulerGestures(self)
        rulerGestures = d
        let pan = UIPanGestureRecognizer(target: self, action: #selector(rulerPanned(_:)))
        pan.maximumNumberOfTouches = 2
        let turn = UIRotationGestureRecognizer(target: self, action: #selector(rulerTurned(_:)))
        for g in [pan, turn] as [UIGestureRecognizer] {
            g.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            g.delegate = d
            view.addGestureRecognizer(g)
        }
        // on the ruler, moving it wins over scrolling and zooming the page
        scroll.panGestureRecognizer.require(toFail: pan)
        scroll.pinchGestureRecognizer?.require(toFail: turn)
    }

    @objc func rulerPanned(_ g: UIPanGestureRecognizer) {
        guard let r = ruler else { return }
        let t = g.translation(in: view)
        r.center = CGPoint(x: r.center.x + t.x, y: r.center.y + t.y)
        g.setTranslation(.zero, in: view)
    }

    @objc func rulerTurned(_ g: UIRotationGestureRecognizer) {
        guard let r = ruler else { return }
        rulerAngle += g.rotation
        g.rotation = 0
        // settles on 0°, 45°, 90°… within 3°
        let step = CGFloat.pi / 4
        let near = (rulerAngle / step).rounded() * step
        r.angle = abs(rulerAngle - near) < 3 * .pi / 180 ? near : rulerAngle
        if g.state == .ended { rulerAngle = r.angle }
    }

    /// the ruler's edge for a stroke starting at p (editor coordinates), as a line in the page's coordinates
    func rulerLine(at p: CGPoint, on page: PageView) -> (a: CGPoint, d: CGPoint)? {
        guard let r = ruler, let e = r.edge(near: p, in: view) else { return nil }
        let a = page.convert(e.point, from: view)
        let b = page.convert(CGPoint(x: e.point.x + e.dir.x * 100, y: e.point.y + e.dir.y * 100), from: view)
        let len = hypot(b.x - a.x, b.y - a.y)
        guard len > 0 else { return nil }
        return (a, CGPoint(x: (b.x - a.x) / len, y: (b.y - a.y) / len))
    }
}
