import Foundation

/// A stroke held still at its end, turned into a clean shape (port of src/canvas/recognize.ts).
public enum RecognizedShape: Equatable {
    case line([Double])                      // x1, y1, x2, y2
    case rect(Double, Double, Double, Double) // x, y, width, height
    case ellipse(Double, Double, Double, Double)
    case polygon([Double])                   // x, y, x, y…
}

public enum Recognize {
    struct P { var x: Double; var y: Double }
    static func d(_ a: P, _ b: P) -> Double { hypot(a.x - b.x, a.y - b.y) }

    static func perpDist(_ p: P, _ a: P, _ b: P) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let l = hypot(dx, dy)
        if l == 0 { return d(p, a) }
        return abs(dy * p.x - dx * p.y + b.x * a.y - b.y * a.x) / l
    }

    static func rdp(_ pts: [P], _ eps: Double) -> [P] {
        if pts.count < 3 { return pts }
        var maxD = 0.0, idx = 0
        for i in 1..<(pts.count - 1) {
            let dd = perpDist(pts[i], pts[0], pts[pts.count - 1])
            if dd > maxD { maxD = dd; idx = i }
        }
        if maxD <= eps { return [pts[0], pts[pts.count - 1]] }
        let a = rdp(Array(pts[0...idx]), eps)
        let b = rdp(Array(pts[idx...]), eps)
        return Array(a.dropLast()) + b
    }

    static func angleAt(_ a: P, _ b: P, _ c: P) -> Double {
        let v1 = P(x: a.x - b.x, y: a.y - b.y), v2 = P(x: c.x - b.x, y: c.y - b.y)
        let den = hypot(v1.x, v1.y) * hypot(v2.x, v2.y)
        let cosv = (v1.x * v2.x + v1.y * v2.y) / (den != 0 ? den : 1)
        return acos(max(-1, min(1, cosv))) * 180 / Double.pi
    }

    /// line, rectangle, ellipse / circle, triangle or polygon from flat [x, y, pressure…]; nil if none
    public static func shape(_ flat: [Double]) -> RecognizedShape? {
        var pts: [P] = []
        var i = 0
        while i + 1 < flat.count { pts.append(P(x: flat[i], y: flat[i + 1])); i += 3 }
        if pts.count < 4 { return nil }
        var L = 0.0
        for k in 1..<pts.count { L += d(pts[k - 1], pts[k]) }
        let minX = pts.map { $0.x }.min()!, maxX = pts.map { $0.x }.max()!
        let minY = pts.map { $0.y }.min()!, maxY = pts.map { $0.y }.max()!
        let w = maxX - minX, h = maxY - minY
        let diag = hypot(w, h)
        if diag < 12 { return nil }
        let start = pts[0], end = pts[pts.count - 1]
        let D = d(start, end)
        if D / L > 0.9 { return .line([start.x, start.y, end.x, end.y]) }
        // a hand-drawn line with a little wobble (and the jitter of holding still): every point stays close
        // to the straight line from start to end
        if D > 20 {
            var far = 0.0
            for p in pts { far = max(far, perpDist(p, start, end)) }
            if far < max(5, 0.07 * D) { return .line([start.x, start.y, end.x, end.y]) }
        }
        let closed = D < max(0.22 * diag, 14) && L > diag * 1.6
        if !closed { return nil }
        var simple = rdp(pts + [start], max(4, 0.07 * diag))
        if d(simple[0], simple[simple.count - 1]) < 1e-6 { simple = Array(simple.dropLast()) }
        let s0 = simple
        simple = s0.enumerated().filter { k, p in k == 0 || d(p, s0[k - 1]) > 0.12 * diag }.map { $0.1 }
        let cx = minX + w / 2, cy = minY + h / 2
        let dev = pts.reduce(0.0) { a, p in a + abs(hypot((p.x - cx) / max(w / 2, 1), (p.y - cy) / max(h / 2, 1)) - 1) } / Double(pts.count)
        let corners = simple.count
        let flatPts = simple.flatMap { [$0.x, $0.y] }
        if corners == 3 { return .polygon(flatPts) }
        if corners == 4 {
            let angles = (0..<4).map { k in angleAt(simple[(k + 3) % 4], simple[k], simple[(k + 1) % 4]) }
            let rightish = angles.allSatisfy { abs($0 - 90) < 28 }
            let e = simple[1]
            let tilt = abs((atan2(e.y - simple[0].y, e.x - simple[0].x) * 180 / Double.pi).truncatingRemainder(dividingBy: 90))
            let axisAligned = tilt < 14 || tilt > 76
            if rightish && axisAligned { return .rect(minX, minY, w, h) }
            if dev > 0.12 { return .polygon(flatPts) }
        }
        if dev < 0.16 { return .ellipse(minX, minY, w, h) }
        if corners >= 5 && corners <= 8 { return .polygon(flatPts) }
        return .ellipse(minX, minY, w, h)
    }

    /// nearest anchor within `tol`, or the point itself
    public static func snap(_ x: Double, _ y: Double, anchors: [(Double, Double)], tol: Double) -> (Double, Double) {
        var best: (Double, Double)? = nil
        var bd = tol
        for a in anchors {
            let dd = hypot(x - a.0, y - a.1)
            if dd <= bd { bd = dd; best = a }
        }
        return best ?? (x, y)
    }
}
