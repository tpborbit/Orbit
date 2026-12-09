import UIKit

/// "Invert colours", the way the web does it: ink turns into its opposite (pushed so dark becomes clearly
/// light), highlighter and pictures keep their colours, the PDF page turns dark with its pictures untouched.
enum Invert {
    private static var cache: [String: String] = [:]

    /// context.ts invertColor
    static func hex(_ c: String) -> String {
        if let h = cache[c] { return h }
        let col = parseColor(c)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard col.getRed(&r, green: &g, blue: &b, alpha: &a) else { return c }
        let src = [r, g, b].map { max(0, min(255, Double($0) * 255)) }
        var inv = src.map { 255 - $0 }
        let lum = { (x: [Double]) in (0.299 * x[0] + 0.587 * x[1] + 0.114 * x[2]) / 255 }
        let toward = { (x: [Double], to: Double, t: Double) in x.map { $0 + (to - $0) * t } }
        let wasDark = lum(src) < 0.5
        let ok = { (x: [Double]) in wasDark ? lum(x) >= 0.62 : lum(x) <= 0.38 }
        if !ok(inv) {
            var lo = 0.0, hi = 1.0
            for _ in 0..<16 {
                let mid = (lo + hi) / 2
                if ok(toward(inv, wasDark ? 255 : 0, mid)) { hi = mid } else { lo = mid }
            }
            inv = toward(inv, wasDark ? 255 : 0, hi)
        }
        var out = "#" + inv.map { String(format: "%02x", Int($0.rounded())) }.joined()
        if a < 1 { out += String(format: "%02x", Int((a * 255).rounded())) }
        cache[c] = out
        return out
    }

    /// the colour to draw an item's colour with
    static func show(_ c: String, _ on: Bool) -> UIColor { parseColor(on ? hex(c) : c) }

    /// pdf.ts invertRgb on a UIColor (the paper)
    static func lightness(_ col: UIColor) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        col.getRed(&r, green: &g, blue: &b, alpha: &a)
        let k = 1 - max(r, g, b) - min(r, g, b)
        return UIColor(red: r + k, green: g + k, blue: b + k, alpha: a)
    }

    /// invert a premultiplied RGBA bitmap in place, keeping each colour's hue (pdf.ts renderInverted)
    static func pixels(_ ctx: CGContext) {
        guard let data = ctx.data else { return }
        let w = ctx.width, h = ctx.height, row = ctx.bytesPerRow
        let p = data.bindMemory(to: UInt8.self, capacity: row * h)
        for y in 0..<h {
            var i = y * row
            for _ in 0..<w {
                let a = Int(p[i + 3])
                if a > 0 {
                    var r = Int(p[i]), g = Int(p[i + 1]), b = Int(p[i + 2])
                    if a < 255 { r = r * 255 / a; g = g * 255 / a; b = b * 255 / a }
                    let k = 255 - max(r, g, b) - min(r, g, b)
                    r += k; g += k; b += k
                    if a < 255 { r = r * a / 255; g = g * a / 255; b = b * a / 255 }
                    p[i] = UInt8(clamping: r); p[i + 1] = UInt8(clamping: g); p[i + 2] = UInt8(clamping: b)
                }
                i += 4
            }
        }
    }
}

/// Where a PDF page paints pictures, as quads in PDF user space (pdf.ts pageImageQuads), so the
/// inverted page can keep them in their real colours.
final class PdfImageQuads {
    private static var cache: [String: [[CGPoint]]] = [:]
    private var ctm = CGAffineTransform.identity
    private var stack: [CGAffineTransform] = []
    private var quads: [[CGPoint]] = []
    private var depth = 0
    private var table: CGPDFOperatorTableRef

    static func of(_ page: CGPDFPage, key: String) -> [[CGPoint]] {
        if let q = cache[key] { return q }
        let s = PdfImageQuads()
        let cs = CGPDFContentStreamCreateWithPage(page)
        s.scan(cs)
        cache[key] = s.quads
        return s.quads
    }

    private init() {
        table = CGPDFOperatorTableCreate()!
        func me(_ info: UnsafeMutableRawPointer?) -> PdfImageQuads { Unmanaged<PdfImageQuads>.fromOpaque(info!).takeUnretainedValue() }
        CGPDFOperatorTableSetCallback(table, "q") { _, info in let m = me(info); m.stack.append(m.ctm) }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in let m = me(info); m.ctm = m.stack.popLast() ?? m.ctm }
        CGPDFOperatorTableSetCallback(table, "cm") { s, info in
            var v = [CGPDFReal](repeating: 0, count: 6)
            for i in (0..<6).reversed() { guard CGPDFScannerPopNumber(s, &v[i]) else { return } }
            let m = me(info)
            m.ctm = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]).concatenating(m.ctm)
        }
        CGPDFOperatorTableSetCallback(table, "BI") { _, info in me(info).addQuad() }
        CGPDFOperatorTableSetCallback(table, "Do") { s, info in
            let m = me(info)
            var name: UnsafePointer<CChar>?
            guard CGPDFScannerPopName(s, &name), let name = name else { return }
            let cs = CGPDFScannerGetContentStream(s)
            guard let obj = CGPDFContentStreamGetResource(cs, "XObject", name) else { return }
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(obj, .stream, &stream), let st = stream, let dict = CGPDFStreamGetDictionary(st) else { return }
            var sub: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(dict, "Subtype", &sub), let sub = sub else { return }
            let kind = String(cString: sub)
            if kind == "Image" { m.addQuad(); return }
            guard kind == "Form", m.depth < 8 else { return }
            m.stack.append(m.ctm)
            var arr: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(dict, "Matrix", &arr), let arr = arr, CGPDFArrayGetCount(arr) == 6 {
                var v = [CGPDFReal](repeating: 0, count: 6)
                for i in 0..<6 { _ = CGPDFArrayGetNumber(arr, i, &v[i]) }
                m.ctm = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]).concatenating(m.ctm)
            }
            var res: CGPDFDictionaryRef?
            _ = CGPDFDictionaryGetDictionary(dict, "Resources", &res)
            let fcs = CGPDFContentStreamCreateWithStream(st, res ?? dict, cs)
            m.depth += 1
            m.scan(fcs)
            m.depth -= 1
            m.ctm = m.stack.popLast() ?? m.ctm
        }
    }

    private func scan(_ cs: CGPDFContentStreamRef) {
        let sc = CGPDFScannerCreate(cs, table, Unmanaged.passUnretained(self).toOpaque())
        PdfDrawLock.with { _ = CGPDFScannerScan(sc) }
        CGPDFScannerRelease(sc)
    }

    private func addQuad() {
        // image space is the unit square
        quads.append([CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)].map { $0.applying(ctm) })
    }
}
