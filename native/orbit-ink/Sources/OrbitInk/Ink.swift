import Foundation
import CoreGraphics

/// The pens. Raw values match the web app's `InkTool`.
public enum InkTool: String, CaseIterable {
    case pen, fountain, ballpoint, brush, pencil, highlighter
}

public struct InkPreset {
    public let thinning, smoothing, streamline, opacity, taperStart, taperEnd: Double
}

/// Port of src/canvas/ink.ts + the stroke smoothing in src/canvas/geometry.ts.
/// Points are flat [x, y, pressure, x, y, pressure, …] like the saved strokes.
public enum Ink {
    public static let presets: [InkTool: InkPreset] = [
        .fountain: InkPreset(thinning: 0.72, smoothing: 0.62, streamline: 0.28, opacity: 1, taperStart: 0, taperEnd: 10),
        .pen: InkPreset(thinning: 0.55, smoothing: 0.55, streamline: 0.25, opacity: 1, taperStart: 0, taperEnd: 0),
        .ballpoint: InkPreset(thinning: 0.08, smoothing: 0.45, streamline: 0.2, opacity: 1, taperStart: 0, taperEnd: 0),
        .brush: InkPreset(thinning: 0.9, smoothing: 0.7, streamline: 0.35, opacity: 0.96, taperStart: 30, taperEnd: 55),
        .pencil: InkPreset(thinning: 0.3, smoothing: 0.5, streamline: 0.2, opacity: 1, taperStart: 0, taperEnd: 0),
        .highlighter: InkPreset(thinning: 0, smoothing: 0.6, streamline: 0.6, opacity: 0.35, taperStart: 0, taperEnd: 0),
    ]

    public static func preset(_ t: InkTool) -> InkPreset { presets[t] ?? presets[.pen]! }

    static let nib = 40 * Double.pi / 180
    static let K = 16.0

    /// spacing of the smoothed points for a pen size (same as the web app's inkStep)
    public static func step(for size: Double) -> Double { min(2.5, max(0.6, size * 0.3)) }

    // MARK: width shaping

    public static func smoothAlong(_ values: [Double], _ points: [Double], _ sigma: Double) -> [Double] {
        let n = values.count
        if n < 3 || sigma <= 0 { return values }
        var s = [0.0]
        for i in 1..<n { s.append(s[i - 1] + hypot(points[i * 3] - points[i * 3 - 3], points[i * 3 + 1] - points[i * 3 - 2])) }
        var out = [Double](repeating: 0, count: n)
        let reach = sigma * 2.5
        var lo = 0, hi = 0
        for i in 0..<n {
            while s[i] - s[lo] > reach { lo += 1 }
            while hi + 1 < n && s[hi + 1] - s[i] <= reach { hi += 1 }
            var sum = 0.0, wsum = 0.0
            for j in lo...hi {
                let d = (s[j] - s[i]) / sigma
                let w = exp(-0.5 * d * d)
                sum += values[j] * w
                wsum += w
            }
            out[i] = wsum != 0 ? sum / wsum : values[i]
        }
        return out
    }

    static func nibFactor(_ points: [Double], _ span: Double) -> [Double] {
        let n = points.count / 3
        var s = [0.0]
        if n > 1 { for i in 1..<n { s.append(s[i - 1] + hypot(points[i * 3] - points[i * 3 - 3], points[i * 3 + 1] - points[i * 3 - 2])) } }
        var out: [Double] = []
        var a = 0, b = 0
        for i in 0..<n {
            while a < i && s[i] - s[a + 1] >= span / 2 { a += 1 }
            while b < n - 1 && s[b] - s[i] < span / 2 { b += 1 }
            let dx = points[b * 3] - points[a * 3]
            let dy = points[b * 3 + 1] - points[a * 3 + 1]
            out.append(dx != 0 || dy != 0 ? abs(sin(atan2(dy, dx) - nib)) : 0.6)
        }
        return out
    }

    static func shapeInput(_ points: [Double], tool: InkTool, pressure: Bool, size rawSize: Double) -> (input: [(Double, Double, Double)], simulate: Bool) {
        let n = points.count / 3
        var input: [(Double, Double, Double)] = []
        let size = max(0.5, rawSize != 0 ? rawSize : 2)
        switch tool {
        case .fountain, .pen:
            var width = (0..<n).map { pressure ? points[$0 * 3 + 2] : 0.6 }
            if tool == .fountain {
                let dir = nibFactor(points, max(1.5, size * 2))
                width = width.enumerated().map { i, p in min(1, max(0.05, p * (0.5 + 0.8 * dir[i]))) }
            }
            width = smoothAlong(width, points, max(0.6, size * 0.9))
            for i in 0..<n { input.append((points[i * 3], points[i * 3 + 1], width[i])) }
            return (input, tool == .pen ? !pressure : false)
        case .ballpoint:
            for i in 0..<n { input.append((points[i * 3], points[i * 3 + 1], pressure ? 0.45 + 0.12 * points[i * 3 + 2] : 0.5)) }
            return (input, false)
        case .brush:
            let w = smoothAlong((0..<n).map { pressure ? pow(points[$0 * 3 + 2], 0.8) : 0.5 }, points, max(0.6, size * 0.6))
            for i in 0..<n { input.append((points[i * 3], points[i * 3 + 1], w[i])) }
            return (input, !pressure)
        case .pencil, .highlighter:
            for i in 0..<n { input.append((points[i * 3], points[i * 3 + 1], points[i * 3 + 2])) }
            return (input, !pressure && tool != .highlighter)
        }
    }

    // MARK: outline

    /// Outline polygon of a stroke (same as the web app's strokeOutline).
    public static func outline(_ points: [Double], tool: InkTool, size: Double, pressure: Bool, complete: Bool = true) -> [V] {
        if tool == .highlighter { return highlighterOutline(points, size: size) }
        let p = preset(tool)
        let (input, simulate) = shapeInput(points, tool: tool, pressure: pressure, size: size)
        let scaled = input.map { PF.In(x: $0.0 * K, y: $0.1 * K, p: $0.2) }
        let sp = PF.strokePoints(scaled, streamline: p.streamline, size: 1e-6, last: complete)
        if sp.isEmpty { return [] }
        let o = PF.Options(size: size * K, thinning: tool == .highlighter ? 0 : p.thinning, smoothing: p.smoothing, simulate: simulate,
                           taperStart: p.taperStart * K, taperEnd: p.taperEnd * K, last: complete)
        return PF.outline(sp, o).map { V($0.x / K, $0.y / K) }
    }

    /// Highlighter: the same width all along with round ends exactly as wide as the line (no big blob at the
    /// start that then narrows). Same as the web's highlighterOutline (ink.ts).
    public static func highlighterOutline(_ points: [Double], size: Double) -> [V] {
        var xy: [(Double, Double)] = []
        var i = 0
        while i + 1 < points.count {
            if let last = xy.last, hypot(points[i] - last.0, points[i + 1] - last.1) < 0.3 { i += 3; continue }
            xy.append((points[i], points[i + 1]))
            i += 3
        }
        let h = max(0.5, size) / 2
        func cap(_ cx: Double, _ cy: Double, _ from: Double, _ steps: Int = 8) -> [V] {
            var out: [V] = []
            for k in 0..<(steps - 1) {
                let a: Double = from - Double.pi * Double(k + 1) / Double(steps)
                out.append(V(cx + cos(a) * h, cy + sin(a) * h))
            }
            return out
        }
        if xy.count < 2 {
            let (x, y) = xy.first ?? (points.first ?? 0, points.count > 1 ? points[1] : 0)
            var dot: [V] = []
            for k in 0..<16 {
                let a: Double = Double(k) / 16 * 2 * Double.pi
                dot.append(V(x + cos(a) * h, y + sin(a) * h))
            }
            return dot
        }
        var c = xy
        for _ in 0..<2 {
            let prev = c
            var next: [(Double, Double)] = prev
            if prev.count > 2 {
                for k in 1..<(prev.count - 1) {
                    let sx: Double = prev[k - 1].0 + 2 * prev[k].0 + prev[k + 1].0
                    let sy: Double = prev[k - 1].1 + 2 * prev[k].1 + prev[k + 1].1
                    next[k] = (sx / 4, sy / 4)
                }
            }
            c = next
        }
        var left: [V] = [], right: [V] = []
        for k in 0..<c.count {
            let a = c[max(0, k - 1)], b = c[min(c.count - 1, k + 1)]
            var l = hypot(b.0 - a.0, b.1 - a.1)
            if l == 0 { l = 1 }
            let dx = (b.0 - a.0) / l, dy = (b.1 - a.1) / l
            left.append(V(c[k].0 - dy * h, c[k].1 + dx * h))
            right.append(V(c[k].0 + dy * h, c[k].1 - dx * h))
        }
        // round ends: half circles of the line's own width, around the last and the first point
        let n = c.count
        func aL(_ i: Int) -> Double { atan2(left[i].y - c[i].1, left[i].x - c[i].0) }
        let endCap = cap(c[n - 1].0, c[n - 1].1, aL(n - 1))
        let startCap = cap(c[0].0, c[0].1, aL(0) + .pi)
        return left + endCap + right.reversed() + startCap
    }

    /// Outline → closed path, with the same quadratic smoothing as the web's SVG path.
    public static func path(_ pts: [V]) -> CGMutablePath {
        let path = CGMutablePath()
        let len = pts.count
        if len == 0 { return path }
        if len < 4 {
            path.addEllipse(in: CGRect(x: pts[0].x - 0.5, y: pts[0].y - 0.5, width: 1, height: 1))
            return path
        }
        func cg(_ v: V) -> CGPoint { CGPoint(x: v.x, y: v.y) }
        func avg(_ a: V, _ b: V) -> V { V((a.x + b.x) / 2, (a.y + b.y) / 2) }
        path.move(to: cg(pts[0]))
        var ctrl = pts[1]
        var cur = avg(pts[1], pts[2])
        path.addQuadCurve(to: cg(cur), control: cg(ctrl))
        // SVG "T": each control point is the previous one mirrored through the current point
        var i = 2
        while i < len - 1 {
            let target = avg(pts[i], pts[i + 1])
            ctrl = V(2 * cur.x - ctrl.x, 2 * cur.y - ctrl.y)
            path.addQuadCurve(to: cg(target), control: cg(ctrl))
            cur = target
            i += 1
        }
        path.closeSubpath()
        return path
    }

    /// Path of a saved stroke (points relative to the object).
    public static func strokePath(points: [Double], tool: InkTool, size: Double, pressure: Bool) -> CGMutablePath {
        var pts = points
        if pts.count == 3 { pts += [pts[0] + 0.1, pts[1] + 0.1, pts[2]] }
        return path(outline(pts, tool: tool, size: size, pressure: pressure, complete: true))
    }

    // MARK: smoothing while writing (geometry.ts)

    public static func resample(_ points: [Double], _ step: Double) -> [Double] {
        if points.count < 6 { return points }
        var out = [points[0], points[1], points[2]]
        var i = 3
        while i < points.count {
            let x0 = out[out.count - 3], y0 = out[out.count - 2], p0 = out[out.count - 1]
            let x1 = points[i], y1 = points[i + 1], p1 = points[i + 2]
            let d = hypot(x1 - x0, y1 - y0)
            if d > step {
                let n = Int(ceil(d / step))
                if n > 1 { for k in 1..<n { let t = Double(k) / Double(n); out += [x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, p0 + (p1 - p0) * t] } }
            }
            out += [x1, y1, p1]
            i += 3
        }
        return out
    }

    /// a point while smoothing (a small array for each one was made and copied for every point, at every move of the Pencil)
    struct P3 {
        var x: Double, y: Double, p: Double
        init(_ x: Double, _ y: Double, _ p: Double) { self.x = x; self.y = y; self.p = p }
    }

    static func denoise(_ P: inout [P3], _ sigma: Double) {
        let n = P.count
        if n < 3 || !(sigma > 0) { return }
        var S = [0.0]
        for i in 1..<n { S.append(S[i - 1] + hypot(P[i].x - P[i - 1].x, P[i].y - P[i - 1].y)) }
        let total = S[n - 1]
        let src = P
        for i in 1..<(n - 1) {
            let r = min(2.5 * sigma, S[i], total - S[i])
            if r <= 0 { continue }
            var wx = 0.0, wy = 0.0, wp = 0.0, w = 0.0
            var j = i
            while j >= 0 && S[i] - S[j] <= r {
                let k = exp(-0.5 * pow((S[i] - S[j]) / sigma, 2))
                wx += k * src[j].x; wy += k * src[j].y; wp += k * src[j].p; w += k
                j -= 1
            }
            j = i + 1
            while j < n && S[j] - S[i] <= r {
                let k = exp(-0.5 * pow((S[j] - S[i]) / sigma, 2))
                wx += k * src[j].x; wy += k * src[j].y; wp += k * src[j].p; w += k
                j += 1
            }
            P[i] = P3(wx / w, wy / w, wp / w)
        }
    }

    /// De-jitter, calm tremor, then a centripetal Catmull–Rom spline (same as the web app's smoothInk).
    public static func smooth(_ points: [Double], step: Double, minDist: Double = 0.4) -> [Double] {
        let n0 = points.count / 3
        if n0 < 2 { return points }
        var P: [P3] = [P3(points[0], points[1], points[2])]
        P.reserveCapacity(n0)
        for i in 1..<n0 {
            let q = P3(points[i * 3], points[i * 3 + 1], points[i * 3 + 2])
            let l = P[P.count - 1]
            if hypot(q.x - l.x, q.y - l.y) >= minDist || i == n0 - 1 { P.append(q) } else { P[P.count - 1].p = max(l.p, q.p) }
        }
        if P.count < 3 { return resample(P.flatMap { (v: P3) -> [Double] in [v.x, v.y, v.p] }, step) }
        denoise(&P, minDist * 2)
        var out: [Double] = [P[0].x, P[0].y, P[0].p]
        func tj(_ a: P3, _ b: P3) -> Double { sqrt(max(1e-6, hypot(b.x - a.x, b.y - a.y))) }
        /// one coordinate of the spline between b and c, at t
        func at(_ t: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double, _ t1: Double, _ t2: Double, _ t3: Double) -> Double {
            let A1: Double = (t1 - t) / t1 * a + t / t1 * b
            let A2: Double = (t2 - t) / (t2 - t1) * b + (t - t1) / (t2 - t1) * c
            let A3: Double = (t3 - t) / (t3 - t2) * c + (t - t2) / (t3 - t2) * d
            let B1: Double = (t2 - t) / t2 * A1 + t / t2 * A2
            let B2: Double = (t3 - t) / (t3 - t1) * A2 + (t - t1) / (t3 - t1) * A3
            return (t2 - t) / (t2 - t1) * B1 + (t - t1) / (t2 - t1) * B2
        }
        for i in 0..<(P.count - 1) {
            let p1 = P[i], p2 = P[i + 1]
            let p0 = i > 0 ? P[i - 1] : P3(2 * p1.x - p2.x, 2 * p1.y - p2.y, p1.p)
            let p3 = i + 2 < P.count ? P[i + 2] : P3(2 * p2.x - p1.x, 2 * p2.y - p1.y, p2.p)
            let d = hypot(p2.x - p1.x, p2.y - p1.y)
            let segs = max(1, Int(ceil(d / step)))
            let t1 = tj(p0, p1)
            let t2 = t1 + tj(p1, p2)
            let t3 = t2 + tj(p2, p3)
            for k in 1...segs {
                let t = t1 + (t2 - t1) * Double(k) / Double(segs)
                let x = at(t, p0.x, p1.x, p2.x, p3.x, t1, t2, t3)
                let y = at(t, p0.y, p1.y, p2.y, p3.y, t1, t2, t3)
                let pr = p1.p + (p2.p - p1.p) * Double(k) / Double(segs)
                out.append(x.isFinite ? x : p2.x)
                out.append(y.isFinite ? y : p2.y)
                out.append(pr)
            }
        }
        return out
    }

    /// Keep the end of a Pencil stroke at a steady width (no pinch at lift-off).
    public static func steadyLiftOff(_ points: [Double], tail: Int = 8) -> [Double] {
        let n = points.count / 3
        if n < 4 { return points }
        var out = points
        let refEnd = max(1, n - tail)
        let refStart = max(0, refEnd - 6)
        var ref = 0.0
        for i in refStart..<refEnd { ref = max(ref, out[i * 3 + 2]) }
        if ref == 0 { return out }
        let floor = ref * 0.7
        for i in refEnd..<n where out[i * 3 + 2] < floor { out[i * 3 + 2] = floor }
        return out
    }

    /// Highlighter: a roughly straight swipe becomes a straight line (level within 5°), else nil.
    public static func straighten(_ points: [Double], scale: Double) -> [Double]? {
        let n = points.count / 3
        if n < 2 { return nil }
        let x0 = points[0], y0 = points[1]
        let x1 = points[(n - 1) * 3], y1 = points[(n - 1) * 3 + 1]
        let L = hypot(x1 - x0, y1 - y0)
        if L * scale < 14 { return nil }
        var path = 0.0, dev = 0.0, pSum = 0.0, ySum = 0.0
        for i in 0..<n {
            let x = points[i * 3], y = points[i * 3 + 1]
            pSum += points[i * 3 + 2]
            ySum += y
            if i > 0 { path += hypot(x - points[(i - 1) * 3], y - points[(i - 1) * 3 + 1]) }
            dev = max(dev, abs((x1 - x0) * (y0 - y) - (x0 - x) * (y1 - y0)) / L)
        }
        if path > L * 1.2 { return nil }
        if dev * scale > max(7, 0.1 * L * scale) { return nil }
        let p = pSum / Double(n)
        var ay = y0, by = y1
        let angle = abs(atan2(y1 - y0, x1 - x0))
        if angle < 5 * Double.pi / 180 || angle > Double.pi - 5 * Double.pi / 180 { ay = ySum / Double(n); by = ay }
        let steps = max(2, Int(ceil(L / 2)))
        var out: [Double] = []
        for i in 0...steps { out += [x0 + (x1 - x0) * Double(i) / Double(steps), ay + (by - ay) * Double(i) / Double(steps), p] }
        return out
    }

    /// Bounding box (padded by the pen size) and points relative to it — the saved stroke's geometry.
    public static func geometry(_ abs: [Double], size: Double) -> (x: Double, y: Double, width: Double, height: Double, points: [Double]) {
        var x1 = Double.infinity, y1 = Double.infinity, x2 = -Double.infinity, y2 = -Double.infinity
        var i = 0
        while i < abs.count {
            x1 = min(x1, abs[i]); y1 = min(y1, abs[i + 1]); x2 = max(x2, abs[i]); y2 = max(y2, abs[i + 1])
            i += 3
        }
        let bx = x1 - size, by = y1 - size
        var rel: [Double] = []
        rel.reserveCapacity(abs.count)
        i = 0
        while i < abs.count { rel += [abs[i] - bx, abs[i + 1] - by, abs[i + 2]]; i += 3 }
        return (bx, by, x2 - x1 + size * 2, y2 - y1 + size * 2, rel)
    }
}
