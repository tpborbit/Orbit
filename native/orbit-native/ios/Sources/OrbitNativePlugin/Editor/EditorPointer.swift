import UIKit

// MARK: Laser › Pointer: a soft grey arrow with a white edge that follows the Pencil or finger, leaves no
// trail and fades a moment after you lift. Drawn above the page like the red laser.

enum PointerLayer {
    static var layer: CAShapeLayer?
    static func make(fill: UIColor = UIColor(red: 0.37, green: 0.42, blue: 0.44, alpha: 1), edge: UIColor = .white) -> CAShapeLayer {
        let l = CAShapeLayer()
        // tip at (0,0), pointing up-left, rounded corners
        let p = UIBezierPath()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: 30, y: 21))
        p.addLine(to: CGPoint(x: 16, y: 24))
        p.addLine(to: CGPoint(x: 8, y: 37))
        p.close()
        l.path = p.cgPath
        l.fillColor = fill.cgColor
        l.strokeColor = edge.cgColor
        l.lineWidth = 2.5
        l.lineJoin = .round
        l.shadowColor = UIColor.black.cgColor
        l.shadowOpacity = 0.35
        l.shadowRadius = 3
        l.shadowOffset = CGSize(width: 0, height: 2)
        l.bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        l.anchorPoint = .zero
        return l
    }
}

/// Laser › Spotlight: the screen dims except a circle around the pen
enum SpotlightLayer {
    static var layer: CAShapeLayer?
    static func make() -> CAShapeLayer {
        let l = CAShapeLayer()
        l.fillRule = .evenOdd
        l.fillColor = UIColor.black.withAlphaComponent(0.55).cgColor
        return l
    }
}

extension EditorViewController {
    /// Laser look: dot (the red laser) · pointer (an arrow) · spotlight (dims everything but a circle)
    var laserLook: String {
        get { UserDefaults.standard.string(forKey: "orbit-laser-look") ?? "dot" }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-laser-look") }
    }
    var laserPointer: Bool {
        get { laserLook == "pointer" }
        set { laserLook = newValue ? "pointer" : "dot" }
    }
    /// grey · white · pen (the current pen colour)
    var pointerColour: String {
        get { UserDefaults.standard.string(forKey: "orbit-pointer-colour") ?? "grey" }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-pointer-colour") }
    }

    func moveSpotlight(to p: CGPoint) {
        let l = SpotlightLayer.layer ?? SpotlightLayer.make()
        SpotlightLayer.layer = l
        if l.superlayer !== view.layer { view.layer.insertSublayer(l, below: topBar.layer) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.removeAnimation(forKey: "fade")
        l.opacity = 1
        l.frame = view.bounds
        l.fillColor = UIColor.black.withAlphaComponent(CGFloat(spotlightDark)).cgColor
        let r: CGFloat = min(view.bounds.width, view.bounds.height) * CGFloat(spotlightSize)
        let path = UIBezierPath(rect: view.bounds)
        path.append(UIBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)))
        l.path = path.cgPath
        CATransaction.commit()
    }

    func fadeSpotlight() {
        guard let l = SpotlightLayer.layer else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1; a.toValue = 0
        a.beginTime = CACurrentMediaTime() + 0.8
        a.duration = 0.4
        a.fillMode = .forwards
        a.isRemovedOnCompletion = false
        l.add(a, forKey: "fade")
    }

    func movePointer(to p: CGPoint) {
        let l = PointerLayer.layer ?? PointerLayer.make(fill: pointerColour == "white" ? .white : pointerColour == "pen" ? parseColor(config.ink[config.penType]?.color ?? "#1d3a8a") : UIColor(red: 0.37, green: 0.42, blue: 0.44, alpha: 1),
                                                       edge: pointerColour == "white" ? UIColor(white: 0.25, alpha: 1) : .white)
        PointerLayer.layer = l
        if l.superlayer !== view.layer { view.layer.insertSublayer(l, below: topBar.layer) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.removeAnimation(forKey: "fade")
        l.opacity = 1
        // a little up-left of the pen tip so the tip isn't hidden under the Pencil
        l.position = CGPoint(x: p.x - 2, y: p.y - 2)
        CATransaction.commit()
    }

    func fadePointer() {
        guard let l = PointerLayer.layer else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1; a.toValue = 0
        a.beginTime = CACurrentMediaTime() + 0.6
        a.duration = 0.35
        a.fillMode = .forwards
        a.isRemovedOnCompletion = false
        l.add(a, forKey: "fade")
    }
}
