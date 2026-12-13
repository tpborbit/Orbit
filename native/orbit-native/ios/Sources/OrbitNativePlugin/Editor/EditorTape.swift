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
    var tile: String? = nil  // photo pattern: a small PNG, base64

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
            if let t = part.tile, let data = Data(base64Encoded: t), let img = UIImage(data: data), img.size.height > 0 {
                let th = h, tw = img.size.width * th / img.size.height
                var x = r.minX
                while x < r.maxX { img.draw(in: CGRect(x: x, y: r.minY, width: tw, height: th)); x += tw }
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
        return UIGraphicsImageRenderer(size: CGSize(width: max(1, w), height: max(1, h)), format: f).image { c in
            let ctx = c.cgContext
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
    private static let washiCache = NSCache<NSString, UIImage>()

    /// a washi tape on the page (rotated as laid)
    static func washiLayer(_ o: EdObject, _ d: [String: Any], frame: CGRect) -> CALayer {
        let style = WashiStyle(d["washi"] as? [String: Any])
        let key = "\(o.id)|\(o.raw["updatedAt"] as? String ?? "")|\(((o.raw["data"] as? [String: Any])?["washi"] as? [String: Any]).map { "\($0.count)" } ?? "")|\(Int(o.width))x\(Int(o.height))" as NSString
        let img: UIImage
        if let c = washiCache.object(forKey: key) { img = c } else {
            img = style.image(w: CGFloat(o.width), h: CGFloat(o.height), seed: o.id)
            washiCache.setObject(img, forKey: key)
        }
        let host = CALayer()
        host.frame = frame
        let l = CALayer()
        l.anchorPoint = .zero
        l.bounds = CGRect(x: 0, y: 0, width: o.width, height: o.height)
        l.position = .zero
        l.contents = img.cgImage
        l.contentsScale = img.scale
        l.setAffineTransform(o.transform)
        l.opacity = Float(style.opacity)
        l.shadowColor = UIColor.black.cgColor
        l.shadowOpacity = 0.08
        l.shadowRadius = 1
        l.shadowOffset = CGSize(width: 0, height: 0.5)
        host.addSublayer(l)
        return host
    }
}

extension EditorViewController {
    /// the Tape tool: shapes of kind "tape" (study) or "washi"; config.shape["tapeKind"] says which
    var isTapeTool: Bool { tool == .shape && ["tape", "washi"].contains(config.shape["kind"] as? String ?? "") }
    var washiStyle: WashiStyle {
        get { WashiStyle(config.shape["washi"] as? [String: Any]) }
        set { config.shape["washi"] = newValue.dict; rebuildTools() }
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
            config.shape["kind"] = config.shape["tapeKind"] as? String ?? "washi"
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
        let png = st.image(w: len, h: w, seed: id, scale: 2).pngData()?.base64EncodedString() ?? ""
        var data: [String: Any] = ["kind": "washi", "stroke": "", "fill": "", "strokeWidth": 0, "washi": st.dict, "base": st.top.base, "opacity": st.opacity]
        if png.count < 400_000 { data["preview"] = png }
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
        let kind = config.shape["kind"] as? String ?? "washi"
        optionStack.addArrangedSubview(segment([("tape", "Study tape"), ("washi", "Washi tape")], selected: kind) { [weak self] v in
            self?.config.shape["kind"] = v; self?.config.shape["tapeKind"] = v; self?.rebuildTools()
        })
        if kind == "tape" {
            optionStack.addArrangedSubview(divider())
            optionStack.addArrangedSubview(optionDot((config.shape["stroke"] as? String ?? "#ff9f0a").lowercased(), label: "Tape colour") { [weak self] b in self?.openShapePanel(from: b) })
            optionStack.addArrangedSubview(optionPill(UIImage(systemName: "eye.slash"), "Cover all", label: "Cover all tape on this page") { [weak self] _ in self?.setAllTape(revealed: false) })
            optionStack.addArrangedSubview(optionPill(UIImage(systemName: "eye"), "Reveal all", label: "Reveal all tape on this page") { [weak self] _ in self?.setAllTape(revealed: true) })
            return
        }
        let st = washiStyle
        let part = washiEditingBottom ? (st.bottom ?? st.top) : st.top
        optionStack.addArrangedSubview(divider())
        // the look so far
        let look = optionPill(st.image(w: 70, h: 16, seed: "preview", scale: UIScreen.main.scale), "", label: "Washi tape style") { _ in }
        look.menu = myTapesMenu()
        look.showsMenuAsPrimaryAction = true
        optionStack.addArrangedSubview(look)
        // two parts: which one the next buttons change
        if st.bottom != nil {
            optionStack.addArrangedSubview(segment([("top", "Top"), ("bottom", "Bottom")], selected: washiEditingBottom ? "bottom" : "top") { [weak self] v in self?.washiEditingBottom = v == "bottom" })
        }
        let pat = optionPill(UIImage(systemName: "square.grid.3x3"), WashiStyle.patterns.first { $0.0 == part.pattern }?.1 ?? (part.pattern == "photo" ? "Photo" : "Pattern"), label: "Pattern") { _ in }
        pat.menu = UIMenu(title: "Pattern", children: WashiStyle.patterns.map { k, t in
            UIAction(title: t, image: WashiStyle.swatch(k, base: part.base, ink: part.ink), state: part.pattern == k ? .on : .off) { [weak self] _ in self?.updatePart { $0.pattern = k } }
        } + [UIAction(title: "From a photo…", image: UIImage(systemName: "photo")) { [weak self] _ in self?.pickTapePhoto() }])
        pat.showsMenuAsPrimaryAction = true
        optionStack.addArrangedSubview(pat)
        optionStack.addArrangedSubview(colourPill(part.base, "Base colour") { [weak self] c in self?.updatePart { $0.base = c } })
        optionStack.addArrangedSubview(colourPill(part.ink, "Pattern colour") { [weak self] c in self?.updatePart { $0.ink = c } })
        // edges and ends
        let edges = optionPill(UIImage(systemName: "scribble"), "Edges", label: "Top edge, bottom edge and ends") { _ in }
        edges.menu = UIMenu(title: "Edges & ends", children: [
            UIMenu(title: "Top edge", image: UIImage(systemName: "arrow.up.to.line"), children: WashiStyle.edges.map { k, t in UIAction(title: t, state: st.edgeTop == k ? .on : .off) { [weak self] _ in self?.updateWashi { $0.edgeTop = k } } }),
            UIMenu(title: "Bottom edge", image: UIImage(systemName: "arrow.down.to.line"), children: WashiStyle.edges.map { k, t in UIAction(title: t, state: st.edgeBottom == k ? .on : .off) { [weak self] _ in self?.updateWashi { $0.edgeBottom = k } } }),
            UIMenu(title: "Ends", image: UIImage(systemName: "arrow.left.and.right"), children: WashiStyle.endsList.map { k, t in UIAction(title: t, state: st.ends == k ? .on : .off) { [weak self] _ in self?.updateWashi { $0.ends = k } } }),
        ])
        edges.showsMenuAsPrimaryAction = true
        optionStack.addArrangedSubview(edges)
        // two parts on / off, where they split
        let parts = optionPill(UIImage(systemName: "rectangle.split.1x2"), st.bottom == nil ? "One part" : "Two parts", label: "Top and bottom parts") { _ in }
        parts.menu = UIMenu(title: "Parts", children: [
            UIAction(title: "One part", state: st.bottom == nil ? .on : .off) { [weak self] _ in self?.updateWashi { $0.bottom = nil }; self?.washiEditingBottom = false },
            UIAction(title: "Two parts (top and bottom designed separately)", state: st.bottom != nil ? .on : .off) { [weak self] _ in
                self?.updateWashi { s in if s.bottom == nil { var b = s.top; b.pattern = "plain"; b.base = "#cfe8ff"; s.bottom = b; if s.edgeBottom == "straight" { s.edgeBottom = "scallop" } } }
                self?.washiEditingBottom = true
            },
            UIMenu(title: "Top part takes", children: [(0.35, "A third"), (0.5, "Half"), (0.65, "Two thirds")].map { v, t in UIAction(title: t, state: abs(st.split - v) < 0.05 ? .on : .off) { [weak self] _ in self?.updateWashi { $0.split = v } } }),
        ])
        parts.showsMenuAsPrimaryAction = true
        optionStack.addArrangedSubview(parts)
        // width, see-through, stickers
        let size = optionPill(UIImage(systemName: "arrow.up.and.down"), WashiStyle.widths.first { abs($0.0 - st.width) < 1 }?.1 ?? "\(Int(st.width))", label: "Width") { _ in }
        size.menu = UIMenu(title: "Width & look", children: [
            UIMenu(title: "Width", options: .displayInline, children: WashiStyle.widths.map { v, t in UIAction(title: t, state: abs(st.width - v) < 1 ? .on : .off) { [weak self] _ in self?.updateWashi { $0.width = v } } }),
            UIMenu(title: "See-through", image: UIImage(systemName: "circle.lefthalf.filled"), children: [(1.0, "Solid"), (0.92, "A little"), (0.8, "Some"), (0.65, "A lot")].map { v, t in UIAction(title: t, state: abs(st.opacity - v) < 0.02 ? .on : .off) { [weak self] _ in self?.updateWashi { $0.opacity = v } } }),
            UIMenu(title: "Stickers on the tape", image: UIImage(systemName: "sparkles"), children: [("none", "None"), ("few", "A few"), ("many", "Many")].map { k, t in UIAction(title: t, state: st.stickers == k ? .on : .off) { [weak self] _ in self?.updateWashi { $0.stickers = k } } }),
        ])
        size.showsMenuAsPrimaryAction = true
        optionStack.addArrangedSubview(size)
        optionStack.addArrangedSubview(hint("Drag to lay tape"))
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
            UIAction(title: "My tape \(i + 1)", image: WashiStyle(d).image(w: 70, h: 16, seed: "m\(i)", scale: UIScreen.main.scale)) { [weak self] _ in self?.washiStyle = WashiStyle(d) }
        }
        return UIMenu(title: "My tapes", children: [UIMenu(options: .displayInline, children: saved),
            UIAction(title: "Save this tape", image: UIImage(systemName: "plus")) { [weak self] _ in
                guard let self = self else { return }
                EditorViewController.myTapes = EditorViewController.myTapes + [self.washiStyle.dict]
                self.showToast("Saved to My tapes")
            },
        ] + (mine.isEmpty ? [] : [UIMenu(title: "Remove", image: UIImage(systemName: "trash"), children: mine.indices.map { i in
            UIAction(title: "My tape \(i + 1)", attributes: .destructive) { _ in var m = EditorViewController.myTapes; if m.indices.contains(i) { m.remove(at: i) }; EditorViewController.myTapes = m }
        })]))
    }

    /// a photo as the pattern: cut to a strip and repeated along the tape
    func pickTapePhoto() {
        var c = PHPickerConfiguration()
        c.filter = .images
        c.selectionLimit = 1
        let p = PHPickerViewController(configuration: c)
        let d = TapePhotoDelegate { [weak self] img in
            guard let self = self, let img = img else { return }
            let h: CGFloat = 64, w = max(8, img.size.width * h / max(1, img.size.height))
            let f = UIGraphicsImageRendererFormat(); f.scale = 1
            let small = UIGraphicsImageRenderer(size: CGSize(width: min(w, 512), height: h), format: f).image { _ in img.draw(in: CGRect(x: 0, y: 0, width: min(w, 512), height: h)) }
            guard let png = small.pngData()?.base64EncodedString() else { return }
            self.updatePart { $0.pattern = "photo"; $0.tile = png }
        }
        tapePhotoDelegate = d
        p.delegate = d
        present(p, animated: true)
    }
}

extension WashiStyle {
    /// a small sample of a pattern for menus
    static func swatch(_ pattern: String, base: String, ink: String) -> UIImage {
        var p = WashiPart(); p.pattern = pattern; p.base = base; p.ink = ink
        return UIGraphicsImageRenderer(size: CGSize(width: 40, height: 16)).image { c in
            WashiStyle.drawPattern(p, in: CGRect(x: 0, y: 0, width: 40, height: 16), ctx: c.cgContext, seed: "sw")
        }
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
