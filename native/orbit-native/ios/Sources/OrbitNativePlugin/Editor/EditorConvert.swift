import UIKit
import Vision

/// Handwriting → text (Thai and English), and text in pictures (OCR): Apple's on-device text recognition.
extension EditorViewController {
    /// the selected ink as a black-on-white picture (just the writing, nothing of the page under it)
    func inkImage(_ items: [EdObject], on page: PageView) -> (UIImage, CGRect)? {
        let strokes = items.filter { $0.isStroke && $0.tool != .highlighter }
        guard !strokes.isEmpty else { return nil }
        var b = CGRect.null
        for o in strokes { b = b.union(o.pageBounds) }
        b = b.insetBy(dx: -12, dy: -12)
        let scale: CGFloat = max(1, min(4, 1600 / max(b.width, b.height)))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = scale
        let img = UIGraphicsImageRenderer(size: b.size, format: fmt).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(origin: .zero, size: b.size))
            let ctx = c.cgContext
            ctx.translateBy(x: -b.minX, y: -b.minY)
            for o in strokes {
                let dark = o.recoloured("#000000")
                guard let l = page.makeLayer(dark) else { continue }
                ctx.saveGState()
                ctx.translateBy(x: l.frame.minX, y: l.frame.minY)
                l.render(in: ctx)
                ctx.restoreGState()
            }
        }
        return (img, b)
    }

    /// recognised lines (Thai and English) in a picture, top to bottom
    static func recognize(_ image: UIImage, done: @escaping ([(String, CGRect)]) -> Void) {
        guard let cg = image.cgImage else { return done([]) }
        let req = VNRecognizeTextRequest { r, _ in
            let obs = (r.results as? [VNRecognizedTextObservation]) ?? []
            let lines = obs.compactMap { o -> (String, CGRect)? in
                guard let t = o.topCandidates(1).first?.string else { return nil }
                return (t, o.boundingBox) // normalised, origin bottom-left
            }.sorted { $0.1.maxY > $1.1.maxY }
            DispatchQueue.main.async { done(lines) }
        }
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        let want = ["th-TH", "en-US"]
        let have = (try? req.supportedRecognitionLanguages()) ?? ["en-US"]
        req.recognitionLanguages = want.filter { have.contains($0) }.isEmpty ? ["en-US"] : want.filter { have.contains($0) }
        if #available(iOS 16.0, *) { req.automaticallyDetectsLanguage = true }
        DispatchQueue.global(qos: .userInitiated).async {
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        }
    }

    /// the lasso's handwriting becomes a text box in the same place (one Undo brings the writing back)
    func convertInkToText() {
        guard let page = selPage else { return }
        let items = selection.compactMap { model.objects[$0] }
        guard let (img, b) = inkImage(items, on: page) else { showToast("Select handwriting first"); return }
        showToast("Reading your handwriting…")
        EditorViewController.recognize(img) { [weak self] lines in
            guard let self = self else { return }
            let text = lines.map { $0.0 }.joined(separator: "\n")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { self.showToast("No writing recognised"); return }
            // letters about as tall as the written lines
            let lineH = lines.map { $0.1.height * b.height }.sorted().dropFirst(lines.count / 3).first ?? 24
            let size = Double(max(10, min(64, lineH * 0.75)))
            let ink = items.first { $0.isStroke }?.color ?? "#1d1d1f"
            let now = isoNow(), id = newId()
            guard var t = EdObject(["id": id, "ownerId": page.page.ownerId, "type": "text", "x": Double(b.minX + 8), "y": Double(b.minY + 4), "width": Double(max(80, b.width - 16)), "height": 40.0,
                              "rotation": 0, "z": self.model.nextZ(page.page.ownerId), "locked": false,
                              "data": ["variant": "text", "text": text, "fontSize": size, "color": ink, "fill": "", "align": "left", "bold": false, "font": "sans"],
                              "createdAt": now, "updatedAt": now]) else { return }
            t.height = TextDraw.fitHeight(t)
            var changes: [(String, EdObject?)] = items.filter { $0.isStroke && $0.tool != .highlighter }.map { ($0.id, nil) }
            changes.append((id, t))
            self.clearSelection()
            self.model.commit(changes)
            self.showToast("Converted to text", action: ("Undo", { [weak self] in self?.model.undo() }))
        }
    }

    /// text in a picture (OCR): copy it, or put it on the page as a text box
    func readTextInPicture(_ o: EdObject, on page: PageView) {
        guard let l = page.layer(for: o.id) else { return }
        let r = l.frame
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = max(1, min(4, 2000 / max(r.width, r.height)))
        let img = UIGraphicsImageRenderer(size: r.size, format: fmt).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(origin: .zero, size: r.size))
            l.render(in: c.cgContext)
        }
        showToast("Reading the text in the picture…")
        EditorViewController.recognize(img) { [weak self] lines in
            guard let self = self else { return }
            let text = lines.map { $0.0 }.joined(separator: "\n")
            guard !text.isEmpty else { self.showToast("No text found in this picture"); return }
            let a = UIAlertController(title: "Text in the picture", message: String(text.prefix(1200)), preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "Copy", style: .default) { _ in UIPasteboard.general.string = text; self.showToast("Text copied") })
            a.addAction(UIAlertAction(title: "Add as text box", style: .default) { [weak self] _ in
                guard let self = self else { return }
                let now = isoNow(), id = newId()
                guard var t = EdObject(["id": id, "ownerId": page.page.ownerId, "type": "text", "x": Double(r.maxX + 12), "y": Double(r.minY), "width": 260.0, "height": 40.0,
                                  "rotation": 0, "z": self.model.nextZ(page.page.ownerId), "locked": false,
                                  "data": ["variant": "text", "text": text, "fontSize": 14.0, "color": "#1d1d1f", "fill": "", "align": "left", "bold": false, "font": "sans"],
                                  "createdAt": now, "updatedAt": now]) else { return }
                t.height = TextDraw.fitHeight(t)
                self.model.commit([(id, t)])
            })
            a.addAction(UIAlertAction(title: "Look Up", style: .default) { [weak self] _ in self?.lookUp(String(text.prefix(400))) })
            a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            self.present(a, animated: true)
        }
    }
}
