import UIKit

/// The lasso's area and what it touches (page units).
final class LassoArea {
    enum Meeting { case no, touches, around }
    private let path: CGPath
    private let bounds: CGRect
    /// the band around the loop for lines of a given thickness (the loop meets a thick line's edge, not its middle)
    private var bands: [Int: CGPath] = [:]

    init(_ path: CGPath) {
        self.path = path
        bounds = path.boundingBoxOfPath
    }

    private func holds(_ p: CGPoint, _ thick: Double) -> Bool {
        if path.contains(p, using: .winding) { return true }
        let k = Int(thick.rounded())
        guard k >= 1, bounds.insetBy(dx: -CGFloat(k), dy: -CGFloat(k)).contains(p) else { return false }
        let band = bands[k] ?? path.copy(strokingWithWidth: CGFloat(k), lineCap: .round, lineJoin: .round, miterLimit: 2)
        bands[k] = band
        return band.contains(p, using: .winding)
    }

    /// `.touches`: a part of it (its line, or its edge) is in the loop; `.around`: the loop is wholly on it
    func meets(_ o: EdObject) -> Meeting {
        let kind = o.type == "shape" ? o.data["kind"] as? String ?? "rect" : ""
        let thick = o.isStroke ? o.size : (o.type == "shape" ? num(o.data["strokeWidth"], 2) : 0)
        let m = CGFloat(thick) + 2
        guard o.pageBounds.insetBy(dx: -m, dy: -m).intersects(bounds) else { return .no }
        let w = o.width, h = o.height
        var line: [CGPoint] = []
        var solid = true
        if o.isStroke {
            line = stride(from: 0, to: max(0, o.points.count - 1), by: 3).map { CGPoint(x: o.points[$0], y: o.points[$0 + 1]) }
            solid = false
        } else {
            let raw = (o.data["points"] as? [Any])?.map { num($0) } ?? []
            if o.type == "shape", raw.count >= 4 {
                line = stride(from: 0, to: raw.count - 1, by: 2).map { CGPoint(x: raw[$0], y: raw[$0 + 1]) }
                if kind == "polygon", let f = line.first { line.append(f) }
            } else if kind == "ellipse" {
                line = (0...48).map { (k: Int) -> CGPoint in
                    let a = Double(k) / 48 * 2 * .pi
                    return CGPoint(x: w / 2 + w / 2 * cos(a), y: h / 2 + h / 2 * sin(a))
                }
            } else {
                line = [CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w, y: h), CGPoint(x: 0, y: h), CGPoint(x: 0, y: 0)]
            }
            // an outline has no inside: circling something within a big frame doesn't pick the frame
            if o.type == "shape", !["tape", "washi"].contains(kind) {
                let fill = o.data["fill"] as? String ?? ""
                solid = !fill.isEmpty && fill != "transparent" && fill != "none" && kind != "line"
            }
        }
        guard let first = line.first else { return .no }
        let t = o.transform
        var last = first.applying(t)
        if holds(last, thick) { return .touches }
        for q in line.dropFirst() {
            let p = q.applying(t)
            // every 2 units along it, so a small loop can't slip between two points
            let n = max(1, min(400, Int((hypot(p.x - last.x, p.y - last.y) / 2).rounded(.up))))
            for k in 1...n {
                let f = CGFloat(k) / CGFloat(n)
                if holds(CGPoint(x: last.x + (p.x - last.x) * f, y: last.y + (p.y - last.y) * f), thick) { return .touches }
            }
            last = p
        }
        guard solid else { return .no }
        // its edge isn't in the loop: is the loop on it?
        let body = CGMutablePath()
        body.addLines(between: line)
        body.closeSubpath()
        let inside = path.currentPoint.applying(t.inverted())
        return body.contains(inside, using: .winding) ? .around : .no
    }
}
