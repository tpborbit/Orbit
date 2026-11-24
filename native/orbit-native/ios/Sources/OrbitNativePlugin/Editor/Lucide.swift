import UIKit

/// Orbit's icons (Lucide, the same set as the web app), drawn natively from their SVG shapes.
enum Lucide {
    private static var cache: [String: UIImage] = [:]

    /// a template image (tinted by the button), 24-unit Lucide grid scaled to `size`
    static func image(_ name: String, size: CGFloat = 20, weight: CGFloat = 2) -> UIImage? {
        let key = "\(name)@\(size)/\(weight)"
        if let i = cache[key] { return i }
        guard let els = LucideData.icons[name] else { return UIImage(systemName: "questionmark.square") }
        let r = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let img = r.image { ctx in
            let c = ctx.cgContext
            c.scaleBy(x: size / 24, y: size / 24)
            c.setLineWidth(weight)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            c.setStrokeColor(UIColor.black.cgColor)
            c.setFillColor(UIColor.black.cgColor)
            for (tag, a) in els {
                let p = path(tag, a)
                c.addPath(p)
                if a["fill"] == "currentColor" { c.fillPath() } else { c.strokePath() }
            }
        }.withRenderingMode(.alwaysTemplate)
        cache[key] = img
        return img
    }

    static func path(_ tag: String, _ a: [String: String]) -> CGPath {
        func f(_ k: String) -> CGFloat { CGFloat(Double(a[k] ?? "") ?? 0) }
        let p = CGMutablePath()
        switch tag {
        case "path": return SVGPath.parse(a["d"] ?? "")
        case "circle": p.addEllipse(in: CGRect(x: f("cx") - f("r"), y: f("cy") - f("r"), width: f("r") * 2, height: f("r") * 2))
        case "ellipse": p.addEllipse(in: CGRect(x: f("cx") - f("rx"), y: f("cy") - f("ry"), width: f("rx") * 2, height: f("ry") * 2))
        case "rect":
            let rx = a["rx"] != nil ? f("rx") : f("ry")
            let rect = CGRect(x: f("x"), y: f("y"), width: f("width"), height: f("height"))
            if rx > 0 { p.addRoundedRect(in: rect, cornerWidth: min(rx, rect.width / 2), cornerHeight: min(rx, rect.height / 2)) } else { p.addRect(rect) }
        case "line": p.move(to: CGPoint(x: f("x1"), y: f("y1"))); p.addLine(to: CGPoint(x: f("x2"), y: f("y2")))
        case "polyline", "polygon":
            let nums = (a["points"] ?? "").split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
            var i = 0
            while i + 1 < nums.count { let q = CGPoint(x: nums[i], y: nums[i + 1]); if i == 0 { p.move(to: q) } else { p.addLine(to: q) }; i += 2 }
            if tag == "polygon" { p.closeSubpath() }
        default: break
        }
        return p
    }
}

/// SVG path data → CGPath (all commands, including arcs with packed flags like "a4 4 0 00-2.7-3.2")
enum SVGPath {
    static func parse(_ d: String) -> CGPath {
        let p = CGMutablePath()
        let chars = Array(d.utf8)
        var i = 0
        var cmd: UInt8 = 0
        var cur = CGPoint.zero, start = CGPoint.zero
        var lastCtrl: CGPoint? = nil
        var lastQuad: CGPoint? = nil
        func skip() { while i < chars.count, chars[i] == 32 || chars[i] == 44 || chars[i] == 10 || chars[i] == 9 || chars[i] == 13 { i += 1 } }
        func number() -> CGFloat? {
            skip()
            let s = i
            if i < chars.count, chars[i] == 45 || chars[i] == 43 { i += 1 }
            var dot = false, digits = false
            while i < chars.count {
                let c = chars[i]
                if c >= 48 && c <= 57 { digits = true; i += 1 } else if c == 46 && !dot { dot = true; i += 1 } else if (c == 101 || c == 69) && digits {
                    i += 1
                    if i < chars.count, chars[i] == 45 || chars[i] == 43 { i += 1 }
                } else { break }
            }
            guard digits, let v = Double(String(decoding: chars[s..<i], as: UTF8.self)) else { i = s; return nil }
            return CGFloat(v)
        }
        func flag() -> Bool? {
            skip()
            guard i < chars.count, chars[i] == 48 || chars[i] == 49 else { return nil }
            defer { i += 1 }
            return chars[i] == 49
        }
        func isCmd(_ c: UInt8) -> Bool { (c >= 65 && c <= 90 || c >= 97 && c <= 122) && c != 101 && c != 69 }
        while true {
            skip()
            if i >= chars.count { break }
            if isCmd(chars[i]) { cmd = chars[i]; i += 1 }
            let rel = cmd >= 97
            let base = rel ? cur : .zero
            switch cmd | 0x20 {
            case 109: // m
                guard let x = number(), let y = number() else { i += 1; continue }
                cur = CGPoint(x: base.x + x, y: base.y + y); start = cur
                p.move(to: cur)
                cmd = rel ? 108 : 76 // following pairs are line-tos
                lastCtrl = nil; lastQuad = nil
            case 108: // l
                guard let x = number(), let y = number() else { i += 1; continue }
                cur = CGPoint(x: base.x + x, y: base.y + y); p.addLine(to: cur); lastCtrl = nil; lastQuad = nil
            case 104: // h
                guard let x = number() else { i += 1; continue }
                cur = CGPoint(x: rel ? cur.x + x : x, y: cur.y); p.addLine(to: cur); lastCtrl = nil; lastQuad = nil
            case 118: // v
                guard let y = number() else { i += 1; continue }
                cur = CGPoint(x: cur.x, y: rel ? cur.y + y : y); p.addLine(to: cur); lastCtrl = nil; lastQuad = nil
            case 99: // c
                guard let x1 = number(), let y1 = number(), let x2 = number(), let y2 = number(), let x = number(), let y = number() else { i += 1; continue }
                let c1 = CGPoint(x: base.x + x1, y: base.y + y1), c2 = CGPoint(x: base.x + x2, y: base.y + y2)
                cur = CGPoint(x: base.x + x, y: base.y + y)
                p.addCurve(to: cur, control1: c1, control2: c2); lastCtrl = c2; lastQuad = nil
            case 115: // s
                guard let x2 = number(), let y2 = number(), let x = number(), let y = number() else { i += 1; continue }
                let c1 = lastCtrl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let c2 = CGPoint(x: base.x + x2, y: base.y + y2)
                cur = CGPoint(x: base.x + x, y: base.y + y)
                p.addCurve(to: cur, control1: c1, control2: c2); lastCtrl = c2; lastQuad = nil
            case 113: // q
                guard let x1 = number(), let y1 = number(), let x = number(), let y = number() else { i += 1; continue }
                let c = CGPoint(x: base.x + x1, y: base.y + y1)
                cur = CGPoint(x: base.x + x, y: base.y + y)
                p.addQuadCurve(to: cur, control: c); lastQuad = c; lastCtrl = nil
            case 116: // t
                guard let x = number(), let y = number() else { i += 1; continue }
                let c = lastQuad.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                cur = CGPoint(x: base.x + x, y: base.y + y)
                p.addQuadCurve(to: cur, control: c); lastQuad = c; lastCtrl = nil
            case 97: // a
                guard let rx = number(), let ry = number(), let rot = number(), let large = flag(), let sweep = flag(), let x = number(), let y = number() else { i += 1; continue }
                let end = CGPoint(x: base.x + x, y: base.y + y)
                arc(p, from: cur, to: end, rx: rx, ry: ry, rot: rot, large: large, sweep: sweep)
                cur = end; lastCtrl = nil; lastQuad = nil
            case 122: // z
                p.closeSubpath(); cur = start; lastCtrl = nil; lastQuad = nil
            default:
                i += 1
            }
        }
        return p
    }

    /// SVG elliptical arc as cubic Béziers
    static func arc(_ p: CGMutablePath, from a: CGPoint, to b: CGPoint, rx rx0: CGFloat, ry ry0: CGFloat, rot: CGFloat, large: Bool, sweep: Bool) {
        var rx = abs(rx0), ry = abs(ry0)
        if rx == 0 || ry == 0 || a == b { p.addLine(to: b); return }
        let phi = rot * .pi / 180, cp = cos(phi), sp = sin(phi)
        let dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
        let x1 = cp * dx + sp * dy, y1 = -sp * dx + cp * dy
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 { rx *= sqrt(lambda); ry *= sqrt(lambda) }
        let num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let den = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var k = sqrt(max(0, num / den))
        if large == sweep { k = -k }
        let cxp = k * rx * y1 / ry, cyp = -k * ry * x1 / rx
        let cx = cp * cxp - sp * cyp + (a.x + b.x) / 2, cy = sp * cxp + cp * cyp + (a.y + b.y) / 2
        func ang(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let s: CGFloat = ux * vy - uy * vx < 0 ? -1 : 1
            let d = max(-1, min(1, (ux * vx + uy * vy) / (hypot(ux, uy) * hypot(vx, vy))))
            return s * acos(d)
        }
        let t1 = ang(1, 0, (x1 - cxp) / rx, (y1 - cyp) / ry)
        var dt = ang((x1 - cxp) / rx, (y1 - cyp) / ry, (-x1 - cxp) / rx, (-y1 - cyp) / ry)
        if !sweep && dt > 0 { dt -= 2 * .pi } else if sweep && dt < 0 { dt += 2 * .pi }
        let segs = max(1, Int(ceil(abs(dt) / (.pi / 2))))
        let step = dt / CGFloat(segs)
        let alpha = 4 / 3 * tan(step / 4)
        var t = t1
        func pt(_ t: CGFloat) -> (CGPoint, CGPoint) {
            let x = rx * cos(t), y = ry * sin(t)
            let pos = CGPoint(x: cx + cp * x - sp * y, y: cy + sp * x + cp * y)
            let dxt = -rx * sin(t), dyt = ry * cos(t)
            return (pos, CGPoint(x: cp * dxt - sp * dyt, y: sp * dxt + cp * dyt))
        }
        for _ in 0..<segs {
            let (p0, d0) = pt(t)
            let (p1, d1) = pt(t + step)
            p.addCurve(to: p1, control1: CGPoint(x: p0.x + alpha * d0.x, y: p0.y + alpha * d0.y), control2: CGPoint(x: p1.x - alpha * d1.x, y: p1.y - alpha * d1.y))
            t += step
        }
    }
}
