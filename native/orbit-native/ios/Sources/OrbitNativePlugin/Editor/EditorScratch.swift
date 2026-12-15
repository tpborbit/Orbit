import UIKit

// MARK: Scratch to erase (on by default): scribble back and forth over ink with any pen and the ink it crosses is
// erased, scribble and all. One Undo brings it back. Off: tap the Pen again › Scratch to erase, or Settings ›
// Writing & canvas.

extension EditorViewController {
    static var scratchErase: Bool {
        get { UserDefaults.standard.object(forKey: "orbit-scratch-erase") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-scratch-erase") }
    }

    /// a scribble: 4+ legs going back and forth along one line (any direction), packed tightly. `pts` are x, y, pressure triples (page points)
    static func isScribble(_ pts: [Double], zoom: Double) -> Bool {
        guard pts.count >= 18 else { return false }
        // even out the points (a few screen points apart) so slow writing doesn't count jitter as turns
        let gap = 3 / max(0.1, zoom)
        var path: [CGPoint] = [CGPoint(x: pts[0], y: pts[1])]
        var i = 3
        while i + 1 < pts.count {
            let p = CGPoint(x: pts[i], y: pts[i + 1])
            if hypot(p.x - path.last!.x, p.y - path.last!.y) >= gap { path.append(p) }
            i += 3
        }
        guard path.count >= 6 else { return false }
        var length: CGFloat = 0
        var minX = CGFloat.infinity, maxX = -CGFloat.infinity, minY = CGFloat.infinity, maxY = -CGFloat.infinity
        for (k, p) in path.enumerated() {
            minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y)
            if k > 0 { length += hypot(p.x - path[k - 1].x, p.y - path[k - 1].y) }
        }
        let diag = hypot(maxX - minX, maxY - minY)
        guard diag * CGFloat(zoom) > 12 else { return false }
        // sharp corners: the line before and after a point run opposite ways (more than ~125°)
        let run = 3
        var cuts = [0]
        var k = run
        while k + run < path.count {
            let a = path[k - run], b = path[k], c = path[k + run]
            let d1 = CGVector(dx: b.x - a.x, dy: b.y - a.y), d2 = CGVector(dx: c.x - b.x, dy: c.y - b.y)
            let l1 = hypot(d1.dx, d1.dy), l2 = hypot(d2.dx, d2.dy)
            if l1 > 0.0001, l2 > 0.0001, (d1.dx * d2.dx + d1.dy * d2.dy) / (l1 * l2) < -0.57 { cuts.append(k); k += run; continue }
            k += 1
        }
        cuts.append(path.count - 1)
        // back and forth along one line: each leg runs opposite to the one before (letters like m or loops don't)
        var back = 0
        for j in 1..<max(1, cuts.count - 1) {
            let p0 = path[cuts[j - 1]], p1 = path[cuts[j]], p2 = path[cuts[j + 1]]
            let a = CGVector(dx: p1.x - p0.x, dy: p1.y - p0.y), b = CGVector(dx: p2.x - p1.x, dy: p2.y - p1.y)
            let la = hypot(a.dx, a.dy), lb = hypot(b.dx, b.dy)
            if la > 0.0001, lb > 0.0001, (a.dx * b.dx + a.dy * b.dy) / (la * lb) < -0.7 { back += 1 }
        }
        return back >= 3 && length >= diag * 2.6
    }

    /// what a scribble crosses on its page (strokes and drawn shapes, not locked ones); empty: not a scratch-out
    func scratchTargets(_ pts: [Double], owner: String, width: Double) -> [String] {
        let r = max(2, width / 2)
        var hits: [String] = []
        let items = model.on(owner).filter { !$0.locked && ($0.isStroke || $0.type == "shape") }
        var i = 0
        while i + 1 < pts.count {
            let s = CGPoint(x: pts[i], y: pts[i + 1])
            for o in items where !hits.contains(o.id) {
                if o.isStroke ? o.hit(s, r: r) : (o.pageBounds.insetBy(dx: -r, dy: -r).contains(s) && shapeNear(o, s, r)) { hits.append(o.id) }
            }
            i += 3
        }
        return hits
    }

    /// a finished pen line: a scribble over ink erases that ink (true: handled, the scribble isn't kept)
    func scratchErased(_ pts: [Double], owner: String, width: Double) -> Bool {
        guard EditorViewController.scratchErase, EditorViewController.isScribble(pts, zoom: zoom) else { return false }
        let hits = scratchTargets(pts, owner: owner, width: width)
        guard !hits.isEmpty else { return false }
        model.commit(hits.map { ($0, nil) })
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        return true
    }
}
