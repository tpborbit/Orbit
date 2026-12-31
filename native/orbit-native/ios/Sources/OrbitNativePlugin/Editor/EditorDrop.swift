import UIKit
import UniformTypeIdentifiers

/// Drag pictures in from other apps (Safari, Photos, Files, Notes… in Split View or Slide Over): they land on
/// the page where you drop them. GIFs keep playing, PNGs keep their see-through parts; an image link (e.g. a
/// picture's address from Safari) is downloaded first.
extension EditorViewController: UIDropInteractionDelegate {
    func setUpDrops() {
        content.addInteraction(UIDropInteraction(delegate: self))
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        if readingOnly { return false }
        return session.hasItemsConforming(toTypeIdentifiers: [UTType.image.identifier, UTType.url.identifier]) || session.canLoadObjects(ofClass: UIImage.self)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        let p = session.location(in: content)
        return UIDropProposal(operation: pageViews.contains { $0.frame.contains(p) } ? .copy : .forbidden)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        let at = session.location(in: content)
        guard let page = pageViews.first(where: { $0.frame.contains(at) }) else { return }
        let base = CGPoint(x: at.x - page.frame.minX, y: at.y - page.frame.minY)
        for (i, item) in session.items.enumerated() {
            // several pictures: a little apart from each other
            let point = CGPoint(x: base.x + CGFloat(i) * 24, y: base.y + CGFloat(i) * 24)
            loadDropped(item.itemProvider) { [weak self] data, type, name in
                guard let self = self, let data = data else {
                    self?.showToast("That couldn’t be added. Try dragging the picture itself.")
                    return
                }
                self.sendImageData(data, type: type, name: name, at: point, on: page)
            }
        }
    }

    /// the picture's own bytes when possible (GIF / PNG / JPEG / HEIC…), else a picture object, else a link to one
    func loadDropped(_ p: NSItemProvider, _ done: @escaping (Data?, String, String) -> Void) {
        let name = p.suggestedName ?? "Picture"
        let finish: (Data?, String, String) -> Void = { d, t, n in DispatchQueue.main.async { done(d, t, n) } }
        let kinds: [(UTType, String, String)] = [(.gif, "image/gif", "gif"), (.png, "image/png", "png"), (.jpeg, "image/jpeg", "jpg"), (.webP, "image/webp", "webp"), (.heic, "image/heic", "heic")]
        for (ut, mime, ext) in kinds where p.hasItemConformingToTypeIdentifier(ut.identifier) {
            _ = p.loadDataRepresentation(forTypeIdentifier: ut.identifier) { data, _ in
                // HEIC / WebP: as JPEG (every device can show it)
                if let d = data, mime == "image/heic" || mime == "image/webp", let img = UIImage(data: d), let j = img.jpegData(compressionQuality: 0.9) { finish(j, "image/jpeg", name + ".jpg"); return }
                finish(data, mime, name.hasSuffix("." + ext) ? name : name + "." + ext)
            }
            return
        }
        if p.canLoadObject(ofClass: UIImage.self) {
            _ = p.loadObject(ofClass: UIImage.self) { obj, _ in
                guard let img = obj as? UIImage else { finish(nil, "", name); return }
                // keeps see-through parts as PNG, photos as JPEG
                let alpha = img.cgImage.map { [.first, .last, .premultipliedFirst, .premultipliedLast].contains($0.alphaInfo) } ?? false
                if alpha, let d = img.pngData() { finish(d, "image/png", name + ".png") } else { finish(img.jpegData(compressionQuality: 0.9), "image/jpeg", name + ".jpg") }
            }
            return
        }
        if p.canLoadObject(ofClass: URL.self) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url = url, url.scheme == "https" || url.scheme == "http" else { finish(nil, "", name); return }
                URLSession.shared.dataTask(with: url) { data, resp, _ in
                    let mime = (resp as? HTTPURLResponse)?.mimeType ?? ""
                    guard let d = data, mime.hasPrefix("image/") || UIImage(data: d) != nil else { finish(nil, "", name); return }
                    finish(d, mime.hasPrefix("image/") ? mime : "image/jpeg", url.lastPathComponent.isEmpty ? name : url.lastPathComponent)
                }.resume()
            }
            return
        }
        finish(nil, "", name)
    }

    /// a picture's own bytes to the web app to store, placed at a point on a page (same as the photo strip)
    func sendImageData(_ data: Data, type: String, name: String, at point: CGPoint, on page: PageView) {
        guard data.count < 25_000_000 else { showToast("Pictures must be 25 MB or smaller."); return }
        onCommand?(["cmd": "store-image", "data": data.base64EncodedString(), "name": name, "type": type,
                    "ownerId": page.page.ownerId, "x": Double(point.x), "y": Double(point.y), "pageWidth": page.page.width])
    }

    /// Paste from the system clipboard (also Handoff from a Mac): a picture is read in the background from its own
    /// bytes (no freeze while it comes over, no re-encoding), and wins over the "￼" placeholder text that copied
    /// pictures carry (that's what showed up as [obj])
    func pasteSystem(at p: CGPoint, on page: PageView) {
        let pb = UIPasteboard.general
        if pb.hasImages, let provider = pb.itemProviders.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) || $0.canLoadObject(ofClass: UIImage.self) }) {
            showToast("Pasting picture…")
            if provider.suggestedName == nil { provider.suggestedName = "Pasted" }
            loadDropped(provider) { [weak self] data, type, name in
                guard let self = self, let data = data else { self?.showToast("That picture couldn’t be pasted."); return }
                self.sendImageData(data, type: type, name: name, at: p, on: page)
            }
            return
        }
        if pb.hasStrings, let t = EditorViewController.cleanPasteText(pb.string) { pasteText(t, at: p, on: page) }
    }

    /// copied text without the "￼" object placeholders; nil when nothing real is left
    static func cleanPasteText(_ s: String?) -> String? {
        guard let s = s else { return nil }
        let t = s.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// what Paste would add, without fetching it (Handoff fetches are slow): "picture", "text" or nil
    var systemPasteKind: String? {
        let pb = UIPasteboard.general
        if pb.hasImages { return "picture" }
        if pb.hasStrings { return "text" }
        return nil
    }
}
