import UIKit

/// Cookie oven: a focus timer that bakes a cookie. A cosy kitchen with an oven; the cookie you picked spreads and
/// browns as you focus — pale dough, golden edges, then evenly well-done with a crackled top and melted chips.
/// On a break it comes out to cool and you decorate it (sprinkles fall; tap for more). Every finished focus puts
/// that cookie in today's box; stopping early puts a pale, underbaked one in. More cookies unlock as you bake.
enum CookieKinds {
    struct Kind { let id: String; let name: String; let unlockAt: Int }
    static let all: [Kind] = [
        Kind(id: "chip", name: "Choc chip", unlockAt: 0), Kind(id: "heart", name: "Heart choc chip", unlockAt: 0), Kind(id: "bear", name: "Teddy bear", unlockAt: 0),
        Kind(id: "snow", name: "Snowflake sugar", unlockAt: 3), Kind(id: "ginger", name: "Gingerbread", unlockAt: 6), Kind(id: "linzer", name: "Linzer heart", unlockAt: 10),
        Kind(id: "tree", name: "Iced tree", unlockAt: 15), Kind(id: "walnut", name: "Walnut", unlockAt: 20),
    ]
    static var chosen: String {
        get { UserDefaults.standard.string(forKey: "orbit-cookie-kind") ?? "chip" }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-cookie-kind") }
    }
    /// which cookie each focus session baked (session id → kind)
    static var baked: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "orbit-cookie-baked") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-cookie-baked") }
    }

    // ---- colours of baking: raw dough → golden → well done
    static func mix(_ a: (CGFloat, CGFloat, CGFloat), _ b: (CGFloat, CGFloat, CGFloat), _ t: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
        (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
    }
    static let raw: (CGFloat, CGFloat, CGFloat) = (0.95, 0.88, 0.72)
    static let golden: (CGFloat, CGFloat, CGFloat) = (0.86, 0.66, 0.38)
    static let done: (CGFloat, CGFloat, CGFloat) = (0.70, 0.45, 0.21)
    /// the dough's colour at bake `p` (0…1); `edge` true for the rim, which browns first
    static func dough(_ p: CGFloat, edge: Bool) -> UIColor {
        let q = max(0, min(1, edge ? p * 1.35 : p * 0.95))
        let c = q < 0.55 ? mix(raw, golden, q / 0.55) : mix(golden, done, (q - 0.55) / 0.45)
        return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
    }
    static func darker(_ c: UIColor, _ k: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r * k, green: g * k, blue: b * k, alpha: a)
    }

    /// a cookie of kind `id`, baked `p` (0 raw … 1 well done), centred at `c`, radius `r`; `sprinkles` 0…1 decorated
    static func draw(_ id: String, p: CGFloat, at c: CGPoint, r baseR: CGFloat, sprinkles: CGFloat = 0, seed: Int = 7, in ctx: CGContext) {
        // dough spreads as it bakes (most in the first half)
        let spread = 1 + 0.22 * min(1, p * 1.6)
        let r = baseR * spread
        let body = dough(p, edge: false), rim = dough(p, edge: true)
        ctx.saveGState()
        let shape = outline(id, c: c, r: r, p: p, seed: seed)
        // a soft shadow under it on the tray
        ctx.setShadow(offset: CGSize(width: 0, height: r * 0.08), blur: r * 0.15, color: UIColor(white: 0, alpha: 0.25).cgColor)
        ctx.addPath(shape)
        ctx.setFillColor(rim.cgColor)
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        // the middle stays paler than the rim: a radial wash from centre to edge
        ctx.addPath(shape)
        ctx.clip()
        let cs = CGColorSpaceCreateDeviceRGB()
        if let g = CGGradient(colorsSpace: cs, colors: [body.cgColor, body.cgColor, rim.cgColor] as CFArray, locations: [0, 0.55, 1]) {
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: c.x - r * 0.1, y: c.y - r * 0.12), startRadius: 0, endCenter: c, endRadius: r * 1.05, options: [.drawsAfterEndLocation])
        }
        // sugar texture: tiny specks that show more as it bakes
        var rng = SeededRandom(seed)
        for _ in 0..<Int(30 + r) {
            let a = rng.next() * .pi * 2, d = sqrt(rng.next()) * r * 0.95
            let pt = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
            ctx.setFillColor(UIColor(white: rng.next() > 0.5 ? 1 : 0, alpha: 0.05 + 0.08 * p).cgColor)
            ctx.fillEllipse(in: CGRect(x: pt.x, y: pt.y, width: max(1, r * 0.025), height: max(1, r * 0.025)))
        }
        // a crackled top once it's set (from half way), darker in the cracks
        if p > 0.45 && id != "snow" && id != "tree" && id != "linzer" {
            let k = min(1, (p - 0.45) / 0.45)
            ctx.setStrokeColor(darker(rim, 0.78).withAlphaComponent(0.55 * k).cgColor)
            ctx.setLineWidth(max(1, r * 0.03))
            ctx.setLineCap(.round)
            for _ in 0..<6 {
                let a = rng.next() * .pi * 2, d = r * (0.2 + 0.45 * rng.next())
                var pt = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
                ctx.move(to: pt)
                for _ in 0..<3 {
                    pt = CGPoint(x: pt.x + (rng.next() - 0.5) * r * 0.35 * k, y: pt.y + (rng.next() - 0.5) * r * 0.35 * k)
                    ctx.addLine(to: pt)
                }
                ctx.strokePath()
            }
        }
        // what's on top of each kind
        switch id {
        case "chip", "heart":
            chips(c: c, r: r, p: p, rng: &rng, ctx: ctx)
        case "bear":
            // half chocolate dough, a pale muzzle, chocolate-chip eyes and nose
            let choc = UIColor(red: 0.42 - 0.12 * p, green: 0.25 - 0.08 * p, blue: 0.13 - 0.04 * p, alpha: 1)
            ctx.setFillColor(choc.cgColor)
            ctx.fill(CGRect(x: c.x, y: c.y - r * 1.6, width: r * 1.6, height: r * 3.2))
            ctx.setFillColor(dough(p * 0.6, edge: false).cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - r * 0.38, y: c.y + r * 0.05, width: r * 0.76, height: r * 0.52))
            ctx.setFillColor(UIColor(red: 0.18, green: 0.1, blue: 0.06, alpha: 1).cgColor)
            for e in [CGPoint(x: c.x - r * 0.32, y: c.y - r * 0.18), CGPoint(x: c.x + r * 0.32, y: c.y - r * 0.18)] { ctx.fillEllipse(in: CGRect(x: e.x - r * 0.08, y: e.y - r * 0.09, width: r * 0.16, height: r * 0.18)) }
            ctx.fillEllipse(in: CGRect(x: c.x - r * 0.11, y: c.y + r * 0.1, width: r * 0.22, height: r * 0.15))
        case "snow":
            // white icing, piped once it's baked
            if p > 0.7 {
                let k = min(1, (p - 0.7) / 0.3)
                ctx.setFillColor(UIColor(white: 0.97, alpha: 0.95 * k).cgColor)
                ctx.fillEllipse(in: CGRect(x: c.x - r * 0.82, y: c.y - r * 0.82, width: r * 1.64, height: r * 1.64))
                ctx.setStrokeColor(UIColor(red: 0.75, green: 0.85, blue: 0.95, alpha: k).cgColor)
                ctx.setLineWidth(max(1, r * 0.05))
                for i in 0..<6 {
                    let a = CGFloat(i) * .pi / 3
                    ctx.move(to: c); ctx.addLine(to: CGPoint(x: c.x + cos(a) * r * 0.6, y: c.y + sin(a) * r * 0.6))
                }
                ctx.strokePath()
            }
        case "ginger":
            if p > 0.6 {
                ctx.setStrokeColor(UIColor(white: 1, alpha: min(1, (p - 0.6) / 0.3)).cgColor)
                ctx.setLineWidth(max(1, r * 0.05))
                for y in [-0.1, 0.15, 0.4] as [CGFloat] { ctx.move(to: CGPoint(x: c.x - r * 0.3, y: c.y + r * y)); ctx.addLine(to: CGPoint(x: c.x + r * 0.3, y: c.y + r * y)) }
                ctx.strokePath()
                ctx.setFillColor(UIColor(white: 1, alpha: 0.9).cgColor)
                ctx.fillEllipse(in: CGRect(x: c.x - r * 0.18, y: c.y - r * 0.7, width: r * 0.1, height: r * 0.1))
                ctx.fillEllipse(in: CGRect(x: c.x + r * 0.08, y: c.y - r * 0.7, width: r * 0.1, height: r * 0.1))
            }
        case "linzer":
            ctx.addPath(heartPath(c: CGPoint(x: c.x, y: c.y + r * 0.05), r: r * 0.36))
            ctx.setFillColor(UIColor(red: 0.62, green: 0.08, blue: 0.14, alpha: 1).cgColor)
            ctx.fillPath()
            ctx.setFillColor(UIColor(white: 1, alpha: 0.35).cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - r * 0.16, y: c.y - r * 0.12, width: r * 0.1, height: r * 0.06))
        case "tree":
            if p > 0.6 {
                let k = min(1, (p - 0.6) / 0.3)
                ctx.setFillColor(UIColor(red: 0.55, green: 0.78, blue: 0.4, alpha: k).cgColor)
                ctx.fill(CGRect(x: c.x - r * 2, y: c.y - r * 2, width: r * 4, height: r * 4))
                ctx.setStrokeColor(UIColor(white: 1, alpha: k).cgColor)
                ctx.setLineWidth(max(1, r * 0.05))
                for y in [-0.2, 0.15, 0.5] as [CGFloat] { ctx.move(to: CGPoint(x: c.x - r * (0.2 + y * 0.5), y: c.y + r * y)); ctx.addQuadCurve(to: CGPoint(x: c.x + r * (0.2 + y * 0.5), y: c.y + r * y + r * 0.05), control: CGPoint(x: c.x, y: c.y + r * (y + 0.15))) }
                ctx.strokePath()
            }
        case "walnut":
            ctx.setStrokeColor(darker(rim, 0.8).cgColor)
            ctx.setLineWidth(max(1, r * 0.04))
            for x in [-0.45, -0.15, 0.15, 0.45] as [CGFloat] { ctx.move(to: CGPoint(x: c.x + r * x, y: c.y - r * 0.85)); ctx.addQuadCurve(to: CGPoint(x: c.x + r * x, y: c.y + r * 0.85), control: CGPoint(x: c.x + r * x * 1.4, y: c.y)) }
            ctx.strokePath()
        default: break
        }
        // decorated on the break: sprinkles
        if sprinkles > 0 {
            let cols: [UIColor] = [UIColor(red: 0.93, green: 0.58, blue: 0.69, alpha: 1), UIColor(red: 0.89, green: 0.29, blue: 0.29, alpha: 1), .white, UIColor(red: 0.96, green: 0.75, blue: 0.82, alpha: 1)]
            var s = SeededRandom(seed &+ 99)
            for i in 0..<Int(40 * sprinkles) {
                let a = s.next() * .pi * 2, d = sqrt(s.next()) * r * 0.85
                let pt = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
                ctx.saveGState()
                ctx.translateBy(x: pt.x, y: pt.y)
                ctx.rotate(by: s.next() * .pi)
                ctx.setFillColor(cols[i % cols.count].cgColor)
                if i % 5 == 0 { ctx.addPath(heartPath(c: .zero, r: r * 0.07)); ctx.fillPath() }
                else { ctx.fill(CGRect(x: -r * 0.06, y: -r * 0.018, width: r * 0.12, height: r * 0.036)) }
                ctx.restoreGState()
            }
        }
        ctx.restoreGState()
    }

    /// chocolate pieces: hard and matt when raw, then melting into glossy puddles
    static func chips(c: CGPoint, r: CGFloat, p: CGFloat, rng: inout SeededRandom, ctx: CGContext) {
        let melt = max(0, min(1, (p - 0.3) / 0.6))
        for _ in 0..<7 {
            let a = rng.next() * .pi * 2, d = sqrt(rng.next()) * r * 0.7
            let pt = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
            let w = r * (0.16 + 0.08 * rng.next()) * (1 + 0.5 * melt), h = r * (0.13 + 0.06 * rng.next()) * (1 + 0.35 * melt)
            let rect = CGRect(x: pt.x - w / 2, y: pt.y - h / 2, width: w, height: h)
            let piece = UIBezierPath(roundedRect: rect, cornerRadius: min(w, h) * (0.25 + 0.25 * melt))
            ctx.addPath(piece.cgPath)
            ctx.setFillColor(UIColor(red: 0.24, green: 0.13, blue: 0.07, alpha: 1).cgColor)
            ctx.fillPath()
            if melt > 0.15 {
                ctx.setFillColor(UIColor(white: 1, alpha: 0.28 * melt).cgColor)
                ctx.fillEllipse(in: CGRect(x: rect.minX + w * 0.18, y: rect.minY + h * 0.15, width: w * 0.35, height: h * 0.22))
            }
        }
    }

    static func heartPath(c: CGPoint, r: CGFloat) -> CGPath {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: c.x, y: c.y + r))
        p.addCurve(to: CGPoint(x: c.x, y: c.y - r * 0.45), controlPoint1: CGPoint(x: c.x - r * 1.9, y: c.y - r * 0.2), controlPoint2: CGPoint(x: c.x - r * 0.75, y: c.y - r * 1.5))
        p.addCurve(to: CGPoint(x: c.x, y: c.y + r), controlPoint1: CGPoint(x: c.x + r * 0.75, y: c.y - r * 1.5), controlPoint2: CGPoint(x: c.x + r * 1.9, y: c.y - r * 0.2))
        p.close()
        return p.cgPath
    }

    /// each kind's outline; round ones get a slightly uneven edge as they spread (like a real bake)
    static func outline(_ id: String, c: CGPoint, r: CGFloat, p: CGFloat, seed: Int) -> CGPath {
        switch id {
        case "heart", "linzer": return heartPath(c: CGPoint(x: c.x, y: c.y + r * 0.1), r: r * 0.95)
        case "bear":
            let m = CGMutablePath()
            m.addEllipse(in: CGRect(x: c.x - r * 0.85, y: c.y - r * 0.8, width: r * 1.7, height: r * 1.6))
            m.addEllipse(in: CGRect(x: c.x - r * 0.95, y: c.y - r * 1.05, width: r * 0.6, height: r * 0.6))
            m.addEllipse(in: CGRect(x: c.x + r * 0.35, y: c.y - r * 1.05, width: r * 0.6, height: r * 0.6))
            return m
        case "ginger":
            let m = CGMutablePath()
            m.addEllipse(in: CGRect(x: c.x - r * 0.32, y: c.y - r * 1.0, width: r * 0.64, height: r * 0.6))
            m.addRoundedRect(in: CGRect(x: c.x - r * 0.45, y: c.y - r * 0.45, width: r * 0.9, height: r * 1.0), cornerWidth: r * 0.2, cornerHeight: r * 0.2)
            m.addRoundedRect(in: CGRect(x: c.x - r * 0.85, y: c.y - r * 0.4, width: r * 1.7, height: r * 0.28), cornerWidth: r * 0.14, cornerHeight: r * 0.14)
            m.addRoundedRect(in: CGRect(x: c.x - r * 0.45, y: c.y + r * 0.4, width: r * 0.3, height: r * 0.6), cornerWidth: r * 0.14, cornerHeight: r * 0.14)
            m.addRoundedRect(in: CGRect(x: c.x + r * 0.15, y: c.y + r * 0.4, width: r * 0.3, height: r * 0.6), cornerWidth: r * 0.14, cornerHeight: r * 0.14)
            return m
        case "tree":
            let m = CGMutablePath()
            for (i, w) in [0.45, 0.7, 0.95].enumerated() {
                let y = c.y - r * 0.9 + CGFloat(i) * r * 0.55
                m.move(to: CGPoint(x: c.x, y: y)); m.addLine(to: CGPoint(x: c.x + r * CGFloat(w), y: y + r * 0.75)); m.addLine(to: CGPoint(x: c.x - r * CGFloat(w), y: y + r * 0.75)); m.closeSubpath()
            }
            m.addRect(CGRect(x: c.x - r * 0.14, y: c.y + r * 0.9, width: r * 0.28, height: r * 0.25))
            return m
        case "walnut": return CGPath(ellipseIn: CGRect(x: c.x - r * 0.8, y: c.y - r, width: r * 1.6, height: r * 2), transform: nil)
        default:
            // round: a wobbly rim that grows with the spread
            var rng = SeededRandom(seed)
            let m = CGMutablePath()
            let n = 36
            let wob = (0.02 + 0.05 * min(1, p * 1.4)) * r
            var pts: [CGPoint] = []
            for i in 0..<n {
                let a = CGFloat(i) / CGFloat(n) * .pi * 2
                let rr = r + (rng.next() - 0.5) * 2 * wob
                pts.append(CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr))
            }
            m.move(to: CGPoint(x: (pts[n - 1].x + pts[0].x) / 2, y: (pts[n - 1].y + pts[0].y) / 2))
            for i in 0..<n {
                let a = pts[i], b = pts[(i + 1) % n]
                m.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
            }
            m.closeSubpath()
            return m
        }
    }

    static func image(_ id: String, p: CGFloat, size: CGFloat, sprinkles: CGFloat = 0) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { c in
            draw(id, p: p, at: CGPoint(x: size / 2, y: size / 2), r: size * 0.34, sprinkles: sprinkles, in: c.cgContext)
        }
    }
}

/// the same numbers every time for one cookie (its cracks and chips don't jump about while it bakes)
struct SeededRandom {
    private var s: UInt64
    init(_ seed: Int) { s = UInt64(truncatingIfNeeded: seed &* 2654435761 &+ 1) }
    mutating func next() -> CGFloat {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat((s >> 33) % 1_000_000) / 1_000_000
    }
}

/// the kitchen: shelves, jars, fairy lights, the oven with its window and light, the tray, and the cookie in it
final class CookieKitchenView: UIView {
    var progress: CGFloat = 0 { didSet { setNeedsDisplay() } }
    var kind = CookieKinds.chosen { didSet { setNeedsDisplay() } }
    var breakTime = false { didSet { setNeedsDisplay() } }
    var running = false { didSet { setNeedsDisplay() } }
    var sprinkles: CGFloat = 0 { didSet { setNeedsDisplay() } }
    var seed = 7
    var timeText = "25:00" { didSet { setNeedsDisplay() } }
    /// tap on the cookie on a break: more sprinkles
    var onCookieTap: (() -> Void)?
    private var cookieRect = CGRect.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous
        clipsToBounds = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
        accessibilityIdentifier = "shell-focus-oven"
        isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func tap(_ g: UITapGestureRecognizer) {
        if cookieRect.insetBy(dx: -20, dy: -20).contains(g.location(in: self)) { onCookieTap?() }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let w = bounds.width, h = bounds.height
        let p = max(0, min(1, progress))
        let wall = UIColor(red: 0.96, green: 0.90, blue: 0.83, alpha: 1)
        wall.setFill(); ctx.fill(bounds)
        // tiles behind the oven
        ctx.setStrokeColor(UIColor(red: 0.90, green: 0.82, blue: 0.73, alpha: 1).cgColor)
        ctx.setLineWidth(1)
        var y = h * 0.45
        while y < h { ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: w, y: y)); y += 22 }
        ctx.strokePath()
        // fairy lights
        ctx.setStrokeColor(UIColor(red: 0.6, green: 0.45, blue: 0.3, alpha: 0.6).cgColor)
        ctx.setLineWidth(1.2)
        ctx.move(to: CGPoint(x: 0, y: 14))
        var x: CGFloat = 0
        while x < w { ctx.addQuadCurve(to: CGPoint(x: x + 60, y: 14), control: CGPoint(x: x + 30, y: 30)); x += 60 }
        ctx.strokePath()
        x = 30
        var i = 0
        while x < w {
            let on = running ? (Int(Date().timeIntervalSince1970) + i) % 3 != 0 : true
            ctx.setFillColor(UIColor(red: 1, green: 0.8, blue: 0.45, alpha: on ? 1 : 0.5).cgColor)
            ctx.fillEllipse(in: CGRect(x: x - 4, y: 18, width: 8, height: 8))
            x += 60; i += 1
        }
        // shelves with jars and cookies
        let ow = min(w * 0.78, 440), oh = min(h * 0.68, ow * 0.8)
        let shelfW = min(170, max(90, (w - ow) / 2 - 28))
        for (sx, isLeft) in [(CGFloat(20), true), (w - shelfW - 20, false)] {
            let sy: CGFloat = 92
            ctx.setFillColor(UIColor(red: 0.63, green: 0.44, blue: 0.25, alpha: 1).cgColor)
            ctx.fill(CGRect(x: sx, y: sy, width: shelfW, height: 7))
            if isLeft {
                let jars: [(CGFloat, CGFloat, UIColor)] = [(0.05, 34, UIColor(red: 0.96, green: 0.75, blue: 0.82, alpha: 1)), (0.3, 44, UIColor(red: 0.98, green: 0.93, blue: 0.85, alpha: 1)), (0.58, 30, UIColor(red: 0.75, green: 0.87, blue: 0.59, alpha: 1)), (0.8, 38, UIColor(red: 0.97, green: 0.76, blue: 0.76, alpha: 1))]
                for (fx, jh, col) in jars {
                    let jr = CGRect(x: sx + shelfW * fx, y: sy - jh, width: shelfW * 0.18, height: jh)
                    ctx.setFillColor(col.cgColor)
                    ctx.addPath(UIBezierPath(roundedRect: jr, cornerRadius: 6).cgPath); ctx.fillPath()
                    ctx.setFillColor(UIColor(red: 0.63, green: 0.44, blue: 0.25, alpha: 1).cgColor)
                    ctx.fill(CGRect(x: jr.minX + 2, y: jr.minY - 5, width: jr.width - 4, height: 6))
                }
            } else {
                for (j, k) in ["heart", "bear", "snow"].enumerated() {
                    let s = shelfW * 0.3
                    CookieKinds.draw(k, p: 1, at: CGPoint(x: sx + shelfW * (0.18 + CGFloat(j) * 0.32), y: sy - s * 0.42), r: s * 0.36, seed: 3 + j, in: ctx)
                }
            }
        }
        // the oven
        let oven = CGRect(x: (w - ow) / 2, y: h - oh - 10, width: ow, height: oh)
        ctx.setFillColor(UIColor(red: 0.85, green: 0.35, blue: 0.19, alpha: 1).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: oven, cornerRadius: 24).cgPath); ctx.fillPath()
        // knobs; the right one is the timer dial and turns down as the time runs
        for k in 0..<3 {
            let kc = CGPoint(x: oven.minX + 34 + CGFloat(k) * 40, y: oven.minY + 30)
            ctx.setFillColor(UIColor(red: 0.98, green: 0.93, blue: 0.9, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: kc.x - 13, y: kc.y - 13, width: 26, height: 26))
            ctx.setStrokeColor(UIColor(white: 0.3, alpha: 1).cgColor); ctx.setLineWidth(2.5)
            ctx.move(to: kc); ctx.addLine(to: CGPoint(x: kc.x, y: kc.y - 10)); ctx.strokePath()
        }
        let dc = CGPoint(x: oven.maxX - 82, y: oven.minY + 30)
        ctx.setFillColor(UIColor(red: 0.98, green: 0.93, blue: 0.85, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: dc.x - 18, y: dc.y - 18, width: 36, height: 36))
        let ang = -CGFloat.pi / 2 + (1 - p) * .pi * 1.7
        ctx.setStrokeColor(UIColor(red: 0.39, green: 0.22, blue: 0.02, alpha: 1).cgColor); ctx.setLineWidth(3.5); ctx.setLineCap(.round)
        ctx.move(to: dc); ctx.addLine(to: CGPoint(x: dc.x + cos(ang) * 14, y: dc.y + sin(ang) * 14)); ctx.strokePath()
        // the oven light: on while it bakes
        let lit = running && !breakTime && p < 1
        ctx.setFillColor((lit ? UIColor(red: 1, green: 0.8, blue: 0.35, alpha: 1) : UIColor(white: 0.6, alpha: 1)).cgColor)
        ctx.fillEllipse(in: CGRect(x: oven.maxX - 44, y: oven.minY + 22, width: 16, height: 16))
        // the window: dark glass that glows warmer as it heats
        let win = CGRect(x: oven.minX + 22, y: oven.minY + 58, width: ow - 44, height: oh - 100)
        let glow = breakTime ? 0 : (running ? 0.35 + 0.45 * min(1, p * 2) : 0.2)
        ctx.setFillColor(UIColor(red: 0.2 + 0.32 * glow, green: 0.12 + 0.13 * glow, blue: 0.07, alpha: 1).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: win, cornerRadius: 16).cgPath); ctx.fillPath()
        if glow > 0.3, let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [UIColor(red: 1, green: 0.65, blue: 0.3, alpha: 0.35 * glow).cgColor, UIColor(red: 1, green: 0.65, blue: 0.3, alpha: 0).cgColor] as CFArray, locations: [0, 1]) {
            ctx.saveGState()
            ctx.addPath(UIBezierPath(roundedRect: win, cornerRadius: 16).cgPath); ctx.clip()
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: win.midX, y: win.maxY), startRadius: 0, endCenter: CGPoint(x: win.midX, y: win.maxY), endRadius: win.width * 0.7, options: [])
            ctx.restoreGState()
        }
        ctx.setStrokeColor(UIColor(red: 0.98, green: 0.93, blue: 0.9, alpha: 1).cgColor); ctx.setLineWidth(5)
        ctx.addPath(UIBezierPath(roundedRect: win, cornerRadius: 16).cgPath); ctx.strokePath()
        // the tray and the cookie (out on the counter, cooling, on a break)
        let cr = min(win.width * 0.22, win.height * 0.3)
        let cookieC: CGPoint
        if breakTime {
            cookieC = CGPoint(x: win.midX, y: win.midY + 6)
            ctx.setFillColor(UIColor(white: 0.97, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: cookieC.x - cr * 1.7, y: cookieC.y - cr * 0.5, width: cr * 3.4, height: cr * 1.6))
        } else {
            cookieC = CGPoint(x: win.midX, y: win.maxY - cr * 1.3)
            ctx.setFillColor(UIColor(white: 0.72, alpha: 1).cgColor)
            ctx.fill(CGRect(x: win.minX + 18, y: cookieC.y + cr * 0.95, width: win.width - 36, height: 6))
        }
        CookieKinds.draw(kind, p: breakTime ? 1 : p, at: cookieC, r: cr, sprinkles: breakTime ? sprinkles : 0, seed: seed, in: ctx)
        cookieRect = CGRect(x: cookieC.x - cr, y: cookieC.y - cr, width: cr * 2, height: cr * 2)
        // heat waves while it bakes
        if lit {
            ctx.setStrokeColor(UIColor(red: 1, green: 0.78, blue: 0.45, alpha: 0.55).cgColor); ctx.setLineWidth(2.5)
            let t = CGFloat(Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 2))
            for k in -1...1 {
                let x0 = cookieC.x + CGFloat(k) * cr * 0.7, y0 = cookieC.y - cr * 1.05 - t * 4
                ctx.move(to: CGPoint(x: x0, y: y0))
                ctx.addCurve(to: CGPoint(x: x0, y: y0 - 34), control1: CGPoint(x: x0 + 9, y: y0 - 11), control2: CGPoint(x: x0 - 9, y: y0 - 23))
                ctx.strokePath()
            }
        }
        // handle
        ctx.setFillColor(UIColor(red: 0.6, green: 0.24, blue: 0.11, alpha: 1).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: CGRect(x: oven.minX + 20, y: oven.maxY - 34, width: ow - 40, height: 10), cornerRadius: 5).cgPath); ctx.fillPath()
        // what's happening, on the window
        let state: String
        if breakTime { state = sprinkles > 0 ? "Decorated ✿" : "Cooling · tap to decorate" }
        else if p >= 0.999 { state = "Well done! 🍪" }
        else if p > 0.75 { state = "Turning well done" }
        else if p > 0.4 { state = "Golden edges" }
        else if p > 0.05 { state = "Spreading" }
        else { state = "Raw dough" }
        let a: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: UIColor(white: 1, alpha: 0.9)]
        let s = state as NSString
        let sz = s.size(withAttributes: a)
        let pill = CGRect(x: oven.midX - sz.width / 2 - 12, y: oven.minY - sz.height - 18, width: sz.width + 24, height: sz.height + 8)
        ctx.setFillColor(UIColor(red: 0.39, green: 0.22, blue: 0.02, alpha: 0.85).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: pill, cornerRadius: pill.height / 2).cgPath); ctx.fillPath()
        s.draw(at: CGPoint(x: pill.minX + 12, y: pill.minY + 4), withAttributes: a)
        accessibilityLabel = "Cookie oven: \(state), \(timeText) left"
    }
}

/// Today's cookie box: one cookie per focus session today (pale when it was stopped early)
final class CookieBoxView: UIView {
    var cookies: [(String, Bool)] = [] { didSet { setNeedsDisplay(); invalidateIntrinsicContentSize() } }
    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = .clear; contentMode = .redraw; accessibilityIdentifier = "shell-cookie-box" }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 150) }
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let box = bounds.insetBy(dx: 2, dy: 2)
        // a kraft-paper lined box
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.addPath(UIBezierPath(roundedRect: box, cornerRadius: 14).cgPath); ctx.fillPath()
        let paper = box.insetBy(dx: 8, dy: 8)
        ctx.setFillColor(UIColor(red: 0.93, green: 0.80, blue: 0.64, alpha: 1).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: paper, cornerRadius: 10).cgPath); ctx.fillPath()
        if cookies.isEmpty {
            let a: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: UIColor(red: 0.45, green: 0.3, blue: 0.15, alpha: 1)]
            let s = "Your baked cookies go here" as NSString
            let sz = s.size(withAttributes: a)
            s.draw(at: CGPoint(x: paper.midX - sz.width / 2, y: paper.midY - sz.height / 2), withAttributes: a)
            return
        }
        let cols = 6
        let cw = paper.width / CGFloat(cols)
        for (i, c) in cookies.prefix(12).enumerated() {
            let cc = CGPoint(x: paper.minX + cw * (CGFloat(i % cols) + 0.5), y: paper.minY + 32 + CGFloat(i / cols) * 60)
            CookieKinds.draw(c.0, p: c.1 ? 1 : 0.18, at: cc, r: min(cw, 60) * 0.32, seed: i * 13 + 5, in: ctx)
        }
    }
}
