import XCTest
@testable import OrbitInk

/// The Swift ink engine must draw exactly what the web app draws (golden.json comes from the JS code).
final class InkTests: XCTestCase {
    struct OutlineCase: Decodable { let points: [Double]; let tool: String; let size: Double; let pressure: Bool; let outline: [Double] }
    struct SmoothCase: Decodable { let points: [Double]; let step: Double; let minDist: Double; let out: [Double] }
    struct MiscCase: Decodable { let points: [Double]; let lift: [Double]; let straight: [Double]? }
    struct Golden: Decodable { let outlines: [OutlineCase]; let smooth: [SmoothCase]; let misc: [MiscCase] }

    lazy var golden: Golden = {
        let url = Bundle.module.url(forResource: "golden", withExtension: "json")!
        return try! JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }()

    func close(_ a: [Double], _ b: [Double], _ what: String, tol: Double = 1e-6) {
        XCTAssertEqual(a.count, b.count, "\(what): count")
        guard a.count == b.count else { return }
        var worst = 0.0
        for i in 0..<a.count { worst = max(worst, abs(a[i] - b[i])) }
        XCTAssertLessThan(worst, tol, "\(what): max difference \(worst)")
    }

    func testOutlines() {
        for (k, c) in golden.outlines.enumerated() {
            let pts = c.points.count == 3 ? c.points + [c.points[0] + 0.1, c.points[1] + 0.1, c.points[2]] : c.points
            let o = Ink.outline(pts, tool: InkTool(rawValue: c.tool)!, size: c.size, pressure: c.pressure, complete: true)
            close(o.flatMap { [$0.x, $0.y] }, c.outline, "outline #\(k) \(c.tool) size \(c.size) pressure \(c.pressure)")
        }
    }

    func testSmoothing() {
        for (k, c) in golden.smooth.enumerated() {
            close(Ink.smooth(c.points, step: c.step, minDist: c.minDist), c.out, "smooth #\(k)")
        }
    }

    func testLiftOffAndStraighten() {
        for (k, c) in golden.misc.enumerated() {
            close(Ink.steadyLiftOff(c.points), c.lift, "lift #\(k)")
            let s = Ink.straighten(c.points, scale: 1.3)
            XCTAssertEqual(s == nil, c.straight == nil, "straight #\(k) nil-ness")
            if let s = s, let g = c.straight { close(s, g, "straight #\(k)") }
        }
    }

    func testPathIsClosed() {
        let p = Ink.strokePath(points: [0, 0, 0.5, 10, 0, 0.5, 20, 5, 0.5], tool: .fountain, size: 3, pressure: true)
        XCTAssertFalse(p.isEmpty)
        XCTAssertGreaterThan(p.boundingBox.width, 15)
    }
}
