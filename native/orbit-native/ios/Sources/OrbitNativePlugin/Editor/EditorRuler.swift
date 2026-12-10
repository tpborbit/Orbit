import UIKit

/// The ruler (tools row › Ruler), like Apple Notes: a see-through straight edge on the screen.
/// One finger drags it, two fingers turn it (the angle shows on it, and it settles on 0°, 45°, 90°… when close).
/// Pen, pencil and highlighter strokes started along either long edge are kept perfectly straight on that edge.
final class RulerView: UIView {
    static let thickness: CGFloat = 96
    var angle: CGFloat = 0 { didSet { transform = CGAffineTransform(rotationAngle: angle); label.text = degrees } }
    /// screen points in one inch of the page (follows zoom, so the marks match the page as printed)
    var pointsPerInch: CGFloat = 72 { didSet { if abs(oldValue - pointsPerInch) > 0.01 { setNeedsDisplay() } } }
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
        // top edge: centimetres (millimetre marks); bottom edge: inches (eighths), both to the page's scale
        let ink = dark ? UIColor(white: 1, alpha: 0.7) : UIColor(white: 0, alpha: 0.55)
        let text = dark ? UIColor(white: 1, alpha: 0.85) : UIColor(white: 0.15, alpha: 1)
        c.setStrokeColor(ink.cgColor)
        c.setLineWidth(1)
        let x0: CGFloat = 14
        let h = bounds.height
        let font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: text]
        func number(_ n: Int, at x: CGFloat, y: CGFloat) {
            let t = "\(n)" as NSString
            let w = t.size(withAttributes: attrs).width
            t.draw(at: CGPoint(x: n == 0 ? x : x - w / 2, y: y), withAttributes: attrs)
        }
        // centimetres
        let mm = pointsPerInch / 25.4
        let mmStep = mm >= 3 ? 1 : mm * 5 >= 3 ? 5 : 10       // fewer marks when zoomed far out
        let labelEvery = mm * 10 >= 22 ? 1 : mm * 10 >= 10 ? 2 : 5
        var k = 0
        while x0 + CGFloat(k) * mm < bounds.width - 4 {
            let x = x0 + CGFloat(k) * mm
            let len: CGFloat = k % 10 == 0 ? 16 : k % 5 == 0 ? 11 : 6
            c.move(to: CGPoint(x: x, y: 0)); c.addLine(to: CGPoint(x: x, y: len))
            if k % 10 == 0, (k / 10) % labelEvery == 0 { number(k / 10, at: x, y: 18) }
            k += mmStep
        }
        // inches
        let eighth = pointsPerInch / 8
        let eStep = eighth >= 4 ? 1 : eighth * 2 >= 4 ? 2 : 4
        let inchEvery = pointsPerInch >= 22 ? 1 : 2
        k = 0
        while x0 + CGFloat(k) * eighth < bounds.width - 4 {
            let x = x0 + CGFloat(k) * eighth
            let len: CGFloat = k % 8 == 0 ? 16 : k % 4 == 0 ? 12 : k % 2 == 0 ? 9 : 6
            c.move(to: CGPoint(x: x, y: h)); c.addLine(to: CGPoint(x: x, y: h - len))
            if k % 8 == 0, (k / 8) % inchEvery == 0 { number(k / 8, at: x, y: h - 32) }
            k += eStep
        }
        c.strokePath()
        // which edge is which, beside the angle
        let small: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: text.withAlphaComponent(0.7)]
        ("cm" as NSString).draw(at: CGPoint(x: bounds.midX - 7, y: h / 2 - 30), withAttributes: small)
        ("in" as NSString).draw(at: CGPoint(x: bounds.midX - 5, y: h / 2 + 15), withAttributes: small)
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
            r.pointsPerInch = rulerPointsPerInch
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

extension EditorViewController {
    /// one inch of the page, in screen points right now (zoom included)
    var rulerPointsPerInch: CGFloat {
        guard let p = pageViews.first else { return 72 * CGFloat(zoom) }
        let r = p.convert(CGRect(x: 0, y: 0, width: 72, height: 1), to: view)
        return r.width > 1 ? r.width : 72 * CGFloat(zoom)
    }

    func updateRulerScale() { ruler?.pointsPerInch = rulerPointsPerInch }
}
