import UIKit

/// The Café room's drinks. Which one is on the table is remembered on this iPad; the timer is the same as in the other rooms.
enum Cafe {
    static let drinks: [(id: String, label: String, note: String)] = [("americano", "Americano", "Bold and simple"), ("latte", "Latte", "Smooth and milky"), ("cappuccino", "Cappuccino", "A foamy classic"),
                                                                       ("mocha", "Mocha", "Chocolatey"), ("matcha", "Matcha", "Calm and green"), ("blacktea", "Black tea", "Warm and clear"),
                                                                       ("thaitea", "Thai tea", "Sweet and orange"), ("cocoa", "Cocoa", "A warm hug"), ("bluepea", "Blue pea lemonade", "Blue turns purple"),
                                                                       ("strawberry", "Strawberry milk", "Pink and creamy"), ("lemontea", "Iced lemon tea", "Bright and cool")]
    /// stamps (finished sessions) until it's on the menu; the others always are
    static let unlock: [String: Int] = ["cocoa": 4, "bluepea": 8, "strawberry": 13, "lemontea": 18]
    /// the café's sounds, made by the web app (features/cafe/ambience.ts)
    static let sounds: [(id: String, label: String, symbol: String)] = [("cafe", "Café", "cup.and.saucer"), ("rain", "Rain", "cloud.rain"), ("fire", "Fire", "flame")]
    static var drink: String {
        get { UserDefaults.standard.string(forKey: "orbit-cafe-drink") ?? "latte" }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-cafe-drink") }
    }
    /// the name on the cup
    static var name: String {
        get { UserDefaults.standard.string(forKey: "orbit-cafe-name") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-cafe-name") }
    }
    static var volume: Double {
        get { (UserDefaults.standard.object(forKey: "orbit-cafe-volume") as? Double) ?? 0.6 }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-cafe-volume") }
    }
    static func label(_ id: String) -> String { drinks.first { $0.id == id }?.label ?? id }
}

/// a clear glass cup, so you can see how much is left
enum CafeCup {
    enum Shape { case glass, mug, cup }
    struct Drink { let shape: Shape; let layers: [(Int, CGFloat)]; let top: Int }
    static func drink(_ id: String) -> Drink {
        switch id {
        case "americano": return Drink(shape: .mug, layers: [(0x3B2416, 1)], top: 0x8A5A34)
        case "matcha": return Drink(shape: .glass, layers: [(0x7FAE62, 0.62), (0xD5E7BD, 1)], top: 0xEAF3DA)
        case "cappuccino": return Drink(shape: .cup, layers: [(0x7A4A2B, 0.6), (0xD9B48C, 1)], top: 0xFBF1E3)
        case "mocha": return Drink(shape: .mug, layers: [(0x43251A, 0.7), (0x7C4C33, 1)], top: 0xFFF6EC)
        case "thaitea": return Drink(shape: .glass, layers: [(0xC8581F, 0.7), (0xF2C79A, 1)], top: 0xFBE9D3)
        case "cocoa": return Drink(shape: .mug, layers: [(0x5A3322, 1)], top: 0xF7E6D4)
        case "bluepea": return Drink(shape: .glass, layers: [(0x3B4FB8, 0.45), (0x7A62C9, 0.72), (0xD9A6D8, 1)], top: 0xF0DDF2)
        case "strawberry": return Drink(shape: .glass, layers: [(0xE4586B, 0.35), (0xF6A9B6, 0.7), (0xFDEBEC, 1)], top: 0xFFF5F6)
        case "lemontea": return Drink(shape: .glass, layers: [(0xB0561C, 0.6), (0xE39A3B, 1)], top: 0xF6C871)
        case "blacktea": return Drink(shape: .cup, layers: [(0xB05A1E, 1)], top: 0xC9742F)
        default: return Drink(shape: .glass, layers: [(0x5F3A22, 0.26), (0xC4966A, 0.55), (0xECD6BA, 1)], top: 0xFDF6EA)
        }
    }

    /// iced: no steam
    static func cold(_ id: String) -> Bool { ["thaitea", "bluepea", "strawberry", "lemontea"].contains(id) }

    private struct Size { let w: CGFloat; let b: CGFloat; let h: CGFloat; let k: CGFloat }
    /// half the rim, half the foot, the height, and how big it stands on the table
    private static func size(_ s: Shape) -> Size {
        switch s {
        case .glass: return Size(w: 112, b: 80, h: 300, k: 1.02)
        case .mug: return Size(w: 128, b: 112, h: 236, k: 1.14)
        case .cup: return Size(w: 158, b: 84, h: 178, k: 1.12)
        }
    }
    static func height(_ id: String) -> CGFloat { let s = size(drink(id).shape); return s.h * s.k }

    private static func body(_ shape: Shape, _ z: Size, _ inset: CGFloat) -> CGPath {
        let w = z.w - inset, b = z.b - inset, top = -z.h, foot = -inset * 1.3
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -w, y: top))
        if shape == .cup {
            p.addCurve(to: CGPoint(x: -b * 0.7, y: foot), control1: CGPoint(x: -w, y: foot - z.h * 0.35), control2: CGPoint(x: -b * 1.15, y: foot))
            p.addLine(to: CGPoint(x: b * 0.7, y: foot))
            p.addCurve(to: CGPoint(x: w, y: top), control1: CGPoint(x: b * 1.15, y: foot), control2: CGPoint(x: w, y: foot - z.h * 0.35))
        } else {
            p.addLine(to: CGPoint(x: -b, y: foot - 26))
            p.addQuadCurve(to: CGPoint(x: -b + 26, y: foot), control: CGPoint(x: -b, y: foot))
            p.addLine(to: CGPoint(x: b - 26, y: foot))
            p.addQuadCurve(to: CGPoint(x: b, y: foot - 26), control: CGPoint(x: b, y: foot))
            p.addLine(to: CGPoint(x: w, y: top))
        }
        p.closeSubpath()
        return p
    }

    /// `fill` 1 full … 0 empty; it stands at `at` (the middle of its foot)
    static func draw(_ id: String, fill: CGFloat, name: String = "", at: CGPoint, scale: CGFloat = 1, in c: CGContext) {
        let d = drink(id), z = size(d.shape)
        let isCup = d.shape == .cup
        let f = max(0, min(1, fill))
        c.saveGState()
        c.translateBy(x: at.x, y: at.y)
        c.scaleBy(x: z.k * scale, y: z.k * scale)
        // its shadow on the table, and a saucer
        c.saveGState()
        c.translateBy(x: 0, y: 4)
        c.scaleBy(x: 1, y: 30 / (z.w * 1.7))
        FocusScenes.light(c, 0, 0, z.w * 1.7, [(0, FocusScenes.hx(0x281206, 0.45)), (1, FocusScenes.hx(0x281206, 0))])
        c.restoreGState()
        if isCup {
            FocusScenes.ellipse(c, 0, 8, 210, 34, FocusScenes.hx(0xD9CFC2))
            FocusScenes.ellipse(c, 0, 0, 210, 34, FocusScenes.hx(0xF8F3EA))
            FocusScenes.ellipse(c, 0, 0, 120, 18, FocusScenes.hx(0xE6DDCF))
        }
        if d.shape != .glass {
            let handle = CGMutablePath()
            handle.move(to: CGPoint(x: z.w - 6, y: -z.h * 0.80))
            handle.addCurve(to: CGPoint(x: (z.w + z.b) / 2, y: -z.h * 0.26), control1: CGPoint(x: z.w + 92, y: -z.h * 0.86), control2: CGPoint(x: z.w + 84, y: -z.h * 0.26))
            c.setLineCap(.round)
            c.addPath(handle)
            c.setLineWidth(22)
            c.setStrokeColor(UIColor(white: 1, alpha: 0.55).cgColor)
            c.strokePath()
            c.addPath(handle)
            c.setLineWidth(6)
            c.setStrokeColor(FocusScenes.hx(0x785A46, 0.22).cgColor)
            c.strokePath()
        }
        let outer = body(d.shape, z, 0), inner = body(d.shape, z, 12)
        c.addPath(outer)
        c.setFillColor(UIColor(white: 1, alpha: 0.34).cgColor)
        c.fillPath()
        // the drink, in its layers, down to where you've got to
        c.saveGState()
        c.addPath(inner)
        c.clip()
        let bottom: CGFloat = -15, full = z.h * 0.86
        let level = bottom - full * f
        var from: CGFloat = 0
        for (col, to) in d.layers {
            let a = max(bottom - full * to, level), e = bottom - full * from
            if a < e {
                c.setFillColor(FocusScenes.hx(col).cgColor)
                c.fill(CGRect(x: -200, y: a, width: 400, height: e - a + 1))
            }
            from = to
        }
        func half(_ y: CGFloat) -> CGFloat {
            let t = -y / z.h
            return isCup ? (z.w - 12) * min(1, 0.62 + 0.5 * t) : (z.b - 12) + (z.w - z.b) * t
        }
        if f > 0.02 {
            FocusScenes.ellipse(c, 0, level, half(level) + 4, 15, FocusScenes.hx(d.top))
            FocusScenes.ellipse(c, 0, level + 2, half(level) * 0.8, 9, UIColor(white: 1, alpha: 0.18))
        } else { FocusScenes.ellipse(c, 0, bottom, z.b * 0.5, 6, FocusScenes.hx(d.layers[0].0, 0.5)) }
        // what was drunk leaves a faint line
        if f < 0.9 {
            let w = half(bottom - full)
            c.setLineWidth(3)
            c.setStrokeColor(FocusScenes.hx(0x785032, 0.22).cgColor)
            c.strokeEllipse(in: CGRect(x: -w, y: bottom - full - 13, width: w * 2, height: 26))
        }
        // the shine of the glass
        rounded(c, x: -z.w * 0.76, z.h, 0.34)
        c.restoreGState()
        c.setLineWidth(5)
        c.setLineJoin(.round)
        c.addPath(outer)
        c.setStrokeColor(UIColor(white: 1, alpha: 0.75).cgColor)
        c.strokePath()
        c.setStrokeColor(UIColor(white: 1, alpha: 0.9).cgColor)
        c.strokeEllipse(in: CGRect(x: -z.w, y: -z.h - 15, width: z.w * 2, height: 30))
        if !name.isEmpty { write(name, z) }
        c.restoreGState()
    }

    private static func rounded(_ c: CGContext, x: CGFloat, _ h: CGFloat, _ a: CGFloat) {
        FocusScenes.rounded(c, CGRect(x: x, y: -h * 0.92, width: 16, height: h * 0.72), 8, UIColor(white: 1, alpha: a))
    }

    /// your name on the glass, in a white marker
    private static func write(_ name: String, _ z: Size) {
        let text = (name.count > 11 ? String(name.prefix(10)) + "…" : name) as NSString
        let shadow = NSShadow()
        shadow.shadowColor = UIColor(white: 0, alpha: 0.35)
        shadow.shadowBlurRadius = 3
        let font = UIFont(name: "Noteworthy-Bold", size: 38) ?? UIFont.systemFont(ofSize: 34, weight: .semibold)
        let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 1, alpha: 0.95), .shadow: shadow]
        let s = text.size(withAttributes: a)
        text.draw(at: CGPoint(x: -s.width / 2, y: -z.h * 0.46 - s.height / 2), withAttributes: a)
    }

    static func image(_ id: String, size s: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { r in
            let c = r.cgContext
            c.scaleBy(x: s / 440, y: s / 440)
            draw(id, fill: 1, at: CGPoint(x: 220, y: 390), in: c)
        }
    }
}
