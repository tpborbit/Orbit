import UIKit
import OrbitInk

/// "#rrggbb", "#rgb", "#rrggbbaa" or "rgba(r,g,b,a)" → UIColor
func parseColor(_ s: String) -> UIColor {
    var t = s.trimmingCharacters(in: .whitespaces).lowercased()
    if t.hasPrefix("rgb") {
        let nums = t.drop(while: { $0 != "(" }).dropFirst().prefix(while: { $0 != ")" }).split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
        if nums.count >= 3 { return UIColor(red: nums[0] / 255, green: nums[1] / 255, blue: nums[2] / 255, alpha: nums.count > 3 ? nums[3] : 1) }
        return .black
    }
    if t.hasPrefix("#") { t.removeFirst() }
    if t.count == 3 { t = t.map { "\($0)\($0)" }.joined() }
    guard let v = UInt64(t, radix: 16) else { return .black }
    if t.count == 8 {
        return UIColor(red: CGFloat((v >> 24) & 255) / 255, green: CGFloat((v >> 16) & 255) / 255, blue: CGFloat((v >> 8) & 255) / 255, alpha: CGFloat(v & 255) / 255)
    }
    return UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
}

/// A PDF page drawn from its vector content, in tiles, at whatever zoom it is shown — always sharp.
final class PdfTiledView: UIView {
    override class var layerClass: AnyClass { CATiledLayer.self }
    let page: CGPDFPage
    /// inverted colours: draw the page dark, its pictures as they are
    var invert = false
    var quadKey = ""

    init(frame: CGRect, page: CGPDFPage) {
        self.page = page
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        let tiled = layer as! CATiledLayer
        // levels from 1× up to 64× (pages are laid out at 1 unit = 1 point): each zoom draws only the tiles
        // it needs at its own sharpness (one level at 64× made every page draw far too many tiles)
        tiled.levelsOfDetail = 7
        tiled.levelsOfDetailBias = 6
        tiled.tileSize = CGSize(width: 512, height: 512)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        if invert { drawInverted(rect, into: ctx); return }
        // paper first: a PDF without its own white page (text only, like some exported from iOS) would
        // otherwise let the blurry preview below show around every letter
        UIColor.white.setFill()
        ctx.fill(rect)
        ctx.saveGState()
        drawPage(in: ctx)
        ctx.restoreGState()
    }

    /// the page in a context whose coordinates are this view's (top-left origin)
    private func drawPage(in ctx: CGContext, clip: [[CGPoint]]? = nil) {
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        // the page's own rotation and crop box are applied by the drawing transform
        let box = page.getBoxRect(.cropBox)
        let rot = abs(page.rotationAngle) % 180 == 90
        let w = rot ? box.height : box.width
        let h = rot ? box.width : box.height
        ctx.scaleBy(x: bounds.width / max(1, w), y: bounds.height / max(1, h))
        ctx.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(x: 0, y: 0, width: w, height: h), rotate: 0, preserveAspectRatio: true))
        ctx.interpolationQuality = .high
        ctx.setRenderingIntent(.defaultIntent)
        if let q = clip {
            let path = CGMutablePath()
            for quad in q where quad.count == 4 { path.addLines(between: quad); path.closeSubpath() }
            ctx.addPath(path)
            ctx.clip()
        }
        ctx.drawPDFPageSafely(page)
    }

    /// render the tile offscreen, invert it, then paint the pictures back in their real colours
    private func drawInverted(_ rect: CGRect, into ctx: CGContext) {
        let s = max(1, abs(ctx.ctm.a))
        let w = Int(ceil(rect.width * s)), h = Int(ceil(rect.height * s))
        guard w > 0, h > 0, let bmp = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let toView = { (c: CGContext) in
            c.translateBy(x: 0, y: CGFloat(h))
            c.scaleBy(x: s, y: -s)
            c.translateBy(x: -rect.minX, y: -rect.minY)
            // (drawPage turns the PDF's bottom-up coordinates itself: flipping here too drew inverted pages upside down)
        }
        bmp.saveGState()
        toView(bmp)
        drawPage(in: bmp)
        bmp.restoreGState()
        Invert.pixels(bmp)
        let quads = PdfImageQuads.of(page, key: quadKey)
        if !quads.isEmpty {
            bmp.saveGState()
            toView(bmp)
            drawPage(in: bmp, clip: quads)
            bmp.restoreGState()
        }
        guard let img = bmp.makeImage() else { return }
        UIImage(cgImage: img).draw(in: CGRect(x: rect.minX, y: rect.minY, width: CGFloat(w) / s, height: CGFloat(h) / s))
    }
}

/// graphite grain tile (same recipe as the web app's pencil.ts), as an alpha mask
enum Grain {
    /// the tile as a colour (made once, not for every page and pencil stroke)
    static let color: CGColor = UIColor(patternImage: tile).cgColor
    static let tile: UIImage = {
        let n = 96
        var seed: Int64 = 7
        func rnd() -> Double { seed = (seed * 16807) % 2147483647; return Double(seed) / 2147483647 }
        var a = [UInt8](repeating: 0, count: n * n)
        for i in 0..<a.count {
            let r = rnd()
            a[i] = r < 0.2 ? 0 : r < 0.32 ? UInt8(70 + rnd() * 60) : UInt8(min(255, 150 + rnd() * 105))
        }
        for _ in 0..<Int(Double(n * n) * 0.05) {
            let x = Int(rnd() * Double(n)), y = Int(rnd() * Double(n))
            let v = UInt8(min(255, 200 + rnd() * 55))
            for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] { a[((y + dy) % n) * n + ((x + dx) % n)] = v }
        }
        for _ in 0..<Int(Double(n * n) * 0.02) {
            let x = Int(rnd() * Double(n)), y = Int(rnd() * Double(n))
            a[y * n + x] = 0
            a[y * n + (x + 1) % n] = 0
        }
        // white with the grain as alpha; coloured per stroke by a colour layer masked with it
        var rgba = [UInt8](repeating: 255, count: n * n * 4)
        for i in 0..<(n * n) { rgba[i * 4 + 3] = a[i] }
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: &rgba, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return UIImage(cgImage: ctx.makeImage()!, scale: 1 / 0.55, orientation: .up) // grain scale like the web
    }()
}

/// One page: paper, PDF or template lines, and its ink (vector layers, sharp at any zoom).
final class PageView: UIView {
    /// (updated in place when only its flag changes: the view is kept, nothing reloads)
    var page: EdPage
    private let inkHost = CALayer()
    let liveLayer = CAShapeLayer()
    /// the pencil while it's being drawn: graphite grain from the first point (not only after lifting)
    let livePencil = CALayer()
    let livePencilShape = CAShapeLayer()
    private let livePencilColor = CALayer()
    /// the live pencil's shading, a few points at a time (see PencilShade)
    private var livePencilChunks: [CAShapeLayer] = []
    private var livePencilTail: CAShapeLayer?
    private var livePencilInk: UIColor = .black
    private let livePencilGrain = CALayer()
    let overlay = CAShapeLayer()
    private var layers: [String: (version: Int, layer: CALayer)] = [:]
    /// how each ink layer was drawn: ink that only moved or turned keeps its layer (dragging a lassoed page of
    /// writing worked out every stroke's outline again at each step)
    private var inkDrawn: [String: InkDrawn] = [:]
    private struct InkDrawn {
        let points: [Double]
        let tool: InkTool
        let color: String
        let size: Double
        let opacity: Double
        let pressure: Bool
        /// where it was drawn on the page
        let at: CGAffineTransform

        init(_ o: EdObject) {
            points = o.points
            tool = o.tool
            color = o.color
            size = o.size
            opacity = o.opacity
            pressure = o.pressure
            at = o.transform
        }

        /// the same ink, wherever it is now
        func matches(_ o: EdObject) -> Bool {
            guard tool == o.tool, color == o.color, size == o.size, opacity == o.opacity, pressure == o.pressure else { return false }
            return points == o.points
        }
    }
    private var pictureKeys: [String: String] = [:]
    private(set) var loaded = false
    private var pdfView: PdfTiledView?
    /// a saved picture of the PDF page, shown at once while the sharp tiles draw
    private var preview: UIImageView?
    private let pdfProvider: (EdPage) -> CGPDFPage?
    var hiddenBadge: UILabel?
    private var snaps: [String: Snap] = [:]
    private var byId: [String: EdObject] = [:]
    /// washi tape is drawn for how close you're looking: the settled zoom, for the tapes in this part of the page
    private var tapeZoom: CGFloat = 1
    private var tapeArea: CGRect = .null
    private var tapeLater: DispatchWorkItem?
    /// the focus timer's state (drawn natively, updated every second while it runs)
    var focus: FocusState?

    /// Hide a colour (EditorColorQuiz.swift): what is covered on this page, asked again whenever it's drawn
    var covers: (([EdObject]) -> [ColourCover])?
    private(set) var coverList: [ColourCover] = []
    private var peeked = Set<String>()
    private let coverLayer = CALayer()

    let searchLayer = CAShapeLayer()
    /// the text box being typed in: hidden (the text view shows it), also after a redraw
    var hideId: String?
    /// text boxes just closed whose ink is still shown over the page (EditorLiveInk.swift): hidden until the page has it
    var heldIds = Set<String>()

    private let dark: Bool
    /// inverted colours (see Invert)
    let invert: Bool

    init(page: EdPage, paper: UIColor, dark: Bool, invert: Bool = false, pdf: @escaping (EdPage) -> CGPDFPage?) {
        self.page = page
        self.dark = dark || invert
        self.invert = invert
        pdfProvider = pdf
        super.init(frame: CGRect(x: 0, y: 0, width: page.width, height: page.height))
        backgroundColor = invert ? Invert.lightness(paper) : paper
        isUserInteractionEnabled = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 2)
        // a page is a plain sheet: with its shape given, the shadow isn't worked out from everything on the page
        // again in every frame while scrolling and zooming
        layer.shadowPath = CGPath(rect: bounds, transform: nil)
        if page.kind == "template" { addTemplate(dark: dark || invert) }
        inkHost.frame = bounds
        layer.addSublayer(inkHost)
        coverLayer.frame = bounds
        layer.addSublayer(coverLayer)
        liveLayer.frame = bounds
        layer.addSublayer(liveLayer)
        for l in [livePencil, livePencilShape, livePencilColor, livePencilGrain] { l.frame = bounds }
        livePencilGrain.backgroundColor = Grain.color
        livePencilColor.mask = livePencilGrain
        livePencil.addSublayer(livePencilColor)
        livePencil.mask = livePencilShape
        livePencil.isHidden = true
        layer.addSublayer(livePencil)
        searchLayer.frame = bounds
        searchLayer.fillColor = UIColor(red: 1, green: 0.84, blue: 0.04, alpha: 0.4).cgColor
        layer.addSublayer(searchLayer)
        overlay.frame = bounds
        overlay.fillColor = UIColor.clear.cgColor
        overlay.lineWidth = 1
        layer.addSublayer(overlay)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func addTemplate(dark: Bool) {
        let w = page.width, h = page.height
        let l = CAShapeLayer()
        l.frame = bounds
        // the lines or dots are worked out once for all pages alike (a dotted page has over 800 dots, a notebook hundreds of pages)
        let path = PageView.templatePath(page.template, w, h)
        if page.template == "dotted" {
            l.fillColor = (dark ? UIColor(white: 1, alpha: 0.25) : UIColor(red: 30 / 255, green: 40 / 255, blue: 80 / 255, alpha: 0.28)).cgColor
        }
        if page.template == "cornell" {
            // the title line, cue column and summary box a little stronger, on their own layer
            let fp = CGMutablePath()
            Cornell.add(Cornell.lines(w: w, h: h).frame, to: fp)
            let f = CAShapeLayer()
            f.frame = bounds
            f.path = fp
            f.fillColor = nil
            f.strokeColor = (dark ? UIColor(white: 1, alpha: 0.28) : UIColor(red: 30 / 255, green: 60 / 255, blue: 120 / 255, alpha: 0.38)).cgColor
            f.lineWidth = 1.25
            layer.addSublayer(f)
        }
        l.path = path
        if page.template != "dotted" {
            l.fillColor = nil
            l.strokeColor = (dark ? UIColor(white: 1, alpha: 0.12) : UIColor(red: 30 / 255, green: 60 / 255, blue: 120 / 255, alpha: 0.16)).cgColor
            l.lineWidth = 0.75
        }
        layer.addSublayer(l)
    }

    /// (main thread only, like the views that use it)
    private static var templatePaths: [String: CGPath] = [:]
    private static func templatePath(_ template: String, _ w: Double, _ h: Double) -> CGPath {
        let key = "\(template)|\(w)|\(h)"
        if let p = templatePaths[key] { return p }
        let step = 24.0
        let path = CGMutablePath()
        switch template {
        case "lined":
            var y = 72.0
            while y < h - 24 { path.move(to: CGPoint(x: 36, y: y)); path.addLine(to: CGPoint(x: w - 36, y: y)); y += step }
        case "grid":
            var y = step
            while y < h { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: w, y: y)); y += step }
            var x = step
            while x < w { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: h)); x += step }
        case "dotted":
            var x = step
            while x < w {
                var y = step
                while y < h { path.addEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)); y += step }
                x += step
            }
        case "cornell":
            // the ruled lines (the frame is added above)
            Cornell.add(Cornell.lines(w: w, h: h).rules, to: path)
        default: break
        }
        // (a few sizes at most in one notebook; whiteboards that keep growing don't pile up)
        if templatePaths.count > 24 { templatePaths.removeAll() }
        templatePaths[key] = path
        return path
    }

    /// show the page's content (PDF + ink) — called when it comes near the screen
    func load(_ objects: [EdObject], snaps: [String: Snap] = [:]) {
        if !loaded {
            loaded = true
            if page.kind == "pdf", let p = pdfProvider(page) {
                let v = PdfTiledView(frame: bounds, page: p)
                v.invert = invert
                v.quadKey = "\(page.fileId ?? ""):\(page.pdfIndex)"
                insertSubview(v, at: 0)
                pdfView = v
                if !invert, let fid = page.fileId {
                    let iv = UIImageView(frame: bounds)
                    iv.isUserInteractionEnabled = false
                    insertSubview(iv, belowSubview: v)
                    preview = iv
                    PagePreviews.image(fileId: fid, index: page.pdfIndex, page: p, aspect: page.height / max(1, page.width)) { [weak iv] img in iv?.image = img }
                }
            }
        }
        render(objects, snaps: snaps)
    }

    /// free memory when the page is far from the screen
    func unload() {
        guard loaded else { return }
        loaded = false
        pdfView?.removeFromSuperview()
        pdfView = nil
        preview?.removeFromSuperview()
        preview = nil
        layers.values.forEach { $0.layer.removeFromSuperlayer() }
        layers.removeAll()
        inkDrawn.removeAll()
    }

    /// (re)build the layers of changed items only
    func render(_ objects: [EdObject], snaps: [String: Snap] = [:]) {
        self.snaps = snaps
        guard loaded else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var seen = Set<String>()
        byId = Dictionary(objects.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for o in objects {
            seen.insert(o.id)
            // connectors follow the items they join, so they are always redrawn
            if o.type != "connector" && o.type != "focus", let l = layers[o.id], l.version == o.version, l.layer.superlayer != nil { l.layer.zPosition = CGFloat(o.z); continue }
            // a picture that only moved / resized / turned: move the same layer (no redraw, GIFs keep playing)
            if o.type == "image", let l = layers[o.id], l.layer.superlayer != nil, pictureKeys[o.id] == Gif.contentKey(o), Gif.update(l.layer, o) {
                l.layer.zPosition = CGFloat(o.z)
                layers[o.id] = (o.version, l.layer)
                continue
            }
            // ink that only moved or turned: the same layer, put where it is now
            if o.isStroke, let l = layers[o.id], l.layer.superlayer != nil, let was = inkDrawn[o.id], was.matches(o) {
                PageView.place(l.layer, drawn: was.at, now: o.transform)
                l.layer.zPosition = CGFloat(o.z)
                layers[o.id] = (o.version, l.layer)
                continue
            }
            layers[o.id]?.layer.removeFromSuperlayer()
            guard let l = makeLayer(o) else { layers.removeValue(forKey: o.id); inkDrawn.removeValue(forKey: o.id); continue }
            inkDrawn[o.id] = o.isStroke ? InkDrawn(o) : nil
            l.zPosition = CGFloat(o.z)
            l.isHidden = o.id == hideId || heldIds.contains(o.id)
            inkHost.addSublayer(l)
            layers[o.id] = (o.version, l)
            if o.type == "image" { pictureKeys[o.id] = Gif.contentKey(o) }
        }
        for (id, l) in layers where !seen.contains(id) {
            l.layer.removeFromSuperlayer()
            layers.removeValue(forKey: id)
            inkDrawn.removeValue(forKey: id)
        }
        if covers != nil || !coverList.isEmpty { drawCovers(objects) }
        CATransaction.commit()
    }

    /// covers made, changed or gone
    func showCovers(peeked p: Set<String>) {
        peeked = p
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawCovers(Array(byId.values))
        CATransaction.commit()
    }

    private func drawCovers(_ objects: [EdObject]) {
        coverList = covers?(objects) ?? []
        coverLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        var hidden = Set<String>()
        for c in coverList {
            let open = c.ids.allSatisfy { peeked.contains($0) }
            if !open { hidden.formUnion(c.ids) }
            let l = CAShapeLayer()
            let r = c.rect.insetBy(dx: -4, dy: -3)
            l.path = UIBezierPath(roundedRect: r, cornerRadius: min(7, r.height / 2)).cgPath
            l.fillColor = c.color.withAlphaComponent(open ? 0 : 0.20).cgColor
            l.strokeColor = c.color.withAlphaComponent(open ? 0.35 : 0.55).cgColor
            l.lineWidth = 1
            l.lineDashPattern = [4, 3]
            coverLayer.addSublayer(l)
        }
        for (id, l) in layers { l.layer.isHidden = id == hideId || heldIds.contains(id) || hidden.contains(id) }
    }

    /// a page-sized layer whose drawing was made for one place on the page, shown at another
    private static func place(_ l: CALayer, drawn: CGAffineTransform, now: CGAffineTransform) {
        // from the page back to the item as it was drawn, then to where it is now
        let t = drawn.inverted().concatenating(now)
        l.anchorPoint = .zero
        l.position = .zero
        l.setAffineTransform(t)
    }

    func layer(for id: String) -> CALayer? { layers[id]?.layer }

    private func washiZoom(_ o: EdObject) -> CGFloat {
        guard tapeArea.intersects(o.pageBounds) else { return 1 }
        // being resized: a plain picture for now (a big one at every step would stutter), sharp once it stops
        let old = layers[o.id]?.layer.sublayers?.first as? WashiPictureLayer
        if let w = old, abs(w.size.width - CGFloat(o.width)) > 0.01 || abs(w.size.height - CGFloat(o.height)) > 0.01 {
            tapeLater?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.sharpenTapes(zoom: self.tapeZoom, visible: self.tapeArea)
            }
            tapeLater = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
            return 1
        }
        return tapeZoom
    }

    /// redraw washi for this zoom (tapes off screen go back to the plain size, to save memory)
    func sharpenTapes(zoom: CGFloat, visible: CGRect) {
        tapeZoom = zoom
        tapeArea = visible
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (_, l) in layers {
            guard let w = l.layer.sublayers?.first as? WashiPictureLayer else { continue }
            w.show(zoom: w.frame.intersects(visible) ? zoom : 1)
        }
        CATransaction.commit()
    }

    func makeLayer(_ o: EdObject) -> CALayer? {
        if o.isStroke {
            let p = Ink.strokePath(points: o.points, tool: o.tool, size: o.size, pressure: o.pressure)
            var t = o.transform
            guard let path = p.copy(using: &t) else { return nil }
            return PageView.strokeLayer(path: path, tool: o.tool, color: invert && o.tool != .highlighter ? Invert.hex(o.color) : o.color, opacity: o.opacity, points: o.points, pressure: o.pressure, frame: bounds, size: o.size, transform: t)
        }
        if o.type == "focus" { return PageView.focusLayer(o, focus, dark: dark) }
        // text boxes: drawn here (no waiting for a picture from the web app)
        if o.type == "text" { return TextDraw.layer(o, invert: invert) }
        // pictures, stickers, GIFs: drawn natively from their files (smooth to move, GIFs play)
        if o.type == "image" { return Gif.pictureLayer(o, pageBounds: bounds) }
        if !o.isStroke && o.type != "shape" && o.type != "connector" {
            // text, pictures, stickers, cards, widgets, comments: the web app's own drawing
            guard let snap = snaps[o.id] else { return nil }
            if snap.animated, let fid = o.data["fileId"] as? String {
                if let g = Gif.cache[fid] { return Gif.layer(object: o, gif: g, pageBounds: bounds) }
                if !Gif.asked.contains(fid) { Gif.asked.insert(fid); Gif.request?(fid) }
            }
            let l = CALayer()
            l.contents = snap.image
            l.contentsGravity = .resize
            l.minificationFilter = .trilinear
            let sx = o.width / snap.ow, sy = o.height / snap.oh
            let d = (o.rotation - snap.orot) * .pi / 180
            if abs(d) > 0.0001 {
                // turned since it was drawn: the old picture, put back to where it was relative to the item, turned
                // about the item's corner (its turning point) by the difference
                l.frame = CGRect(x: o.x + (Double(snap.rect.minX) - snap.ox) * sx, y: o.y + (Double(snap.rect.minY) - snap.oy) * sy,
                                 width: Double(snap.rect.width) * sx, height: Double(snap.rect.height) * sy)
                let c = CGPoint(x: l.frame.midX, y: l.frame.midY)
                let v = CGPoint(x: o.x - Double(c.x), y: o.y - Double(c.y))
                l.setAffineTransform(CGAffineTransform(translationX: v.x, y: v.y).rotated(by: CGFloat(d)).translatedBy(x: -v.x, y: -v.y))
                return l
            }
            l.frame = CGRect(x: o.x + (Double(snap.rect.minX) - snap.ox) * sx, y: o.y + (Double(snap.rect.minY) - snap.oy) * sy,
                             width: Double(snap.rect.width) * sx, height: Double(snap.rect.height) * sy)
            return l
        }
        if o.type == "connector", let d = o.raw["data"] as? [String: Any],
           let a = byId[d["fromId"] as? String ?? ""], let b = byId[d["toId"] as? String ?? ""] {
            // from edge to edge of the two items, like the classic editor
            let ra = a.pageBounds, rb = b.pageBounds
            let p1 = PageView.edgePoint(ra, toward: CGPoint(x: rb.midX, y: rb.midY))
            let p2 = PageView.edgePoint(rb, toward: CGPoint(x: ra.midX, y: ra.midY))
            return PageView.arrowLayer(from: p1, to: p2, color: Invert.show(d["color"] as? String ?? "#1d1d1f", invert), width: 2, head: (d["arrow"] as? Bool ?? true) ? 10 : 0, frame: bounds, dash: nil, opacity: 1)
        }
        if o.type == "shape", let d = o.raw["data"] as? [String: Any] {
            let kind = d["kind"] as? String ?? "rect"
            let sw = num(d["strokeWidth"], 0)
            let strokeHex = d["stroke"] as? String ?? ""
            let dotted = d["dotted"] as? Bool ?? false
            let gap = num(d["dashScale"], 1)
            let dash: [NSNumber]? = dotted ? [0, NSNumber(value: sw * 2 * gap)] : (d["dash"] as? Bool ?? false) ? [NSNumber(value: sw * 3 * gap), NSNumber(value: sw * 2.2 * gap)] : nil
            let opacity = Float(num(d["opacity"], 1))
            // translucent shapes (highlights) keep their colour; solid shapes follow the inverted page
            let inv = invert && opacity > 0.6
            var t = o.transform
            if kind == "arrow" {
                let pts = (d["points"] as? [Any])?.map { num($0) } ?? [0, 0, o.width, o.height]
                guard pts.count >= 4 else { return nil }
                let a = CGPoint(x: pts[0], y: pts[1]).applying(t), b = CGPoint(x: pts[pts.count - 2], y: pts[pts.count - 1]).applying(t)
                // heads: at the end (the usual), at both ends, or none
                let heads = d["heads"] as? String ?? "end"
                return PageView.arrowLayer(from: a, to: b, color: Invert.show(strokeHex.isEmpty ? "#1d1d1f" : strokeHex, inv), width: sw, head: heads == "none" ? 0 : 8 + sw * 2, frame: bounds, dash: dash, opacity: opacity, startHead: heads == "both")
            }
            if kind == "tape" { return PageView.tapeLayer(o, d, frame: bounds, invert: invert) }
            if kind == "washi" { return PageView.washiLayer(o, d, frame: bounds, zoom: washiZoom(o)) }
            let l = CAShapeLayer()
            l.frame = bounds
            let path = CGMutablePath()
            let r = CGRect(x: 0, y: 0, width: o.width, height: o.height)
            switch kind {
            case "ellipse": path.addEllipse(in: r)
            case "line", "polygon":
                let pts = (d["points"] as? [Any])?.map { num($0) } ?? [0, 0, o.width, o.height]
                var i = 0
                if kind == "line" && UnderlineGeometry.isCurve(points: pts, flagged: d["curve"] as? Bool ?? false) {
                    path.addPath(UnderlineStyle.linePath(pts, curve: true))
                } else {
                    while i + 1 < pts.count { let pt = CGPoint(x: pts[i], y: pts[i + 1]); if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }; i += 2 }
                }
                if kind == "polygon" { path.closeSubpath() }
            default:
                let rad = min(num(d["radius"], 6), min(o.width, o.height) / 2)
                path.addRoundedRect(in: r, cornerWidth: max(0, rad), cornerHeight: max(0, rad))
            }
            l.path = path.copy(using: &t)
            let fill = d["fill"] as? String ?? ""
            l.fillColor = fill.isEmpty || kind == "line" ? nil : Invert.show(fill, inv).cgColor
            l.strokeColor = strokeHex.isEmpty || sw <= 0 ? nil : Invert.show(strokeHex, inv).cgColor
            l.lineWidth = sw
            l.lineCap = .round
            l.lineJoin = .round
            l.lineDashPattern = dash
            l.opacity = opacity
            return l
        }
        return nil
    }

    /// study tape: solid (with faint diagonal stripes, like masking tape) while it covers; a dashed outline once
    /// tapped open
    static func tapeLayer(_ o: EdObject, _ d: [String: Any], frame: CGRect, invert: Bool) -> CALayer {
        let hex = (d["fill"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (d["stroke"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "#ff9f0a"
        let color = parseColor(hex)
        var t = o.transform
        let r = CGRect(x: 0, y: 0, width: o.width, height: o.height)
        let shape = CGPath(roundedRect: r, cornerWidth: min(4, r.width / 2), cornerHeight: min(4, r.height / 2), transform: &t)
        let l = CAShapeLayer()
        l.frame = frame
        l.path = shape
        if d["revealed"] as? Bool == true {
            l.fillColor = color.withAlphaComponent(0.14).cgColor
            l.strokeColor = color.cgColor
            l.lineWidth = 1.2
            l.lineDashPattern = [5, 4]
            return l
        }
        l.fillColor = color.cgColor
        l.shadowColor = UIColor.black.cgColor
        l.shadowOpacity = 0.12
        l.shadowRadius = 2
        l.shadowOffset = CGSize(width: 0, height: 1)
        // stripes, clipped to the tape
        let stripes = CAShapeLayer()
        stripes.frame = frame
        let sp = CGMutablePath()
        var x = -o.height
        while x < o.width { sp.move(to: CGPoint(x: x, y: o.height)); sp.addLine(to: CGPoint(x: x + o.height, y: 0)); x += 9 }
        stripes.path = sp.copy(using: &t)
        stripes.strokeColor = UIColor(white: 1, alpha: 0.18).cgColor
        stripes.lineWidth = 3
        let mask = CAShapeLayer()
        mask.frame = frame
        mask.path = shape
        stripes.mask = mask
        l.addSublayer(stripes)
        return l
    }

    /// where the line from the middle of `r` towards `toward` leaves `r`
    static func edgePoint(_ r: CGRect, toward: CGPoint) -> CGPoint {
        let dx = toward.x - r.midX, dy = toward.y - r.midY
        if dx == 0 && dy == 0 { return CGPoint(x: r.midX, y: r.midY) }
        let sx = dx != 0 ? r.width / 2 / abs(dx) : .greatestFiniteMagnitude
        let sy = dy != 0 ? r.height / 2 / abs(dy) : .greatestFiniteMagnitude
        let k = min(sx, sy)
        return CGPoint(x: r.midX + dx * k, y: r.midY + dy * k)
    }

    /// a line with an arrow head (head 0 = plain line)
    static func arrowLayer(from a: CGPoint, to b: CGPoint, color: UIColor, width: Double, head: Double, frame: CGRect, dash: [NSNumber]?, opacity: Float, startHead: Bool = false) -> CALayer {
        let host = CALayer()
        host.frame = frame
        host.opacity = opacity
        let line = CAShapeLayer()
        line.frame = frame
        let ang = atan2(b.y - a.y, b.x - a.x)
        let len = hypot(b.x - a.x, b.y - a.y)
        // the line stops where the head starts (at both ends for a two-headed arrow)
        let cut = head > 0 ? min(CGFloat(head) * 0.8, startHead ? len / 2 : len) : 0
        let end = CGPoint(x: b.x - cos(ang) * cut, y: b.y - sin(ang) * cut)
        let start = startHead ? CGPoint(x: a.x + cos(ang) * cut, y: a.y + sin(ang) * cut) : a
        let p = CGMutablePath()
        p.move(to: start)
        p.addLine(to: end)
        line.path = p
        line.strokeColor = color.cgColor
        line.fillColor = nil
        line.lineWidth = CGFloat(width)
        line.lineCap = .round
        line.lineDashPattern = dash
        host.addSublayer(line)
        if head > 0 {
            let h = CGFloat(head), w = CGFloat(head) / 2
            let tri = CGMutablePath()
            tri.move(to: b)
            tri.addLine(to: CGPoint(x: b.x - cos(ang) * h - sin(ang) * w, y: b.y - sin(ang) * h + cos(ang) * w))
            tri.addLine(to: CGPoint(x: b.x - cos(ang) * h + sin(ang) * w, y: b.y - sin(ang) * h - cos(ang) * w))
            tri.closeSubpath()
            let hl = CAShapeLayer()
            hl.frame = frame
            hl.path = tri
            hl.fillColor = color.cgColor
            host.addSublayer(hl)
            if startHead {
                let back = CGMutablePath()
                back.move(to: a)
                back.addLine(to: CGPoint(x: a.x + cos(ang) * h - sin(ang) * w, y: a.y + sin(ang) * h + cos(ang) * w))
                back.addLine(to: CGPoint(x: a.x + cos(ang) * h + sin(ang) * w, y: a.y + sin(ang) * h - cos(ang) * w))
                back.closeSubpath()
                let bl = CAShapeLayer()
                bl.frame = frame
                bl.path = back
                bl.fillColor = color.cgColor
                host.addSublayer(bl)
            }
        }
        return host
    }

    /// start a live pencil stroke: its colour and how dark (the same look the finished stroke gets)
    func startLivePencil(_ color: UIColor, opacity: Float) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        livePencilColor.backgroundColor = nil
        livePencilInk = color
        livePencilChunks.forEach { $0.removeFromSuperlayer() }
        livePencilChunks = []
        livePencilTail?.removeFromSuperlayer()
        livePencilTail = nil
        livePencil.opacity = 1
        livePencilShape.path = nil
        livePencil.isHidden = false
        CATransaction.commit()
    }

    /// the live pencil's shading: darker where pressed harder, along the line (finished chunks stay, the end
    /// follows the Pencil) — the same shading the finished stroke gets, so lifting changes nothing
    func updateLivePencilShade(_ pts: [Double], steady: Int, size: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let w = PencilShade.width(size)
        let done = steady / PencilShade.chunk
        while livePencilChunks.count < done {
            let i = livePencilChunks.count
            let l = PencilShade.layer(pts, from: i * PencilShade.chunk, to: (i + 1) * PencilShade.chunk, color: livePencilInk, width: w, transform: .identity, frame: bounds)
            livePencilColor.addSublayer(l)
            livePencilChunks.append(l)
        }
        livePencilTail?.removeFromSuperlayer()
        let from = done * PencilShade.chunk, to = pts.count / 3
        if to > from {
            let t = PencilShade.layer(pts, from: from, to: to, color: livePencilInk, width: w, transform: .identity, frame: bounds)
            livePencilColor.addSublayer(t)
            livePencilTail = t
        }
        CATransaction.commit()
    }

    /// how dark a pencil stroke is from its pressures (x, y, pressure triples): the same while it's drawn as once
    /// it's finished, so lifting the Pencil doesn't redraw it lighter or darker
    static func pencilOpacity(_ points: [Double], pressure: Bool) -> Float {
        var avg = 0.6
        if pressure && points.count >= 3 {
            var s = 0.0
            var i = 2
            while i < points.count { s += points[i]; i += 3 }
            avg = s / Double(points.count / 3)
        }
        return Float(min(1, max(0.35, 0.35 + avg * 0.85)))
    }

    func setLivePencilOpacity(_ o: Float) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        livePencil.opacity = o
        CATransaction.commit()
    }

    func endLivePencil() {
        livePencilChunks.forEach { $0.removeFromSuperlayer() }
        livePencilChunks = []
        livePencilTail?.removeFromSuperlayer()
        livePencilTail = nil
        livePencilShape.path = nil
        livePencil.isHidden = true
    }

    /// a stroke's layer: a filled outline, or for the pencil a graphite-grain fill shaded by pressure
    static func strokeLayer(path: CGPath, tool: InkTool, color: String, opacity: Double, points: [Double], pressure: Bool, frame: CGRect, size: Double = 2, transform: CGAffineTransform = .identity) -> CALayer {
        if tool == .pencil {
            let host = CALayer()
            host.frame = frame
            let colorLayer = CALayer()
            colorLayer.frame = frame
            if pressure && points.count >= 6 {
                // darker where pressed harder, along the line (like graphite)
                let ink = parseColor(color)
                let k = sqrt(abs(transform.a * transform.d - transform.b * transform.c))
                let w = PencilShade.width(size) * max(0.1, k)
                var i = 0
                let n = points.count / 3
                while i < n {
                    colorLayer.addSublayer(PencilShade.layer(points, from: i, to: min(n, i + PencilShade.chunk), color: ink, width: w, transform: transform, frame: frame))
                    i += PencilShade.chunk
                }
            } else {
                colorLayer.backgroundColor = parseColor(color).cgColor
            }
            let grain = CALayer()
            grain.frame = frame
            grain.backgroundColor = Grain.color
            let shape = CAShapeLayer()
            shape.frame = frame
            shape.path = path
            colorLayer.mask = grain // colour through the grain…
            host.addSublayer(colorLayer)
            host.mask = shape // …inside the stroke's outline
            // (without pressure: one darkness for the whole line)
            host.opacity = pressure && points.count >= 6 ? 1 : pencilOpacity(points, pressure: pressure)
            return host
        }
        let l = CAShapeLayer()
        l.frame = frame
        l.path = path
        l.fillColor = parseColor(color).cgColor
        l.opacity = Float(opacity)
        return l
    }

    func showHiddenBadge(_ n: Int) {
        if n == 0 { hiddenBadge?.removeFromSuperview(); hiddenBadge = nil; return }
        let b = hiddenBadge ?? UILabel()
        b.text = "  \(n) item\(n == 1 ? "" : "s") (text, pictures) show in the classic editor  "
        b.font = .systemFont(ofSize: 9, weight: .semibold)
        b.textColor = .white
        b.backgroundColor = UIColor(white: 0, alpha: 0.55)
        b.layer.cornerRadius = 6
        b.clipsToBounds = true
        b.sizeToFit()
        b.frame.origin = CGPoint(x: 8, y: 8)
        if b.superview == nil { addSubview(b) }
        hiddenBadge = b
    }
}

/// what the focus timer widget shows (sent by the web app, which runs the timer)
struct FocusState {
    let label: String
    let mode: String
    let status: String
    let remainingMs: Double
    let at: Double
    let subtitle: String
    /// time left now (counts down locally while running)
    var left: Double {
        status == "running" ? max(0, remainingMs - (Date().timeIntervalSince1970 * 1000 - at)) : remainingMs
    }
}

extension PageView {
    static func text(_ s: String, size: CGFloat, weight: UIFont.Weight, color: UIColor, frame: CGRect, kern: CGFloat = 0) -> CATextLayer {
        let t = CATextLayer()
        t.frame = frame
        t.contentsScale = 4 // sharp when zoomed in
        t.truncationMode = .end
        t.string = NSAttributedString(string: s, attributes: [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .kern: kern])
        return t
    }

    /// the focus timer card, same layout as the classic editor's
    static func focusLayer(_ o: EdObject, _ f: FocusState?, dark: Bool) -> CALayer {
        let W = CGFloat(o.width), H = CGFloat(o.height)
        let card = CALayer()
        card.bounds = CGRect(x: 0, y: 0, width: W, height: H)
        card.anchorPoint = .zero
        card.position = CGPoint(x: o.x, y: o.y)
        card.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(o.rotation * .pi / 180)))
        card.backgroundColor = (dark ? UIColor(red: 0.165, green: 0.169, blue: 0.192, alpha: 1) : .white).cgColor
        card.cornerRadius = 16
        card.borderWidth = 1
        card.borderColor = UIColor(white: dark ? 1 : 0, alpha: dark ? 0.1 : 0.08).cgColor
        card.shadowColor = UIColor.black.cgColor
        card.shadowOpacity = 0.08
        card.shadowRadius = 7
        card.shadowOffset = CGSize(width: 0, height: 4)
        let ink = dark ? UIColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1) : UIColor(red: 0.114, green: 0.114, blue: 0.122, alpha: 1)
        // everything inside grows and shrinks with the box (made for 280 × 140, like the web's cards)
        let k = max(0.4, min(5, min(W / 280, H / 140)))
        let inner = CALayer()
        inner.anchorPoint = .zero
        inner.bounds = CGRect(x: 0, y: 0, width: W / k, height: H / k)
        inner.position = .zero
        inner.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
        card.addSublayer(inner)
        let w = W / k, h = H / k
        let mode = f?.mode ?? "focus"
        let accent = mode == "focus" ? UIColor(red: 0.04, green: 0.52, blue: 1, alpha: 1) : UIColor(red: 0.2, green: 0.78, blue: 0.35, alpha: 1)
        inner.addSublayer(text((f?.label ?? "Focus").uppercased(), size: 11, weight: .bold, color: accent, frame: CGRect(x: 18, y: 16, width: w - 36, height: 15), kern: 0.6))
        let ms = f?.left ?? 25 * 60 * 1000
        let secs = Int((ms / 1000).rounded(.up))
        inner.addSublayer(text(String(format: "%02d:%02d", secs / 60, secs % 60), size: 40, weight: .light, color: ink, frame: CGRect(x: 18, y: 34, width: w - 90, height: 50)))
        inner.addSublayer(text(f?.subtitle ?? "", size: 13, weight: .regular, color: ink.withAlphaComponent(0.6), frame: CGRect(x: 18, y: h - 30, width: w - 90, height: 18)))
        let btn = CAShapeLayer()
        btn.path = CGPath(ellipseIn: CGRect(x: w - 70, y: h / 2 - 24, width: 48, height: 48), transform: nil)
        btn.fillColor = UIColor(red: 0.04, green: 0.52, blue: 1, alpha: 1).cgColor
        inner.addSublayer(btn)
        let icon = CAShapeLayer()
        let p = CGMutablePath()
        let c = CGPoint(x: w - 46, y: h / 2)
        if f?.status == "running" {
            p.addRoundedRect(in: CGRect(x: c.x - 7, y: c.y - 8, width: 5, height: 16), cornerWidth: 1, cornerHeight: 1)
            p.addRoundedRect(in: CGRect(x: c.x + 2, y: c.y - 8, width: 5, height: 16), cornerWidth: 1, cornerHeight: 1)
        } else {
            p.move(to: CGPoint(x: c.x - 5, y: c.y - 9)); p.addLine(to: CGPoint(x: c.x + 10, y: c.y)); p.addLine(to: CGPoint(x: c.x - 5, y: c.y + 9)); p.closeSubpath()
        }
        icon.path = p
        icon.fillColor = UIColor.white.cgColor
        inner.addSublayer(icon)
        // sharp at its size
        inner.sublayers?.forEach { $0.contentsScale = 4 * max(1, k) }
        return card
    }
}


extension UIImage {
    /// about how much memory it takes once drawn, for the limits of the picture caches
    var memoryCost: Int { Int(size.width * scale * size.height * scale) * 4 }
}

/// Small saved pictures of PDF pages (in the app's Caches folder): a page shows at once from its picture,
/// then the sharp tiles draw over it. Made once per page, kept between launches, removed by iOS when space is short.
enum PagePreviews {
    private static let queue = DispatchQueue(label: "orbit.page-previews", qos: .utility)
    private static let mem: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 24; return c }()
    static let width: CGFloat = 700

    static var folder: URL {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("OrbitPages", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func image(fileId: String, index: Int, page: CGPDFPage, aspect: Double, done: @escaping (UIImage) -> Void) {
        image(fileId: fileId, index: index, aspect: aspect, page: { page }) { if let i = $0 { done(i) } }
    }

    /// the same, with the PDF opened on the preview queue, and only when no saved picture exists — for lists of
    /// many notebooks (opening each PDF on the main thread while cells were set up made big libraries stutter)
    static func image(fileId: String, index: Int, url: URL, aspect: Double, done: @escaping (UIImage?) -> Void) {
        image(fileId: fileId, index: index, aspect: aspect, page: {
            guard let doc = CGPDFDocument(url as CFURL) else { return nil }
            return doc.page(at: index + 1)
        }, done: done)
    }

    private static func image(fileId: String, index: Int, aspect: Double, page getPage: @escaping () -> CGPDFPage?, done: @escaping (UIImage?) -> Void) {
        let key = "\(fileId)-\(index)" as NSString
        if let m = mem.object(forKey: key) { done(m); return }
        queue.async {
            let url = folder.appendingPathComponent("\(key).jpg")
            var img: UIImage?
            if let d = try? Data(contentsOf: url), let i = UIImage(data: d) {
                img = i.preparingForDisplay() ?? i
            } else if let page = getPage() {
                let w = width, h = (width * CGFloat(aspect)).rounded()
                let fmt = UIGraphicsImageRendererFormat()
                fmt.scale = 1
                fmt.opaque = true
                let made = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { r in
                    let c = r.cgContext
                    UIColor.white.setFill()
                    c.fill(CGRect(x: 0, y: 0, width: w, height: h))
                    c.translateBy(x: 0, y: h)
                    c.scaleBy(x: 1, y: -1)
                    let box = page.getBoxRect(.cropBox)
                    let rot = abs(page.rotationAngle) % 180 == 90
                    let pw = rot ? box.height : box.width, ph = rot ? box.width : box.height
                    c.scaleBy(x: w / max(1, pw), y: h / max(1, ph))
                    c.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(x: 0, y: 0, width: pw, height: ph), rotate: 0, preserveAspectRatio: true))
                    c.drawPDFPageSafely(page)
                }
                if let d = made.jpegData(compressionQuality: 0.7) { try? d.write(to: url, options: .atomic) }
                img = made
            }
            guard let out = img else { DispatchQueue.main.async { done(nil) }; return }
            mem.setObject(out, forKey: key)
            DispatchQueue.main.async { done(out) }
        }
    }

    static func clearMemory() { mem.removeAllObjects() }
}

/// Only one PDF page is drawn at a time, anywhere in Orbit. Page tiles draw on several threads at once, and
/// drawing PDFs at the same time from several threads broke the iPad's shared font cache (a crash inside
/// CGContextDrawPDFPage, seen opening a 79-page notebook).
enum PdfDrawLock {
    static let lock = NSRecursiveLock()
    @inline(__always) static func with<T>(_ f: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return f()
    }
}

extension CGContext {
    /// drawPDFPage, one at a time (see PdfDrawLock)
    func drawPDFPageSafely(_ page: CGPDFPage) { PdfDrawLock.with { drawPDFPage(page) } }
}

/// A pencil line's shading: its centre line, a few points at a time, each part as dark as it was pressed.
/// Drawn wide under the line's own outline (which trims it) and through the graphite grain.
enum PencilShade {
    static let chunk = 6
    static func width(_ size: Double) -> CGFloat { CGFloat(size) * 3 + 6 }
    static func alpha(_ p: Double) -> CGFloat { CGFloat(min(1, max(0.3, 0.3 + p * 0.9))) }

    /// points [from, to) (x, y, pressure triples), joined to the point before so the parts meet
    static func layer(_ pts: [Double], from: Int, to: Int, color: UIColor, width: CGFloat, transform: CGAffineTransform, frame: CGRect) -> CAShapeLayer {
        let l = CAShapeLayer()
        l.frame = frame
        let path = CGMutablePath()
        let start = max(0, from - 1)
        var sum = 0.0
        for i in start..<to {
            let p = CGPoint(x: pts[i * 3], y: pts[i * 3 + 1]).applying(transform)
            if i == start { path.move(to: p) } else { path.addLine(to: p) }
            if i >= from { sum += pts[i * 3 + 2] }
        }
        if to - start == 1 { path.addLine(to: path.currentPoint.applying(CGAffineTransform(translationX: 0.1, y: 0))) }
        l.path = path
        l.fillColor = nil
        l.strokeColor = color.withAlphaComponent(alpha(sum / Double(max(1, to - from)))).cgColor
        l.lineWidth = width
        l.lineCap = .butt
        l.lineJoin = .round
        return l
    }
}
