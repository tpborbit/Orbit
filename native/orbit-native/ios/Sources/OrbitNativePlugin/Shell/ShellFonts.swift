import UIKit
import CoreText
import Compression

/// The app fonts chosen in Settings › Appearance, for the native screens.
/// They ship as web font files (.woff) inside the app; each is unpacked to a normal font here, once, and
/// used without installing it. A font comes in two halves (latin letters and Thai letters): the Thai half
/// is the fallback of the latin one, so mixed text shows in the one font.
enum OrbitAppFonts {
    private static var descriptors: [String: CTFontDescriptor] = [:]
    private static var fonts: [String: UIFont] = [:]

    /// a font from its files ({ "latin-400", "thai-400", "latin-bold", "thai-bold" } → app paths)
    static func font(_ files: [String: String], size: CGFloat, bold: Bool) -> UIFont? {
        let key = bold ? "bold" : "400"
        guard let latin = files["latin-\(key)"] ?? files["latin-400"] else { return nil }
        let thai = files["thai-\(key)"] ?? files["thai-400"]
        let cacheKey = "\(latin)|\(thai ?? "")|\(size)"
        if let f = fonts[cacheKey] { return f }
        guard var d = descriptor(latin) else { return nil }
        if let t = thai, let td = descriptor(t) {
            d = CTFontDescriptorCreateCopyWithAttributes(d, [kCTFontCascadeListAttribute: [td]] as CFDictionary)
        }
        let f = CTFontCreateWithFontDescriptor(d, size, nil) as UIFont
        fonts[cacheKey] = f
        return f
    }

    private static func descriptor(_ path: String) -> CTFontDescriptor? {
        if let d = descriptors[path] { return d }
        // capacitor://localhost/assets/x.woff → the app's own copy of the web app
        let sub = URL(string: path)?.path ?? path
        let file = Bundle.main.bundleURL.appendingPathComponent("public").appendingPathComponent(sub)
        guard let data = try? Data(contentsOf: file) else { return nil }
        let sfnt = woffToFont(data) ?? data
        guard let d = CTFontManagerCreateFontDescriptorFromData(sfnt as CFData) else { return nil }
        descriptors[path] = d
        return d
    }

    /// WOFF (a font with its tables squeezed) → the plain font it holds
    static func woffToFont(_ data: Data) -> Data? {
        let b = [UInt8](data)
        guard b.count > 44, b[0] == 0x77, b[1] == 0x4F, b[2] == 0x46, b[3] == 0x46 else { return nil } // "wOFF"
        func u32(_ o: Int) -> UInt32 { UInt32(b[o]) << 24 | UInt32(b[o + 1]) << 16 | UInt32(b[o + 2]) << 8 | UInt32(b[o + 3]) }
        func u16(_ o: Int) -> Int { Int(b[o]) << 8 | Int(b[o + 1]) }
        var out = Data()
        func put32(_ v: UInt32) { out.append(contentsOf: [UInt8(v >> 24), UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)]) }
        func put16(_ v: Int) { out.append(contentsOf: [UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)]) }
        let n = u16(12)
        guard n > 0, 44 + n * 20 <= b.count else { return nil }
        var tables: [(tag: UInt32, sum: UInt32, data: Data)] = []
        for i in 0..<n {
            let e = 44 + i * 20
            let off = Int(u32(e + 4)), comp = Int(u32(e + 8)), orig = Int(u32(e + 12))
            guard off + comp <= b.count else { return nil }
            let raw = Data(b[off..<off + comp])
            guard let t = comp < orig ? inflate(raw, orig) : raw, t.count == orig else { return nil }
            tables.append((u32(e), u32(e + 16), t))
        }
        var es = 0
        while (1 << (es + 1)) <= n { es += 1 }
        let sr = (1 << es) * 16
        put32(u32(4)) // the font's own kind (TrueType / OpenType)
        put16(n); put16(sr); put16(es); put16(n * 16 - sr)
        var at = 12 + n * 16
        for t in tables {
            put32(t.tag); put32(t.sum); put32(UInt32(at)); put32(UInt32(t.data.count))
            at += (t.data.count + 3) & ~3
        }
        for t in tables {
            out.append(t.data)
            let pad = (4 - t.data.count % 4) % 4
            if pad > 0 { out.append(contentsOf: [UInt8](repeating: 0, count: pad)) }
        }
        return out
    }

    /// a zlib stream (2 header bytes, then plain deflate) → its bytes
    private static func inflate(_ z: Data, _ size: Int) -> Data? {
        guard z.count > 2, size > 0 else { return nil }
        let src = [UInt8](z.dropFirst(2))
        var dst = [UInt8](repeating: 0, count: size)
        let got = compression_decode_buffer(&dst, size, src, src.count, nil, COMPRESSION_ZLIB)
        return got == size ? Data(dst) : nil
    }
}

extension UIView {
    /// how far in from the left the window's own buttons reach (iPadOS 26 windows: close, minimise, full size),
    /// so a bar's first buttons sit beside them, not under them; 0 elsewhere
    var windowControlsInset: CGFloat {
        #if compiler(>=6.2)
        // only once on screen in a window: asked earlier (a notebook reopening as Orbit starts) it crashed
        if #available(iOS 26.0, *), window != nil, window?.windowScene != nil {
            let a = edgeInsets(for: .safeArea(cornerAdaptation: .horizontal))
            return max(0, a.left - safeAreaInsets.left)
        }
        #endif
        return 0
    }
}
