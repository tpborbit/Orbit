import UIKit
import PhotosUI

// MARK: Tape tool: Study tape (covers answers, tap to peek) and Washi tape (decoration), out of Shapes.
// A washi tape is a shape of kind "washi": a pattern in two colours, optionally a second part along the bottom
// with its own pattern and colours, a top edge and a bottom edge chosen separately, ends, width, see-through and
// little stickers. It's drawn on the iPad and a picture of it is kept in the item for exports elsewhere.

struct WashiPart {
    var pattern = "grid"     // plain grid lined dots gingham stripes diagonal stars flowers hearts starline photo
    var base = "#ffffff"
    var ink = "#cfd8e3"
    var tile: String? = nil  // photo pattern: a picture about 320 px high (JPEG, or PNG when see-through), base64

    init() {}
    init(_ d: [String: Any]?) {
        guard let d = d else { return }
        pattern = d["pattern"] as? String ?? pattern
        base = d["base"] as? String ?? base
        ink = d["ink"] as? String ?? ink
        tile = d["tile"] as? String
    }
    var dict: [String: Any] {
        var d: [String: Any] = ["pattern": pattern, "base": base, "ink": ink]
        if let t = tile { d["tile"] = t }
        return d
    }
}

struct WashiStyle {
    var top = WashiPart()
    var bottom: WashiPart? = nil   // the second part (nil: one part)
    var split = 0.55               // where the top part ends (share of the height)
    var edgeTop = "straight"       // straight scallop small wavy zigzag lace
    var edgeBottom = "straight"
    var ends = "zigzag"            // straight zigzag torn
    var width = 22.0
    var opacity = 0.92
    var stickers = "none"          // none few many

    init() {}
    init(_ d: [String: Any]?) {
        guard let d = d else { return }
        top = WashiPart(d["top"] as? [String: Any])
        if let b = d["bottom"] as? [String: Any] { bottom = WashiPart(b) }
        split = num(d["split"], split)
        edgeTop = d["edgeTop"] as? String ?? edgeTop
        edgeBottom = d["edgeBottom"] as? String ?? edgeBottom
        ends = d["ends"] as? String ?? ends
        width = num(d["width"], width)
        opacity = num(d["opacity"], opacity)
        stickers = d["stickers"] as? String ?? stickers
    }
    var dict: [String: Any] {
        var d: [String: Any] = ["top": top.dict, "split": split, "edgeTop": edgeTop, "edgeBottom": edgeBottom, "ends": ends, "width": width, "opacity": opacity, "stickers": stickers]
        if let b = bottom { d["bottom"] = b.dict }
        return d
    }

    static let patterns: [(String, String)] = [("plain", "Plain"), ("grid", "Grid"), ("lined", "Lined"), ("dots", "Dots"), ("gingham", "Gingham"), ("stripes", "Stripes"), ("diagonal", "Diagonal"),
                                               ("stars", "Stars"), ("flowers", "Flowers"), ("hearts", "Hearts"), ("bows", "Bows"), ("starline", "Star line")]
    static let edges: [(String, String)] = [("straight", "Straight"), ("scallop", "Scallop"), ("small", "Small scallop"), ("wavy", "Wavy"), ("zigzag", "Zigzag"), ("lace", "Lace")]
    static let endsList: [(String, String)] = [("straight", "Straight"), ("zigzag", "Zigzag"), ("torn", "Torn")]
    static let widths: [(Double, String)] = [(10, "Thin"), (22, "Medium"), (34, "Wide"), (50, "Extra wide")]
    static let colours = ["#ffffff", "#fff6c9", "#ffe39a", "#f9c6d6", "#f7a6c1", "#fbd3e0", "#cfe8ff", "#b9dcff", "#d9f0cf", "#c9e8b8", "#e6dcff", "#c9ccd2", "#f3efe6",
                          "#cfd8e3", "#9fc3e6", "#7cc4e8", "#d9425f", "#e04557", "#e58fb3", "#7bbf6a", "#b5d56a", "#f5a623", "#8e7cc3", "#5b6470", "#1f2430"]

    /// a little seeded random, so a tape looks the same every time it's drawn
    struct Seeded {
        var s: UInt64
        // FNV-1a of the text: the same tape draws the same way on every launch and device
        init(_ seed: String) { var h: UInt64 = 0xcbf29ce484222325; for b in seed.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }; s = h | 1 }
        mutating func next() -> CGFloat { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return CGFloat(s % 10_000) / 10_000 }
    }

    // MARK: outline: top edge, right end, bottom edge (backwards), left end

    func outline(w: CGFloat, h: CGFloat, seed: String) -> CGPath {
        var rnd = Seeded(seed + "edge")
        let p = CGMutablePath()
        let endDepth: CGFloat = ends == "straight" ? 0 : min(6, h / 3)
        let x0 = endDepth, x1 = w - endDepth
        func edge(_ kind: String, y: CGFloat, inward: CGFloat, forward: Bool) -> [CGPoint] {
            // points along an edge from left to right (reversed for the bottom)
            var pts: [CGPoint] = []
            let span = x1 - x0
            switch kind {
            case "scallop", "small", "lace":
                let r: CGFloat = kind == "small" ? max(2.5, h * 0.09) : max(4, h * 0.2)
                let n = max(1, Int((span / (r * 2)).rounded()))
                let step = span / CGFloat(n)
                for i in 0..<n {
                    let cx = x0 + step * (CGFloat(i) + 0.5)
                    for k in 0...8 {
                        let a = CGFloat.pi * CGFloat(k) / 8
                        pts.append(CGPoint(x: cx - cos(a) * step / 2, y: y + inward * sin(a) * r))
                    }
                }
            case "wavy":
                let n = max(2, Int(span / 3))
                let wl = max(10, h * 0.9)
                for i in 0...n { let x = x0 + span * CGFloat(i) / CGFloat(n); pts.append(CGPoint(x: x, y: y + inward * (1 - cos((x - x0) / wl * 2 * .pi)) * max(1.5, h * 0.06))) }
            case "zigzag":
                let t = max(3, h * 0.12)
                let n = max(1, Int(span / (t * 2)))
                for i in 0...n * 2 { pts.append(CGPoint(x: x0 + span * CGFloat(i) / CGFloat(n * 2), y: y + (i % 2 == 1 ? inward * t : 0))) }
            default:
                pts = [CGPoint(x: x0, y: y), CGPoint(x: x1, y: y)]
            }
            return forward ? pts : pts.reversed()
        }
        func end(_ x: CGFloat, fromTop: Bool) -> [CGPoint] {
            // an end from top to bottom (right end) or bottom to top (left end), cutting inwards
            let inward: CGFloat = x > w / 2 ? -1 : 1
            var pts: [CGPoint] = []
            switch ends {
            case "zigzag":
                let n = max(2, Int(h / 5))
                for i in 0...n { pts.append(CGPoint(x: x + (i % 2 == 1 ? inward * endDepth : 0), y: h * CGFloat(i) / CGFloat(n))) }
            case "torn":
                let n = max(3, Int(h / 3))
                for i in 0...n { pts.append(CGPoint(x: x + inward * endDepth * rnd.next(), y: h * CGFloat(i) / CGFloat(n))) }
            default:
                pts = [CGPoint(x: x, y: 0), CGPoint(x: x, y: h)]
            }
            return fromTop ? pts : pts.reversed()
        }
        let top = edge(edgeTop, y: 0, inward: 1, forward: true)
        let right = end(ends == "straight" ? w : w, fromTop: true).map { CGPoint(x: min(w, $0.x), y: $0.y) }
        let bottom = edge(edgeBottom, y: h, inward: -1, forward: false)
        let left = end(0, fromTop: false)
        p.move(to: top[0])
        for q in top.dropFirst() { p.addLine(to: q) }
        if ends == "straight" { p.addLine(to: CGPoint(x: w, y: 0)) }
        for q in right { p.addLine(to: q) }
        for q in bottom { p.addLine(to: q) }
        if ends == "straight" { p.addLine(to: CGPoint(x: 0, y: h)) }
        for q in left { p.addLine(to: q) }
        p.closeSubpath()
        return p
    }

    // MARK: drawing

    static func drawPattern(_ part: WashiPart, in r: CGRect, ctx: CGContext, seed: String) {
        let base = parseColor(part.base), ink = parseColor(part.ink)
        ctx.setFillColor(base.cgColor)
        ctx.fill(r)
        ctx.saveGState()
        ctx.clip(to: r)
        let h = r.height
        func glyphs(_ s: String, size: CGFloat, every: CGFloat, color: UIColor) {
            let f = UIFont.systemFont(ofSize: size)
            var x = r.minX + every / 2
            let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color]
            let sz = (s as NSString).size(withAttributes: attrs)
            UIGraphicsPushContext(ctx)
            while x < r.maxX { (s as NSString).draw(at: CGPoint(x: x - sz.width / 2, y: r.midY - sz.height / 2), withAttributes: attrs); x += every }
            UIGraphicsPopContext()
        }
        switch part.pattern {
        case "grid":
            ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(0.6)
            var x = r.minX; while x < r.maxX { ctx.move(to: CGPoint(x: x, y: r.minY)); ctx.addLine(to: CGPoint(x: x, y: r.maxY)); x += 6 }
            var y = r.minY; while y < r.maxY { ctx.move(to: CGPoint(x: r.minX, y: y)); ctx.addLine(to: CGPoint(x: r.maxX, y: y)); y += 6 }
            ctx.strokePath()
        case "lined":
            ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(0.7)
            var y = r.minY + 5; while y < r.maxY { ctx.move(to: CGPoint(x: r.minX, y: y)); ctx.addLine(to: CGPoint(x: r.maxX, y: y)); y += 5 }
            ctx.strokePath()
        case "dots":
            ctx.setFillColor(ink.cgColor)
            var row = 0
            var y = r.minY + 4
            while y < r.maxY { var x = r.minX + (row % 2 == 0 ? 3 : 7); while x < r.maxX { ctx.fillEllipse(in: CGRect(x: x - 1.4, y: y - 1.4, width: 2.8, height: 2.8)); x += 8 }; y += 6; row += 1 }
        case "gingham":
            ctx.setFillColor(ink.withAlphaComponent(0.35).cgColor)
            var x = r.minX; while x < r.maxX { ctx.fill(CGRect(x: x, y: r.minY, width: 5, height: h)); x += 10 }
            var y = r.minY; while y < r.maxY { ctx.fill(CGRect(x: r.minX, y: y, width: r.width, height: 5)); y += 10 }
        case "stripes":
            ctx.setFillColor(ink.cgColor)
            var x = r.minX + 8; while x < r.maxX { ctx.fill(CGRect(x: x, y: r.minY, width: 1.6, height: h)); x += 11 }
        case "diagonal":
            ctx.setStrokeColor(ink.cgColor); ctx.setLineWidth(2.4)
            var x = r.minX - h; while x < r.maxX { ctx.move(to: CGPoint(x: x, y: r.maxY)); ctx.addLine(to: CGPoint(x: x + h, y: r.minY)); x += 8 }
            ctx.strokePath()
        case "stars": glyphs("★", size: h * 0.62, every: max(18, h * 1.6), color: ink)
        case "flowers": glyphs("✿", size: h * 0.6, every: max(18, h * 1.5), color: ink)
        case "hearts": glyphs("♥", size: h * 0.55, every: max(16, h * 1.4), color: ink)
        case "bows": glyphs("⋈", size: h * 0.6, every: max(18, h * 1.6), color: ink)
        case "starline":
            ctx.setStrokeColor(ink.withAlphaComponent(0.7).cgColor); ctx.setLineWidth(0.6)
            ctx.move(to: CGPoint(x: r.minX, y: r.midY)); ctx.addLine(to: CGPoint(x: r.maxX, y: r.midY)); ctx.strokePath()
            glyphs("★", size: max(6, h * 0.45), every: max(14, h * 1.8), color: ink)
        case "photo":
            if let t = part.tile, let img = WashiStyle.decodedTile(t), img.size.height > 0 {
                let th: CGFloat = h
                let tw: CGFloat = max(1, img.size.width * th / img.size.height)
                var x = r.minX
                ctx.interpolationQuality = .high
                UIGraphicsPushContext(ctx)
                while x < r.maxX { img.draw(in: CGRect(x: x, y: r.minY, width: tw, height: th)); x += tw }
                UIGraphicsPopContext()
            }
        default: break
        }
        ctx.restoreGState()
    }

    /// the tape as a picture, w × h points (at `scale`), see-through left to the layer
    func image(w: CGFloat, h: CGFloat, seed: String, scale: CGFloat = 2) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = scale
        f.opaque = false
        f.preferredRange = .standard // 4 bytes a pixel, not 8 on wide-colour screens
        return UIGraphicsImageRenderer(size: CGSize(width: max(1, w), height: max(1, h)), format: f).image { c in
            let ctx = c.cgContext
            ctx.interpolationQuality = .high
            let shape = outline(w: w, h: h, seed: seed)
            ctx.addPath(shape)
            ctx.clip()
            if let b = bottom {
                let sy = (h * CGFloat(split)).rounded()
                WashiStyle.drawPattern(top, in: CGRect(x: 0, y: 0, width: w, height: sy), ctx: ctx, seed: seed)
                WashiStyle.drawPattern(b, in: CGRect(x: 0, y: sy, width: w, height: h - sy), ctx: ctx, seed: seed + "b")
            } else {
                WashiStyle.drawPattern(top, in: CGRect(x: 0, y: 0, width: w, height: h), ctx: ctx, seed: seed)
            }
            // lace: little holes along scalloped edges
            for (kind, y, dir) in [(edgeTop, CGFloat(0), CGFloat(1)), (edgeBottom, h, CGFloat(-1))] where kind == "lace" {
                let r = max(4, h * 0.2)
                ctx.setBlendMode(.clear)
                var x = r
                while x < w { ctx.fillEllipse(in: CGRect(x: x - 1.3, y: y + dir * r * 0.55 - 1.3, width: 2.6, height: 2.6)); x += r * 2 }
                ctx.setBlendMode(.normal)
            }
            // stickers: little shapes scattered along the tape
            if stickers != "none" {
                var rnd = Seeded(seed + "st")
                let every: CGFloat = stickers == "many" ? 26 : 60
                let marks = ["✦", "★", "✿", "♥", "●", "✧"]
                let tints = ["#e58fb3", "#7cc4e8", "#b5d56a", "#f5a623", "#8e7cc3", "#e04557"]
                UIGraphicsPushContext(ctx)
                var x = every * (0.3 + rnd.next() * 0.5)
                while x < w - 6 {
                    let m = marks[Int(rnd.next() * CGFloat(marks.count)) % marks.count]
                    let tint = parseColor(tints[Int(rnd.next() * CGFloat(tints.count)) % tints.count])
                    let size = h * (0.38 + rnd.next() * 0.3)
                    let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size), .foregroundColor: tint]
                    let sz = (m as NSString).size(withAttributes: attrs)
                    (m as NSString).draw(at: CGPoint(x: x - sz.width / 2, y: h * (0.2 + rnd.next() * 0.6) - sz.height / 2), withAttributes: attrs)
                    x += every * (0.7 + rnd.next() * 0.6)
                }
                UIGraphicsPopContext()
            }
        }
    }
}

extension PageView {
    /// a washi tape on the page (rotated as laid)
    static func washiLayer(_ o: EdObject, _ d: [String: Any], frame: CGRect, zoom: CGFloat = 1) -> CALayer {
        let style = WashiStyle(d["washi"] as? [String: Any])
        if d["revealed"] as? Bool == true {
            // peeked (like study tape): only a dashed outline of the tape, its own edges and ends
            var t = o.transform
            let l = CAShapeLayer()
            l.frame = frame
            l.path = style.outline(w: CGFloat(o.width), h: CGFloat(o.height), seed: o.id).copy(using: &t)
            var ink = parseColor(style.top.ink)
            var wh: CGFloat = 0, a: CGFloat = 0
            ink.getWhite(&wh, alpha: &a)
            if wh > 0.78 { ink = UIColor(white: 0.55, alpha: 1) }  // a very light pattern colour wouldn't show
            l.fillColor = ink.withAlphaComponent(0.08).cgColor
            l.strokeColor = ink.cgColor
            l.lineWidth = 1.2
            l.lineDashPattern = [5, 4]
            return l
        }
        let host = CALayer()
        host.frame = frame
        let size = CGSize(width: o.width, height: o.height)
        let l = WashiPictureLayer()
        l.itemId = o.id
        l.size = size
        l.look = style
        l.anchorPoint = .zero
        l.bounds = CGRect(origin: .zero, size: size)
        l.position = .zero
        l.show(zoom: zoom)
        l.setAffineTransform(o.transform)
        l.opacity = Float(style.opacity)
        l.shadowColor = UIColor.black.cgColor
        l.shadowOpacity = 0.08
        l.shadowRadius = 1
        l.shadowOffset = CGSize(width: 0, height: 0.5)
        // (the shadow's shape given: not worked out from the big picture in every frame)
        l.shadowPath = style.outline(w: size.width, h: size.height, seed: o.id)
        host.addSublayer(l)
        return host
    }
}

/// how sharp a washi tape's bitmap is: the screen's scale times the zoom, in steps, within a size limit
@MainActor
enum WashiSharp {
    static let steps: [CGFloat] = [1, 1.5, 2, 3, 4, 6, 8, 12, 16, 24]
    static let maxSide: CGFloat = 8190
    static let maxPixels: CGFloat = 16_000_000

    static func step(_ zoom: CGFloat) -> CGFloat { steps.first { $0 >= zoom - 0.01 } ?? 24 }

    static func scale(_ size: CGSize, zoom: CGFloat) -> CGFloat {
        let w: CGFloat = max(1, size.width)
        let h: CGFloat = max(1, size.height)
        var s: CGFloat = UIScreen.main.scale * step(zoom)
        s = min(s, maxSide / max(w, h))
        s = min(s, (maxPixels / (w * h)).squareRoot())
        return max(0.25, s)
    }

    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 96 * 1024 * 1024
        return c
    }()

    static func clear() { cache.removeAllObjects() }

    /// the tape's bitmap at this sharpness, made once
    static func picture(id: String, size: CGSize, style: WashiStyle, scale: CGFloat) -> UIImage {
        let key = "\(id)|\(size.width)x\(size.height)|\(scale)|\(style.signature)" as NSString
        if let c = cache.object(forKey: key) { return c }
        let img = style.image(w: size.width, h: size.height, seed: id, scale: scale)
        cache.setObject(img, forKey: key, cost: img.memoryCost)
        return img
    }
}

/// a washi tape's picture: redrawn when you look closer (PageView.sharpenTapes)
final class WashiPictureLayer: CALayer {
    var itemId = ""
    var size = CGSize.zero
    var look = WashiStyle()
    private(set) var pixelWidth = 0

    override init() { super.init() }
    override init(layer: Any) {
        super.init(layer: layer)
        if let w = layer as? WashiPictureLayer { itemId = w.itemId; size = w.size; look = w.look; pixelWidth = w.pixelWidth }
    }
    required init?(coder: NSCoder) { fatalError() }

    @MainActor func show(zoom: CGFloat) {
        let s: CGFloat = WashiSharp.scale(size, zoom: zoom)
        if contents != nil && abs(contentsScale - s) < 0.01 { return }
        let img = WashiSharp.picture(id: itemId, size: size, style: look, scale: s)
        contents = img.cgImage
        contentsScale = img.scale
        pixelWidth = img.cgImage?.width ?? 0
    }
}

extension EditorViewController {
    /// the Tape tool: shapes of kind "tape" (study) or "washi"; config.shape["tapeKind"] says which
    var isTapeTool: Bool { tool == .shape && ["tape", "washi"].contains(config.shape["kind"] as? String ?? "") }
    var washiStyle: WashiStyle {
        get { WashiStyle(config.shape["washi"] as? [String: Any]) }
        set { config.shape["washi"] = newValue.dict; rebuildTools() }
    }
    var washiStyleRaw: WashiStyle {
        get { WashiStyle(config.shape["washi"] as? [String: Any]) }
        set { config.shape["washi"] = newValue.dict }
    }
    var washiEditingBottomRaw: Bool {
        get { config.shape["washiPart"] as? String == "bottom" }
        set { config.shape["washiPart"] = newValue ? "bottom" : "top" }
    }

    /// selected washi tapes take the panel's look (their own length and width stay)
    func applyWashiToSelection(width: Bool = false) {
        let st = washiStyleRaw
        var changes: [(String, EdObject?)] = []
        for id in selection {
            guard var o = model.objects[id], (o.data["kind"] as? String) == "washi" else { continue }
            var look = st
            if width, abs(o.height - st.width) > 0.5 {
                // wider or narrower about the tape's middle line (it turns about its top-left corner)
                let th = o.rotation * .pi / 180
                let dh = st.width - o.height
                o.x = o.x + sin(th) * dh / 2
                o.y = o.y - cos(th) * dh / 2
                o.height = st.width
            }
            look.width = o.height
            let png = look.previewBase64(w: CGFloat(o.width), h: CGFloat(o.height), seed: o.id)
            changes.append((id, o.updatingData { d in
                d["washi"] = look.dict
                d["base"] = look.top.base
                d["opacity"] = look.opacity
                if let p = png { d["preview"] = p } else { d["preview"] = nil }
            }))
        }
        if !changes.isEmpty { model.commit(changes) }
    }

    func openTapePanel(from anchor: UIView) {
        let p = TapePanelController(host: self)
        p.preferredContentSize = CGSize(width: 400, height: 640)
        // from a selection: keep it (the panel changes the picked tapes)
        popover(p, from: anchor) { [weak self] in if self?.selection.isEmpty ?? true { self?.rebuildTools() } }
        SamutWalk.arrived("tape")
    }

    /// which part the pattern and colour buttons change (two parts: top or bottom)
    var washiEditingBottom: Bool {
        get { config.shape["washiPart"] as? String == "bottom" }
        set { config.shape["washiPart"] = newValue ? "bottom" : "top"; rebuildTools() }
    }

    func setTapeTool() {
        let k = config.shape["kind"] as? String ?? ""
        if !["tape", "washi"].contains(k) {
            if k != "underline" { config.shape["lastKind"] = k.isEmpty ? "rect" : k }
            config.shape["kind"] = "washi"
        }
        setTool(.shape)
        rebuildTools()
    }

    static var myTapes: [[String: Any]] {
        get { UserDefaults.standard.array(forKey: "orbit-my-tapes") as? [[String: Any]] ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-my-tapes") }
    }

    /// a laid washi tape: along the drag at any angle, as wide as chosen
    func addWashi(page: PageView, from a: CGPoint, to b: CGPoint) {
        let st = washiStyle
        var dx = b.x - a.x, dy = b.y - a.y
        if hypot(dx, dy) < 12 { dx = 160; dy = 0 }
        let len = hypot(dx, dy)
        let ang = atan2(dy, dx) * 180 / .pi
        let w = CGFloat(st.width)
        // items turn about their top-left corner: put that corner so the tape's middle line runs from a to b
        let rot = abs(ang) < 2 ? 0 : ang
        let th = rot * .pi / 180
        let ox = a.x + sin(th) * w / 2, oy = a.y - cos(th) * w / 2
        let now = isoNow()
        let id = newId()
        // the picture kept for exports made elsewhere (web, Android)
        let png = st.previewBase64(w: len, h: w, seed: id)
        var data: [String: Any] = ["kind": "washi", "stroke": "", "fill": "", "strokeWidth": 0, "revealed": false, "washi": st.dict, "base": st.top.base, "opacity": st.opacity]
        if let p = png { data["preview"] = p }
        let d: [String: Any] = ["id": id, "ownerId": page.page.ownerId, "type": "shape", "x": Double(ox), "y": Double(oy), "width": Double(len), "height": Double(w),
                                "rotation": Double(rot), "z": model.nextZ(page.page.ownerId), "locked": false, "data": data, "createdAt": now, "updatedAt": now]
        if let o = EdObject(d) { model.commit([(o.id, o)]) }
    }

    /// the drag preview: the tape's outline along the drag
    func washiPreviewPath(from a: CGPoint, to b: CGPoint) -> CGPath {
        let w = CGFloat(washiStyle.width)
        let dx = b.x - a.x, dy = b.y - a.y
        let len = max(1, hypot(dx, dy))
        let ang = atan2(dy, dx)
        var t = CGAffineTransform(translationX: a.x, y: a.y).rotated(by: ang).translatedBy(x: 0, y: -w / 2)
        return CGPath(rect: CGRect(x: 0, y: 0, width: len, height: w), transform: &t)
    }

    // MARK: options bar

    func buildTapeOptions() {
        // one tape, Washi: study tape's tap-to-peek, customised (old study tapes still work)
        if config.shape["kind"] as? String == "tape" { config.shape["kind"] = "washi" }
        let st = washiStyle
        optionStack.addArrangedSubview(divider())
        // your tape: tap for My tapes
        let look = optionPill(st.thumb(w: 84, h: 24, seed: "preview"), "", label: "My tapes") { _ in }
        look.menu = myTapesMenu()
        look.showsMenuAsPrimaryAction = true
        look.accessibilityIdentifier = "tape-mine"
        optionStack.addArrangedSubview(look)
        let cust = optionPill(UIImage(systemName: "slider.horizontal.3"), "Customise", label: "Customise washi") { [weak self] b in self?.openTapePanel(from: b) }
        cust.accessibilityIdentifier = "tape-customise"
        optionStack.addArrangedSubview(cust)
        optionStack.addArrangedSubview(tapeAllPill(revealed: false))
        optionStack.addArrangedSubview(tapeAllPill(revealed: true))
        optionStack.addArrangedSubview(hint("Drag to lay washi"))
    }

    private func updateWashi(_ f: (inout WashiStyle) -> Void) { var s = washiStyle; f(&s); washiStyle = s }
    private func updatePart(_ f: (inout WashiPart) -> Void) {
        updateWashi { s in
            if washiEditingBottom, var b = s.bottom { f(&b); s.bottom = b } else { f(&s.top) }
        }
    }

    private func colourPill(_ hex: String, _ title: String, _ set: @escaping (String) -> Void) -> UIButton {
        let b = optionDot(hex.lowercased(), label: title) { _ in }
        let swatches: [UIMenuElement] = WashiStyle.colours.map { c in
            UIAction(title: "", image: UIImage(systemName: c.lowercased() == hex.lowercased() ? "checkmark.circle.fill" : "circle.fill")?.withTintColor(parseColor(c), renderingMode: .alwaysOriginal)) { _ in set(c) }
        }
        let grid: UIMenu
        if #available(iOS 16.0, *) { grid = UIMenu(options: .displayInline, preferredElementSize: .small, children: swatches) } else { grid = UIMenu(options: .displayInline, children: swatches) }
        b.menu = UIMenu(title: title, children: [grid, UIAction(title: "Any colour…", image: UIImage(systemName: "paintpalette")) { [weak self] _ in
            let p = UIColorPickerViewController()
            p.selectedColor = parseColor(hex)
            p.supportsAlpha = false
            let d = TapeColourDelegate(set)
            self?.tapeColourDelegate = d
            p.delegate = d
            self?.present(p, animated: true)
        }])
        b.showsMenuAsPrimaryAction = true
        return b
    }

    private func myTapesMenu() -> UIMenu {
        let mine = EditorViewController.myTapes
        let saved = mine.enumerated().map { i, d in
            UIAction(title: "My tape \(i + 1)", image: WashiStyle(d).thumb(w: 96, h: 30, seed: "m\(i)")) { [weak self] _ in self?.washiStyle = WashiStyle(d) }
        }
        return UIMenu(title: "My tapes", children: [UIMenu(options: .displayInline, children: saved),
            UIAction(title: "Save this tape", image: UIImage(systemName: "plus")) { [weak self] _ in
                guard let self = self, SamutPlan.ask(.tape) else { return }
                EditorViewController.myTapes = EditorViewController.myTapes + [self.washiStyle.dict]
                self.showToast("Saved to My tapes")
            },
        ] + (mine.isEmpty ? [] : [UIMenu(title: "Remove", image: UIImage(systemName: "trash"), children: mine.indices.map { i in
            UIAction(title: "My tape \(i + 1)", attributes: .destructive) { _ in var m = EditorViewController.myTapes; if m.indices.contains(i) { m.remove(at: i) }; EditorViewController.myTapes = m }
        })]))
    }

    /// a photo as the pattern: cut to a strip and repeated along the tape
    func pickTapePhoto(onDone: (() -> Void)? = nil) {
        var c = PHPickerConfiguration()
        c.filter = .images
        c.selectionLimit = 1
        let p = PHPickerViewController(configuration: c)
        let d = TapePhotoDelegate { [weak self] img in
            guard let self = self, let img = img else { return }
            guard let tile = WashiStyle.tile(from: img) else { self.showToast("That photo couldn’t be used"); return }
            var s = self.washiStyleRaw
            if self.washiEditingBottomRaw, var b = s.bottom { b.pattern = "photo"; b.tile = tile; s.bottom = b } else { s.top.pattern = "photo"; s.top.tile = tile }
            self.washiStyleRaw = s
            self.applyWashiToSelection()
            onDone?()
        }
        tapePhotoDelegate = d
        p.delegate = d
        (presentedViewController ?? self).present(p, animated: true)
    }
}

extension WashiStyle {
    /// a small sample of a pattern for menus
    @MainActor static func swatch(_ pattern: String, base: String, ink: String) -> UIImage {
        var p = WashiPart(); p.pattern = pattern; p.base = base; p.ink = ink
        let size = CGSize(width: 58, height: 26)
        let f = UIGraphicsImageRendererFormat()
        f.scale = UIScreen.main.scale
        f.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: f).image { c in
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4).addClip()
            WashiStyle.drawPattern(p, in: CGRect(origin: .zero, size: size), ctx: c.cgContext, seed: "sw")
        }.withRenderingMode(.alwaysOriginal)
    }

    /// the whole tape, small, at the size it is shown (menus, My tapes)
    @MainActor func thumb(w: CGFloat, h: CGFloat, seed: String) -> UIImage {
        let th: CGFloat = min(h, max(12, CGFloat(width)))
        let tape = image(w: w, h: th, seed: seed, scale: UIScreen.main.scale)
        let f = UIGraphicsImageRendererFormat()
        f.scale = UIScreen.main.scale
        f.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: f).image { _ in
            tape.draw(in: CGRect(x: 0, y: (h - th) / 2, width: w, height: th), blendMode: .normal, alpha: CGFloat(opacity))
        }.withRenderingMode(.alwaysOriginal)
    }

    /// what tells two looks apart (for the picture cache)
    var signature: String {
        func part(_ p: WashiPart) -> String {
            var t = "-"
            if let tile = p.tile { t = "\(tile.utf8.count).\(tile.hashValue)" }
            return [p.pattern, p.base, p.ink, t].joined(separator: ",")
        }
        var second = "-"
        if let b = bottom { second = part(b) }
        let numbers: String = "\(split),\(width),\(opacity)"
        let fields: [String] = [part(top), second, numbers, edgeTop, edgeBottom, ends, stickers]
        return fields.joined(separator: "|")
    }

    /// the picture kept in the item for exports and other devices: as sharp as fits (4×, else 3×, 2×, 1×)
    func previewBase64(w: CGFloat, h: CGFloat, seed: String) -> String? {
        // photos make big pictures: a tighter limit while there is a smaller size to go to (items sync)
        let photo = top.pattern == "photo" || bottom?.pattern == "photo"
        let sharpest: CGFloat = min(8190 / max(1, w, h), (6_000_000 / max(1, w * h)).squareRoot())
        for s in [4, 3, 2, 1] as [CGFloat] {
            let limit = photo && s > 2 ? 250_000 : 400_000
            let png: String? = autoreleasepool { () -> String? in
                image(w: w, h: h, seed: seed, scale: min(s, sharpest)).pngData()?.base64EncodedString()
            }
            if let t = png, t.count < limit { return t }
        }
        return nil
    }

    // MARK: photo pattern

    static let tileLimit = 350_000
    private static let tiles: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 32 * 1024 * 1024
        return c
    }()

    /// a tile's picture, decoded once
    static func decodedTile(_ t: String) -> UIImage? {
        let key = "\(t.utf8.count).\(t.hashValue)" as NSString
        if let c = tiles.object(forKey: key) { return c }
        guard let data = Data(base64Encoded: t), let raw = UIImage(data: data) else { return nil }
        let img = raw.preparingForDisplay() ?? raw
        tiles.setObject(img, forKey: key, cost: img.memoryCost)
        return img
    }

    /// a photo cut to a strip: 320 px high and up to 2048 wide, smaller only if needed to stay under the limit
    static func tile(from photo: UIImage) -> String? {
        let pw: CGFloat = photo.size.width * photo.scale
        let ph: CGFloat = photo.size.height * photo.scale
        guard pw > 0, ph > 0 else { return nil }
        let clear = hasSeeThrough(photo)
        for target in [320, 256, 192, 144, 96, 64] as [CGFloat] {
            let h: CGFloat = min(target, ph.rounded())
            let full: CGFloat = max(8, (pw * h / ph).rounded())
            // a very long photo is cut at both sides, not squeezed
            let w: CGFloat = min(full, (target * 6.4).rounded())
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            f.opaque = !clear
            f.preferredRange = .standard
            // (draw() turns the photo the right way up)
            let small = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: f).image { c in
                c.cgContext.interpolationQuality = .high
                photo.draw(in: CGRect(x: (w - full) / 2, y: 0, width: full, height: h))
            }
            if clear {
                if let t = small.pngData()?.base64EncodedString(), t.count <= tileLimit { return t }
            } else {
                for q in [0.85, 0.72, 0.6] as [CGFloat] {
                    if let t = small.jpegData(compressionQuality: q)?.base64EncodedString(), t.count <= tileLimit { return t }
                }
            }
        }
        return nil
    }

    /// does the picture really have see-through parts (not only an alpha channel)
    private static func hasSeeThrough(_ img: UIImage) -> Bool {
        guard let cg = img.cgImage else { return false }
        switch cg.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: break
        }
        let n = 256
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let info: UInt32 = CGImageAlphaInfo.premultipliedLast.rawValue
        let drawn: Bool = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space, bitmapInfo: info) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return true }
        return stride(from: 3, to: px.count, by: 4).contains { px[$0] < 250 }
    }
}

extension EditorViewController {
    /// sharp washi pictures drawn for one export (the notebook itself isn't changed): id → PNG, base64
    func tapePictures(owners: Set<String>, covered: Bool) -> [String: String] {
        let tapes: [EdObject] = model.objects.values.filter { (o: EdObject) -> Bool in
            guard o.type == "shape", o.data["kind"] as? String == "washi", o.data["washi"] != nil else { return false }
            guard owners.contains(o.ownerId), !model.hiddenLayers.contains(o.layer) else { return false }
            return covered || !(o.data["revealed"] as? Bool ?? false)
        }.sorted { $0.id < $1.id }
        var out: [String: String] = [:]
        // past this the rest use the pictures saved with them (the whole file has to fit in memory)
        var room = 16_000_000
        for o in tapes {
            if room <= 0 { break }
            let style = WashiStyle(o.data["washi"] as? [String: Any])
            let w = CGFloat(o.width), h = CGFloat(o.height)
            let sharpest: CGFloat = min(8190 / max(1, w, h), (6_000_000 / max(1, w * h)).squareRoot())
            for s in [6, 4, 3] as [CGFloat] {
                let png: String? = autoreleasepool { () -> String? in
                    style.image(w: w, h: h, seed: o.id, scale: min(s, sharpest)).pngData()?.base64EncodedString()
                }
                if let t = png, t.count <= min(900_000, room) {
                    out[o.id] = t
                    room -= t.count
                    break
                }
            }
        }
        return out
    }

    /// after scrolling or zooming settles: washi on screen is redrawn for how close you're looking
    func scheduleTapeSharpen() {
        tapeSettle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.sharpenTapes() }
        tapeSettle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func sharpenTapes() {
        // never in the middle of a pinch
        if scroll.isZooming || scroll.isZoomBouncing { scheduleTapeSharpen(); return }
        let zoom: CGFloat = scroll.zoomScale
        let visible: CGRect = scroll.convert(scroll.bounds, to: content).insetBy(dx: -40, dy: -80)
        for v in pageViews where v.loaded { v.sharpenTapes(zoom: zoom, visible: content.convert(visible, to: v)) }
    }
}

final class TapeColourDelegate: NSObject, UIColorPickerViewControllerDelegate {
    let set: (String) -> Void
    init(_ set: @escaping (String) -> Void) { self.set = set }
    func colorPickerViewController(_ vc: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        if !continuously { set(DeskColourDelegate.hex(color)) }
    }
    func colorPickerViewControllerDidFinish(_ vc: UIColorPickerViewController) { set(DeskColourDelegate.hex(vc.selectedColor)) }
}

final class TapePhotoDelegate: NSObject, PHPickerViewControllerDelegate {
    let done: (UIImage?) -> Void
    init(_ done: @escaping (UIImage?) -> Void) { self.done = done }
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let r = results.first, r.itemProvider.canLoadObject(ofClass: UIImage.self) else { done(nil); return }
        r.itemProvider.loadObject(ofClass: UIImage.self) { [weak self] obj, _ in
            DispatchQueue.main.async { self?.done(obj as? UIImage) }
        }
    }
}
