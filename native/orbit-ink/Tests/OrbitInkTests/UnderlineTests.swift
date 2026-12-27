import XCTest
@testable import OrbitInk

final class UnderlineTests: XCTestCase {
    private let styles = ["straight", "double", "wavy", "dashed", "dotted", "swoosh", "diamond", "ring", "star", "marker", "arrow", "bracket"]

    func testEveryStyleHasParts() {
        for s in styles {
            for k in [0.4, 1.0, 3.0] {
                let parts = UnderlineGeometry.parts(style: s, start: 10, end: 210, y: 50, width: 3, height: k, spacing: k)
                XCTAssertFalse(parts.isEmpty, s)
                XCTAssertTrue(parts.allSatisfy { $0.points.allSatisfy { $0.isFinite } && $0.box.allSatisfy { $0.isFinite } }, s)
            }
        }
    }

    func testWaveKeepsItsPointsWhileDragged() {
        for dir in [1.0, -1.0] {
            let a = UnderlineGeometry.parts(style: "wavy", start: 200, end: 200 + dir * 90, y: 40, width: 3)[0].points
            let b = UnderlineGeometry.parts(style: "wavy", start: 200, end: 200 + dir * 150, y: 40, width: 3)[0].points
            XCTAssertEqual(Array(a.dropLast(2)), Array(b.prefix(a.count - 2)))
            XCTAssertEqual(a[0], 200)
            XCTAssertEqual(a[1], 40, accuracy: 1e-9)
        }
    }

    func testWaveHeightAndLength() {
        let p = UnderlineGeometry.parts(style: "wavy", start: 0, end: 300, y: 0, width: 3, height: 2, spacing: 1)[0].points
        let ys = stride(from: 1, to: p.count, by: 2).map { p[$0] }
        XCTAssertEqual(ys.min() ?? 0, -7.2, accuracy: 1e-6)
        XCTAssertEqual(ys.max() ?? 0, 7.2, accuracy: 1e-6)
    }

    func testOldWaveIsRecognised() {
        let amp = 3.6, wl = 15.0, len = 280.0
        let n = max(8, Int(len / wl * 10))
        let p: [Double] = (0...n).flatMap { i -> [Double] in let x = len * Double(i) / Double(n); return [x, amp - amp * sin(x / wl * 2 * Double.pi)] }
        let w = UnderlineGeometry.sampledWave(p)
        XCTAssertEqual(w?.amp ?? 0, amp, accuracy: 1e-6)
        XCTAssertEqual(w?.length ?? 0, wl, accuracy: 1e-6)
        XCTAssertNil(UnderlineGeometry.sampledWave([0, 0, 10, 5, 20, 0, 30, 5, 40, 0, 50, 5, 60, 0, 70, 5, 80, 0]))
    }

    func testSwooshIsRecognised() {
        let p = UnderlineGeometry.parts(style: "swoosh", start: 0, end: 200, y: 10, width: 3)[0].points
        XCTAssertEqual(UnderlineGeometry.sampledSwoosh(p) ?? 0, 4.8, accuracy: 1e-6)
    }

    func testCurveGoesThroughThePoints() {
        let p = UnderlineGeometry.parts(style: "wavy", start: 0, end: 100, y: 0, width: 3)[0].points
        let c = UnderlineGeometry.bezier(p)
        XCTAssertEqual(c.count, (p.count / 2 - 1) * 6)
        XCTAssertEqual(c[c.count - 2], p[p.count - 2])
        XCTAssertEqual(c[c.count - 1], p[p.count - 1])
    }
}
