import Foundation

/// Geometry of the Underline tool, and the curve through a sampled line (mirrored for the web in
/// src/canvas/underline.ts). `height` and `spacing` are multipliers of the style's own look: 1 = as designed.
public struct UnderlineShape: Equatable {
    public var kind: String = "line"          // line, polygon, ellipse
    public var points: [Double] = []          // x, y, x, y… (page)
    public var box: [Double] = []             // ellipse: x, y, width, height
    public var filled: Bool = false
    public var dash: Bool = false
    public var dotted: Bool = false
    public var dashScale: Double = 1
    public var curve: Bool = false            // drawn as a smooth curve through the points
    public var strokeWidth: Double = 0
    public var opacity: Double = 1
    public init() {}
}

public enum UnderlineGeometry {
    public static let heightRange: ClosedRange<Double> = 0.5...3
    public static let spacingRange: ClosedRange<Double> = 0.6...3

    public static func hasHeight(_ style: String) -> Bool {
        ["double", "wavy", "swoosh", "diamond", "ring", "star", "marker", "arrow", "bracket"].contains(style)
    }

    public static func hasSpacing(_ style: String) -> Bool {
        ["wavy", "dashed", "dotted", "ring"].contains(style)
    }

    /// a size made bigger by `k`, but never so big that a short line's ornaments cross over
    static func sized(_ base: Double, _ k: Double, limit: Double) -> Double {
        k <= 1 ? base * k : min(base * k, max(base, limit))
    }

    /// the parts of an underline from where the drag started to where it is now, level with the start.
    /// Patterns (waves, dashes, dots) are anchored at the start, so they don't crawl while you drag.
    public static func parts(style: String, start: Double, end: Double, y: Double, width sw: Double, height: Double = 1, spacing: Double = 1) -> [UnderlineShape] {
        let x0: Double = min(start, end)
        let x1: Double = max(start, end)
        let dir: Double = end < start ? -1 : 1
        let length: Double = max(8, x1 - x0)
        let cx: Double = x0 + length / 2

        func line(_ pts: [Double]) -> UnderlineShape {
            var s = UnderlineShape()
            s.points = pts
            s.strokeWidth = sw
            return s
        }
        func level(_ a: Double, _ b: Double, _ yy: Double) -> UnderlineShape { line([a, yy, b, yy]) }
        func polygon(_ pts: [Double]) -> UnderlineShape {
            var s = UnderlineShape()
            s.kind = "polygon"
            s.points = pts
            s.filled = true
            s.strokeWidth = 0.8
            return s
        }
        func ellipse(_ bx: Double, _ by: Double, _ d: Double, filled: Bool) -> UnderlineShape {
            var s = UnderlineShape()
            s.kind = "ellipse"
            s.box = [bx, by, d, d]
            s.filled = filled
            s.strokeWidth = sw
            return s
        }

        switch style {
        case "double":
            // (closed up, the two still show as two lines)
            let usual: Double = max(3, sw * 1.6)
            let g: Double = max(min(usual, sw + 1), usual * height)
            return [level(x0, x1, y - g / 2), level(x0, x1, y + g / 2)]
        case "wavy":
            let amp: Double = max(2.2, sw * 1.2) * height
            let wl: Double = max(9, sw * 5) * spacing
            let span: Double = abs(end - start)
            let step: Double = wl / 16
            var pts: [Double] = []
            var u: Double = 0
            var k: Int = 0
            // whole steps from the start (the points already there stay where they are), then the very end
            while u < span - step * 0.25 {
                pts.append(start + dir * u)
                pts.append(y - amp * sin(u / wl * 2 * Double.pi))
                k += 1
                u = Double(k) * step
            }
            pts.append(end)
            pts.append(y - amp * sin(span / wl * 2 * Double.pi))
            var w = line(pts)
            w.curve = true
            return [w]
        case "dashed", "dotted":
            var s = line([start, y, end, y])
            s.dash = style == "dashed"
            s.dotted = style == "dotted"
            s.dashScale = spacing
            return [s]
        case "swoosh":
            let amp: Double = max(3, sw * 1.6) * height
            var pts: [Double] = []
            for i in 0...28 {
                let t: Double = Double(i) / 28
                let u: Double = 1 - t
                pts.append(x0 + (x1 - x0) * t)
                pts.append(y + 6 * amp * u * t * (t - u))
            }
            var s = line(pts)
            s.curve = true
            return [s]
        case "diamond":
            let d: Double = sized(max(8, sw * 3.6), height, limit: length / 4)
            func diamond(_ c: Double) -> UnderlineShape { polygon([c - d, y, c, y - d * 0.45, c + d, y, c, y + d * 0.45]) }
            return [level(x0 + d * 2, x1 - d * 2, y), diamond(x0 + d), diamond(x1 - d)]
        case "ring":
            let r: Double = sized(max(5.5, sw * 2.6), height, limit: length / 4)
            let gap: Double = r + sized(max(3, sw), spacing, limit: length / 6)
            return [level(x0, cx - gap, y), level(cx + gap, x1, y),
                    ellipse(cx - r, y - r, r * 2, filled: false), ellipse(cx - r / 3, y - r / 3, r / 1.5, filled: true)]
        case "star":
            let big: Double = sized(max(8, sw * 4), height, limit: length / 3)
            let k: Double = big * 0.28
            let d: Double = max(2.4, sw * 1.1)
            let star: [Double] = [cx, y - big, cx + k, y - k, cx + big, y, cx + k, y + k,
                                  cx, y + big, cx - k, y + k, cx - big, y, cx - k, y - k]
            return [level(x0 + d * 2, x1 - d * 2, y), polygon(star),
                    ellipse(x0, y - d, d * 2, filled: true), ellipse(x1 - d * 2, y - d, d * 2, filled: true)]
        case "marker":
            var s = level(x0, x1, y)
            s.strokeWidth = max(8, sw * 4) * height
            s.opacity = 0.4
            return [s]
        case "arrow":
            let h: Double = sized(max(7, sw * 3.4), height, limit: length / 2)
            return [level(x0, x1 - h, y), polygon([x1, y, x1 - h * 1.4, y - h * 0.6, x1 - h * 1.1, y, x1 - h * 1.4, y + h * 0.6])]
        case "bracket":
            let h: Double = max(6, sw * 3) * height
            return [line([x0, y - h, x0, y, x1, y, x1, y - h])]
        default:
            return [level(x0, x1, y)]
        }
    }

    // MARK: smooth curves

    /// cubic Béziers through the points: c1x, c1y, c2x, c2y, x, y for each segment after the first point.
    /// Handles are a third of each segment long, so an uneven last step can't make a hook.
    public static func bezier(_ p: [Double]) -> [Double] {
        let n: Int = p.count / 2
        if n < 2 { return [] }
        func unit(_ x: Double, _ y: Double) -> (Double, Double) {
            let l: Double = hypot(x, y)
            return l > 0 ? (x / l, y / l) : (0, 0)
        }
        var tangents: [(Double, Double)] = Array(repeating: (0.0, 0.0), count: n)
        for i in 0..<n {
            let a: Int = max(0, i - 1), b: Int = min(n - 1, i + 1)
            tangents[i] = unit(p[b * 2] - p[a * 2], p[b * 2 + 1] - p[a * 2 + 1])
        }
        if n > 2 {
            // the ends: the curve carries on, rather than going flat along the first step
            let f = unit(p[2] - p[0], p[3] - p[1])
            tangents[0] = unit(2 * f.0 - tangents[1].0, 2 * f.1 - tangents[1].1)
            let l = unit(p[(n - 1) * 2] - p[(n - 2) * 2], p[(n - 1) * 2 + 1] - p[(n - 2) * 2 + 1])
            tangents[n - 1] = unit(2 * l.0 - tangents[n - 2].0, 2 * l.1 - tangents[n - 2].1)
        }
        var out: [Double] = []
        out.reserveCapacity((n - 1) * 6)
        for i in 0..<(n - 1) {
            let ax: Double = p[i * 2], ay: Double = p[i * 2 + 1]
            let bx: Double = p[i * 2 + 2], by: Double = p[i * 2 + 3]
            let h: Double = hypot(bx - ax, by - ay) / 3
            out.append(ax + tangents[i].0 * h)
            out.append(ay + tangents[i].1 * h)
            out.append(bx - tangents[i + 1].0 * h)
            out.append(by - tangents[i + 1].1 * h)
            out.append(bx)
            out.append(by)
        }
        return out
    }

    // MARK: underlines drawn before (plain points, no note of their style)

    /// a wavy underline as it used to be stored (evenly spaced samples of a sine): its height and wave length
    public static func sampledWave(_ p: [Double]) -> (amp: Double, length: Double)? {
        let n: Int = p.count / 2
        if n < 9 || p.count % 2 != 0 { return nil }
        let dx: Double = p[2] - p[0]
        let y0: Double = p[1]
        let d1: Double = p[3] - y0
        if abs(dx) < 0.0001 || abs(d1) < 0.05 { return nil }
        let c: Double = (p[5] - y0) / (2 * d1)
        if !(c > 0.3 && c < 0.99) { return nil }
        let theta: Double = acos(c)
        let amp: Double = abs(d1) / sin(theta)
        for i in 1..<(n - 1) {
            if abs((p[(i + 1) * 2] - p[i * 2]) - dx) > abs(dx) * 0.001 { return nil }
            let r: Double = (p[(i + 1) * 2 + 1] - y0) + (p[(i - 1) * 2 + 1] - y0) - 2 * c * (p[i * 2 + 1] - y0)
            if abs(r) > amp * 0.01 { return nil }
        }
        return (amp, 2 * Double.pi * abs(dx) / theta)
    }

    /// a swoosh as it used to be stored (29 samples of its curve): its height
    public static func sampledSwoosh(_ p: [Double]) -> Double? {
        if p.count != 58 { return nil }
        let y0: Double = p[1]
        let dx: Double = p[2] - p[0]
        func f(_ i: Int) -> Double { let t: Double = Double(i) / 28; return 6 * (1 - t) * t * (t - (1 - t)) }
        let amp: Double = (p[15] - y0) / f(7)
        if abs(dx) < 0.0001 || !(amp > 0.5) { return nil }
        for i in 1...28 {
            if abs((p[i * 2] - p[i * 2 - 2]) - dx) > abs(dx) * 0.001 { return nil }
            if abs(p[i * 2 + 1] - y0 - amp * f(i)) > amp * 0.01 { return nil }
        }
        return amp
    }

    /// whether a stored line is to be drawn as a curve
    public static func isCurve(points: [Double], flagged: Bool) -> Bool {
        if points.count < 6 { return false }
        return flagged || sampledWave(points) != nil || sampledSwoosh(points) != nil
    }
}
