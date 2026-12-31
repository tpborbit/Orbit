import UIKit
import Vision

/// "My handwriting": the letters written once in a grid (Settings › My handwriting), used by the Text tool to write
/// typed text as real ink. Contract: docs/handwriting.md. The record lives in the web app's db (synced, backed up);
/// the grid edits a copy here and saves it back whole (`handwritingSave`), a moment after each letter.
enum HandwritingKeys {
    struct Tab { let id: String; let name: String; let keys: [String] }

    static let thaiMarks: Set<String> = ["ั", "ิ", "ี", "ึ", "ื", "ุ", "ู", "็", "่", "้", "๊", "๋", "์", "ํ"]
    static let belowMarks: Set<String> = ["ุ", "ู"]
    static let toneMarks: Set<String> = ["่", "้", "๊", "๋", "์"]

    static let tabs: [Tab] = {
        let lower = (UnicodeScalar("a").value...UnicodeScalar("z").value).map { String(UnicodeScalar($0)!) }
        let en = lower + lower.map { $0.uppercased() }
        // the same lists as the web app's (src/features/handwriting/testHand.ts), so the counts agree
        var th = "กขฃคฅฆงจฉชซฌญฎฏฐฑฒณดตถทธนบปผฝพฟภมยรลวศษสหฬอฮ".map { String($0) }
        th += "ะาเแโใไๅฤฦฯๆ".map { String($0) }
        th += ["\u{0E31}", "\u{0E34}", "\u{0E35}", "\u{0E36}", "\u{0E37}", "\u{0E47}", "\u{0E4D}", "\u{0E48}", "\u{0E49}", "\u{0E4A}", "\u{0E4B}", "\u{0E4C}", "\u{0E38}", "\u{0E39}"]
        th += "๐๑๒๓๔๕๖๗๘๙".map { String($0) }
        th += ["ญ.nofoot", "ฐ.nofoot"]
        let num = "0123456789".map { String($0) } + ".,!?()-:;/%+=\'\"&@#*_[]<>".map { String($0) } + ["…", "–"]
        return [Tab(id: "en", name: "English", keys: en), Tab(id: "th", name: "ไทย", keys: th), Tab(id: "num", name: "Numbers & symbols", keys: num)]
    }()

    static var total: Int { tabs.reduce(0) { $0 + $1.keys.count } }
    static func isMark(_ k: String) -> Bool { thaiMarks.contains(k) }
    static func isThai(_ k: String) -> Bool { tabs[1].keys.contains(k) }
    /// what the tile / the writing box shows faintly
    static func ghost(_ k: String) -> String {
        if k.hasSuffix(".nofoot") { return String(k.prefix(1)) }
        return k
    }
    /// the name used in messages ("h", "ี", "ญ without its foot")
    static func spoken(_ k: String) -> String {
        if k.hasSuffix(".nofoot") { return "\(k.prefix(1)) without its foot" }
        if isMark(k) { return "◌" + k }
        return k
    }
    /// letters the recogniser can sensibly check
    static func checkable(_ k: String) -> Bool {
        guard k.count == 1, let s = k.unicodeScalars.first else { return false }
        return CharacterSet.alphanumerics.contains(s) && !isMark(k)
    }
}

/// glyph geometry in the writing box (docs/handwriting.md): em = box height / 1.3, baseline at 72 % of the height
enum HandwritingBox {
    static func em(_ h: CGFloat) -> CGFloat { h / 1.3 }
    static func baseline(_ h: CGFloat) -> CGFloat { h * 0.72 }
    /// the left guide (where letters start) as a share of the box width
    static let left: CGFloat = 0.18

    /// a glyph's strokes as a path, drawn in a box of `size`, centred (at its proper size: `fit`)
    static func path(_ raw: [String: Any], key: String, in size: CGSize, em fixed: CGFloat? = nil) -> CGPath {
        let p = CGMutablePath()
        let em = fixed ?? em(size.height), base = baseline(size.height)
        let g = fit(raw, key: key)
        let all = strokes(g)
        let ink = inkOf(all)
        let x0 = ink.isNull ? size.width / 2 : size.width / 2 - ink.midX * em
        for v in all where v.count >= 3 {
            p.move(to: CGPoint(x: x0 + v[0] * em, y: base + v[1] * em))
            var i = 3
            if v.count == 3 { p.addLine(to: CGPoint(x: x0 + v[0] * em + 0.5, y: base + v[1] * em)) }
            while i + 2 < v.count { p.addLine(to: CGPoint(x: x0 + v[i] * em, y: base + v[i + 1] * em)); i += 3 }
        }
        return p
    }

    private static func strokes(_ g: [String: Any]) -> [[CGFloat]] {
        (g["strokes"] as? [[Any]] ?? []).map { s in s.map { CGFloat(num($0)) } }
    }

    static func inkOf(_ all: [[CGFloat]]) -> CGRect {
        var a = CGPoint(x: CGFloat.infinity, y: CGFloat.infinity), b = CGPoint(x: -CGFloat.infinity, y: -CGFloat.infinity)
        for s in all {
            var i = 0
            while i + 1 < s.count {
                a.x = min(a.x, s[i]); b.x = max(b.x, s[i])
                a.y = min(a.y, s[i + 1]); b.y = max(b.y, s[i + 1])
                i += 3
            }
        }
        return a.x <= b.x ? CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y) : .null
    }

    // the same measures as the web app's engine (src/features/handwriting/engine.ts: properSize, tidyMark, fitGlyph)
    private static let markHeight: [String: CGFloat] = ["\u{0E31}": 0.2, "\u{0E34}": 0.16, "\u{0E35}": 0.18, "\u{0E36}": 0.18, "\u{0E37}": 0.19, "\u{0E47}": 0.2, "\u{0E4D}": 0.13,
                                                        "\u{0E48}": 0.15, "\u{0E49}": 0.17, "\u{0E4A}": 0.18, "\u{0E4B}": 0.18, "\u{0E4C}": 0.2, "\u{0E38}": 0.2, "\u{0E39}": 0.22]
    /// where a letter's ink should start and end (em; baseline 0, up is negative)
    static func properSize(_ key: String) -> (CGFloat, CGFloat)? {
        if let h = markHeight[key] { return (-h, 0) }
        let c = key.replacingOccurrences(of: ".nofoot", with: "")
        guard c.count == 1 else { return nil }
        if "bdfhklABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".contains(c) { return (-0.72, 0) }
        if "acemnorsuvwxz".contains(c) { return (-0.48, 0) }
        if "gpqy".contains(c) { return (-0.48, 0.28) }
        if c == "t" || c == "i" { return (-0.66, 0) }
        if c == "j" { return (-0.66, 0.28) }
        if "ปฝฟฬ".contains(c) { return (-0.76, 0) }
        if "ญฐฎฏฤฦ".contains(c) { return (-0.54, key.hasSuffix(".nofoot") ? 0 : 0.24) }
        if "โใไ".contains(c) { return (-0.82, 0) }
        if "กขฃคฅฆงจฉชซฌฑฒณดตถทธนบผพภมยรลวศษสหอฮะาเแ".contains(c) { return (-0.54, 0) }
        return nil
    }

    /// the letter measured from its top to its bottom and brought to its proper size and place on the line; a ก
    /// written along with a vowel or tone mark is left out
    static func fit(_ g: [String: Any], key: String) -> [String: Any] {
        let mark = HandwritingKeys.isMark(key), below = HandwritingKeys.belowMarks.contains(key)
        var all = strokes(g)
        if mark || key.hasSuffix(".nofoot") {
            let keep = all.filter { s in
                let mid = inkOf([s]).midY
                return mark ? (below ? mid > -0.05 : mid < -0.42) : mid < 0.06
            }
            if !keep.isEmpty { all = keep }
        }
        var adv = CGFloat(num(g["advance"], 0.6))
        let ink = inkOf(all)
        if !ink.isNull, ink.height > 0.03, let want = properSize(key) {
            let room: CGFloat = mark ? 0.2 : 0.08
            let full = (want.1 - want.0) / ink.height
            let k: CGFloat = full > 1 + room ? full / (1 + room) : (full < 1 - room ? full / (1 - room) : 1)
            // a mark keeps its place in its band; a letter goes back on the line
            let low = mark ? (below ? ink.minY + ink.height * k : ink.maxY) : min(max(ink.maxY * k, want.1 - 0.05), want.1 + 0.05)
            all = all.map { s in
                var o = s
                var i = 0
                while i + 1 < o.count {
                    o[i] = ink.minX + (o[i] - ink.minX) * k
                    o[i + 1] = low + (o[i + 1] - ink.maxY) * k
                    i += 3
                }
                return o
            }
            if !mark { adv += ink.width * (k - 1) }
        }
        return ["advance": Double(adv), "strokes": all.map { s in s.map { Double($0) } }]
    }

    /// the letter's shape in `font`, centred on x = 0 with its baseline at y = 0. A vowel or tone mark is alone
    /// (set on a ก so it gets its place, the ก left out); "without its foot" stops at the baseline.
    static func ghostPath(_ key: String, font: UIFont) -> CGPath {
        let mark = HandwritingKeys.isMark(key)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: mark ? "ก" + key : HandwritingKeys.ghost(key), attributes: [.font: font]))
        let p = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let n = CTRunGetGlyphCount(run)
            guard n > 0, let any = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] else { continue }
            let f = any as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: n), spots = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &spots)
            var ch: [UniChar] = [0x0E01], ka: [CGGlyph] = [0]
            CTFontGetGlyphsForCharacters(f, &ch, &ka, 1)
            for i in 0..<n where !(mark && glyphs[i] == ka[0]) {
                var t = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: spots[i].x, ty: -spots[i].y)
                if let q = CTFontCreatePathForGlyph(f, glyphs[i], &t) { p.addPath(q) }
            }
        }
        var out: CGPath = p
        if key.hasSuffix(".nofoot"), #available(iOS 16.0, *) {
            out = p.intersection(CGPath(rect: CGRect(x: -2000, y: -4000, width: 6000, height: 4000 + font.pointSize * 0.03), transform: nil))
        }
        let b = out.boundingBoxOfPath
        guard !b.isNull, !b.isEmpty else { return out }
        var t = CGAffineTransform(translationX: -b.midX, y: 0)
        return out.copy(using: &t) ?? out
    }
}

// MARK: the writing box

/// a box for one letter: guide lines (tall letters, x-height, baseline, tails; Thai: four bands), the letter faintly,
/// and the Pencil's ink. Finger writes too (the simulator, and people without a Pencil).
/// claims a touch on the writing box from its very first moment, so nothing else (the sheet's drag, a scroll)
/// can take the pen away; the box still gets every touch itself (touchesBegan/Moved…)
final class PenHoldGesture: UIGestureRecognizer {
    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }
    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent) { state = state == .possible ? .began : .changed }
    override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent) { state = .changed }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent) { state = .ended }
    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent) { state = .cancelled }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { true }
}

final class HandwritingPad: UIView {
    var key = "a" { didSet { setNeedsDisplay(); clear() } }
    var theme = ShellTheme() { didSet { ink.strokeColor = theme.text.cgColor; setNeedsDisplay() } }
    /// the letter's current version (drawn grey while nothing new is written)
    var existing: [String: Any]? { didSet { drawExisting() } }
    /// strokes in box points: [x, y, force 0…1]
    private(set) var strokes: [[CGFloat]] = []
    private var cur: [CGFloat] = []
    private let ink = CAShapeLayer()
    private let old = CAShapeLayer()
    var onPause: (() -> Void)?
    var onStart: (() -> Void)?
    private var pauseTimer: Timer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = false
        isOpaque = false
        // the pen keeps the touch: the sheet doesn't move while you write
        addGestureRecognizer(PenHoldGesture(target: nil, action: nil))
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        layer.borderWidth = 2
        for l in [old, ink] {
            l.fillColor = nil
            l.lineCap = .round
            l.lineJoin = .round
            l.lineWidth = 3.4
            layer.addSublayer(l)
        }
        accessibilityIdentifier = "hw-pad"
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        ink.frame = bounds
        old.frame = bounds
        layer.borderColor = theme.accent.cgColor
        drawExisting()
        redrawInk()
    }

    /// XS: letters the size of ordinary notes, in a box that still leaves room for the hand
    var fixedEm: CGFloat? { didSet { if fixedEm != oldValue { ink.lineWidth = lineW; old.lineWidth = lineW; setNeedsLayout(); setNeedsDisplay() } } }
    private var lineW: CGFloat { fixedEm == nil ? 3.4 : 1.8 }
    var em: CGFloat { fixedEm ?? HandwritingBox.em(bounds.height) }
    var baseY: CGFloat { HandwritingBox.baseline(bounds.height) }
    var leftX: CGFloat { bounds.width * HandwritingBox.left }
    private var ghostFont: UIFont { UIFont.systemFont(ofSize: em * 0.98, weight: .light) }
    /// a whole line of words instead of one letter (Learn my spacing)
    var lineMode = false { didSet { setNeedsDisplay() } }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let w = bounds.width
        let line = { (y: CGFloat, color: UIColor, dashed: Bool, width: CGFloat) in
            ctx.saveGState()
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            if dashed { ctx.setLineDash(phase: 0, lengths: [6, 5]) }
            ctx.move(to: CGPoint(x: 14, y: y)); ctx.addLine(to: CGPoint(x: w - 14, y: y)); ctx.strokePath()
            ctx.restoreGState()
        }
        let guide = theme.accent.withAlphaComponent(0.35), faint = theme.text3
        let small: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: faint]
        if HandwritingKeys.isThai(key) {
            // four bands: tone marks, vowels above, the consonant, vowels below
            let bands: [(String, CGFloat, CGFloat, UIColor)] = [("tone", -0.93, -0.78, .systemRed), ("vowel above", -0.78, -0.6, .systemOrange),
                                                                ("consonant", -0.6, 0, .systemBlue), ("vowel below", 0, 0.28, .systemGreen)]
            for (name, a, b, c) in bands {
                let r = CGRect(x: 10, y: baseY + a * em, width: w - 20, height: (b - a) * em).insetBy(dx: 0, dy: 1.5)
                ctx.saveGState()
                ctx.setStrokeColor(c.withAlphaComponent(0.35).cgColor)
                ctx.setLineDash(phase: 0, lengths: [5, 4])
                ctx.stroke(r)
                ctx.restoreGState()
                if fixedEm == nil { (name as NSString).draw(at: CGPoint(x: 16, y: r.minY + 2), withAttributes: small) }
            }
            line(baseY, theme.accent.withAlphaComponent(0.6), false, 1.5)
        } else {
            line(baseY - 0.72 * em, guide, true, 1)
            line(baseY - 0.48 * em, guide.withAlphaComponent(0.18), true, 1)
            line(baseY, theme.accent.withAlphaComponent(0.6), false, 1.5)
            line(baseY + 0.28 * em, guide, true, 1)
            // no room for the names between lines this close
            if fixedEm == nil {
            ("tall letters" as NSString).draw(at: CGPoint(x: 18, y: baseY - 0.72 * em - 14), withAttributes: small)
            let blue: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: theme.accentText]
            ("baseline" as NSString).draw(at: CGPoint(x: 18, y: baseY - 14), withAttributes: blue)
            ("tails (g, p, y)" as NSString).draw(at: CGPoint(x: 18, y: baseY + 0.28 * em - 14), withAttributes: small)
            }
        }
        // the letter, faintly, sitting on the baseline (a vowel or tone mark on its own, in the middle)
        guard !lineMode, strokes.isEmpty, existing == nil else { return }
        ctx.saveGState()
        ctx.translateBy(x: w / 2, y: baseY)
        ctx.addPath(HandwritingBox.ghostPath(key, font: ghostFont))
        ctx.setFillColor(theme.text.withAlphaComponent(0.13).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawExisting() {
        old.strokeColor = theme.text.withAlphaComponent(0.3).cgColor
        guard let g = existing, bounds.width > 0 else { old.path = nil; return }
        old.path = HandwritingBox.path(g, key: key, in: bounds.size, em: em)
        setNeedsDisplay()
    }

    func clear() {
        strokes = []
        cur = []
        redrawInk()
        setNeedsDisplay()
    }

    /// strokes written programmatically (the self-test)
    func write(_ s: [[CGFloat]]) {
        strokes += s
        redrawInk()
        setNeedsDisplay()
    }

    private func redrawInk() {
        let p = CGMutablePath()
        for s in strokes + (cur.isEmpty ? [] : [cur]) where s.count >= 3 {
            p.move(to: CGPoint(x: s[0], y: s[1]))
            if s.count == 3 { p.addLine(to: CGPoint(x: s[0] + 0.5, y: s[1])) }
            var i = 3
            while i + 2 < s.count {
                // smooth: through the midpoints
                let a = CGPoint(x: s[i - 3], y: s[i - 2]), b = CGPoint(x: s[i], y: s[i + 1])
                p.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
                i += 3
            }
            if s.count >= 6 { p.addLine(to: CGPoint(x: s[s.count - 3], y: s[s.count - 2])) }
        }
        ink.path = p
        old.isHidden = !strokes.isEmpty || !cur.isEmpty
    }

    private func add(_ t: UITouch) {
        let pt = t.preciseLocation(in: self)
        let f = t.type == .pencil && t.maximumPossibleForce > 0 ? min(1, t.force / max(1, t.maximumPossibleForce) * 1.6) : 0.5
        cur += [pt.x, pt.y, f]
    }

    /// only the Apple Pencil writes here (a resting hand or finger never makes a mark), unless Settings ›
    /// Pencil & touch is "Finger draws too"
    static var fingerWrites: Bool { OrbitDevice.inputMode(OrbitShell.state.setting("inputMode", "pencil-write-finger-nav")) == "finger-draw" }
    private var writing = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        writing = t.type == .pencil || HandwritingPad.fingerWrites
        guard writing else { return }
        pauseTimer?.invalidate()
        if strokes.isEmpty { onStart?() }
        cur = []
        add(t)
        redrawInk()
        setNeedsDisplay()
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard writing, let t = touches.first else { return }
        for c in event?.coalescedTouches(for: t) ?? [t] { add(c) }
        redrawInk()
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard writing else { return }
        writing = false
        if !cur.isEmpty { strokes.append(cur) }
        cur = []
        redrawInk()
        // a short pause after the last stroke: the letter is done (multi-stroke letters have time between strokes)
        pauseTimer?.invalidate()
        pauseTimer = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: false) { [weak self] _ in self?.onPause?() }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { writing = false; cur = []; redrawInk() }
    func stopTimer() { pauseTimer?.invalidate() }

    /// the written strokes as a glyph in em units (docs/handwriting.md)
    func glyph() -> [String: Any]? {
        guard !strokes.isEmpty, bounds.height > 0 else { return nil }
        let e = em, b = baseY
        let mark = HandwritingKeys.isMark(key)
        let xs = strokes.flatMap { s in stride(from: 0, to: s.count, by: 3).map { s[$0] } }
        let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
        let ox: CGFloat = mark ? maxX : minX - 0.04 * e
        func r(_ v: CGFloat) -> Double { (Double(v) * 1000).rounded() / 1000 }
        let out = strokes.map { s -> [Double] in
            var o: [Double] = []
            var i = 0
            while i + 2 < s.count { o += [r((s[i] - ox) / e), r((s[i + 1] - b) / e), r(s[i + 2])]; i += 3 }
            return o
        }
        let adv = mark ? 0 : r((maxX - minX) / e + 0.16)
        return ["strokes": out, "advance": adv]
    }

    /// the ink as a picture for the recogniser (black on white)
    func image() -> UIImage? {
        guard !strokes.isEmpty else { return nil }
        if fixedEm != nil, !lineMode, let p = ink.path {
            // written small: only the letter, enlarged, or the recogniser misses it
            let b = p.boundingBoxOfPath
            let k = min(8, 150 / max(b.width, b.height, 4))
            let size = CGSize(width: b.width * k + 100, height: b.height * k + 100)
            return UIGraphicsImageRenderer(size: size).image { c in
                UIColor.white.setFill(); c.fill(CGRect(origin: .zero, size: size))
                c.cgContext.translateBy(x: 50 - b.minX * k, y: 50 - b.minY * k)
                c.cgContext.scaleBy(x: k, y: k)
                c.cgContext.setStrokeColor(UIColor.black.cgColor)
                c.cgContext.setLineWidth(6 / k); c.cgContext.setLineCap(.round); c.cgContext.setLineJoin(.round)
                c.cgContext.addPath(p); c.cgContext.strokePath()
            }
        }
        let r = UIGraphicsImageRenderer(size: bounds.size)
        return r.image { c in
            UIColor.white.setFill(); c.fill(bounds)
            c.cgContext.setStrokeColor(UIColor.black.cgColor)
            c.cgContext.setLineWidth(5); c.cgContext.setLineCap(.round); c.cgContext.setLineJoin(.round)
            if let p = ink.path { c.cgContext.addPath(p); c.cgContext.strokePath() }
        }
    }
}

// MARK: a tile in the grid

final class HandwritingTile: UICollectionViewCell {
    static let id = "hw-tile"
    private let ghost = CAShapeLayer()
    private let shape = CAShapeLayer()
    private let tick = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
    private let count = UILabel()
    private let dash = CAShapeLayer()
    private var glyph: [String: Any]?
    private var key = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 10
        contentView.layer.cornerCurve = .continuous
        contentView.layer.borderWidth = 1.5
        contentView.layer.addSublayer(ghost)
        dash.lineDashPattern = [4, 3]
        dash.lineWidth = 1
        contentView.layer.addSublayer(dash)
        shape.fillColor = nil
        shape.lineWidth = 1.8
        shape.lineCap = .round
        shape.lineJoin = .round
        contentView.layer.addSublayer(shape)
        count.font = .systemFont(ofSize: 10, weight: .semibold)
        count.textAlignment = .right
        contentView.addSubview(count)
        addSubview(tick)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(key: String, versions: [[String: Any]], selected: Bool, theme t: ShellTheme) {
        self.key = key
        glyph = versions.first
        // written: only your ink (the printed letter behind it made it hard to see)
        ghost.fillColor = t.text.withAlphaComponent(glyph == nil ? 0.24 : 0).cgColor
        contentView.backgroundColor = selected ? t.accentSoft : (glyph == nil ? t.hover : t.panel)
        contentView.layer.borderColor = (selected ? t.accent : t.separator).cgColor
        contentView.layer.borderWidth = selected ? 2 : 1.5
        shape.strokeColor = t.text.cgColor
        dash.strokeColor = t.text3.cgColor
        tick.tintColor = t.accent
        tick.isHidden = glyph == nil
        count.text = versions.count > 1 ? "×\(versions.count)" : nil
        count.textColor = t.text2
        accessibilityLabel = "\(HandwritingKeys.spoken(key))\(glyph == nil ? "" : ", written")"
        accessibilityIdentifier = "hw-tile-\(key)"
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        let em = HandwritingBox.em(b.height), base = HandwritingBox.baseline(b.height)
        var at = CGAffineTransform(translationX: b.width / 2, y: base)
        ghost.path = HandwritingBox.ghostPath(key, font: .systemFont(ofSize: em * 0.9, weight: .light)).copy(using: &at)
        let dp = CGMutablePath()
        dp.move(to: CGPoint(x: 6, y: base)); dp.addLine(to: CGPoint(x: b.width - 6, y: base))
        dash.path = dp
        shape.path = glyph.map { HandwritingBox.path($0, key: key, in: b.size) }
        count.frame = CGRect(x: 0, y: b.height - 15, width: b.width - 5, height: 12)
        tick.frame = CGRect(x: bounds.width - 13, y: -7, width: 20, height: 20)
    }
}

// MARK: the grid sheet

final class ShellHandwritingGrid: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    static weak var shown: ShellHandwritingGrid?

    private var hw: [String: Any]
    private var loaded: Bool
    private var curTab = 0
    private var keyIndex = 0
    /// which version of the letter is in the box (0…2): writing changes only that one, or adds it when it's new
    private var version = 0
    /// chosen with the picker: stay on this letter after writing, to see it
    private var picked = false
    private let versionPicker = UISegmentedControl(items: ["1", "2", "3"])
    private let theme: ShellTheme
    private let nameButton = UIButton(type: .system)
    private let progressLabel = UILabel()
    private let doneButton = UIButton(type: .system)
    private let moreButton = UIButton(type: .system)
    private let seg = UISegmentedControl(items: HandwritingKeys.tabs.map { $0.name })
    private var tiles: UICollectionView!
    private let caption = UILabel()
    /// the writing box's size: small is easier for some letters; letters are kept in em, so any size gives the same font
    private let boxSize = UISegmentedControl(items: ["XS", "S", "M", "L"])
    static let boxKey = "orbit-hw-box-size"
    /// XS: about the size of handwriting in a notebook
    static let smallEm: CGFloat = 28
    private func applyBoxSize() { pad.fixedEm = boxSize.selectedSegmentIndex == 0 ? ShellHandwritingGrid.smallEm : nil }
    let pad = HandwritingPad()
    private let clearButton = UIButton(type: .system)
    private let anotherButton = UIButton(type: .system)
    private let advanceButton = UIButton(type: .system)
    private let status = UILabel()
    private var saveTimer: Timer?
    /// something changed since the last save (an untouched new handwriting is never saved)
    private var dirty = false

    /// a new handwriting, or one from the list (its glyphs come from the web app)
    init(id: String?, name: String? = nil, theme: ShellTheme) {
        self.theme = theme
        if let id = id {
            hw = ["id": id, "name": name ?? "My handwriting", "glyphs": [String: Any]()]
            loaded = false
        } else {
            let now = ShellHandwritingGrid.now()
            let n = (OrbitShell.state.raw["handwritings"] as? [[String: Any]] ?? []).count
            hw = ["id": UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(16).description,
                  "name": n == 0 ? "My handwriting" : "Handwriting \(n + 1)", "glyphs": [String: Any](), "createdAt": now, "updatedAt": now]
            loaded = true
        }
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
        // writing letters: the sheet stays put (no drag, no swipe down to close; Done closes it)
        isModalInPresentation = true
        if let sheet = sheetPresentationController { sheet.detents = [.large()]; sheet.prefersGrabberVisible = false }
    }
    required init?(coder: NSCoder) { fatalError() }

    static func now() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: Date())
    }

    var hwId: String { hw.str("id") }
    private var glyphs: [String: [[String: Any]]] {
        get { (hw["glyphs"] as? [String: Any] ?? [:]).compactMapValues { $0 as? [[String: Any]] } }
        set { hw["glyphs"] = newValue }
    }
    private var keys: [String] { HandwritingKeys.tabs[curTab].keys }
    var currentKey: String { keys.indices.contains(keyIndex) ? keys[keyIndex] : keys.first ?? "a" }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        holdSheetStill()
    }

    /// as the signature pad: the sheet's own drag gestures off while it's open, so writing never moves it
    /// (again after every layout: the sheet can put its drag back when its size or the box size changes)
    func holdSheetStill() {
        var v: UIView? = view
        let container = presentationController?.containerView
        while let x = v {
            x.gestureRecognizers?.filter { $0 is UIPanGestureRecognizer && $0.isEnabled && !($0.view is UIScrollView) }.forEach { $0.isEnabled = false }
            if x === container { break }
            v = x.superview
        }
        container?.gestureRecognizers?.filter { $0 is UIPanGestureRecognizer && $0.isEnabled }.forEach { $0.isEnabled = false }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        ShellHandwritingGrid.shown = self
        let t = theme
        view.backgroundColor = t.paper ? t.bg : t.panel
        view.accessibilityIdentifier = "hw-grid"
        nameButton.titleLabel?.font = t.font(19, .semibold)
        nameButton.setTitleColor(t.text, for: .normal)
        nameButton.addAction(UIAction { [weak self] _ in self?.rename() }, for: .touchUpInside)
        progressLabel.font = t.font(14)
        progressLabel.textColor = t.text2
        doneButton.accessibilityIdentifier = "hw-done"
        doneButton.setTitle("Done", for: .normal)
        doneButton.titleLabel?.font = t.font(17, .semibold)
        doneButton.tintColor = t.accentText
        doneButton.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)
        moreButton.setImage(UIImage(systemName: "ellipsis.circle"), for: .normal)
        moreButton.tintColor = t.accentText
        moreButton.showsMenuAsPrimaryAction = true
        moreButton.menu = UIMenu(children: [
            UIAction(title: "Rename", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.rename() },
            UIAction(title: "Use in the Text tool", image: UIImage(systemName: "textformat")) { [weak self] _ in
                guard let self = self else { return }
                ShellHandwriting.setDefault(self.hwId)
            },
            UIAction(title: "Delete handwriting", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.askDelete() },
        ])
        seg.selectedSegmentIndex = 0
        seg.selectedSegmentTintColor = t.paper ? t.panel : nil
        seg.setTitleTextAttributes([.font: t.font(14, .semibold), .foregroundColor: t.text], for: .selected)
        seg.setTitleTextAttributes([.font: t.font(14), .foregroundColor: t.text2], for: .normal)
        seg.accessibilityIdentifier = "hw-tabs"
        seg.addAction(UIAction { [weak self] _ in self?.choose(tab: self?.seg.selectedSegmentIndex ?? 0) }, for: .valueChanged)
        let lay = UICollectionViewFlowLayout()
        lay.minimumInteritemSpacing = 8
        lay.minimumLineSpacing = 10
        lay.sectionInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 8)
        tiles = UICollectionView(frame: .zero, collectionViewLayout: lay)
        tiles.backgroundColor = .clear
        tiles.register(HandwritingTile.self, forCellWithReuseIdentifier: HandwritingTile.id)
        tiles.dataSource = self
        tiles.delegate = self
        tiles.accessibilityIdentifier = "hw-tiles"
        caption.font = .systemFont(ofSize: 12, weight: .semibold)
        caption.textColor = t.text2
        boxSize.selectedSegmentIndex = UserDefaults.standard.object(forKey: ShellHandwritingGrid.boxKey) as? Int ?? (UserDefaults.standard.object(forKey: "orbit-hw-box") as? Int).map { $0 + 1 } ?? 3
        applyBoxSize()
        // readable in every theme (it was white on light grey in Paper)
        boxSize.selectedSegmentTintColor = t.paper ? t.panel : nil
        boxSize.setTitleTextAttributes([.font: t.font(13, .semibold), .foregroundColor: t.text], for: .selected)
        boxSize.setTitleTextAttributes([.font: t.font(13), .foregroundColor: t.text2], for: .normal)
        boxSize.accessibilityIdentifier = "hw-box-size"
        boxSize.accessibilityLabel = "Writing box size"
        boxSize.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            UserDefaults.standard.set(self.boxSize.selectedSegmentIndex, forKey: ShellHandwritingGrid.boxKey)
            // what's half written was at the old size: start the letter again at the new one
            self.pad.clear()
            self.applyBoxSize()
            UIView.animate(withDuration: 0.2) { self.view.setNeedsLayout(); self.view.layoutIfNeeded() }
        }, for: .valueChanged)
        versionPicker.selectedSegmentTintColor = t.paper ? t.panel : nil
        versionPicker.setTitleTextAttributes([.font: t.font(13, .semibold), .foregroundColor: t.text], for: .selected)
        versionPicker.setTitleTextAttributes([.font: t.font(13), .foregroundColor: t.text2], for: .normal)
        versionPicker.setTitleTextAttributes([.font: t.font(13), .foregroundColor: t.text3], for: .disabled)
        versionPicker.accessibilityIdentifier = "hw-version"
        versionPicker.accessibilityLabel = "Version of this letter"
        versionPicker.addAction(UIAction { [weak self] _ in self?.choose(version: self?.versionPicker.selectedSegmentIndex ?? 0) }, for: .valueChanged)
        pad.theme = t
        pad.backgroundColor = t.dark ? UIColor(white: 0.12, alpha: 1) : .white
        pad.onPause = { [weak self] in self?.commitWriting(advance: self?.picked != true) }
        pad.onStart = { [weak self] in self?.status.text = nil; self?.clearButton.configuration?.title = "Clear" }
        status.font = t.font(13)
        status.textColor = t.text2
        status.numberOfLines = 2
        func style(_ b: UIButton, _ title: String, primary: Bool) {
            var c = primary ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
            c.title = title
            c.cornerStyle = t.rounded ? .capsule : .large
            c.baseBackgroundColor = primary ? t.accent : t.hover
            c.baseForegroundColor = primary ? t.onAccent : t.text
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = t.font(15, .semibold); return a }
            b.configuration = c
        }
        style(clearButton, "Clear", primary: false)
        style(anotherButton, "Write another", primary: false)
        style(advanceButton, "Next", primary: true)
        clearButton.accessibilityIdentifier = "hw-clear"
        anotherButton.accessibilityIdentifier = "hw-another"
        advanceButton.accessibilityIdentifier = "hw-next"
        clearButton.addAction(UIAction { [weak self] _ in self?.clearLetter() }, for: .touchUpInside)
        anotherButton.addAction(UIAction { [weak self] _ in self?.writeAnother() }, for: .touchUpInside)
        advanceButton.addAction(UIAction { [weak self] _ in self?.commitWriting(advance: true) }, for: .touchUpInside)
        [nameButton, progressLabel, doneButton, moreButton, seg, tiles, caption, versionPicker, boxSize, pad, clearButton, anotherButton, advanceButton, status].forEach { view.addSubview($0) }
        if !loaded { OrbitShell.command("handwritingGet", ["id": hwId]) }
        refresh()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pad.stopTimer()
        saveNow()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if view.window != nil { holdSheetStill() }
        let b = view.bounds, sa = view.safeAreaInsets
        let side: CGFloat = b.width > 700 ? 28 : 16
        let w = b.width - side * 2
        var y = sa.top + 16
        doneButton.sizeToFit()
        doneButton.frame = CGRect(x: b.width - side - doneButton.bounds.width, y: y, width: doneButton.bounds.width, height: 36)
        moreButton.frame = CGRect(x: doneButton.frame.minX - 44, y: y, width: 36, height: 36)
        nameButton.sizeToFit()
        progressLabel.sizeToFit()
        let tw = min(nameButton.bounds.width, w - 230) + 8 + progressLabel.bounds.width
        let tx = max(side, (b.width - tw) / 2)
        nameButton.frame = CGRect(x: tx, y: y, width: min(nameButton.bounds.width, w - 230), height: 36)
        progressLabel.frame = CGRect(x: nameButton.frame.maxX + 8, y: y + 9, width: progressLabel.bounds.width, height: 20)
        y += 46
        seg.frame = CGRect(x: side, y: y, width: w, height: 34)
        y += 42
        let buttonsH: CGFloat = 48
        let fullH = min(250, max(190, (b.height - y) * 0.36))
        let padH = fullH * [0.5, 0.5, 0.72, 1][max(0, min(3, boxSize.selectedSegmentIndex))]
        let bottom = b.height - sa.bottom - 12
        let buttonsY = bottom - buttonsH
        let padY = buttonsY - 10 - padH
        let capY = padY - 24
        // 8 wider, with 8 of inset: the last column's tick isn't cut off
        tiles.frame = CGRect(x: side, y: y, width: w + 8, height: max(80, capY - y - 10))
        caption.frame = CGRect(x: side, y: capY, width: w - 190 - 124, height: 18)
        versionPicker.frame = CGRect(x: side + w - 176 - 10 - 114, y: capY - 7, width: 114, height: 28)
        boxSize.frame = CGRect(x: side + w - 176, y: capY - 7, width: 176, height: 28)
        pad.frame = CGRect(x: side, y: padY, width: w, height: padH)
        pad.setNeedsDisplay()
        status.frame = CGRect(x: side, y: buttonsY - 2, width: 0, height: 0)
        let gap: CGFloat = 10
        let bw = (w - gap * 2) / 3.4
        clearButton.frame = CGRect(x: side, y: buttonsY, width: bw, height: buttonsH)
        anotherButton.frame = CGRect(x: clearButton.frame.maxX + gap, y: buttonsY, width: bw * 1.2, height: buttonsH)
        advanceButton.frame = CGRect(x: anotherButton.frame.maxX + gap, y: buttonsY, width: w - (anotherButton.frame.maxX + gap - side), height: buttonsH)
        // the recogniser's question sits over the pad's top edge
        status.frame = CGRect(x: side + 14, y: padY + 8, width: w - 28, height: 36)
        if let l = tiles.collectionViewLayout as? UICollectionViewFlowLayout {
            let cols = max(6, min(12, Int(w / 84)))
            let cw = floor((w - CGFloat(cols - 1) * 8) / CGFloat(cols))
            if l.itemSize.width != cw { l.itemSize = CGSize(width: cw, height: min(78, cw * 0.95)); l.invalidateLayout() }
        }
    }

    // MARK: data

    /// the record from the web app (kind "handwriting")
    func load(_ json: Any?) {
        var d: [String: Any]?
        if let s = json as? String, let data = s.data(using: .utf8) { d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] }
        if let o = json as? [String: Any] { d = o }
        guard let r = d, r.str("id") == hwId else { return }
        hw = r
        loaded = true
        refresh()
    }

    private func save() {
        hw["updatedAt"] = ShellHandwritingGrid.now()
        dirty = true
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in self?.saveNow() }
    }

    func saveNow() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard dirty, loaded else { return }
        dirty = false
        guard let data = try? JSONSerialization.data(withJSONObject: hw), let s = String(data: data, encoding: .utf8) else { return }
        OrbitShell.command("handwritingSave", ["json": s, "handwriting": hw])
    }

    private func written(_ tabIndex: Int) -> Int { HandwritingKeys.tabs[tabIndex].keys.filter { !(glyphs[$0] ?? []).isEmpty }.count }

    private func refresh() {
        nameButton.setTitle(hw.str("name"), for: .normal)
        let done = (0..<HandwritingKeys.tabs.count).reduce(0) { $0 + written($1) }
        progressLabel.text = "· \(done) of \(HandwritingKeys.total)"
        for (i, tb) in HandwritingKeys.tabs.enumerated() {
            let n = written(i)
            seg.setTitle(n == tb.keys.count ? "\(tb.name) ✓" : tb.name, forSegmentAt: i)
        }
        tiles.reloadData()
        showKey()
        view.setNeedsLayout()
    }

    private func showKey() {
        let k = currentKey
        let versions = glyphs[k] ?? []
        pad.key = k
        version = min(version, min(2, versions.count))
        let has = version < versions.count
        pad.existing = has ? versions[version] : nil
        caption.text = "“\(HandwritingKeys.spoken(k))” · \(has ? "VERSION \(version + 1)" : (versions.isEmpty ? "NOT WRITTEN YET" : "NEW VERSION"))"
        // the written ones by number, then + for the next one
        for i in 0..<3 {
            versionPicker.setTitle(i == versions.count && i > 0 ? "+" : "\(i + 1)", forSegmentAt: i)
            versionPicker.setEnabled(i <= versions.count, forSegmentAt: i)
        }
        versionPicker.selectedSegmentIndex = version
        clearButton.configuration?.title = has && versions.count > 1 ? "Remove \(version + 1)" : "Clear"
        anotherButton.configuration?.title = "Write another “\(HandwritingKeys.spoken(k))”"
        anotherButton.isEnabled = !versions.isEmpty && versions.count < 3
        let nk = keyIndex + 1 < keys.count ? keys[keyIndex + 1] : nil
        advanceButton.configuration?.title = nk.map { "Next: \(HandwritingKeys.spoken($0)) →" } ?? "Done with \(HandwritingKeys.tabs[curTab].name)"
        tiles.selectItem(at: IndexPath(item: keyIndex, section: 0), animated: false, scrollPosition: [])
        if let a = tiles.layoutAttributesForItem(at: IndexPath(item: keyIndex, section: 0)), !tiles.bounds.contains(a.frame) {
            tiles.scrollToItem(at: IndexPath(item: keyIndex, section: 0), at: .centeredVertically, animated: true)
        }
    }

    func choose(tab i: Int) {
        saveNow()
        curTab = i
        seg.selectedSegmentIndex = i
        // the first letter not written yet
        keyIndex = keys.firstIndex { (glyphs[$0] ?? []).isEmpty } ?? 0
        version = 0
        picked = false
        pad.clear()
        status.text = nil
        tiles.reloadData()
        showKey()
    }

    /// one version of the letter, to look at, write again or remove
    func choose(version i: Int) {
        // (kept at once: the recogniser's answer would come after the switch)
        if !pad.strokes.isEmpty { commitWriting(advance: false, checked: true) }
        version = i
        picked = true
        pad.clear()
        status.text = nil
        showKey()
    }

    func pickKey(_ i: Int) {
        guard keys.indices.contains(i) else { return }
        if !pad.strokes.isEmpty { commitWriting(advance: false, checked: true) }
        keyIndex = i
        version = 0
        picked = false
        pad.clear()
        status.text = nil
        tiles.reloadData()
        showKey()
    }

    private func clearLetter() {
        pad.stopTimer()
        if !pad.strokes.isEmpty { pad.clear(); showKey(); return }
        // nothing new written: forget this version (the others stay)
        var g = glyphs
        var all = g[currentKey] ?? []
        guard all.indices.contains(version) else { return }
        all.remove(at: version)
        g[currentKey] = all.isEmpty ? nil : all
        glyphs = g
        version = min(version, max(0, all.count - 1))
        save()
        refresh()
    }

    private func writeAnother() {
        if !pad.strokes.isEmpty { commitWriting(advance: false, checked: true) }
        version = min(2, (glyphs[currentKey] ?? []).count)
        pad.clear()
        showKey()
    }

    /// keep what's written for this letter (asks the recogniser first when it reads another letter)
    func commitWriting(advance: Bool, checked: Bool = false) {
        pad.stopTimer()
        guard let g = pad.glyph() else {
            if advance { goNext() }
            return
        }
        let k = currentKey
        if !checked, HandwritingKeys.checkable(k), let img = pad.image() {
            read(img) { [weak self] seen in
                guard let self = self else { return }
                if let s = seen, !ShellHandwritingGrid.same(s, k) {
                    self.status.text = "That looks like “\(s)”. Keep it as “\(HandwritingKeys.spoken(k))”?"
                    let a = UIAlertController(title: "That looks like “\(s)”", message: "Keep it as “\(HandwritingKeys.spoken(k))”?", preferredStyle: .alert)
                    a.addAction(UIAlertAction(title: "Write again", style: .cancel) { [weak self] _ in self?.pad.clear(); self?.status.text = nil })
                    a.addAction(UIAlertAction(title: "Keep it", style: .default) { [weak self] _ in self?.status.text = nil; self?.commitWriting(advance: advance, checked: true) })
                    if self.presentedViewController == nil { self.present(a, animated: true) }
                } else {
                    self.commitWriting(advance: advance, checked: true)
                }
            }
            return
        }
        var all = glyphs
        var versions = all[k] ?? []
        // only the version in the box changes
        if versions.indices.contains(version) { versions[version] = g } else if versions.count < 3 { versions.append(g) } else { versions[2] = g }
        all[k] = versions
        glyphs = all
        save()
        pad.clear()
        if advance { goNext() } else { refresh() }
    }

    /// "a" vs "a", and the pairs a recogniser can't tell apart in one letter (o O 0, l I 1, s S, c C…)
    static func same(_ seen: String, _ key: String) -> Bool {
        let a = seen.trimmingCharacters(in: .whitespacesAndNewlines), b = key
        if a.isEmpty || a == b { return true }
        if a.lowercased() == b.lowercased() { return true }
        let groups = ["o0O", "l1I|i", "sS5", "zZ2", "gq9", "uv", "cC", "kK", "pP", "wW", "xX", "vV", "ฃข", "ฅค", "บป", "ดต", "ภถ", "ผฝ", "พฟ", "ฎฏ"]
        return groups.contains { $0.contains(a.prefix(1)) && $0.contains(b) } || a.count > 2
    }

    private func read(_ img: UIImage, done: @escaping (String?) -> Void) {
        guard let cg = img.cgImage else { return done(nil) }
        DispatchQueue.global(qos: .userInitiated).async {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            req.recognitionLanguages = Array(EditorViewController.ocrLanguages(req).filter { $0.hasPrefix("th") || $0.hasPrefix("en") }.prefix(2))
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
            let best = req.results?.first?.topCandidates(1).first
            let s = best.flatMap { $0.confidence >= 0.5 ? $0.string : nil }
            DispatchQueue.main.async { done(s) }
        }
    }

    private func goNext() {
        if keyIndex + 1 < keys.count {
            keyIndex += 1
        } else if let t = (curTab + 1..<HandwritingKeys.tabs.count).first(where: { written($0) < HandwritingKeys.tabs[$0].keys.count }) {
            choose(tab: t)
            return
        }
        version = 0
        picked = false
        refresh()
    }

    private func rename() {
        let a = UIAlertController(title: "Name", message: nil, preferredStyle: .alert)
        a.addTextField { [weak self] f in f.text = self?.hw.str("name"); f.clearButtonMode = .whileEditing }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak a] _ in
            let n = a?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let self = self, !n.isEmpty else { return }
            self.hw["name"] = n
            self.save()
            self.refresh()
        })
        present(a, animated: true)
    }

    private func askDelete() {
        let a = UIAlertController(title: "Delete “\(hw.str("name"))”?", message: "Ink already on your pages stays. This handwriting goes to the Recycle Bin on every device.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.saveTimer?.invalidate()
            self.saveTimer = nil
            self.loaded = false
            OrbitShell.command("handwritingDelete", ["id": self.hwId])
            self.dismiss(animated: true)
        })
        present(a, animated: true)
    }

    private func finish() {
        if !pad.strokes.isEmpty { commitWriting(advance: false, checked: true) }
        saveNow()
        dismiss(animated: true)
    }

    // MARK: tiles

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection section: Int) -> Int { keys.count }
    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let c = cv.dequeueReusableCell(withReuseIdentifier: HandwritingTile.id, for: ip) as! HandwritingTile
        let k = keys[ip.item]
        c.set(key: k, versions: glyphs[k] ?? [], selected: ip.item == keyIndex, theme: theme)
        return c
    }
    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) { pickKey(ip.item) }

    // MARK: the self-test

    /// writes "h" (or the selected letter) as two strokes, keeps it, and says whether it was saved
    /// the box at size S: shorter, and a letter written in it saves the same way
    func selfTestSmallBox() -> (Bool, CGFloat, CGFloat) {
        let big = pad.bounds.height
        // XS first: notebook-sized letters, saved like any other
        boxSize.selectedSegmentIndex = 0
        boxSize.sendActions(for: .valueChanged)
        view.layoutIfNeeded()
        if let i = HandwritingKeys.tabs[curTab].keys.firstIndex(of: "n") { pickKey(i) }
        let xs = pad.em == ShellHandwritingGrid.smallEm && selfTestWrite()
        // (whichever version it was saved as)
        let tops: [Double] = (glyphs["n"] ?? []).compactMap { g -> Double? in
            guard let first = (g["strokes"] as? [[Any]])?.first, first.count > 1 else { return nil }
            return num(first[1])
        }
        let tall = tops.min { abs($0 + 0.72) < abs($1 + 0.72) } ?? 0
        SelfTest.log(xs && abs(tall + 0.72) < 0.02 ? "hw XS box PASS (letter \(tall) em)" : "hw XS box FAIL (\(xs), \(tall))")
        boxSize.selectedSegmentIndex = 1
        boxSize.sendActions(for: .valueChanged)
        view.layoutIfNeeded()
        let small = pad.bounds.height
        if let i = HandwritingKeys.tabs[curTab].keys.firstIndex(of: "n") { pickKey(i) }
        let ok = selfTestWrite()
        boxSize.selectedSegmentIndex = 3
        boxSize.sendActions(for: .valueChanged)
        view.layoutIfNeeded()
        return (ok && small < big * 0.7, big, small)
    }

    /// version 2 written again: version 1 stays as it was; removing one leaves the other
    func selfTestVersions() -> String {
        guard let i = keys.firstIndex(of: "n") else { return "FAIL (no n)" }
        pickKey(i)
        while (glyphs["n"] ?? []).count > 1 { choose(version: 1); clearLetter() }
        choose(version: 1)
        _ = selfTestWrite()
        let a = glyphs["n"] ?? []
        choose(version: 1)
        _ = selfTestWrite()
        let b = glyphs["n"] ?? []
        let first = { (g: [[String: Any]]) -> NSArray in (g.first?["strokes"] as? NSArray) ?? [] }
        let ok = a.count == 2 && b.count == 2 && first(a).isEqual(to: first(b) as! [Any]) && versionPicker.selectedSegmentIndex == 1
        clearLetter()
        let left = (glyphs["n"] ?? []).count
        // written again, so the picture shows two and a +
        choose(version: 1)
        _ = selfTestWrite()
        return ok && left == 1 ? "PASS" : "FAIL (\(a.count), \(b.count), left \(left))"
    }

    func selfTestWrite() -> Bool {
        let w = pad.bounds.width, e = pad.em, b = pad.baseY, x = w * 0.45
        pad.write([[x, b - 0.72 * e, 0.5, x, b - 0.3 * e, 0.6, x, b, 0.5],
                   [x, b - 0.3 * e, 0.5, x + 0.2 * e, b - 0.46 * e, 0.6, x + 0.34 * e, b - 0.3 * e, 0.6, x + 0.34 * e, b, 0.5]])
        let k = currentKey
        commitWriting(advance: false, checked: true)
        return !(glyphs[k] ?? []).isEmpty
    }
}

// MARK: Settings › My handwriting

enum ShellHandwriting {
    static var list: [[String: Any]] { OrbitShell.state.raw["handwritings"] as? [[String: Any]] ?? [] }

    /// "English 52/52 · ไทย 30/72 · 1 2 3 12/31"
    static func summary(_ h: [String: Any]) -> String {
        // english / thai / numbers and their totals, from the web app's summary
        let parts: [(String, String, String)] = [("English", "english", "englishOf"), ("ไทย", "thai", "thaiOf"), ("1 2 3", "numbers", "numbersOf")]
        return parts.map { label, k, of in
            let n = Int(num(h[k], 0)), t = Int(num(h[of], 0))
            return t > 0 && n >= t ? "\(label) ✓" : "\(label) \(n)/\(t)"
        }.joined(separator: " · ")
    }

    static var defaultId: String { list.first { $0["isDefault"] as? Bool == true }?.str("id") ?? "" }
    static func setDefault(_ id: String) { OrbitShell.command("handwritingDefault", ["id": id]) }

    static func open(id: String?, name: String? = nil, from presenter: UIViewController? = nil) {
        let vc = ShellHandwritingGrid(id: id, name: name, theme: OrbitShell.state.theme)
        if let p = presenter { p.present(vc, animated: true) } else { OrbitShell.root?.present(vc) }
    }

    /// a font file of one handwriting, made by the web app (features/handwriting/ttf.ts); a plan's, without free tries
    static func exportFont(from root: ShellRootView?) {
        guard let r = root ?? OrbitShell.root, SamutPlan.ask(.font) else { return }
        func make(_ id: String) {
            r.toast("Making your font…")
            OrbitShell.command("handwritingFont", ["id": id])
        }
        if list.count == 1 { make(list[0].str("id")); return }
        let a = UIAlertController(title: "Which handwriting?", message: nil, preferredStyle: .actionSheet)
        for h in list { a.addAction(UIAlertAction(title: h.str("name"), style: .default) { _ in make(h.str("id")) }) }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.popoverPresentationController?.sourceView = r
        a.popoverPresentationController?.sourceRect = CGRect(x: r.bounds.midX, y: r.bounds.midY, width: 1, height: 1)
        a.popoverPresentationController?.permittedArrowDirections = []
        r.present(a)
    }

    /// (self-test) told about the file instead of the share sheet
    static var fontMade: ((URL) -> Void)?
    /// the file is here: share it, save it to Files, open it in another app
    static func gotFont(_ d: [String: Any]) {
        guard let r = OrbitShell.root else { return }
        guard let data = Data(base64Encoded: d.str("data")), data.count > 100 else { r.toast(d.str("error").isEmpty ? "The font couldn’t be made" : d.str("error")); return }
        let name = d.str("file").isEmpty ? "My handwriting.ttf" : d.str("file")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try data.write(to: url, options: .atomic) } catch { r.toast("The font couldn’t be saved: \(error.localizedDescription)"); return }
        if let f = fontMade { fontMade = nil; f(url) } else { r.share(url) }
    }

    static func settingsRows(_ root: ShellRootView?) -> [ShellSettings.Row] {
        var rows: [ShellSettings.Row] = list.map { h in
            .link(h.str("name"), summary(h), { open(id: h.str("id"), name: h.str("name")) })
        }
        rows.append(.link("New handwriting", "Write each letter once in a grid; typed text can then be written in your hand", { open(id: nil) }))
        if !list.isEmpty {
            let opts = [("", "None")] + list.map { ($0.str("id"), $0.str("name")) }
            rows.append(.menu("Default in the Text tool", "Used when the Text tool is set to My handwriting", opts, defaultId, { v in setDefault(v) }))
        }
        if !list.isEmpty {
            rows.append(.button("Export as a font file (.ttf)", "Pro · Install it, or use it in Word, Pages and Canva", "Export…", false, { [weak root] in exportFont(from: root) }))
        }
        return rows
    }
}
