import UIKit

// MARK: Laser › Pointer: a soft grey arrow with a white edge that follows the Pencil or finger, leaves no
// trail and fades a moment after you lift. Drawn above the page like the red laser.

enum PointerLayer {
    static var layer: CAShapeLayer?
    static func make() -> CAShapeLayer {
        let l = CAShapeLayer()
        // tip at (0,0), pointing up-left, rounded corners
        let p = UIBezierPath()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: 21, y: 15))
        p.addLine(to: CGPoint(x: 11, y: 17))
        p.addLine(to: CGPoint(x: 6, y: 26))
        p.close()
        l.path = p.cgPath
        l.fillColor = UIColor(red: 0.37, green: 0.42, blue: 0.44, alpha: 1).cgColor
        l.strokeColor = UIColor.white.cgColor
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

extension EditorViewController {
    var laserPointer: Bool {
        get { UserDefaults.standard.string(forKey: "orbit-laser-look") == "pointer" }
        set { UserDefaults.standard.set(newValue ? "pointer" : "dot", forKey: "orbit-laser-look") }
    }

    func movePointer(to p: CGPoint) {
        let l = PointerLayer.layer ?? PointerLayer.make()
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
