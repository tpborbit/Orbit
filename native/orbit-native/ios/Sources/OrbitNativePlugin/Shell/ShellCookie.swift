import UIKit

/// The Cookie oven's cookies: the one you picked spreads and browns as you focus (pale dough, golden edges, then well
/// done with a crackled top and melted chips). On a break it cools and you decorate it. Every finished focus puts that
/// cookie on today's tray; stopping early leaves a pale one. More kinds unlock as you bake.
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
    /// each focus session that ended today keeps the cookie that was in the oven
    static func keep(_ sessions: [[String: Any]]) {
        let today = ShellDates.key()
        var all = baked
        var changed = false
        for x in sessions where x.str("mode") == "focus" && x.str("date") == today {
            let id = x.str("id")
            if id.isEmpty || all[id] != nil { continue }
            all[id] = chosen
            changed = true
        }
        if changed { baked = all }
    }
    /// how many you have baked (kinds stay unlocked once they are)
    static func total(_ sessions: [[String: Any]]) -> Int {
        let n = sessions.filter { $0.str("mode") == "focus" && $0.str("status") == "completed" }.count
        let most = max(n, UserDefaults.standard.integer(forKey: "orbit-cookie-total"))
        UserDefaults.standard.set(most, forKey: "orbit-cookie-total")
        return most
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

    /// a cookie of kind `id`, baked `p` (0 raw … 1 well done), lying at `c`, radius `r`, seen from above at an angle
    /// (`squash` 1 = straight from above); `sprinkles` 0…1 decorated
    static func draw(_ id: String, p: CGFloat, at centre: CGPoint, r baseR: CGFloat, sprinkles: CGFloat = 0, seed: Int = 7, squash: CGFloat = 0.6, in ctx: CGContext) {
        // dough spreads as it bakes (most in the first half) and rises a little
        let wide = baseR * (0.74 + 0.26 * min(1, p * 1.6))
        let puff: CGFloat = sin(min(1, p * 1.2) * CGFloat.pi * 0.6)
        let high: CGFloat = baseR * (0.13 + 0.05 * puff) / squash
        ctx.saveGState()
        ctx.translateBy(x: centre.x, y: centre.y)
        ctx.scaleBy(x: 1, y: squash)
        // its shadow on the tray
        let dark = UIColor(white: 0, alpha: 1)
        FocusScenes.light(ctx, 0, high + wide * 0.1, wide * 1.12, [(0, dark.withAlphaComponent(0.45)), (0.8, dark.withAlphaComponent(0.28)), (1, dark.withAlphaComponent(0))])
        // the side: slices, a little smaller towards the bottom and the top, so its edge is round
        let brown = UIColor(red: 0.32, green: 0.17, blue: 0.06, alpha: 1)
        for i in stride(from: 10, through: 0, by: -1) {
            let q = CGFloat(i) / 10
            let round = sin(acos(1 - q))
            let k = 1 - 0.05 * (1 - round) - 0.03 * q
            ctx.addPath(outline(id, c: CGPoint(x: 0, y: high * q), r: wide * k, p: p, seed: seed))
            ctx.setFillColor(FocusScenes.mix(dough(p, edge: true), brown, 0.08 + 0.30 * q).cgColor)
            ctx.fillPath()
        }
        top(id, p: p, r: wide * 0.95, sprinkles: sprinkles, seed: seed, in: ctx)
        ctx.restoreGState()
    }

    /// what you see from above, around the middle
    private static func top(_ id: String, p: CGFloat, r: CGFloat, sprinkles: CGFloat, seed: Int, in ctx: CGContext) {
        let c = CGPoint.zero
        let body = dough(p, edge: false), rim = dough(p, edge: true)
        ctx.saveGState()
        ctx.addPath(outline(id, c: c, r: r, p: p, seed: seed))
        ctx.clip()
        // the middle stays paler than the rim
        let lit = FocusScenes.mix(body, .white, 0.10)
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [lit.cgColor, body.cgColor, rim.cgColor] as CFArray, locations: [0, 0.55, 1]) {
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: -r * 0.1, y: -r * 0.15), startRadius: 0, endCenter: c, endRadius: r * 1.1, options: [.drawsAfterEndLocation])
        }
        // sugar texture: tiny specks that show more as it bakes
        var rng = SeededRandom(seed)
        for _ in 0..<Int(min(150, 30 + r)) {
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
            chips(r: id == "heart" ? r * 0.72 : r, p: p, rng: &rng, ctx: ctx)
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

    /// chocolate pieces: hard and matt when raw, then melting and glossy
    private static let spots: [(CGFloat, CGFloat)] = [(-0.45, -0.35), (0.1, -0.55), (0.52, -0.2), (-0.05, -0.05), (-0.6, 0.15), (0.3, 0.28), (-0.22, 0.5), (0.62, 0.32), (0.1, 0.72)]
    private static func chips(r: CGFloat, p: CGFloat, rng: inout SeededRandom, ctx: CGContext) {
        let melt = max(0, min(1, (p - 0.3) / 0.6))
        for s in spots {
            let w = r * (0.17 + 0.06 * rng.next()) * (1 + 0.3 * melt)
            let h = r * (0.17 + 0.05 * rng.next()) * (1 + 0.25 * melt)
            let rect = CGRect(x: s.0 * r * 0.95 - w / 2, y: s.1 * r * 0.95 - h / 2, width: w, height: h)
            let corner = min(w, h) * (0.3 + 0.2 * melt)
            FocusScenes.rounded(ctx, rect.offsetBy(dx: 0, dy: r * 0.03), corner, UIColor(red: 0.24, green: 0.12, blue: 0.04, alpha: 0.35))
            FocusScenes.rounded(ctx, rect, corner, UIColor(red: 0.23, green: 0.13, blue: 0.075, alpha: 1))
            let shine = CGRect(x: rect.minX + w * 0.17, y: rect.minY + h * 0.2, width: w * 0.34, height: h * 0.2)
            ctx.setFillColor(UIColor(white: 1, alpha: 0.18 + 0.25 * melt).cgColor)
            ctx.fillEllipse(in: shine)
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
            let wob = (0.012 + 0.022 * min(1, p * 1.4)) * r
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
            draw(id, p: p, at: CGPoint(x: size / 2, y: size * 0.48), r: size * 0.42, sprinkles: sprinkles, squash: 0.8, in: c.cgContext)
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

/// Today's tray: one cookie for each focus session (pale when it was stopped early)
final class CookieTrayView: UIView {
    var cookies: [(kind: String, done: Bool)] = [] { didSet { setNeedsDisplay(); words() } }
    static let columns = 4
    static func height(_ n: Int, width: CGFloat) -> CGFloat {
        let rows = max(1, (n + columns - 1) / columns)
        return CGFloat(rows) * (width - 48) / CGFloat(columns) * 0.86 + 44
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityIdentifier = "shell-cookie-box"
        words()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func words() {
        let done = cookies.filter { $0.done }.count
        accessibilityLabel = cookies.isEmpty ? "Today's tray, empty" : "Today's tray: \(done) well done, \(cookies.count - done) stopped early"
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let r = bounds.insetBy(dx: 6, dy: 6)
        FocusScenes.rounded(c, r.offsetBy(dx: 0, dy: 3), 20, FocusScenes.hx(0x5C534C))
        FocusScenes.rounded(c, r, 20, FocusScenes.hx(0x9A8F85))
        FocusScenes.rounded(c, r.insetBy(dx: 10, dy: 10), 12, FocusScenes.hx(0xF2DFC2))
        let cell = (bounds.width - 48) / CGFloat(CookieTrayView.columns)
        for (i, k) in cookies.enumerated() {
            let col = CGFloat(i % CookieTrayView.columns) + 0.5
            let row = CGFloat(i / CookieTrayView.columns) + 0.5
            let at = CGPoint(x: 24 + cell * col, y: 20 + cell * 0.86 * row)
            CookieKinds.draw(k.kind, p: k.done ? 1 : 0.18, at: at, r: cell * 0.38, seed: i * 13 + 5, squash: 0.8, in: c)
        }
    }
}
