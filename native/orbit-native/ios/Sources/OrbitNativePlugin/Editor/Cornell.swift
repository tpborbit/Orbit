import CoreGraphics

/// The Cornell notes page (template "cornell"), in page points — the same numbers as the web app
/// (src/canvas/cornell.ts) and Android (NotebookView.java): the title line at y 72, the cue column at 30 % of the
/// width down to the summary line at 80 % of the height (on the 24 pt rule), ruled lines every 24 pt.
enum Cornell {
    typealias Seg = (CGPoint, CGPoint)
    static func lines(w: CGFloat, h: CGFloat) -> (frame: [Seg], rules: [Seg]) {
        let top: CGFloat = 72
        let cue = (w * 0.3).rounded()
        let sum = 24 * (h * 0.8 / 24).rounded()
        let frame: [Seg] = [(CGPoint(x: 24, y: top), CGPoint(x: w - 24, y: top)), (CGPoint(x: cue, y: top), CGPoint(x: cue, y: sum)), (CGPoint(x: 24, y: sum), CGPoint(x: w - 24, y: sum))]
        var rules: [Seg] = []
        var y = top + 24
        while y < sum { rules.append((CGPoint(x: cue + 8, y: y), CGPoint(x: w - 24, y: y))); y += 24 }
        y = sum + 24
        while y < h - 24 { rules.append((CGPoint(x: 24, y: y), CGPoint(x: w - 24, y: y))); y += 24 }
        return (frame, rules)
    }

    /// into a path (or a context), scaled by k
    static func add(_ segs: [Seg], to path: CGMutablePath, k: CGFloat = 1) {
        for s in segs { path.move(to: CGPoint(x: s.0.x * k, y: s.0.y * k)); path.addLine(to: CGPoint(x: s.1.x * k, y: s.1.y * k)) }
    }
}
