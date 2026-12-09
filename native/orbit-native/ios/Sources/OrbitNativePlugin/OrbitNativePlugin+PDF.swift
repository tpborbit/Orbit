import Foundation
import UIKit
import PDFKit
import Capacitor

/// Fast PDF pages for the iPad app (Apple's PDFKit instead of the JavaScript pdf.js).
///  - pdfStatus / pdfWrite: Orbit copies each PDF once into the app's own storage
///  - pdfRender: draws one page with PDFKit into a JPEG, kept on disk, so reopening a notebook
///    shows its pages straight away (only new pages or zoom levels are drawn)
/// The web app falls back to pdf.js whenever any of this fails.
enum OrbitPdf {
    /// thumbnail(of:) draws at the screen's scale; sizes are divided by it to get exact pixels
    static var screenScale: CGFloat = 2
    /** the image scale thumbnail(of:) really draws at (measured on the first page) */
    static var thumbScale: CGFloat? = nil
    static let queue = DispatchQueue(label: "orbit.pdf", qos: .userInitiated)
    static var docs: [String: PDFDocument] = [:]
    static var order: [String] = []
    static var renders = 0
    /// rendered pages kept on disk; the oldest are removed past this size
    static let cacheLimit: UInt64 = 600 * 1024 * 1024
    /// largest page image (pixels), like the web app's cap
    static let maxPixels: CGFloat = 16_000_000

    static func dir(_ name: String, caches: Bool) -> URL {
        let base = FileManager.default.urls(for: caches ? .cachesDirectory : .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static func safe(_ id: String) -> String { id.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression) }
    static func pdfURL(_ id: String) -> URL { dir("orbit-pdfs", caches: false).appendingPathComponent(safe(id) + ".pdf") }
    static func partURL(_ id: String) -> URL { dir("orbit-pdfs", caches: false).appendingPathComponent(safe(id) + ".part") }

    static func document(_ id: String) -> PDFDocument? {
        if let d = docs[id] { return d }
        guard let d = PDFDocument(url: pdfURL(id)) else { return nil }
        docs[id] = d
        order.append(id)
        if order.count > 3 { docs.removeValue(forKey: order.removeFirst()) }
        return d
    }

    /// delete the oldest page images when the cache is over its limit
    static func prune() {
        let root = dir("orbit-pdf-pages", caches: true)
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { return }
        var files: [(URL, Date, UInt64)] = []
        var total: UInt64 = 0
        for case let url as URL in walker {
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            let size = UInt64(v.fileSize ?? 0)
            total += size
            files.append((url, v.contentModificationDate ?? .distantPast, size))
        }
        guard total > cacheLimit else { return }
        for (url, _, size) in files.sorted(by: { $0.1 < $1.1 }) {
            try? FileManager.default.removeItem(at: url)
            total -= size
            if total < cacheLimit * 8 / 10 { break }
        }
    }
}

extension OrbitNativePlugin {
    /// { fileId } → { size } (0 when Orbit hasn't copied this PDF here yet)
    @objc func pdfStatus(_ call: CAPPluginCall) {
        let id = call.getString("fileId") ?? ""
        let size = (try? FileManager.default.attributesOfItem(atPath: OrbitPdf.pdfURL(id).path)[.size] as? NSNumber)?.intValue ?? 0
        call.resolve(["size": size])
    }

    /// { fileId, data (base64), first, last, kind? } — the PDF arrives in pieces; `last` makes it ready.
    /// kind "picture": a picture copied the same way, in pieces, straight into the editor's picture files
    @objc func pdfWrite(_ call: CAPPluginCall) {
        let id = call.getString("fileId") ?? ""
        guard !id.isEmpty, let b64 = call.getString("data"), let data = Data(base64Encoded: b64) else { return call.reject("Bad PDF data") }
        let first = call.getBool("first") ?? false
        let last = call.getBool("last") ?? false
        let picture = call.getString("kind") == "picture"
        OrbitPdf.queue.async {
            let part = picture ? Gif.diskURL(id).appendingPathExtension("part") : OrbitPdf.partURL(id)
            do {
                if first || !FileManager.default.fileExists(atPath: part.path) {
                    try data.write(to: part)
                } else {
                    let h = try FileHandle(forWritingTo: part)
                    defer { try? h.close() }
                    try h.seekToEnd()
                    try h.write(contentsOf: data)
                }
                if last {
                    let final = picture ? Gif.diskURL(id) : OrbitPdf.pdfURL(id)
                    try? FileManager.default.removeItem(at: final)
                    try FileManager.default.moveItem(at: part, to: final)
                    OrbitPdf.docs.removeValue(forKey: id)
                    OrbitTrail.note("\(picture ? "picture" : "PDF") copied: \(id.prefix(8))")
                }
                call.resolve()
            } catch {
                call.reject(error.localizedDescription)
            }
        }
    }

    /// { fileId, index (0-based), scale (pixels per PDF point) } → { path, width, height }
    @objc func pdfRender(_ call: CAPPluginCall) {
        let id = call.getString("fileId") ?? ""
        let index = call.getInt("index") ?? 0
        let scale = CGFloat(call.getDouble("scale") ?? 1)
        OrbitPdf.queue.async {
            let folder = OrbitPdf.dir("orbit-pdf-pages", caches: true).appendingPathComponent(OrbitPdf.safe(id), isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let out = folder.appendingPathComponent("\(index)@\(Int((scale * 1000).rounded()))-v2.jpg")
            if FileManager.default.fileExists(atPath: out.path), let img = UIImage(contentsOfFile: out.path) {
                // touch it so the cache keeps recently used pages
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: out.path)
                return call.resolve(["path": out.absoluteString, "width": img.size.width * img.scale, "height": img.size.height * img.scale])
            }
            guard let doc = OrbitPdf.document(id), let page = doc.page(at: index) else { return call.reject("PDF page not available") }
            // the page as shown: crop box, with the page's own rotation
            let box = page.bounds(for: .cropBox)
            let turned = abs(page.rotation) % 180 == 90
            var w = (turned ? box.height : box.width) * scale
            var h = (turned ? box.width : box.height) * scale
            if w * h > OrbitPdf.maxPixels {
                let k = (OrbitPdf.maxPixels / (w * h)).squareRoot()
                w *= k
                h *= k
            }
            let size = CGSize(width: max(1, w.rounded(.down)), height: max(1, h.rounded(.down)))
            // PDFKit draws the page as displayed (crop box, rotation, annotations) on a white page
            // PDFKit draws the page as displayed (crop box, rotation, annotations). thumbnail(of:)
            // works in points and multiplies by its own image scale, so the size asked for is
            // corrected by the scale it really used (measured once) to get exactly `size` pixels;
            // a page drawn smaller than asked looks grainy when zoomed in.
            func draw(_ k: CGFloat) -> UIImage { PdfDrawLock.with { page.thumbnail(of: CGSize(width: size.width / k, height: size.height / k), for: .cropBox) } }
            var image = draw(OrbitPdf.thumbScale ?? OrbitPdf.screenScale)
            let got = CGFloat(image.cgImage?.width ?? 0)
            if got > 0 {
                let used = got / (size.width / (OrbitPdf.thumbScale ?? OrbitPdf.screenScale))
                if OrbitPdf.thumbScale == nil || abs(used - (OrbitPdf.thumbScale ?? 0)) > 0.05 {
                    let first = OrbitPdf.thumbScale == nil
                    OrbitPdf.thumbScale = used
                    if first, abs(got - size.width) / size.width > 0.05 { image = draw(used) }
                }
            }
            let px = CGSize(width: image.cgImage.map { CGFloat($0.width) } ?? size.width, height: image.cgImage.map { CGFloat($0.height) } ?? size.height)
            guard let jpeg = image.jpegData(compressionQuality: 0.95) else { return call.reject("Couldn’t draw the page") }
            do {
                try jpeg.write(to: out, options: .atomic)
            } catch {
                return call.reject(error.localizedDescription)
            }
            OrbitPdf.renders += 1
            if OrbitPdf.renders % 40 == 0 { OrbitPdf.prune() }
            call.resolve(["path": out.absoluteString, "width": px.width, "height": px.height])
        }
    }
}
