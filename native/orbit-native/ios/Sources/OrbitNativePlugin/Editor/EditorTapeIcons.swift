import UIKit

// MARK: our own washi icons, drawn on a 24 × 24 grid like the toolbar's other icons (2 pt line, round ends)

enum TapeIcon: String {
    case roll = "tape-roll"      // a roll with its loose end cut zigzag
    case cover = "tape-cover"    // a strip laid over lines of writing
    case reveal = "tape-reveal"  // the strip lifted off the lines

    /// a template picture (takes the button's colour) at any size
    func image(size: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
            let c = ctx.cgContext
            c.scaleBy(x: size / 24, y: size / 24)
            UIColor.black.setStroke()
            switch self {
            case .roll: TapeIcon.drawRoll()
            case .cover: TapeIcon.drawCover()
            case .reveal: TapeIcon.drawReveal()
            }
        }.withRenderingMode(.alwaysTemplate)
    }

    private static func stroke(_ p: UIBezierPath) {
        p.lineWidth = 2
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        p.stroke()
    }

    private static func line(_ points: [CGPoint], closed: Bool = false) -> UIBezierPath {
        let p = UIBezierPath()
        for (i, q) in points.enumerated() {
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        if closed { p.close() }
        return p
    }

    /// a strip with zigzag cut ends, lightly filled
    private static func strip(_ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat, tooth: CGFloat) -> UIBezierPath {
        let step: CGFloat = (y1 - y0) / 4
        var points: [CGPoint] = []
        for i in 0...4 {
            let x: CGFloat = i % 2 == 1 ? x1 - tooth : x1
            points.append(CGPoint(x: x, y: y0 + step * CGFloat(i)))
        }
        for i in 0...4 {
            let x: CGFloat = i % 2 == 1 ? x0 + tooth : x0
            points.append(CGPoint(x: x, y: y1 - step * CGFloat(i)))
        }
        return line(points, closed: true)
    }

    private static func fillAndStroke(_ p: UIBezierPath) {
        UIColor.black.withAlphaComponent(0.28).setFill()
        p.fill()
        stroke(p)
    }

    private static func drawRoll() {
        stroke(UIBezierPath(ovalIn: CGRect(x: 2, y: 3, width: 17, height: 17)))
        stroke(UIBezierPath(ovalIn: CGRect(x: 7.3, y: 8.3, width: 6.4, height: 6.4)))
        // the loose end, pulled out to the right
        let tail: [CGPoint] = [CGPoint(x: 10.5, y: 20), CGPoint(x: 22, y: 20), CGPoint(x: 20, y: 17.9), CGPoint(x: 22, y: 15.8),
                               CGPoint(x: 20, y: 13.9), CGPoint(x: 22, y: 12.5), CGPoint(x: 18.94, y: 12.5)]
        stroke(line(tail))
    }

    private static func drawCover() {
        stroke(line([CGPoint(x: 4, y: 4.5), CGPoint(x: 20, y: 4.5)]))
        stroke(line([CGPoint(x: 4, y: 19.5), CGPoint(x: 14, y: 19.5)]))
        fillAndStroke(strip(2.5, 21.5, 8.5, 15.5, tooth: 1.7))
    }

    private static func drawReveal() {
        stroke(line([CGPoint(x: 4, y: 15.5), CGPoint(x: 20, y: 15.5)]))
        stroke(line([CGPoint(x: 4, y: 20.5), CGPoint(x: 14, y: 20.5)]))
        // the strip turned up about its lower left corner
        let p = strip(3.5, 20, 6.6, 11.8, tooth: 1.5)
        var t = CGAffineTransform(translationX: 3.5, y: 11.8)
        t = t.rotated(by: -18 * CGFloat.pi / 180)
        t = t.translatedBy(x: -3.5, y: -11.8)
        p.apply(t)
        fillAndStroke(p)
    }
}
