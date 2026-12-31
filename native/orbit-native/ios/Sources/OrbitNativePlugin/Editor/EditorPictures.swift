import UIKit
import Photos
import PhotosUI
import ImageIO

// Pictures, like the web: crop (rectangle, shapes, freehand), replace, save to My stickers, GIFs that play,
// a photo strip with Camera, and the sticker panel (Orbit packs, My stickers, GIPHY).

// MARK: crop shapes (cropShapes.ts)

enum CropShapes {
    static let all: [(id: String, label: String)] = [("rounded", "Rounded"), ("circle", "Circle"), ("heart", "Heart"), ("star", "Star"), ("flower", "Flower"), ("hexagon", "Hexagon"), ("triangle", "Triangle")]
    static let lockByDefault: Set<String> = ["circle", "heart", "star", "flower", "hexagon", "triangle"]
    static let defaultRound = 0.16
    private static var cache: [String: (pts: [Double], aspect: Double)] = [:]

    static func info(_ shape: String) -> (pts: [Double], aspect: Double) {
        if let c = cache[shape] { return c }
        var pts: [(Double, Double)] = []
        let n = 120
        switch shape {
        case "circle":
            for i in 0..<n { let t = Double(i) / Double(n) * .pi * 2; pts.append((cos(t), sin(t))) }
        case "rounded":
            let r = 0.16
            func corner(_ cx: Double, _ cy: Double, _ a0: Double) { for i in 0...12 { let a = a0 + Double(i) / 12 * (.pi / 2); pts.append((cx + r * cos(a), cy + r * sin(a))) } }
            corner(1 - r, r, -.pi / 2); corner(1 - r, 1 - r, 0); corner(r, 1 - r, .pi / 2); corner(r, r, .pi)
        case "heart":
            for i in 0..<n {
                let t = Double(i) / Double(n) * .pi * 2
                let x = 16 * pow(sin(t), 3)
                let y = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
                pts.append((x, -y))
            }
        case "star":
            for i in 0..<10 { let a = -.pi / 2 + Double(i) * .pi / 5; let r = i % 2 == 1 ? 0.42 : 1; pts.append((r * cos(a), r * sin(a))) }
        case "flower":
            for i in 0..<n { let t = Double(i) / Double(n) * .pi * 2; let r = 0.78 + 0.22 * cos(6 * t); pts.append((r * cos(t - .pi / 2), r * sin(t - .pi / 2))) }
        case "hexagon":
            for i in 0..<6 { let a = Double(i) * .pi / 3; pts.append((cos(a), sin(a))) }
        default:
            pts = [(0.5, 0), (1, 0.866), (0, 0.866)]
        }
        let xs = pts.map { $0.0 }, ys = pts.map { $0.1 }
        let x0 = xs.min() ?? 0, y0 = ys.min() ?? 0
        let w = max(1e-9, (xs.max() ?? 1) - x0), h = max(1e-9, (ys.max() ?? 1) - y0)
        let out = (pts.flatMap { [($0.0 - x0) / w, ($0.1 - y0) / h] }, w / h)
        cache[shape] = out
        return out
    }

    static func roundedRect(_ f: CGRect, _ round: Double) -> [Double] {
        let x = Double(f.minX), y = Double(f.minY), w = Double(f.width), h = Double(f.height)
        let r = max(0, min(0.5, round)) * min(w, h)
        if r < 0.01 { return [x, y, x + w, y, x + w, y + h, x, y + h] }
        var out: [Double] = []
        func corner(_ cx: Double, _ cy: Double, _ a0: Double) { for i in 0...12 { let a = a0 + Double(i) / 12 * (.pi / 2); out += [cx + r * cos(a), cy + r * sin(a)] } }
        corner(x + w - r, y + r, -.pi / 2); corner(x + w - r, y + h - r, 0); corner(x + r, y + h - r, .pi / 2); corner(x + r, y + r, .pi)
        return out
    }

    static func polygon(_ shape: String, _ f: CGRect, _ round: Double) -> [Double] {
        if shape == "rounded" { return roundedRect(f, round) }
        return info(shape).pts.enumerated().map { i, v in i % 2 == 1 ? Double(f.minY) + v * Double(f.height) : Double(f.minX) + v * Double(f.width) }
    }

    static func path(_ p: [Double], scale k: CGFloat = 1, offset: CGPoint = .zero) -> CGPath {
        let path = CGMutablePath()
        var i = 0
        while i + 1 < p.count {
            let pt = CGPoint(x: offset.x + CGFloat(p[i]) * k, y: offset.y + CGFloat(p[i + 1]) * k)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            i += 2
        }
        path.closeSubpath()
        return path
    }

    static func icon(_ shape: String, size: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { r in
            let c = r.cgContext
            if shape == "rect" {
                c.addRect(CGRect(x: 2.5, y: 4.5, width: size - 5, height: size - 9))
            } else {
                let s = size - 5
                c.addPath(path(info(shape).pts, scale: s, offset: CGPoint(x: 2.5, y: 2.5)))
            }
            UIColor.black.setStroke()
            c.setLineWidth(1.8)
            c.setLineJoin(.round)
            c.strokePath()
        }.withRenderingMode(.alwaysTemplate)
    }
}

// MARK: crop

/// the picture with its crop frame (rectangle or a shape stretched over it) or a freehand outline
final class CropCanvas: UIView {
    var image: UIImage?
    var nw: CGFloat = 1
    var nh: CGFloat = 1
    var mode = "rect"
    var lock = true
    var round = CropShapes.defaultRound
    var crop = CGRect.zero
    var path: [Double] = []
    var tracing = false
    var accent = UIColor.systemBlue
    var onChange: (() -> Void)?
    private var drag: (kind: String, start: CGPoint, c0: CGRect)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        // a recogniser on the canvas wins over the sheet's own swipe-down (which cancelled the drag half way)
        let g = UILongPressGestureRecognizer(target: self, action: #selector(track(_:)))
        g.minimumPressDuration = 0
        g.allowableMovement = .greatestFiniteMagnitude
        addGestureRecognizer(g)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func track(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began: begin(p)
        case .changed: move(p)
        default: end()
        }
    }

    var k: CGFloat { min(bounds.width / nw, bounds.height / nh) }
    var origin: CGPoint { CGPoint(x: (bounds.width - nw * k) / 2, y: (bounds.height - nh * k) / 2) }
    var isShape: Bool { mode != "rect" && mode != "free" }
    func toView(_ r: CGRect) -> CGRect { CGRect(x: origin.x + r.minX * k, y: origin.y + r.minY * k, width: r.width * k, height: r.height * k) }
    func toNatural(_ p: CGPoint) -> CGPoint { CGPoint(x: max(0, min(nw, (p.x - origin.x) / k)), y: max(0, min(nh, (p.y - origin.y) / k))) }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let img = CGRect(x: origin.x, y: origin.y, width: nw * k, height: nh * k)
        image?.draw(in: img)
        c.setFillColor(UIColor(white: 0, alpha: 0.5).cgColor)
        let outline: CGPath
        if mode == "free" && tracing {
            // still drawing: an open line — the straight closing edge appears only when the finger lifts
            let m = CGMutablePath()
            var i = 0
            while i + 1 < path.count {
                let q = CGPoint(x: origin.x + CGFloat(path[i]) * k, y: origin.y + CGFloat(path[i + 1]) * k)
                if i == 0 { m.move(to: q) } else { m.addLine(to: q) }
                i += 2
            }
            outline = m
        } else if mode == "free" {
            outline = CropShapes.path(path, scale: k, offset: origin)
        } else if isShape {
            outline = CropShapes.path(CropShapes.polygon(mode, crop, round), scale: k, offset: origin)
        } else {
            outline = CGPath(rect: toView(crop), transform: nil)
        }
        // dim what's cut away
        if mode != "free" || (path.count >= 6 && !tracing) {
            c.addRect(img)
            c.addPath(outline)
            c.fillPath(using: .evenOdd)
        }
        c.setStrokeColor(UIColor.white.cgColor)
        c.setLineWidth(2)
        c.setLineJoin(.round)
        c.addPath(outline)
        c.strokePath()
        if mode != "free" {
            if isShape {
                c.setLineDash(phase: 0, lengths: [4, 4])
                c.setStrokeColor(UIColor(white: 1, alpha: 0.6).cgColor)
                c.stroke(toView(crop))
                c.setLineDash(phase: 0, lengths: [])
            }
            for (_, p) in handles() {
                c.setFillColor(accent.cgColor)
                c.fillEllipse(in: CGRect(x: p.x - 13, y: p.y - 13, width: 26, height: 26))
                c.setStrokeColor(UIColor.white.cgColor)
                c.strokeEllipse(in: CGRect(x: p.x - 13, y: p.y - 13, width: 26, height: 26))
            }
        }
    }

    private func handles() -> [(String, CGPoint)] {
        let r = toView(crop)
        return [("tl", CGPoint(x: r.minX, y: r.minY)), ("tr", CGPoint(x: r.maxX, y: r.minY)), ("bl", CGPoint(x: r.minX, y: r.maxY)), ("br", CGPoint(x: r.maxX, y: r.maxY)),
                ("t", CGPoint(x: r.midX, y: r.minY)), ("b", CGPoint(x: r.midX, y: r.maxY)), ("l", CGPoint(x: r.minX, y: r.midY)), ("r", CGPoint(x: r.maxX, y: r.midY))]
    }

    private func begin(_ p: CGPoint) {
        if mode == "free" {
            tracing = true
            let n = toNatural(p)
            path = [Double(n.x), Double(n.y)]
            setNeedsDisplay()
            return
        }
        // bigger grab area for the handles (corners first)
        let hit = handles().min { hypot($0.1.x - p.x, $0.1.y - p.y) < hypot($1.1.x - p.x, $1.1.y - p.y) }
        if let h = hit, hypot(h.1.x - p.x, h.1.y - p.y) < 40 { drag = (h.0, p, crop) } else if toView(crop).insetBy(dx: -12, dy: -12).contains(p) { drag = ("move", p, crop) }
    }

    private func move(_ p: CGPoint) {
        if mode == "free" {
            guard tracing else { return }
            let n = toNatural(p)
            if path.count >= 2 {
                let lx = CGFloat(path[path.count - 2]), ly = CGFloat(path[path.count - 1])
                if hypot((n.x - lx) * k, (n.y - ly) * k) < 2 { return }
            }
            path += [Double(n.x), Double(n.y)]
            setNeedsDisplay()
            return
        }
        guard let d = drag else { return }
        crop = moved(d.kind, d.c0, dx: (p.x - d.start.x) / k, dy: (p.y - d.start.y) / k)
        setNeedsDisplay()
        onChange?()
    }

    private func end() {
        drag = nil
        if tracing {
            tracing = false
            if path.count < 6 || CropCanvas.area(path) * Double(k * k) < 200 { path = [] }
            setNeedsDisplay()
            onChange?()
        }
    }


    static func area(_ p: [Double]) -> Double {
        var a = 0.0
        var i = 0
        while i + 1 < p.count {
            let j = (i + 2) % p.count
            a += p[i] * p[j + 1] - p[j] * p[i + 1]
            i += 2
        }
        return abs(a) / 2
    }

    /// ItemMenus.tsx CropDialog onMove
    func moved(_ kind: String, _ c0: CGRect, dx: CGFloat, dy: CGFloat) -> CGRect {
        var x = c0.minX, y = c0.minY, w = c0.width, h = c0.height
        let mn = max(8, min(nw, nh) * 0.04)
        if kind == "move" {
            x = max(0, min(nw - w, x + dx))
            y = max(0, min(nh - h, y + dy))
            return CGRect(x: x, y: y, width: w, height: h)
        }
        if kind.contains("l") { let nx = max(0, min(x + w - mn, x + dx)); w += x - nx; x = nx }
        if kind.contains("r") { w = max(mn, min(nw - x, w + dx)) }
        if kind.contains("t") { let ny = max(0, min(y + h - mn, y + dy)); h += y - ny; y = ny }
        if kind.contains("b") { h = max(mn, min(nh - y, h + dy)) }
        if isShape && lock {
            let a = CGFloat(CropShapes.info(mode).aspect)
            let left = kind.contains("l"), top = kind.contains("t")
            let ax = left ? x + w : x, ay = top ? y + h : y
            let maxW = min(left ? ax : nw - ax, (top ? ay : nh - ay) * a)
            // the side you drag decides the size (before, the larger side always won, so a locked shape could
            // grow but hardly shrink); a corner follows whichever side moved more
            let horiz = kind.contains("l") || kind.contains("r"), vert = kind.contains("t") || kind.contains("b")
            let want: CGFloat
            if horiz && !vert { want = w } else if vert && !horiz { want = h * a } else { want = abs(w - c0.width) >= abs(h - c0.height) * a ? w : h * a }
            let nw2 = max(mn, min(maxW, want))
            let nh2 = nw2 / a
            x = left ? ax - nw2 : ax
            y = top ? ay - nh2 : ay
            w = nw2
            h = nh2
        }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    static func fitAspect(_ c: CGRect, _ a: CGFloat) -> CGRect {
        var w = c.width, h = c.height
        if w / h > a { w = h * a } else { h = w / a }
        return CGRect(x: c.minX + (c.width - w) / 2, y: c.minY + (c.height - h) / 2, width: w, height: h)
    }
}

final class CropController: OrbitSheet {
    let objectId: String
    let canvas = CropCanvas()
    private let shapeRow = UIStackView()
    private let roundRow = UIStackView()
    private var lockButton: UIButton?

    init(host: EditorViewController, object o: EdObject, image: UIImage) {
        objectId = o.id
        super.init(host: host, title: "Crop image")
        let d = o.data
        canvas.image = image
        canvas.nw = CGFloat(num(d["naturalWidth"], Double(image.size.width)))
        canvas.nh = CGFloat(num(d["naturalHeight"], Double(image.size.height)))
        if let c = d["crop"] as? [String: Any] {
            canvas.crop = CGRect(x: num(c["x"]), y: num(c["y"]), width: num(c["width"]), height: num(c["height"]))
        } else {
            canvas.crop = CGRect(x: 0, y: 0, width: canvas.nw, height: canvas.nh)
        }
        let clipShape = d["clipShape"] as? String
        canvas.path = clipShape == nil ? ((d["clip"] as? [Any])?.map { num($0) } ?? []) : []
        canvas.mode = clipShape ?? (d["clip"] != nil ? "free" : "rect")
        canvas.lock = clipShape.map { CropShapes.lockByDefault.contains($0) } ?? true
        canvas.round = num(d["clipRound"], CropShapes.defaultRound)
        canvas.accent = host.accent
        preferredContentSize = CGSize(width: 760, height: 900) // room to see and grab the handles
        isModalInPresentation = true // a swipe down mustn't close it mid-crop
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        shapeRow.spacing = 4
        shapeRow.distribution = .fillEqually
        stack.addArrangedSubview(shapeRow)
        let slider = UISlider()
        slider.minimumValue = 0
        slider.maximumValue = 0.5
        slider.value = Float(canvas.round)
        slider.addAction(UIAction { [weak self] _ in self?.canvas.round = Double(slider.value); self?.canvas.setNeedsDisplay() }, for: .valueChanged)
        let l = UILabel()
        l.text = "Corners"
        l.font = .systemFont(ofSize: 13)
        l.textColor = .secondaryLabel
        roundRow.addArrangedSubview(l)
        roundRow.addArrangedSubview(slider)
        roundRow.spacing = 10
        stack.addArrangedSubview(roundRow)
        canvas.backgroundColor = UIColor(white: 0.1, alpha: 1)
        canvas.layer.cornerRadius = 12
        canvas.clipsToBounds = true
        canvas.heightAnchor.constraint(equalToConstant: 400).isActive = true
        stack.addArrangedSubview(canvas)
        stack.addArrangedSubview(note("Drag the corners, or pick a shape. Freehand: draw around what you want to keep."))
        footer.addArrangedSubview(button("Reset") { [weak self] in
            guard let self = self else { return }
            self.canvas.crop = CGRect(x: 0, y: 0, width: self.canvas.nw, height: self.canvas.nh)
            self.canvas.path = []
            if self.canvas.mode != "free" { self.canvas.mode = "rect" }
            self.rebuild()
        })
        footer.addArrangedSubview(button("Cancel") { [weak self] in self?.dismiss(animated: true) })
        footer.addArrangedSubview(button("Done", primary: true) { [weak self] in self?.save() })
        rebuild()
    }

    private func rebuild() {
        guard let host = host else { return }
        shapeRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let modes: [(String, String)] = [("rect", "Rectangle")] + CropShapes.all.map { ($0.id, $0.label) } + [("free", "Freehand")]
        for (id, label) in modes {
            let b = UIButton(type: .system)
            b.setImage(id == "free" ? host.icon("lasso", size: 20) : CropShapes.icon(id, size: 24), for: .normal)
            b.tintColor = .label
            b.backgroundColor = canvas.mode == id ? host.accentSoft : .clear
            b.layer.cornerRadius = 12
            b.accessibilityLabel = label
            b.heightAnchor.constraint(equalToConstant: 44).isActive = true
            b.addAction(UIAction { [weak self] _ in self?.pick(id) }, for: .touchUpInside)
            shapeRow.addArrangedSubview(b)
        }
        if canvas.isShape {
            let b = UIButton(type: .system)
            b.setImage(UIImage(systemName: canvas.lock ? "lock.fill" : "lock.open"), for: .normal)
            b.accessibilityLabel = canvas.lock ? "Unlock proportions" : "Lock proportions"
            b.backgroundColor = canvas.lock ? host.accentSoft : .clear
            b.layer.cornerRadius = 12
            b.addAction(UIAction { [weak self] _ in
                guard let self = self else { return }
                self.canvas.lock.toggle()
                if self.canvas.lock { self.canvas.crop = CropCanvas.fitAspect(self.canvas.crop, CGFloat(CropShapes.info(self.canvas.mode).aspect)) }
                self.rebuild()
            }, for: .touchUpInside)
            shapeRow.addArrangedSubview(b)
        }
        roundRow.isHidden = canvas.mode != "rounded"
        canvas.setNeedsDisplay()
    }

    private func pick(_ m: String) {
        canvas.mode = m
        if m != "rect" && m != "free" {
            canvas.lock = CropShapes.lockByDefault.contains(m)
            if canvas.lock { canvas.crop = CropCanvas.fitAspect(canvas.crop, CGFloat(CropShapes.info(m).aspect)) }
        }
        rebuild()
    }

    private func save() {
        let c = canvas
        var crop: CGRect?
        var clip: [Double]?
        var shape: String?
        var round: Double?
        if c.isShape {
            crop = c.crop
            clip = CropShapes.polygon(c.mode, c.crop, c.round).map { ($0 * 10).rounded() / 10 }
            shape = c.mode
            round = c.mode == "rounded" ? c.round : nil
        } else if c.mode == "free" {
            if c.path.count >= 6 {
                let xs = stride(from: 0, to: c.path.count, by: 2).map { c.path[$0] }, ys = stride(from: 1, to: c.path.count, by: 2).map { c.path[$0] }
                let x0 = max(0, floor(xs.min() ?? 0)), y0 = max(0, floor(ys.min() ?? 0))
                let x1 = min(Double(c.nw), ceil(xs.max() ?? 0)), y1 = min(Double(c.nh), ceil(ys.max() ?? 0))
                crop = CGRect(x: x0, y: y0, width: max(1, x1 - x0), height: max(1, y1 - y0))
                clip = c.path.map { ($0 * 10).rounded() / 10 }
            }
        } else {
            let full = c.crop.minX <= 0.5 && c.crop.minY <= 0.5 && abs(c.crop.width - c.nw) < 1 && abs(c.crop.height - c.nh) < 1
            crop = full ? nil : c.crop
        }
        host?.applyCrop(objectId, crop: crop, clip: clip, shape: shape, round: round)
        dismiss(animated: true)
    }
}

// MARK: GIFs that play

enum Gif {
    /// the longest side of a GIF's frames in pixels: 1024, less when all of them together would pass 160 MB
    static func frameSide(width: Double, height: Double, frames: Int) -> Int {
        let long = max(1, max(width, height))
        let shown = min(1024, long)
        let k = shown / long
        let bytes = width * k * height * k * 4 * Double(frames)
        let most = Double(160 << 20)
        guard bytes > most else { return 1024 }
        return max(240, Int(shown * (most / bytes).squareRoot()))
    }

    static func frames(_ data: Data) -> (frames: [CGImage], durations: [Double])? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let n = CGImageSourceGetCount(src)
        guard n > 1 else { return nil }
        var frames: [CGImage] = [], durs: [Double] = []
        // a long, big GIF took over a gigabyte (300 frames at 4 MB) and iPadOS could close Orbit: its frames are
        // made as large as fits in 160 MB (most GIFs are far below that and stay as they are)
        let first = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let pw = (first?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 1024
        let ph = (first?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 1024
        let side = Gif.frameSide(width: pw, height: ph, frames: min(n, 300))
        // decoded now (off the main thread) and at most 1024 px, so playing and moving never decode
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true]
        for i in 0..<min(n, 300) {
            guard let img = CGImageSourceCreateThumbnailAtIndex(src, i, opts as CFDictionary) else { continue }
            let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any]
            let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            var d = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
            if d < 0.02 { d = 0.1 }
            frames.append(img)
            durs.append(d)
        }
        return frames.isEmpty ? nil : (frames, durs)
    }

    /// a layer (in page coordinates) that plays the frames: the crop shows the visible part, a clip is its mask
    static func layer(object o: EdObject, gif: (frames: [CGImage], durations: [Double]), pageBounds: CGRect) -> CALayer {
        let d = o.data
        let nw = num(d["naturalWidth"], Double(gif.frames[0].width)), nh = num(d["naturalHeight"], Double(gif.frames[0].height))
        let crop = (d["crop"] as? [String: Any]).map { CGRect(x: num($0["x"]), y: num($0["y"]), width: num($0["width"]), height: num($0["height"])) } ?? CGRect(x: 0, y: 0, width: nw, height: nh)
        let play = CALayer()
        play.anchorPoint = .zero
        play.bounds = CGRect(x: 0, y: 0, width: o.width, height: o.height)
        play.position = .zero
        play.setAffineTransform(o.transform)
        play.contentsGravity = .resize
        play.minificationFilter = .trilinear
        play.name = "picture"
        play.contentsRect = CGRect(x: crop.minX / CGFloat(nw), y: crop.minY / CGFloat(nh), width: crop.width / CGFloat(nw), height: crop.height / CGFloat(nh))
        play.contents = gif.frames[0]
        play.opacity = Float(num(d["opacity"], 1))
        if let clip = (d["clip"] as? [Any])?.map({ num($0) }), clip.count >= 6 {
            let m = CAShapeLayer()
            m.frame = play.bounds
            var t = CGAffineTransform(scaleX: CGFloat(o.width) / crop.width, y: CGFloat(o.height) / crop.height).translatedBy(x: -crop.minX, y: -crop.minY)
            m.path = CropShapes.path(clip).copy(using: &t)
            play.mask = m
        }
        if gif.frames.count > 1 {
        let total = max(0.02, gif.durations.reduce(0, +))
        var acc = 0.0
        var times: [NSNumber] = []
        for d in gif.durations { times.append(NSNumber(value: acc / total)); acc += d }
        let a = CAKeyframeAnimation(keyPath: "contents")
        a.values = gif.frames
        a.keyTimes = times
        a.calculationMode = .discrete
        a.duration = total
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        a.beginTime = CACurrentMediaTime()
        play.add(a, forKey: "gif")
        }
        let host = CALayer()
        host.frame = pageBounds
        host.addSublayer(play)
        return host
    }

    /// a still picture, decoded at most `maxSide` pixels (EXIF rotation applied) so big photos stay light
    static func still(_ data: Data, maxSide: Int = 2048) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxSide, kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    /// a picture item drawn natively from its file (no web snapshot): still or animated
    static func pictureLayer(_ o: EdObject, pageBounds: CGRect) -> CALayer {
        let fid = o.data["fileId"] as? String ?? ""
        if let g = cache[fid] { return layer(object: o, gif: g, pageBounds: pageBounds) }
        if let img = stills[fid] { return layer(object: o, gif: ([img], [1]), pageBounds: pageBounds) }
        if !fid.isEmpty, !asked.contains(fid) { asked.insert(fid); request?(fid) }
        // still loading: a soft placeholder where the picture goes
        let host = CALayer()
        host.frame = pageBounds
        let ph = CALayer()
        ph.anchorPoint = .zero
        ph.bounds = CGRect(x: 0, y: 0, width: o.width, height: o.height)
        ph.position = .zero
        ph.setAffineTransform(o.transform)
        ph.backgroundColor = UIColor(white: 0.5, alpha: 0.12).cgColor
        ph.cornerRadius = 6
        host.addSublayer(ph)
        return host
    }

    /// decoded pictures (up to 2048 px each): kept only up to a memory budget, least recently used go first
    /// (they were all kept for good: a notebook full of pictures, scrolled through, ran the iPad out of memory)
    static let stills = PictureMemo<CGImage>(budget: 160 << 20) { $0.width * $0.height * 4 }

    /// what a picture shows apart from where it is (file, crop, clip, opacity, loaded or not): when only the
    /// place / size / angle changes, the same layer is moved instead of drawn again (smooth dragging)
    static func contentKey(_ o: EdObject) -> String {
        let fid = o.data["fileId"] as? String ?? ""
        let state = cache[fid] != nil ? "g" : stills[fid] != nil ? "s" : "-"
        return "\(fid)|\(state)|\(String(describing: o.data["crop"]))|\(String(describing: o.data["clip"]))|\(num(o.data["opacity"], 1))"
    }

    /// move / resize / turn an existing picture layer to the item's new geometry
    static func update(_ host: CALayer, _ o: EdObject) -> Bool {
        guard let play = host.sublayers?.first else { return false }
        play.bounds = CGRect(x: 0, y: 0, width: o.width, height: o.height)
        play.setAffineTransform(o.transform)
        if let m = play.mask as? CAShapeLayer, let clip = (o.data["clip"] as? [Any])?.map({ num($0) }), clip.count >= 6 {
            let nw = num(o.data["naturalWidth"], 1), nh = num(o.data["naturalHeight"], 1)
            let crop = (o.data["crop"] as? [String: Any]).map { CGRect(x: num($0["x"]), y: num($0["y"]), width: num($0["width"]), height: num($0["height"])) } ?? CGRect(x: 0, y: 0, width: nw, height: nh)
            m.frame = play.bounds
            var t = CGAffineTransform(scaleX: CGFloat(o.width) / crop.width, y: CGFloat(o.height) / crop.height).translatedBy(x: -crop.minX, y: -crop.minY)
            m.path = CropShapes.path(clip).copy(using: &t)
        }
        return true
    }

    /// pictures kept on the iPad after the first time (opening a notebook again shows them at once)
    static let diskDir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("orbit-pictures", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    static func diskURL(_ fid: String) -> URL { diskDir.appendingPathComponent(fid.replacingOccurrences(of: "/", with: "_")) }

    /// decode a picture's bytes into the caches (off the main thread); true when it worked
    static func decode(_ fid: String, _ data: Data) -> (gif: (frames: [CGImage], durations: [Double])?, still: CGImage?) {
        OrbitTrail.note("picture \(fid.prefix(8)): \(data.count / 1024) KB")
        let g = frames(data)
        return (g, g == nil ? still(data) : nil)
    }

    /// decoded GIFs by file id (shared by all pages)
    static let cache = PictureMemo<(frames: [CGImage], durations: [Double])>(budget: 120 << 20) { g in g.frames.reduce(0) { $0 + $1.width * $1.height * 4 } }
    static var asked = Set<String>()
    /// a picture's file arrived and was decoded (every notebook showing it redraws)
    static let ready = Notification.Name("OrbitPictureReady")
    /// set by the editor: fetch and decode a GIF's file, then redraw its items
    static var request: ((String) -> Void)?
}

// MARK: photo strip (recent photos, Camera, Photos, Files) like the web's PhotoPanel

final class PhotoStripController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    weak var host: EditorViewController?
    private var assets: [PHAsset] = []
    private var collection: UICollectionView!
    private let manager = PHCachingImageManager()
    private let status = UILabel()

    init(host: EditorViewController) {
        self.host = host
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .popover
        preferredContentSize = CGSize(width: 420, height: 430)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let host = host else { return }
        view.backgroundColor = .systemBackground
        let layout = UICollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 96, height: 96)
        layout.minimumInteritemSpacing = 4
        layout.minimumLineSpacing = 4
        layout.sectionInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.dataSource = self
        collection.delegate = self
        collection.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "c")
        collection.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collection)
        func b(_ t: String, _ sys: String, _ act: @escaping () -> Void) -> UIButton {
            var c = UIButton.Configuration.gray()
            c.title = t
            c.image = UIImage(systemName: sys)
            // icon above a one-line label, so four fit side by side without the words breaking
            c.imagePlacement = .top
            c.imagePadding = 4
            c.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 20, weight: .regular)
            c.titleLineBreakMode = .byTruncatingTail
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
                var a = a; a.font = UIFont.systemFont(ofSize: 13, weight: .medium); return a
            }
            c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4)
            c.cornerStyle = .large
            let x = UIButton(configuration: c)
            x.addAction(UIAction { _ in act() }, for: .touchUpInside)
            return x
        }
        let row = UIStackView(arrangedSubviews: [
            b("Camera", "camera") { [weak self] in self?.camera() },
            b("Photos", "photo.on.rectangle") { [weak self] in self?.dismiss(animated: true) { host.pickPhoto() } },
            b("Files", "folder") { [weak self] in self?.dismiss(animated: true) { host.pickImageFile() } },
            b("Scan", "doc.viewfinder") { [weak self] in self?.dismiss(animated: true) { host.scanDocument() } },
        ])
        row.spacing = 8
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(row)
        // "Remove background" as pictures go in (iPadOS 17+); Undo brings the original back
        let cutLabel = UILabel()
        cutLabel.text = "Remove background"
        cutLabel.font = .systemFont(ofSize: 15, weight: .medium)
        let cutNote = UILabel()
        cutNote.text = Cutout.available ? "New pictures go in cut out · Undo restores" : "Needs iPadOS 17 or later"
        cutNote.font = .systemFont(ofSize: 12)
        cutNote.textColor = .secondaryLabel
        let cutText = UIStackView(arrangedSubviews: [cutLabel, cutNote])
        cutText.axis = .vertical
        cutText.spacing = 1
        let cutSwitch = UISwitch()
        cutSwitch.isOn = Cutout.onAdd
        cutSwitch.isEnabled = Cutout.available
        cutSwitch.addAction(UIAction { [weak cutSwitch] _ in Cutout.onAdd = cutSwitch?.isOn ?? false }, for: .valueChanged)
        let cutIcon = UIImageView(image: UIImage(systemName: "person.and.background.dotted"))
        cutIcon.tintColor = .label
        let cutRow = UIStackView(arrangedSubviews: [cutIcon, cutText, UIView(), cutSwitch])
        cutRow.spacing = 10
        cutRow.alignment = .center
        // a light card of its own (the design: one clear switch with a line saying what it does)
        cutRow.isLayoutMarginsRelativeArrangement = true
        cutRow.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        cutRow.backgroundColor = .secondarySystemBackground
        cutRow.layer.cornerRadius = 12
        cutRow.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cutRow)
        status.font = .systemFont(ofSize: 13)
        status.textColor = .secondaryLabel
        status.numberOfLines = 0
        status.textAlignment = .center
        status.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(status)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            row.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            row.heightAnchor.constraint(equalToConstant: OrbitDevice.phone ? 54 : 40),
            cutRow.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 8),
            cutRow.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            cutRow.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            collection.topAnchor.constraint(equalTo: cutRow.bottomAnchor, constant: 4),
            collection.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            status.centerXAnchor.constraint(equalTo: collection.centerXAnchor),
            status.centerYAnchor.constraint(equalTo: collection.centerYAnchor),
            status.widthAnchor.constraint(equalTo: collection.widthAnchor, constant: -40),
        ])
        // asked only when you choose to see recent photos here (not the moment the panel opens)
        let now = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if now == .notDetermined {
            status.text = "Camera, Photos, Files and Scan work straight away."
            var c = UIButton.Configuration.gray()
            c.title = "Show my recent photos here"
            c.image = UIImage(systemName: "photo.on.rectangle")
            c.imagePadding = 6
            c.cornerStyle = .capsule
            let ask = UIButton(configuration: c)
            ask.addAction(UIAction { [weak self, weak ask] _ in
                ask?.removeFromSuperview()
                PHPhotoLibrary.requestAuthorization(for: .readWrite) { st in DispatchQueue.main.async { self?.status.text = nil; self?.loaded(st) } }
            }, for: .touchUpInside)
            ask.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(ask)
            NSLayoutConstraint.activate([ask.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 12), ask.centerXAnchor.constraint(equalTo: status.centerXAnchor)])
        } else {
            loaded(now)
        }
    }

    private func loaded(_ st: PHAuthorizationStatus) {
        guard st == .authorized || st == .limited else {
            // refused once: iPadOS doesn't ask again, so the way back is a tap away
            status.text = "Samut can't see your photos yet. Camera, Photos and Files above still work."
            var c = UIButton.Configuration.filled()
            c.title = "Allow in \(OrbitDevice.name) Settings"
            c.image = UIImage(systemName: "gearshape")
            c.imagePadding = 6
            c.cornerStyle = .capsule
            let open = UIButton(configuration: c, primaryAction: UIAction { _ in
                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            })
            open.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(open)
            NSLayoutConstraint.activate([open.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 14), open.centerXAnchor.constraint(equalTo: status.centerXAnchor)])
            return
        }
        if st == .limited {
            // only some photos shared: let more be chosen here
            let more = UIButton(configuration: .plain(), primaryAction: UIAction { [weak self] _ in
                guard let self = self else { return }
                PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: self) { _ in DispatchQueue.main.async { self.loaded(.limited) } }
            })
            more.setTitle("Choose more photos", for: .normal)
            if view.viewWithTag(0x6d6f) == nil {
                more.tag = 0x6d6f
                more.translatesAutoresizingMaskIntoConstraints = false
                view.addSubview(more)
                NSLayoutConstraint.activate([more.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8), more.centerXAnchor.constraint(equalTo: view.centerXAnchor)])
            }
        }
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.fetchLimit = 60
        let r = PHAsset.fetchAssets(with: .image, options: opts)
        assets = (0..<r.count).map { r.object(at: $0) }
        status.text = assets.isEmpty ? "No photos yet" : nil
        collection.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { assets.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "c", for: ip)
        let iv = (cell.contentView.viewWithTag(1) as? UIImageView) ?? {
            let v = UIImageView(frame: cell.contentView.bounds)
            v.tag = 1
            v.contentMode = .scaleAspectFill
            v.clipsToBounds = true
            v.layer.cornerRadius = 6
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cell.contentView.addSubview(v)
            return v
        }()
        let a = assets[ip.item]
        cell.tag = ip.item
        manager.requestImage(for: a, targetSize: CGSize(width: 200, height: 200), contentMode: .aspectFill, options: nil) { img, _ in
            if cell.tag == ip.item { iv.image = img }
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt ip: IndexPath) {
        let a = assets[ip.item]
        let o = PHImageRequestOptions()
        o.isNetworkAccessAllowed = true
        o.deliveryMode = .highQualityFormat
        manager.requestImage(for: a, targetSize: CGSize(width: 2400, height: 2400), contentMode: .aspectFit, options: o) { [weak self] img, info in
            guard let img = img, (info?[PHImageResultIsDegradedKey] as? Bool) != true else { return }
            let host = self?.host
            self?.dismiss(animated: true) { host?.sendImage(img, name: "Photo.jpg", cutOut: true) }
        }
    }

    private func camera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { host?.showToast("No camera on this device"); return }
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = self
        present(p, animated: true)
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let img = info[.originalImage] as? UIImage
        let host = self.host
        picker.dismiss(animated: true) { [weak self] in
            self?.dismiss(animated: true) { if let i = img { host?.sendImage(i, name: "Camera.jpg", cutOut: true) } }
        }
    }
}

// MARK: stickers (Orbit packs, My stickers, GIFs)

final class StickerPanelController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate, UISearchBarDelegate, PHPickerViewControllerDelegate {
    struct Item { let id: String; let name: String; let image: UIImage?; let emoji: String?; let fileId: String?; let giphy: [String: Any]?; let w: CGFloat; let h: CGFloat }
    weak var host: EditorViewController?
    private let tabs = UISegmentedControl(items: ["Samut", "My stickers", "GIFs"])
    private let packs = UISegmentedControl()
    private let search = UISearchBar()
    private let keyRow = UIStackView()
    private var collection: UICollectionView!
    private var packList: [(id: String, name: String, items: [Item])] = []
    private var mine: [Item] = []
    private var gifs: [Item] = []
    private var gifKind = "gifs"
    private let status = UILabel()
    private var editingMine = false
    private var gifTimer: Timer?
    static var lastTab = 0

    init(host: EditorViewController) {
        self.host = host
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .formSheet
        preferredContentSize = CGSize(width: 560, height: 640)
    }

    required init?(coder: NSCoder) { fatalError() }

    var items: [Item] {
        switch tabs.selectedSegmentIndex {
        case 0: return packList.indices.contains(packs.selectedSegmentIndex) ? packList[packs.selectedSegmentIndex].items : []
        case 1: return mine
        default: return gifs
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let host = host else { return }
        overrideUserInterfaceStyle = host.config.darkUI ? .dark : .unspecified
        view.backgroundColor = .systemBackground
        let head = UILabel()
        head.text = "Stickers & GIFs"
        head.font = .systemFont(ofSize: 18, weight: .bold)
        let close = UIButton(type: .system)
        close.setImage(host.icon("x", size: 18), for: .normal)
        close.accessibilityLabel = "Close"
        close.tintColor = .label
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        let top = UIStackView(arrangedSubviews: [head, UIView(), close])
        tabs.selectedSegmentIndex = StickerPanelController.lastTab
        tabs.selectedSegmentTintColor = host.accentSoft
        tabs.addAction(UIAction { [weak self] _ in StickerPanelController.lastTab = self?.tabs.selectedSegmentIndex ?? 0; self?.refresh() }, for: .valueChanged)
        packs.addAction(UIAction { [weak self] _ in self?.collection.reloadData() }, for: .valueChanged)
        search.placeholder = "Search GIPHY"
        search.delegate = self
        search.searchBarStyle = .minimal
        status.textColor = .secondaryLabel
        status.font = .systemFont(ofSize: 13)
        status.numberOfLines = 0
        status.textAlignment = .center
        keyRow.axis = .vertical
        keyRow.spacing = 8
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 8
        layout.minimumLineSpacing = 8
        layout.sectionInset = UIEdgeInsets(top: 8, left: 16, bottom: 16, right: 16)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.dataSource = self
        collection.delegate = self
        collection.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "s")
        let main = UIStackView(arrangedSubviews: [top, tabs, packs, search, keyRow, status, collection])
        main.axis = .vertical
        main.spacing = 10
        main.translatesAutoresizingMaskIntoConstraints = false
        main.setCustomSpacing(4, after: search)
        view.addSubview(main)
        NSLayoutConstraint.activate([
            main.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            main.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            main.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            main.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tabs.heightAnchor.constraint(equalToConstant: 34),
        ])
        host.onCommand?(["cmd": "sticker-packs"])
        host.onCommand?(["cmd": "list-stickers"])
        refresh()
    }

    private func refresh() {
        guard let host = host else { return }
        let t = tabs.selectedSegmentIndex
        packs.isHidden = t != 0
        search.isHidden = t != 2
        keyRow.isHidden = true
        keyRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        status.text = nil
        if t == 1 {
            var c = UIButton.Configuration.gray()
            let small = view.bounds.width < 500
            c.title = small ? "Photos" : "Add from Photos"
            c.image = UIImage(systemName: "plus")
            c.imagePadding = 6
            c.titleLineBreakMode = .byTruncatingTail
            c.cornerStyle = .capsule
            let add = UIButton(configuration: c)
            add.addAction(UIAction { [weak self] _ in self?.addMine() }, for: .touchUpInside)
            var e = UIButton.Configuration.plain()
            e.title = editingMine ? "Done" : "Edit"
            let edit = UIButton(configuration: e)
            edit.addAction(UIAction { [weak self] _ in self?.editingMine.toggle(); self?.refresh() }, for: .touchUpInside)
            c.title = small ? "This page" : "From this page"
            c.image = UIImage(systemName: "lasso")
            let page = UIButton(configuration: c)
            page.accessibilityIdentifier = "sticker-from-page"
            page.addAction(UIAction { [weak self] _ in
                let h = self?.host
                self?.dismiss(animated: true) { h?.stickerFromPage() }
            }, for: .touchUpInside)
            let r = UIStackView(arrangedSubviews: [page, add, UIView(), edit])
            r.spacing = 8
            keyRow.addArrangedSubview(r)
            keyRow.isHidden = false
            if mine.isEmpty { status.text = "Make one from a drawing or a picture on your page, or add from Photos." }
        }
        // Orbit's stickers are drawn the first time the panel opens: say so instead of an empty grid
        if t == 0 && packList.isEmpty { status.text = "Getting Samut’s stickers ready…" }
        if t == 2 && gifs.isEmpty {
            host.onCommand?(["cmd": "giphy-search", "q": search.text ?? "", "kind": gifKind])
        }
        collection.reloadData()
    }

    private func showKeyEntry() {
        keyRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        keyRow.isHidden = false
        search.isHidden = true
        let l = UILabel()
        l.text = "GIF search uses GIPHY. It needs a free API key (one time): developers.giphy.com → Create an app → API key."
        l.numberOfLines = 0
        l.font = .systemFont(ofSize: 13)
        let f = UITextField()
        f.placeholder = "GIPHY API key"
        f.borderStyle = .roundedRect
        f.autocapitalizationType = .none
        f.autocorrectionType = .no
        var c = UIButton.Configuration.filled()
        c.title = "Save"
        c.cornerStyle = .capsule
        let save = UIButton(configuration: c)
        save.addAction(UIAction { [weak self, weak f] _ in
            guard let k = f?.text?.trimmingCharacters(in: .whitespaces), !k.isEmpty else { return }
            self?.host?.onCommand?(["cmd": "giphy-key", "key": k])
            self?.host?.onCommand?(["cmd": "giphy-search", "q": "", "kind": self?.gifKind ?? "gifs"])
        }, for: .touchUpInside)
        let r = UIStackView(arrangedSubviews: [f, save])
        r.spacing = 8
        keyRow.addArrangedSubview(l)
        keyRow.addArrangedSubview(r)
        status.text = "You can also import your own GIFs under “My stickers” — no key needed."
    }

    func handle(_ d: [String: Any]) {
        if let ps = d["stickerPacks"] as? [[String: Any]] {
            var list: [(id: String, name: String, items: [Item])] = []
            for p in ps {
                var its: [Item] = []
                for i in p["items"] as? [[String: Any]] ?? [] {
                    its.append(Item(id: i["id"] as? String ?? "", name: i["name"] as? String ?? "", image: StickerPanelController.thumb(i["thumb"]), emoji: i["emoji"] as? String,
                                    fileId: nil, giphy: nil, w: CGFloat(num(i["w"], 128)), h: CGFloat(num(i["h"], 128))))
                }
                list.append((id: p["id"] as? String ?? "", name: p["name"] as? String ?? "", items: its))
            }
            packList = list
            packs.removeAllSegments()
            for (i, p) in packList.enumerated() { packs.insertSegment(withTitle: p.name, at: i, animated: false) }
            packs.selectedSegmentIndex = 0
            if tabs.selectedSegmentIndex == 0 { status.text = nil }
        }
        if let ms = d["stickers"] as? [[String: Any]] {
            var list: [Item] = []
            for i in ms {
                list.append(Item(id: i["id"] as? String ?? "", name: i["name"] as? String ?? "", image: StickerPanelController.thumb(i["thumb"]),
                                 emoji: nil, fileId: i["fileId"] as? String, giphy: nil, w: CGFloat(num(i["width"], 200)), h: CGFloat(num(i["height"], 200))))
            }
            mine = list
        }
        if let g = d["giphy"] as? [String: Any] {
            if g["key"] as? Bool == false {
                gifs = []
                if tabs.selectedSegmentIndex == 2 { showKeyEntry() }
            } else {
                keyRow.isHidden = true
                search.isHidden = tabs.selectedSegmentIndex != 2
                var list: [Item] = []
                for i in g["items"] as? [[String: Any]] ?? [] {
                    list.append(Item(id: i["id"] as? String ?? "", name: i["title"] as? String ?? "GIF", image: nil, emoji: nil, fileId: nil, giphy: i, w: CGFloat(num(i["pw"], 200)), h: CGFloat(num(i["ph"], 150))))
                }
                gifs = list
                status.text = g["error"] as? Bool == true ? "Couldn’t reach GIPHY. Check your connection or API key." : (gifs.isEmpty ? "No GIFs found" : "Powered by GIPHY · GIFs you add are saved to My stickers so they work offline.")
                loadGifPreviews()
            }
        }
        refreshKeepingList()
    }

    static func thumb(_ v: Any?) -> UIImage? {
        guard let b = v as? String, !b.isEmpty, let data = Data(base64Encoded: b) else { return nil }
        return UIImage(data: data)
    }

    private var previews: [String: UIImage] = [:]
    private func loadGifPreviews() {
        for g in gifs {
            guard previews[g.id] == nil, let s = g.giphy?["preview"] as? String, let url = URL(string: s) else { continue }
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let data = data else { return }
                var img: UIImage? = UIImage(data: data)
                if let g = Gif.frames(data) {
                    img = UIImage.animatedImage(with: g.frames.map { UIImage(cgImage: $0) }, duration: g.durations.reduce(0, +))
                }
                DispatchQueue.main.async {
                    self?.previews[g.id] = img
                    self?.collection.reloadData()
                }
            }.resume()
        }
    }

    private func refreshKeepingList() {
        packs.isHidden = tabs.selectedSegmentIndex != 0
        collection.reloadData()
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        gifTimer?.invalidate()
        gifTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            self?.host?.onCommand?(["cmd": "giphy-search", "q": searchText, "kind": self?.gifKind ?? "gifs"])
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ collectionView: UICollectionView, layout l: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        OrbitDevice.phone ? CGSize(width: 98, height: 98) : CGSize(width: 110, height: 110)
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "s", for: ip)
        cell.contentView.subviews.forEach { $0.removeFromSuperview() }
        cell.contentView.backgroundColor = UIColor.secondarySystemBackground
        cell.contentView.layer.cornerRadius = 14
        cell.contentView.clipsToBounds = true
        let it = items[ip.item]
        if let e = it.emoji {
            let l = UILabel(frame: cell.contentView.bounds)
            l.text = e
            l.font = .systemFont(ofSize: 40)
            l.textAlignment = .center
            cell.contentView.addSubview(l)
        } else {
            let iv = UIImageView(frame: cell.contentView.bounds.insetBy(dx: 8, dy: 8))
            iv.contentMode = .scaleAspectFit
            iv.image = it.image ?? previews[it.id]
            cell.contentView.addSubview(iv)
        }
        if tabs.selectedSegmentIndex == 1 && editingMine {
            let x = UIImageView(image: UIImage(systemName: "minus.circle.fill"))
            x.tintColor = .systemRed
            x.frame = CGRect(x: 4, y: 4, width: 24, height: 24)
            cell.contentView.addSubview(x)
        }
        cell.accessibilityLabel = "Add sticker \(it.name)"
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt ip: IndexPath) {
        guard let host = host else { return }
        let it = items[ip.item]
        if tabs.selectedSegmentIndex == 1 && editingMine {
            host.onCommand?(["cmd": "delete-sticker", "id": it.id])
            return
        }
        var cmd: [String: Any] = ["cmd": "place-sticker"]
        switch tabs.selectedSegmentIndex {
        case 0: cmd["builtin"] = it.id
        case 1: cmd["fileId"] = it.fileId ?? ""
        default:
            guard let g = it.giphy else { return }
            cmd["giphy"] = ["url": g["url"] as? String ?? "", "title": it.name, "w": num(g["w"], 240), "h": num(g["h"], 180)]
        }
        host.placeAtVisibleCentre(&cmd)
        host.onCommand?(cmd)
        dismiss(animated: true)
    }

    private func addMine() {
        var c = PHPickerConfiguration(photoLibrary: .shared())
        c.filter = .images
        c.selectionLimit = 10
        let p = PHPickerViewController(configuration: c)
        p.delegate = self
        present(p, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        for r in results {
            let ip = r.itemProvider
            // keep GIFs animated: load the file itself, not a still picture
            let type = ip.hasItemConformingToTypeIdentifier("com.compuserve.gif") ? "com.compuserve.gif" : (ip.registeredTypeIdentifiers.first { $0.hasPrefix("public.") && $0 != "public.image" } ?? "public.image")
            ip.loadDataRepresentation(forTypeIdentifier: type) { [weak self] data, _ in
                guard let data = data else { return }
                let mime = type == "com.compuserve.gif" ? "image/gif" : type == "public.png" ? "image/png" : type == "public.heic" ? "image/heic" : "image/jpeg"
                DispatchQueue.main.async {
                    self?.host?.onCommand?(["cmd": "store-file", "reqId": newId(), "data": data.base64EncodedString(), "name": ip.suggestedName ?? "Sticker", "type": mime, "sticker": true])
                }
            }
        }
    }
}

extension StickerPanelController: UICollectionViewDelegateFlowLayout {}

// MARK: host plumbing

extension EditorViewController {
    /// the picture file of an item (crop, GIFs)
    func requestImageFile(_ fileId: String, _ done: @escaping (Data, String) -> Void) {
        // already on the iPad: read here, no trip through the web app
        if FileManager.default.fileExists(atPath: Gif.diskURL(fileId).path) {
            DispatchQueue.global(qos: .userInitiated).async {
                let data = try? Data(contentsOf: Gif.diskURL(fileId))
                DispatchQueue.main.async { if let d = data { done(d, "") } }
            }
            return
        }
        // the web app copies pictures one at a time, in pieces, into the picture files; asked again only
        // when nothing came for a whole minute (asking every few seconds piled up copies of big photos)
        let stale = Date().timeIntervalSince(fileAskedAt[fileId] ?? .distantPast) > 60
        let first = fileWaiters[fileId] == nil || stale
        fileWaiters[fileId, default: []].append(done)
        if first {
            fileAskedAt[fileId] = Date()
            onCommand?(["cmd": "image-file", "fileId": fileId])
        }
    }

    func applyPictureExtras(_ d: [String: Any]) {
        if let f = d["imageFile"] as? [String: Any], let id = f["fileId"] as? String {
            let waiters = fileWaiters.removeValue(forKey: id) ?? []
            if f["onDisk"] as? Bool == true {
                // copied into the picture files: read it from there
                DispatchQueue.global(qos: .userInitiated).async {
                    guard let data = try? Data(contentsOf: Gif.diskURL(id)) else { return }
                    DispatchQueue.main.async { waiters.forEach { $0(data, f["type"] as? String ?? "") } }
                }
            } else if let b64 = f["b64"] as? String {
                DispatchQueue.global(qos: .userInitiated).async {
                    guard let data = Data(base64Encoded: b64) else { return }
                    DispatchQueue.main.async { waiters.forEach { $0(data, f["type"] as? String ?? "") } }
                }
            }
        }
        if let s = d["stored"] as? [String: Any], let req = s["reqId"] as? String, let w = storeWaiters.removeValue(forKey: req), let id = s["fileId"] as? String {
            w(id, num(s["width"], 400), num(s["height"], 300))
        }
        if let t = d["toast"] as? String { showToast(t) }
        if let id = d["openDoc"] as? String, id != config.docId { close("open:" + id) }
        if let inc = d["incoming"] as? [String: Any] { showIncoming(inc) }
        if d["stickers"] != nil || d["stickerPacks"] != nil || d["giphy"] != nil { stickerPanel?.handle(d) }
    }

    func openStickers() {
        let p = StickerPanelController(host: self)
        stickerPanel = p
        present(p, animated: true)
    }

    func openPhotoStrip(from b: UIView) {
        let p = PhotoStripController(host: self)
        p.popoverPresentationController?.sourceView = b
        p.popoverPresentationController?.sourceRect = b.bounds
        present(p, animated: true)
    }

    /// the middle of what you see on the current page
    func placeAtVisibleCentre(_ cmd: inout [String: Any]) {
        guard pageViews.indices.contains(currentPage) else { return }
        let page = pageViews[currentPage]
        let visible = scroll.convert(scroll.bounds, to: page).intersection(page.bounds)
        let c = visible.isNull ? CGPoint(x: page.bounds.midX, y: page.bounds.midY) : CGPoint(x: visible.midX, y: visible.midY)
        cmd["ownerId"] = page.page.ownerId
        cmd["x"] = Double(c.x)
        cmd["y"] = Double(c.y)
    }

    func openCrop(_ o: EdObject) {
        guard let fid = o.data["fileId"] as? String else { showToast("This picture can't be cropped"); return }
        clearSelection()
        // the picture already on the page: opens at once (no wait for the file)
        let have = Gif.stills[fid] ?? Gif.cache[fid]?.0.first
        if let cg = have {
            present(CropController(host: self, object: model.objects[o.id] ?? o, image: UIImage(cgImage: cg)), animated: true)
            return
        }
        var opened = false
        onCommand?(["cmd": "image-file", "fileId": fid]) // asked again: an earlier ask may have gone unanswered
        requestImageFile(fid) { [weak self] data, _ in
            guard let self = self, !opened, let img = UIImage(data: data) else { return }
            opened = true
            self.present(CropController(host: self, object: self.model.objects[o.id] ?? o, image: img), animated: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            if !opened { opened = true; self?.showToast("Couldn't open this picture to crop") }
        }
    }

    /// ItemMenus.tsx applyCrop: keep the visible content where it was
    func applyCrop(_ id: String, crop: CGRect?, clip: [Double]?, shape: String?, round: Double?) {
        guard var o = model.objects[id] else { return }
        let d = o.data
        let nw = num(d["naturalWidth"], 1), nh = num(d["naturalHeight"], 1)
        let cur = (d["crop"] as? [String: Any]).map { CGRect(x: num($0["x"]), y: num($0["y"]), width: num($0["width"]), height: num($0["height"])) } ?? CGRect(x: 0, y: 0, width: nw, height: nh)
        let next = crop ?? CGRect(x: 0, y: 0, width: nw, height: nh)
        let sx = o.width / Double(cur.width), sy = o.height / Double(cur.height)
        o.x += Double(next.minX - cur.minX) * sx
        o.y += Double(next.minY - cur.minY) * sy
        o.width = Double(next.width) * sx
        o.height = Double(next.height) * sy
        o = o.updatingData { data in
            if let c = crop { data["crop"] = ["x": Double(c.minX), "y": Double(c.minY), "width": Double(c.width), "height": Double(c.height)] } else { data.removeValue(forKey: "crop") }
            if crop != nil, let cl = clip { data["clip"] = cl } else { data.removeValue(forKey: "clip") }
            if crop != nil, clip != nil, let s = shape { data["clipShape"] = s } else { data.removeValue(forKey: "clipShape") }
            if crop != nil, clip != nil, shape == "rounded", let r = round { data["clipRound"] = r } else { data.removeValue(forKey: "clipRound") }
        }
        o.touch()
        model.commit([(id, o)])
    }

    /// Replace: a new picture in the same place, same width, its own proportions
    func replaceImage(_ o: EdObject) {
        replaceTarget = o.id
        pickPhoto()
    }

    func finishReplace(_ img: UIImage, name: String) -> Bool {
        guard let id = replaceTarget else { return false }
        replaceTarget = nil
        let maxSide: CGFloat = 2400
        let k = min(1, maxSide / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * k, height: img.size.height * k)
        let scaled = k < 1 ? UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) } : img
        guard let data = scaled.jpegData(compressionQuality: 0.88) else { return true }
        let req = newId()
        storeWaiters[req] = { [weak self] fileId, w, h in
            guard let self = self, var o = self.model.objects[id] else { return }
            o.height = o.width * h / max(1, w)
            o = o.updatingData { d in
                d["fileId"] = fileId
                d["naturalWidth"] = w
                d["naturalHeight"] = h
                d.removeValue(forKey: "crop")
                d.removeValue(forKey: "clip")
                d.removeValue(forKey: "clipShape")
                d.removeValue(forKey: "clipRound")
            }
            o.touch()
            self.model.commit([(id, o)])
        }
        onCommand?(["cmd": "store-file", "reqId": req, "data": data.base64EncodedString(), "name": name, "type": "image/jpeg"])
        return true
    }
}


/// decoded pictures in memory up to a budget in bytes: the least recently used go first, and all of them when
/// iOS says memory is short. A picture let go is fetched again (from the iPad's own copy) when its page shows.
final class PictureMemo<V> {
    private var items: [String: (v: V, cost: Int)] = [:]
    private var order: [String] = []
    private var total = 0
    private let budget: Int
    private let costOf: (V) -> Int
    private var token: NSObjectProtocol?

    init(budget: Int, cost: @escaping (V) -> Int) {
        self.budget = budget
        costOf = cost
        token = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            self?.removeAll()
        }
    }

    var keys: [String] { Array(items.keys) }

    subscript(k: String) -> V? {
        get {
            guard let x = items[k] else { return nil }
            if order.last != k, let i = order.firstIndex(of: k) { order.remove(at: i); order.append(k) }
            return x.v
        }
        set {
            remove(k)
            guard let v = newValue else { return }
            let c = costOf(v)
            items[k] = (v, c)
            order.append(k)
            total += c
            while total > budget, order.count > 1 { remove(order[0]) }
        }
    }

    func remove(_ k: String) {
        guard let x = items.removeValue(forKey: k) else { return }
        total -= x.cost
        if let i = order.firstIndex(of: k) { order.remove(at: i) }
        // asked again when a page needs it
        Gif.asked.remove(k)
    }

    func removeAll() {
        for k in keys { remove(k) }
    }
}
