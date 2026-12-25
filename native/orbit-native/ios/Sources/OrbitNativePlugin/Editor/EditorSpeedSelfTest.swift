import UIKit
import OrbitInk

/// The self-test's checks of what keeps Orbit quick and light (with "timing" lines to compare from run to run)
extension EditorViewController {
    private static func ms(_ run: () -> Void) -> Double {
        let t = CACurrentMediaTime()
        run()
        return (CACurrentMediaTime() - t) * 1000
    }

    /// in the open notebook
    func speedSelfTestSteps() -> [(String, () -> Void)] {
        let turn: (String, () -> Void) = ("speed: the page list as pages turn", { [weak self] in
            guard let self = self else { return }
            let had = self.sidebar != nil
            if !had { self.togglePageList() }
            guard let list = self.sidebar else { SelfTest.log("speed page list FAIL (no list)"); return }
            list.layoutIfNeeded()
            let whole = EditorViewController.ms { for _ in 0..<10 { list.reload(); list.layoutIfNeeded() } }
            let light = EditorViewController.ms { for _ in 0..<10 { list.pageTurned(); list.layoutIfNeeded() } }
            let text = String(format: "%.1f ms a page (the whole list %.1f ms)", light / 10, whole / 10)
            SelfTest.log("timing page list " + text)
            if !had { self.togglePageList() }
            SelfTest.log("speed page list PASS")
        })
        let ink: (String, () -> Void) = ("speed: ink numbers and GIF frames", {
            var abs: [Double] = []
            for i in 0..<60 {
                let k = Double(i)
                abs.append(100 + k * 1.234567891234)
                abs.append(200 + sin(k / 7) * 12.3456789)
                abs.append(0.5 + sin(k / 5) / 3)
            }
            let o = EdObject.newStroke(ownerId: "speed", z: 1, abs: abs, tool: .ballpoint, color: "#1d1d1f", size: 2, pressure: true)
            var off = 0.0
            for i in 0..<60 {
                off = max(off, Swift.abs(o.x + o.points[i * 3] - abs[i * 3]))
                off = max(off, Swift.abs(o.y + o.points[i * 3 + 1] - abs[i * 3 + 1]))
            }
            let fine = o.points.count == abs.count && off < 0.001
            SelfTest.log(fine ? "speed ink numbers PASS" : "speed ink numbers FAIL (\(o.points.count) numbers, off by \(off))")
            // an ordinary GIF keeps its size, a huge one fits the memory
            let small = Gif.frameSide(width: 480, height: 270, frames: 100)
            let big = Gif.frameSide(width: 2000, height: 2000, frames: 300)
            let bytes = big * big * 4 * 300
            SelfTest.log(small == 1024 && bytes <= 160 << 20 ? "speed gif memory PASS" : "speed gif memory FAIL (\(small), \(big))")
        })
        return [turn, ink]
    }

    /// in the library
    static func speedShellSteps() -> [(String, () -> Void)] {
        let covers: (String, () -> Void) = ("speed: covers kept on the iPad", {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let shot = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 424), format: format).image { c in
                UIColor.white.setFill()
                c.fill(CGRect(x: 0, y: 0, width: 300, height: 424))
            }
            guard let jpeg = shot.jpegData(compressionQuality: 0.75) else { SelfTest.log("speed covers FAIL (no picture)"); return }
            let id = "selftest-cover"
            let key = id + "|2026-01-01T00:00:00.000Z"
            SavedCovers.take(id, key: key, base64: jpeg.base64EncodedString(), save: true) {
                let t = CACurrentMediaTime()
                SavedCovers.load(id, key: key) { (img: UIImage?, settled: Bool) in
                    let took = (CACurrentMediaTime() - t) * 1000
                    SelfTest.log(String(format: "timing cover from disk %.1f ms", took))
                    let kept = img != nil && settled
                    SavedCovers.load(id, key: id + "|2026-01-02T00:00:00.000Z") { (old: UIImage?, _: Bool) in
                        SavedCovers.forget(id)
                        SavedCovers.load(id, key: key) { (gone: UIImage?, _: Bool) in
                            let ok = kept && old == nil && gone == nil
                            SelfTest.log(ok ? "speed covers PASS" : "speed covers FAIL (kept \(kept), old \(old != nil), gone \(gone == nil))")
                        }
                    }
                }
            }
        })
        return [covers]
    }
}
