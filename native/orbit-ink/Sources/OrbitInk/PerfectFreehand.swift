import Foundation

/// A 2-D point / vector.
public struct V: Equatable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

@inline(__always) func add(_ a: V, _ b: V) -> V { V(a.x + b.x, a.y + b.y) }
@inline(__always) func sub(_ a: V, _ b: V) -> V { V(a.x - b.x, a.y - b.y) }
@inline(__always) func mul(_ a: V, _ n: Double) -> V { V(a.x * n, a.y * n) }
@inline(__always) func neg(_ a: V) -> V { V(-a.x, -a.y) }
@inline(__always) func per(_ a: V) -> V { V(a.y, -a.x) }
@inline(__always) func dpr(_ a: V, _ b: V) -> Double { a.x * b.x + a.y * b.y }
@inline(__always) func vlen(_ a: V) -> Double { hypot(a.x, a.y) }
@inline(__always) func uni(_ a: V) -> V { let l = vlen(a); return V(a.x / l, a.y / l) }
@inline(__always) func dist(_ a: V, _ b: V) -> Double { hypot(a.y - b.y, a.x - b.x) }
@inline(__always) func dist2(_ a: V, _ b: V) -> Double { let dx = a.x - b.x, dy = a.y - b.y; return dx * dx + dy * dy }
@inline(__always) func lrp(_ a: V, _ b: V, _ t: Double) -> V { add(a, mul(sub(b, a), t)) }
@inline(__always) func prj(_ a: V, _ b: V, _ c: Double) -> V { add(a, mul(b, c)) }
@inline(__always) func rotAround(_ a: V, _ c: V, _ r: Double) -> V {
    let s = sin(r), co = cos(r)
    let px = a.x - c.x, py = a.y - c.y
    return V(px * co - py * s + c.x, px * s + py * co + c.y)
}

/// Port of perfect-freehand 1.2.3 (getStrokePoints + getStrokeOutlinePoints), kept line-for-line
/// so its output matches the web app exactly (checked by golden tests).
enum PF {
    static let rateOfPressureChange = 0.275
    static let fixedPI = Double.pi + 0.0001
    static let startCapSegments = 13.0
    static let endCapSegments = 29.0
    static let cornerCapSegments = 13.0
    static let endNoiseThreshold = 3.0
    static let minStreamlineT = 0.15
    static let streamlineTRange = 0.85
    static let minRadius = 0.01
    static let defaultFirstPressure = 0.25
    static let defaultPressure = 0.5

    struct StrokePoint {
        var point: V
        var pressure: Double
        var vector: V
        var distance: Double
        var runningLength: Double
    }

    /// input points: x, y and an optional pressure
    struct In { var x: Double; var y: Double; var p: Double? }

    static func valid(_ p: Double?) -> Double? { if let p = p, p >= 0 { return p }; return nil }

    static func strokePoints(_ input: [In], streamline: Double, size: Double, last isComplete: Bool) -> [StrokePoint] {
        if input.isEmpty { return [] }
        let t = minStreamlineT + (1 - streamline) * streamlineTRange
        var pts = input
        if pts.count == 2 {
            let lastP = pts[1]
            pts = [pts[0]]
            for i in 1..<5 {
                let q = lrp(V(pts[0].x, pts[0].y), V(lastP.x, lastP.y), Double(i) / 4)
                pts.append(In(x: q.x, y: q.y, p: nil)) // (the web version drops the pressure here too)
            }
        }
        if pts.count == 1 {
            pts.append(In(x: pts[0].x + 1, y: pts[0].y + 1, p: pts[0].p))
        }
        var out: [StrokePoint] = [StrokePoint(point: V(pts[0].x, pts[0].y), pressure: valid(pts[0].p) ?? defaultFirstPressure, vector: V(1, 1), distance: 0, runningLength: 0)]
        var reached = false
        var running = 0.0
        var prev = out[0]
        let maxI = pts.count - 1
        for i in 1..<pts.count {
            let point: V = (isComplete && i == maxI) ? V(pts[i].x, pts[i].y) : lrp(prev.point, V(pts[i].x, pts[i].y), t)
            if point == prev.point { continue }
            let d = dist(point, prev.point)
            running += d
            if i < maxI && !reached {
                if running < size { continue }
                reached = true
            }
            prev = StrokePoint(point: point, pressure: valid(pts[i].p) ?? defaultPressure, vector: uni(sub(prev.point, point)), distance: d, runningLength: running)
            out.append(prev)
        }
        out[0].vector = out.count > 1 ? out[1].vector : V(0, 0)
        return out
    }

    static func simulatePressure(_ prev: Double, _ distance: Double, _ size: Double) -> Double {
        let sp = min(1, distance / size)
        let rp = min(1, 1 - sp)
        return min(1, prev + (rp - prev) * (sp * rateOfPressureChange))
    }

    static func radius(_ size: Double, _ thinning: Double, _ pressure: Double) -> Double {
        size * (0.5 - thinning * (0.5 - pressure))
    }

    struct Options {
        var size: Double
        var thinning: Double
        var smoothing: Double
        var simulate: Bool
        var taperStart: Double // 0 = none
        var taperEnd: Double
        var last: Bool
    }

    static func outline(_ points: [StrokePoint], _ o: Options) -> [V] {
        let size = o.size
        if points.isEmpty || size <= 0 { return [] }
        let startEase: (Double) -> Double = { t in t * (2 - t) }
        let endEase: (Double) -> Double = { t in let u = t - 1; return u * u * u + 1 }
        let totalLength = points[points.count - 1].runningLength
        let taperStart = o.taperStart
        let taperEnd = o.taperEnd
        let minDistance = pow(size * o.smoothing, 2)
        var leftPts: [V] = []
        var rightPts: [V] = []
        // initial pressure: average of the first points (no fat starts)
        var prevPressure = points[0].pressure
        for p in points.prefix(10) {
            var pr = p.pressure
            if o.simulate { pr = simulatePressure(prevPressure, p.distance, size) }
            prevPressure = (prevPressure + pr) / 2
        }
        // every point's pressure first (simulated or the Pencil's), then the ends evened out: the first and last few
        // points take the pressure of the line next to them, so the round ends are exactly as wide as the line
        // (a hard touch-down or a lift used to leave a knob at the start and a blob at the end)
        var pres = [Double](repeating: 0.5, count: points.count)
        var pp = prevPressure
        for i in 0..<points.count {
            let pr = o.simulate ? simulatePressure(pp, points[i].distance, size) : points[i].pressure
            pres[i] = pr
            pp = pr
        }
        evenEnds(&pres)
        var r = radius(size, o.thinning, pres[points.count - 1])
        var firstRadius: Double? = nil
        var prevVector = points[0].vector
        var prevLeft = points[0].point
        var prevRight = prevLeft
        var tempLeft = prevLeft
        var tempRight = prevRight
        var prevSharp = false

        for i in 0..<points.count {
            var pressure = pres[i]
            let point = points[i].point
            let vector = points[i].vector
            let distance = points[i].distance
            let running = points[i].runningLength
            let isLast = i == points.count - 1
            if !isLast && totalLength - running < endNoiseThreshold { continue }
            if o.thinning != 0 {
                _ = distance
                r = radius(size, o.thinning, pressure)
            } else {
                r = size / 2
            }
            if firstRadius == nil { firstRadius = r }
            let ts = running < taperStart ? startEase(running / taperStart) : 1
            let te = totalLength - running < taperEnd ? endEase((totalLength - running) / taperEnd) : 1
            r = max(minRadius, r * min(ts, te))

            let nextVector = (!isLast ? points[i + 1] : points[i]).vector
            let nextDpr = !isLast ? dpr(vector, nextVector) : 1.0
            let prevDpr = dpr(vector, prevVector)
            let isSharp = prevDpr < 0 && !prevSharp
            let isNextSharp = nextDpr < 0
            if isSharp || isNextSharp {
                let off = mul(per(prevVector), r)
                let step = 1 / cornerCapSegments
                var t = 0.0
                while t <= 1 {
                    tempLeft = rotAround(sub(point, off), point, fixedPI * t)
                    leftPts.append(tempLeft)
                    tempRight = rotAround(add(point, off), point, fixedPI * -t)
                    rightPts.append(tempRight)
                    t += step
                }
                prevLeft = tempLeft
                prevRight = tempRight
                if isNextSharp { prevSharp = true }
                continue
            }
            prevSharp = false
            if isLast {
                let off = mul(per(vector), r)
                leftPts.append(sub(point, off))
                rightPts.append(add(point, off))
                continue
            }
            let off = mul(per(lrp(nextVector, vector, nextDpr)), r)
            tempLeft = sub(point, off)
            let nearEnd = i <= 3 || i >= points.count - 4
            if nearEnd || dist2(prevLeft, tempLeft) > minDistance {
                leftPts.append(tempLeft)
                prevLeft = tempLeft
            }
            tempRight = add(point, off)
            if nearEnd || dist2(prevRight, tempRight) > minDistance {
                rightPts.append(tempRight)
                prevRight = tempRight
            }
            prevPressure = pressure
            prevVector = vector
        }

        let firstPoint = points[0].point
        let lastPoint = points.count > 1 ? points[points.count - 1].point : add(points[0].point, V(1, 1))
        var startCap: [V] = []
        var endCap: [V] = []
        if points.count == 1 {
            if !(taperStart != 0 || taperEnd != 0) || o.last {
                let fr = (firstRadius ?? 0) != 0 ? firstRadius! : r
                return dot(firstPoint, fr)
            }
        } else {
            if taperStart != 0 {
                // tapered start: no cap
            } else if let r0 = rightPts.first {
                let step = 1 / startCapSegments
                var t = step
                while t <= 1 {
                    startCap.append(rotAround(r0, firstPoint, fixedPI * t))
                    t += step
                }
            }
            let direction = per(neg(points[points.count - 1].vector))
            if taperEnd != 0 {
                endCap.append(lastPoint)
            } else {
                let start = prj(lastPoint, direction, r)
                let step = 1 / endCapSegments
                var t = step
                while t < 1 {
                    endCap.append(rotAround(start, lastPoint, fixedPI * 3 * t))
                    t += step
                }
            }
        }
        return leftPts + endCap + rightPts.reversed() + startCap
    }

    /// the first and last few pressures take the value of the line just inside them (no knob, no end blob)
    static func evenEnds(_ p: inout [Double]) {
        let n = p.count
        let k = min(4, (n - 1) / 3)
        guard k >= 1 else { return }
        let a = p[k..<min(n, 2 * k)].reduce(0, +) / Double(min(n, 2 * k) - k)
        let b = p[max(0, n - 2 * k)..<(n - k)].reduce(0, +) / Double(n - k - max(0, n - 2 * k))
        for i in 0..<k { p[i] = a; p[n - 1 - i] = b }
    }

    static func dot(_ center: V, _ r: Double) -> [V] {
        let offset = add(center, V(1, 1))
        let start = prj(center, uni(per(sub(center, offset))), -r)
        var out: [V] = []
        let step = 1 / startCapSegments
        var t = step
        while t <= 1 {
            out.append(rotAround(start, center, fixedPI * 2 * t))
            t += step
        }
        return out
    }
}
