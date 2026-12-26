import UIKit
import OrbitInk

// Typing in My handwriting: the words are your ink while you type, in the place the ink will have on the page.
// The keyboard still types into a text view, but its letters are clear: LiveInk draws the ink over it, and the caret.
// The web app lays the words out (editor command `handwriteLive`, src/features/handwriting/live.ts) the same way as when
// the box closes. One question at a time, the newest words next; letters it hasn't placed yet show in the plain font.
// Without an answer for a second, the text view's own letters show: typed words are never out of sight.

final class LiveInk {
    /// how long new letters wait for their ink before they show in the plain font (at once would flicker at every key)
    static let grace: CFTimeInterval = 0.05
    static let patience: CFTimeInterval = 1

    struct Spot {
        var line: Int
        var x: Double
    }
    /// one letter's ink around its origin
    private struct Shape {
        let path: CGPath
        let strokes: [CGRect]
    }
    private struct Letter {
        let at: Int
        let end: Int
        let line: Int
        let x: Double
        let y: Double
        let shape: Int
    }
    /// letters not in the handwriting yet
    private struct Plain {
        let at: Int
        let end: Int
        let line: Int
        let x: Double
        let y: Double
        let width: Double
        let text: String
        let size: Double
    }
    /// the web app's answer: everything from the box's corner, in page points
    private struct Layout {
        let units: [UInt16]
        let first: Double
        let lineHeight: Double
        let size: Double
        let letters: [Letter]
        let plain: [Plain]
        let carets: [Spot]
        let lineEnds: [Double]
        var height: Double { first + Double(max(0, lineEnds.count - 1)) * lineHeight + size * 0.45 }
    }
    /// what was typed since: units `from`..<`oldEnd` of the laid-out words are now `from`..<`newEnd`
    private struct Gap {
        var from: Int
        var oldEnd: Int
        var newEnd: Int
        var line: Int = 0
        /// the rest of that line moves by this
        var dx: Double = 0
        /// the new letters show in the plain font
        var shown: Bool = false
        var words: String = ""
    }

    private weak var host: EditorViewController?
    private weak var tv: InkTextView?
    private let boxId: String
    let view = LiveInkView()
    private let session = newId()

    private var on = false
    private var failed = false
    private var ended = false
    private var oldShown = false
    private var layout: Layout?
    private var shapes: [Int: Shape] = [:]
    private var gap = Gap(from: 0, oldEnd: 0, newEnd: 0)

    private var text = ""
    private var units: [UInt16] = []
    private var composing = false
    private var asked = ""
    private var next: [String: Any]?
    private var seq = 0
    private var inFlight: Int?
    private var sent: [Int: [UInt16]] = [:]
    /// when the change being asked about was made, and the first one after it
    private var askedSince: CFTimeInterval?
    private var changedSince: CFTimeInterval?
    /// the ink covered the text view's letters when they were last laid out
    private var wasCovering = false
    /// the selection is only being drawn again (nothing for the text bar to follow)
    private(set) var quiet = false
    /// from key to ink, in seconds (self test)
    private(set) var delays: [Double] = []

    init(host: EditorViewController, textView: InkTextView, box: EdObject) {
        self.host = host
        tv = textView
        boxId = box.id
        // (the ink may reach a little above the box: a ruled line)
        textView.clipsToBounds = false
        textView.addSubview(view)
        view.isHidden = true
        // grey words the keyboard guesses ahead aren't typed yet
        if #available(iOS 17.0, *), host.handwritingId != nil { textView.inlinePredictionType = .no }
    }

    /// the ink shows the words now (the text view's own letters are clear)
    var covers: Bool { on && !failed && (layout != nil || oldShown) }
    /// how far down the ink goes, in page points
    var height: Double { covers ? (layout?.height ?? 0) : 0 }

    /// typed ink opened again: it stays in sight until the first answer
    func showOld(_ ink: [EdObject]) {
        guard let h = host, let o = h.model.objects[boxId], h.writesLive(o) else { return }
        on = true
        oldShown = true
        view.showOld(ink, from: CGPoint(x: o.x, y: o.y), invert: h.config.invert)
        view.isHidden = false
    }

    // MARK: asking

    /// something changed (words, size, place, settings) or may have: asks when it did, and draws
    func sync() {
        guard !ended, let h = host, let t = tv, let o = h.model.objects[boxId] else { return }
        guard h.writesLive(o), let hid = h.handwritingId else {
            on = false
            failed = false
            layout = nil
            oldShown = false
            next = nil
            asked = ""
            uncover()
            return
        }
        on = true
        let typed: String = t.text ?? ""
        let marking = t.markedTextRange != nil
        let changed = typed != text
        if changed || marking != composing {
            text = typed
            units = Array(typed.utf16)
            composing = marking
            if let l = layout { gap = findGap(l) }
        }
        let look = h.liveLook(boxId)
        if !marking {
            let d = o.data
            let style: [String] = ["font", "fontSize", "align", "bold", "italic"].map { (k: String) -> String in String(describing: d[k] ?? "") }
            let key: String = "\(hid)|\(o.x)|\(o.y)|\(o.width)|\(o.rotation)|\(look)|\(style)|\(typed)"
            if key != asked {
                asked = key
                next = h.liveCommand(o, text: typed, hand: hid, look: look)
                if changedSince == nil { changedSince = CACurrentMediaTime() }
                ask()
                // still waiting after a moment: the plain letters
                DispatchQueue.main.asyncAfter(deadline: .now() + LiveInk.grace) { [weak self] in self?.draw() }
            }
        }
        view.color = Invert.show(o.data["color"] as? String ?? "#1d1d1f", h.config.invert)
        view.place(at: .zero, zoom: CGFloat(h.zoom))
        uncover()
        draw()
    }

    private func ask() {
        guard inFlight == nil, var cmd = next, let h = host else { return }
        next = nil
        seq += 1
        let mine = seq
        inFlight = mine
        askedSince = changedSince ?? CACurrentMediaTime()
        changedSince = nil
        // (the words asked about: what's being composed now isn't among them)
        let words: String = cmd["text"] as? String ?? ""
        sent[mine] = Array(words.utf16)
        cmd["session"] = session
        cmd["seq"] = mine
        h.onCommand?(cmd)
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveInk.patience) { [weak self] in self?.late(mine) }
    }

    /// no answer: the text view's own letters, until one comes
    private func late(_ n: Int) {
        guard inFlight == n, !ended else { return }
        inFlight = nil
        askedSince = nil
        failed = true
        uncover()
        ask()
    }

    func answer(_ a: [String: Any]) {
        guard !ended, a["session"] as? String == session else { return }
        let n = Int(num(a["seq"], 0))
        // (letters come only once: also from an answer that is too late)
        for (key, v) in a["shapes"] as? [String: [String: Any]] ?? [:] {
            guard let id = Int(key) else { continue }
            let size = num(v["size"], 1)
            let path = CGMutablePath()
            var rects: [CGRect] = []
            for s in v["strokes"] as? [Any] ?? [] {
                let p: CGPath = Ink.strokePath(points: EdObject.numbers(s), tool: .ballpoint, size: size, pressure: false)
                path.addPath(p)
                rects.append(p.boundingBoxOfPath)
            }
            shapes[id] = Shape(path: path, strokes: rects)
        }
        guard let words = sent[n] else { return }
        sent = sent.filter { $0.key > n }
        let since = askedSince
        if inFlight == n {
            inFlight = nil
            askedSince = nil
        }
        defer { ask() }
        guard on else { return }
        guard let l = LiveInk.read(a, words) else {
            // no handwriting, or its page is gone
            failed = true
            uncover()
            return
        }
        let line: Int? = caretSpot()?.line
        let tall = height
        layout = l
        gap = findGap(l)
        failed = false
        if oldShown {
            oldShown = false
            view.dropOld()
        }
        uncover()
        if abs(height - tall) > 0.5 { host?.frameTextView() }
        draw()
        if SelfTest.on, let t = since { delays.append(CACurrentMediaTime() - t) }
        guard let t = tv else { return }
        if t.selectedRange.length > 0, t.markedTextRange == nil {
            // the system draws the selection: asked for its place again
            quiet = true
            let r = t.selectedRange
            t.selectedRange = NSRange(location: r.location, length: 0)
            t.selectedRange = r
            quiet = false
        } else if let was = line, let now = caretSpot()?.line, was != now { host?.keepCaretInView() }
    }

    private static func read(_ a: [String: Any], _ words: [UInt16]) -> Layout? {
        guard a["ok"] as? Bool == true else { return nil }
        let c = EdObject.numbers(a["carets"])
        guard c.count == (words.count + 1) * 2 else { return nil }
        var carets: [Spot] = []
        carets.reserveCapacity(words.count + 1)
        for i in 0...words.count { carets.append(Spot(line: Int(c[i * 2]), x: c[i * 2 + 1])) }
        var letters: [Letter] = []
        for v in a["letters"] as? [Any] ?? [] {
            let q = EdObject.numbers(v)
            guard q.count == 6 else { continue }
            letters.append(Letter(at: Int(q[0]), end: Int(q[1]), line: Int(q[2]), x: q[3], y: q[4], shape: Int(q[5])))
        }
        var plain: [Plain] = []
        for t in a["texts"] as? [[String: Any]] ?? [] {
            plain.append(Plain(at: Int(num(t["at"])), end: Int(num(t["end"])), line: Int(num(t["line"])), x: num(t["x"]), y: num(t["y"]),
                               width: num(t["width"]), text: t["text"] as? String ?? "", size: num(t["size"], 20)))
        }
        return Layout(units: words, first: num(a["first"]), lineHeight: num(a["lineHeight"], 26), size: num(a["size"], 20),
                      letters: letters, plain: plain, carets: carets, lineEnds: EdObject.numbers(a["lineEnds"]))
    }

    /// the ink or the text view's own letters: always one of them
    private func uncover() {
        view.isHidden = !covers
        systemCaret()
        guard wasCovering != covers, let t = tv, t.markedTextRange == nil else { return }
        wasCovering = covers
        host?.rebuildTypedText()
    }

    // MARK: drawing

    private func findGap(_ l: Layout) -> Gap {
        let old = l.units
        if old == units { return Gap(from: old.count, oldEnd: old.count, newEnd: old.count) }
        let most = min(old.count, units.count)
        var p = 0
        while p < most, old[p] == units[p] { p += 1 }
        var s = 0
        while s < most - p, old[old.count - 1 - s] == units[units.count - 1 - s] { s += 1 }
        var oldEnd = old.count - s
        let since: CFTimeInterval = askedSince ?? changedSince ?? 0
        let shown = ended || composing || CACurrentMediaTime() - since >= LiveInk.grace - 0.004
        let ns = text as NSString
        if shown {
            // a vowel or tone mark never stands without its letter
            if p < ns.length { p = min(p, ns.rangeOfComposedCharacterSequence(at: p).location) }
            for x in l.letters where x.at < p && p < x.end { p = x.at }
            for x in l.letters where x.at < oldEnd && oldEnd < x.end { oldEnd = x.end }
        }
        let newEnd = max(p, units.count - (old.count - oldEnd))
        var g = Gap(from: p, oldEnd: oldEnd, newEnd: newEnd, line: l.carets[p].line, dx: 0, shown: shown)
        if l.carets[oldEnd].line == g.line { g.dx = l.carets[p].x - l.carets[oldEnd].x }
        if shown {
            g.words = ns.substring(with: NSRange(location: p, length: newEnd - p))
            if !g.words.contains("\n") { g.dx += LiveInk.plainWidth(g.words, l.size) }
        }
        return g
    }

    func draw() {
        guard covers, let l = layout else { placeCaret(); return }
        gap = findGap(l)
        let g = gap
        var lines: [[(shape: Int, x: Double, y: Double)]] = Array(repeating: [], count: l.lineEnds.count)
        for x in l.letters where lines.indices.contains(x.line) {
            let after = x.at >= g.oldEnd
            guard after || (g.shown ? x.end <= g.from : x.at < g.from) else { continue }
            let dx: Double = after && x.line == g.line ? g.dx : 0
            lines[x.line].append((shape: x.shape, x: x.x + dx, y: x.y))
        }
        view.showLines(lines) { (id: Int) -> CGPath? in self.shapes[id]?.path }
        var plain: [LiveInkView.Words] = []
        for t in l.plain {
            let after = t.at >= g.oldEnd
            if after || t.end <= g.from {
                let dx: Double = after && t.line == g.line ? g.dx : 0
                plain.append(LiveInkView.Words(text: t.text, x: t.x + dx, y: t.y, width: t.width, size: t.size))
                continue
            }
            // changed inside: what's left before and after
            let ns = t.text as NSString
            if t.at < g.from {
                let s = ns.substring(to: min(ns.length, g.from - t.at))
                plain.append(LiveInkView.Words(text: s, x: t.x, y: t.y, width: LiveInk.plainWidth(s, t.size), size: t.size))
            }
            if t.end > g.oldEnd, g.oldEnd - t.at < ns.length {
                let s = ns.substring(from: g.oldEnd - t.at)
                let c = l.carets[g.oldEnd]
                plain.append(LiveInkView.Words(text: s, x: c.x + (c.line == g.line ? g.dx : 0), y: t.y, width: LiveInk.plainWidth(s, t.size), size: t.size))
            }
        }
        if g.shown {
            var x = l.carets[g.from].x
            for (k, s) in g.words.components(separatedBy: "\n").enumerated() {
                if k > 0 { x = l.carets[0].x }
                if s.isEmpty { continue }
                plain.append(LiveInkView.Words(text: s, x: x, y: l.first + Double(g.line + k) * l.lineHeight, width: LiveInk.plainWidth(s, l.size), size: l.size))
            }
        }
        view.showPlain(plain, invert: host?.config.invert ?? false, color: (host?.model.objects[boxId]?.data["color"] as? String) ?? "#1d1d1f")
        placeCaret()
    }

    private static func plainWidth(_ s: String, _ size: Double) -> Double {
        if s.isEmpty { return 0 }
        let style = TextDraw.style(["fontSize": size * 0.92])
        return Double((s as NSString).size(withAttributes: TextDraw.attributes(style, color: .black)).width)
    }

    // MARK: places

    /// where the caret goes before unit `i` of the words
    private func spot(_ i: Int) -> Spot? {
        guard covers, let l = layout, i >= 0, i <= units.count, gap.newEnd <= units.count else { return nil }
        if i <= gap.from { return l.carets.indices.contains(i) ? l.carets[i] : nil }
        let broken = gap.shown && gap.words.contains("\n")
        if i > gap.newEnd || (i == gap.newEnd && !broken) {
            let k = i - gap.newEnd + gap.oldEnd
            guard l.carets.indices.contains(k) else { return nil }
            var c = l.carets[k]
            if c.line == gap.line { c.x += gap.dx }
            return c
        }
        guard gap.shown else { return l.carets[gap.from] }
        let parts = (gap.words as NSString).substring(to: i - gap.from).components(separatedBy: "\n")
        let start = parts.count > 1 ? l.carets[0].x : l.carets[gap.from].x
        return Spot(line: gap.line + parts.count - 1, x: start + LiveInk.plainWidth(parts[parts.count - 1], l.size))
    }

    private func caretSpot() -> Spot? {
        guard let t = tv else { return nil }
        return spot(t.selectedRange.location + t.selectedRange.length)
    }

    /// a caret's or selection's rectangle in the text view
    private func rect(_ line: Int, _ x0: Double, _ x1: Double) -> CGRect? {
        guard let l = layout, let h = host else { return nil }
        let z = h.zoom
        let top = l.first + Double(line) * l.lineHeight - l.size * 0.95
        return CGRect(x: x0 * z, y: top * z, width: max(0, x1 - x0) * z, height: l.size * 1.25 * z)
    }

    /// (nil: the text view's own place)
    func caret(at i: Int) -> CGRect? {
        guard let s = spot(i) else { return nil }
        return rect(s.line, s.x, s.x)
    }

    func selection(_ i: Int, _ j: Int) -> [CGRect]? {
        guard let l = layout, let a = spot(min(i, j)), let b = spot(max(i, j)) else { return nil }
        var out: [CGRect] = []
        for line in a.line...max(a.line, b.line) {
            let x0: Double = line == a.line ? a.x : (l.carets.first(where: { $0.line == line })?.x ?? 0)
            let x1: Double = line == b.line ? b.x : (l.lineEnds.indices.contains(line) ? l.lineEnds[line] : x0)
            // (an empty line between shows a little too)
            if let r = rect(line, x0, line == b.line ? x1 : max(x1, x0 + 4)) { out.append(r) }
        }
        return out
    }

    /// the place in the words nearest to a point of the text view
    func closest(to p: CGPoint) -> Int? {
        guard covers, let l = layout, let h = host, h.zoom > 0, p.x.isFinite, p.y.isFinite else { return nil }
        let y = Double(p.y) / h.zoom
        let line = Int(((y - l.first + l.size * 0.3) / max(1, l.lineHeight)).rounded())
        return closest(x: Double(p.x) / h.zoom, line: max(0, min(l.lineEnds.count - 1, line)))
    }

    private func closest(x: Double, line: Int) -> Int? {
        var best: Int?
        var off = Double.infinity
        for i in 0...units.count {
            guard let s = spot(i), s.line == line else { continue }
            let d = abs(s.x - x)
            if d <= off {
                off = d
                best = i
            }
        }
        guard let i = best else { return nil }
        // never between a letter and its own vowel or tone mark
        let ns = text as NSString
        guard i > 0, i < ns.length else { return i }
        let r = ns.rangeOfComposedCharacterSequence(at: i)
        return r.location == i ? i : NSMaxRange(r)
    }

    /// the arrow keys up and down
    func vertical(from i: Int, by n: Int) -> Int? {
        guard let l = layout, let s = spot(i) else { return nil }
        let line = s.line + n
        if line < 0 { return 0 }
        if line >= l.lineEnds.count { return units.count }
        return closest(x: s.x, line: line)
    }

    func selectionMoved() {
        guard !ended, let t = tv else { return }
        if (t.markedTextRange != nil) != composing { sync(); return }
        placeCaret()
    }

    /// only one caret: the system's is clear while the ink draws its own (a selection keeps its colour and handles)
    private func systemCaret() {
        guard let t = tv, let h = host else { return }
        let own = !ended && covers && layout != nil && t.selectedRange.length == 0
        let c: UIColor = own ? .clear : h.accent
        if t.tintColor != c { t.tintColor = c }
    }

    private func placeCaret() {
        systemCaret()
        guard !ended, let t = tv, let h = host, layout != nil, t.isFirstResponder, t.selectedRange.length == 0 else { view.hideCaret(); return }
        // (between a key and its change: a moment)
        guard ((t.text ?? "") as NSString).length == units.count else { return }
        guard let r = caret(at: t.selectedRange.location) else { view.hideCaret(); return }
        view.showCaret(r, zoom: CGFloat(h.zoom), color: h.accent)
    }

    // MARK: the box closes

    /// the last words, all of them drawn; nothing moves after this
    func finish() {
        guard !ended else { return }
        text = tv?.text ?? text
        units = Array(text.utf16)
        ended = true
        view.hideCaret()
        if covers { draw() }
    }

    /// from the text view onto the page, in the same place
    func put(on page: PageView, at p: CGPoint) {
        view.removeFromSuperview()
        page.addSubview(view)
        view.place(at: p, zoom: 1)
    }
    var hasInk: Bool { covers && layout != nil }

    // MARK: self test

    /// every stroke on screen, in page points from the box's corner; nil while letters still wait for their ink
    func inkRects() -> [CGRect]? {
        guard covers, !view.isHidden, let l = layout, l.units == units else { return nil }
        var out: [CGRect] = []
        for x in l.letters { for r in shapes[x.shape]?.strokes ?? [] { out.append(r.offsetBy(dx: CGFloat(x.x), dy: CGFloat(x.y))) } }
        return out
    }
    var caretFrame: CGRect? { view.caretFrame }
    /// where the last line's ink ends
    var inkEnd: Double? { layout?.lineEnds.last }
}

/// The ink over the text view, from the box's corner in page points (the zoom is its transform)
final class LiveInkView: UIView {
    struct Words {
        let text: String
        let x: Double
        /// its baseline
        let y: Double
        let width: Double
        let size: Double
    }
    var color: UIColor = .black {
        didSet { if color != oldValue { quietly { for l in lines { l.fillColor = color.cgColor } } } }
    }
    private let host = CALayer()
    private let plainHost = CALayer()
    private let oldHost = CALayer()
    private let caret = UIView()
    private var lines: [CAShapeLayer] = []
    private var lineKeys: [[Int]] = []
    private var plainKey = ""
    private var scale: CGFloat = 2

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityIdentifier = "live-ink"
        layer.anchorPoint = .zero
        bounds = .zero
        layer.addSublayer(oldHost)
        layer.addSublayer(host)
        layer.addSublayer(plainHost)
        caret.isHidden = true
        addSubview(caret)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func quietly(_ f: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        f()
        CATransaction.commit()
    }

    func place(at p: CGPoint, zoom: CGFloat) {
        let t = CGAffineTransform(scaleX: zoom, y: zoom)
        if transform != t { transform = t }
        if center != p { center = p }
        // sharp at this zoom
        let s = UIScreen.main.scale * max(1, zoom)
        guard s > scale else { return }
        scale = s
        quietly { for l in lines { l.contentsScale = s } }
    }

    /// each line's letters; a line that is as it was isn't drawn again
    func showLines(_ list: [[(shape: Int, x: Double, y: Double)]], _ path: (Int) -> CGPath?) {
        quietly {
            while lines.count > list.count {
                lines.removeLast().removeFromSuperlayer()
                lineKeys.removeLast()
            }
            for (n, letters) in list.enumerated() {
                let key: [Int] = letters.flatMap { [$0.shape, Int(($0.x * 100).rounded()), Int(($0.y * 100).rounded())] }
                if n < lines.count, lineKeys[n] == key { continue }
                if n >= lines.count {
                    let l = CAShapeLayer()
                    l.contentsScale = scale
                    l.fillColor = color.cgColor
                    host.addSublayer(l)
                    lines.append(l)
                    lineKeys.append([])
                }
                let all = CGMutablePath()
                for x in letters {
                    if let p = path(x.shape) { all.addPath(p, transform: CGAffineTransform(translationX: CGFloat(x.x), y: CGFloat(x.y))) }
                }
                lines[n].path = all
                lineKeys[n] = key
            }
        }
    }

    /// letters in the plain font: the same text box the page gets for them (src/features/handwriting/place.ts)
    func showPlain(_ list: [Words], invert: Bool, color hex: String) {
        let key: String = "\(invert)|\(hex)|" + list.map { "\($0.text)|\($0.x)|\($0.y)|\($0.size)" }.joined(separator: "|")
        guard key != plainKey else { return }
        plainKey = key
        quietly {
            for l in plainHost.sublayers ?? [] { l.removeFromSuperlayer() }
            for w in list {
                let fs = w.size * 0.92
                let data: [String: Any] = ["variant": "text", "text": w.text, "fontSize": fs, "color": hex]
                let box: [String: Any] = ["id": "live", "ownerId": "live", "type": "text", "x": w.x - 4, "y": w.y - fs * 1.005 - 4,
                                          "width": max(fs, w.width + fs * 0.3) + 8, "height": fs * 1.3 + 8, "rotation": 0, "z": 0, "locked": false, "data": data]
                if let o = EdObject(box) { plainHost.addSublayer(TextDraw.layer(o, invert: invert)) }
            }
        }
    }

    /// ink that was on the page, where it was
    func showOld(_ ink: [EdObject], from p: CGPoint, invert: Bool) {
        quietly {
            for o in ink {
                if o.isStroke {
                    let l = CAShapeLayer()
                    var t = o.transform.concatenating(CGAffineTransform(translationX: -p.x, y: -p.y))
                    l.path = Ink.strokePath(points: o.points, tool: o.tool, size: o.size, pressure: o.pressure).copy(using: &t)
                    l.fillColor = Invert.show(o.color, invert).cgColor
                    l.contentsScale = 4
                    oldHost.addSublayer(l)
                } else if o.type == "text" {
                    let l = TextDraw.layer(o, invert: invert)
                    l.position = CGPoint(x: CGFloat(o.x) - p.x, y: CGFloat(o.y) - p.y)
                    oldHost.addSublayer(l)
                }
            }
        }
    }
    func dropOld() { quietly { for l in oldHost.sublayers ?? [] { l.removeFromSuperlayer() } } }

    // MARK: the caret (the text view's own can't follow ink that comes a moment after its key)

    var caretFrame: CGRect? { caret.isHidden ? nil : caret.frame }

    func hideCaret() {
        caret.isHidden = true
        caret.layer.removeAnimation(forKey: "blink")
    }

    /// `r`: in the text view
    func showCaret(_ r: CGRect, zoom: CGFloat, color: UIColor) {
        let z = max(0.01, zoom)
        let f = CGRect(x: r.minX / z - 1 / z, y: r.minY / z, width: 2 / z, height: r.height / z)
        let still = !caret.isHidden && abs(caret.frame.minX - f.minX) < 0.01 && abs(caret.frame.minY - f.minY) < 0.01
        caret.backgroundColor = color
        caret.isHidden = false
        caret.frame = f
        if still, caret.layer.animation(forKey: "blink") != nil { return }
        // steady while it moves, then it blinks
        let a = CAKeyframeAnimation(keyPath: "opacity")
        a.values = [1, 1, 0, 0, 1]
        a.keyTimes = [0, 0.5, 0.6, 0.9, 1]
        a.duration = 1.1
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        caret.layer.add(a, forKey: "blink")
    }
}

/// The text view under the ink: the caret, the selection and taps go by where the ink's letters are
final class InkTextView: UITextView {
    weak var ink: LiveInk?

    private func place(_ p: UITextPosition) -> Int { offset(from: beginningOfDocument, to: p) }
    private func place(_ i: Int) -> UITextPosition? { position(from: beginningOfDocument, offset: i) }

    // (the ink's caret comes and goes with the keyboard)
    @discardableResult
    override func becomeFirstResponder() -> Bool {
        let done = super.becomeFirstResponder()
        ink?.selectionMoved()
        return done
    }

    @discardableResult
    override func resignFirstResponder() -> Bool {
        let done = super.resignFirstResponder()
        ink?.selectionMoved()
        return done
    }

    override func caretRect(for position: UITextPosition) -> CGRect {
        guard let r = ink?.caret(at: place(position)) else { return super.caretRect(for: position) }
        // (too thin to see: the ink draws its own; not empty, which scrolling to it would ignore)
        return CGRect(x: r.minX, y: r.minY, width: 0.01, height: r.height)
    }

    override func selectionRects(for range: UITextRange) -> [UITextSelectionRect] {
        guard let rs = ink?.selection(place(range.start), place(range.end)) else { return super.selectionRects(for: range) }
        return rs.enumerated().map { (i: Int, r: CGRect) -> UITextSelectionRect in InkSelectionRect(r, first: i == 0, last: i == rs.count - 1) }
    }

    override func firstRect(for range: UITextRange) -> CGRect {
        guard let r = ink?.selection(place(range.start), place(range.end))?.first else { return super.firstRect(for: range) }
        return r
    }

    override func closestPosition(to point: CGPoint) -> UITextPosition? {
        guard let i = ink?.closest(to: point) else { return super.closestPosition(to: point) }
        return place(i)
    }

    override func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? {
        guard let i = ink?.closest(to: point) else { return super.closestPosition(to: point, within: range) }
        return place(max(place(range.start), min(place(range.end), i)))
    }

    override func characterRange(at point: CGPoint) -> UITextRange? {
        let ns = (text ?? "") as NSString
        guard let i = ink?.closest(to: point), ns.length > 0 else { return super.characterRange(at: point) }
        let r = ns.rangeOfComposedCharacterSequence(at: min(i, ns.length - 1))
        guard let a = place(r.location), let b = place(NSMaxRange(r)) else { return nil }
        return textRange(from: a, to: b)
    }

    override func position(from position: UITextPosition, in direction: UITextLayoutDirection, offset: Int) -> UITextPosition? {
        if direction == .up || direction == .down, let i = ink?.vertical(from: place(position), by: direction == .up ? -offset : offset) { return place(i) }
        return super.position(from: position, in: direction, offset: offset)
    }
}

final class InkSelectionRect: UITextSelectionRect {
    private let r: CGRect
    private let first: Bool
    private let last: Bool
    init(_ r: CGRect, first: Bool, last: Bool) {
        self.r = r
        self.first = first
        self.last = last
        super.init()
    }
    override var rect: CGRect { r }
    override var writingDirection: NSWritingDirection { .leftToRight }
    override var containsStart: Bool { first }
    override var containsEnd: Bool { last }
    override var isVertical: Bool { false }
}

extension EditorViewController {
    /// this box becomes ink when it closes (as handwriteTextBox decides)
    func writesLive(_ o: EdObject) -> Bool {
        handwritingId != nil && o.type == "text" && (o.data["variant"] as? String ?? "text") == "text"
    }

    /// the Text tool's settings as they are now
    func currentLook(seed: Int, wrap: Bool) -> TypedInk.Look {
        TypedInk.Look(seed: seed, mess: handwritingMess, space: handwritingSpace, lines: handwritingLines, wrap: wrap)
    }

    /// how a box is written while it's typed in and when it closes: opened ink keeps its letters' shapes
    func liveLook(_ boxId: String) -> TypedInk.Look {
        if let e = typedEdit, e.boxId == boxId { return currentLook(seed: e.look.seed, wrap: true) }
        return currentLook(seed: TypedInk.seed(boxId), wrap: true)
    }

    /// the same question as handwrite(…) asks when the box closes
    func liveCommand(_ o: EdObject, text: String, hand: String, look: TypedInk.Look) -> [String: Any] {
        let size = num(o.data["fontSize"], 20)
        var box = TextDraw.place(o)
        box["wrap"] = look.wrap
        box["lines"] = [String]()
        return ["cmd": "handwriteLive", "pageId": pageIdOf(o.ownerId), "x": o.x, "y": o.y, "width": max(40, o.width), "text": text, "size": size,
                "color": "#1d1d1f", "tool": "ballpoint", "handwritingId": hand, "messiness": look.mess, "spacing": look.space / 100,
                "fitLines": look.lines && o.rotation == 0, "lineHeight": size * 1.35, "seed": look.seed, "box": box]
    }

    /// a box just closed: its ink stays in sight, over the page, until the page has it. The answer takes it down
    func holdInk(_ ink: LiveInk?, for o: EdObject) -> () -> Void {
        guard let k = ink, k.hasInk, let page = pageViews.first(where: { $0.page.ownerId == o.ownerId }) else { return {} }
        let id = o.id
        let shown = k.view
        heldInk[id]?()
        page.heldIds.insert(id)
        page.layer(for: id)?.isHidden = true
        k.put(on: page, at: CGPoint(x: o.x, y: o.y))
        let letGo: () -> Void = { [weak self, weak page] in
            shown.removeFromSuperview()
            self?.heldInk[id] = nil
            guard let p = page else { return }
            p.heldIds.remove(id)
            p.layer(for: id)?.isHidden = id == p.hideId
        }
        heldInk[id] = letGo
        return letGo
    }
}

// MARK: the simulator's self-test

extension EditorViewController {
    func liveInkSelfTestSteps() -> [(String, () -> Void)] {
        [("handwriting: ink while typing, letter by letter", { [weak self] in self?.selfTestLiveInk() })]
    }

    private func selfTestLiveInk() {
        guard let page = pageViews.first else { SelfTest.log("live hand FAIL (no page)"); return }
        endTextEditing()
        clearSelection()
        setTool(.text)
        let before = handwritingId
        handwritingId = "test-hand"
        let owner = page.page.ownerId
        guard let o = TypedInk.box(text: "", ownerId: owner, x: 60, y: 330, width: 300, size: 24, color: "#1d1d1f") else { return }
        model.commit([(o.id, o)])
        beginTextEditing(o.id)
        let was = Set(model.on(owner).map { $0.id })
        let all = "Mast cells hold histamine ยาแก้แพ้รุ่นที่ 2".unicodeScalars.map { String($0) }
        SelfTest.busy += 1
        // a fast typist: a key every 90 ms
        func key(_ i: Int) {
            guard let tv = textView, editingText == o.id else { SelfTest.log("live hand FAIL (box closed at \(i))"); SelfTest.busy -= 1; return }
            guard i < all.count else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.selfTestLiveTyped(o, was: was, hand: before) }
                return
            }
            tv.insertText(all[i])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { key(i + 1) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { key(0) }
    }

    private func selfTestLiveTyped(_ o: EdObject, was: Set<String>, hand: String?) {
        guard let ink = liveInk, let tv = textView, let live = ink.inkRects() else {
            SelfTest.log("live hand FAIL (no ink while typing)")
            endTextEditing()
            handwritingId = hand
            SelfTest.busy -= 1
            return
        }
        let ms: [Int] = ink.delays.map { Int(($0 * 1000).rounded()) }.sorted()
        let mid = ms.isEmpty ? -1 : ms[ms.count / 2], most = ms.last ?? -1
        SelfTest.log("live hand key to ink: \(mid) ms (middle), \(most) ms (longest), \(ms.count) answers")
        SelfTest.log(mid >= 0 && mid < 100 ? "live hand speed PASS" : "live hand speed FAIL (\(mid) ms)")
        let nothing = !model.on(o.ownerId).contains { $0.isStroke && !was.contains($0.id) }
        SelfTest.log(live.count > 20 && nothing ? "live hand while typing PASS (\(live.count) strokes)" : "live hand while typing FAIL (strokes \(live.count), page untouched \(nothing))")
        let off = abs(Double(ink.caretFrame?.midX ?? -999) - (ink.inkEnd ?? 999))
        SelfTest.log(off < 1 ? "live hand caret PASS" : "live hand caret FAIL (off \(off))")
        // a tap between two letters goes there
        var tap = false
        if let r = ink.caret(at: 5), let p = tv.closestPosition(to: CGPoint(x: r.minX + 1, y: r.midY)) { tap = tv.offset(from: tv.beginningOfDocument, to: p) == 5 }
        SelfTest.log(tap ? "live hand tap PASS" : "live hand tap FAIL")
        SelfTest.picture("live-hand-typing")
        SelfTest.log("snap live-hand-typing")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self = self else { SelfTest.busy -= 1; return }
            self.endTextEditing()
            // (not on the page yet: the ink stays up)
            SelfTest.log(self.heldInk[o.id] != nil ? "live hand stays up PASS" : "live hand stays up FAIL")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                SelfTest.busy -= 1
                guard let self = self else { return }
                let mine = self.model.on(o.ownerId).filter { $0.isStroke && !was.contains($0.id) }.sorted { $0.z < $1.z }
                var move: CGFloat = mine.count == live.count ? 0 : 999
                for (a, r) in zip(mine, live) {
                    let b = Ink.strokePath(points: a.points, tool: a.tool, size: a.size, pressure: a.pressure).boundingBoxOfPath.offsetBy(dx: CGFloat(a.x - o.x), dy: CGFloat(a.y - o.y))
                    move = max(move, abs(b.minX - r.minX), abs(b.minY - r.minY), abs(b.maxX - r.maxX), abs(b.maxY - r.maxY))
                }
                let clean = self.heldInk.isEmpty && self.model.objects[o.id] == nil
                SelfTest.log(move < 1 && clean ? "live hand closes in place PASS (moved \(move))" : "live hand closes in place FAIL (moved \(move), strokes \(live.count) → \(mine.count), clean \(clean))")
                SelfTest.picture("live-hand-done")
                SelfTest.log("snap live-hand-done")
                self.handwritingId = hand
                self.setTool(.ink(self.config.penType))
            }
        }
    }
}
