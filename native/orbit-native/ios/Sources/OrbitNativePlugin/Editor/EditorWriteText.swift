import UIKit
import CoreText

/// Handwriting into typed text, in place: the Write to text pen (as you write) and lasso › Convert to text.
extension EditorViewController {
    /// the font the writing turns into (nil: the Text tool's font)
    static var writeFont: String? {
        get { UserDefaults.standard.string(forKey: "orbit-wtt-font") }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-wtt-font") }
    }
    static func writeFontLabel() -> String {
        guard let k = writeFont else { return "Font: as Text tool" }
        return "Font: " + (fontNames.first { $0.0 == k }?.1 ?? k)
    }

    private static var warmed = false
    /// one tiny read in the background: the recogniser's models are loaded before the first real conversion
    static func warmUpRecognizer() {
        guard !warmed else { return }
        warmed = true
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) {
            let img = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 40)).image { c in
                UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 0, width: 120, height: 40))
                ("ok" as NSString).draw(at: CGPoint(x: 10, y: 8), withAttributes: [.font: UIFont.systemFont(ofSize: 20), .foregroundColor: UIColor.black])
            }
            DispatchQueue.main.async { recognize(img) { _ in } }
        }
    }

    func queueWriteToText(_ id: String, _ page: PageView) {
        // another page: what was written on the last one is done first
        if let p = writePage, p !== page { flushWriteToText() }
        writePage = page
        writeBatch.append(id)
        writeTimer?.invalidate()
        writeTimer = Timer.scheduledTimer(withTimeInterval: 1.3, repeats: false) { [weak self] _ in self?.flushWriteToText() }
    }

    func flushWriteToText() {
        writeTimer?.invalidate()
        SelfTest.log("write to text: flush \(writeBatch.count), live \(live != nil), target \(writeTarget ?? "-")")
        guard let page = writePage, !writeBatch.isEmpty else { return }
        let ids = writeBatch
        writeBatch = []
        // still writing (the Pencil is down): wait
        if live != nil { writeBatch = ids; writeTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in self?.flushWriteToText() }; return }
        if let box = writeTarget { writeTarget = nil; writeInkIntoBox(ids, on: page, boxId: box); return }
        replaceInkWithText(ids, on: page, quiet: true)
    }

    func convertSelectionInPlace() {
        guard let page = selPage else { return }
        let ids = selection.filter { model.objects[$0]?.isStroke == true && model.objects[$0]?.tool != .highlighter }
        guard !ids.isEmpty else { showToast("Select handwriting first"); return }
        clearSelection()
        replaceInkWithText(ids, on: page, quiet: false)
    }

    /// the writing is read on the iPad; it's swapped for a text box where it was, about its size and in its colour
    /// (one step: Undo brings the writing back)
    func replaceInkWithText(_ ids: [String], on page: PageView, quiet: Bool) {
        let items = ids.compactMap { model.objects[$0] }
        guard let (img, b) = inkImage(items, on: page) else { SelfTest.log("write to text: no ink image"); return }
        if !quiet { showToast("Reading your handwriting…") }
        SelfTest.log("write to text: reading \(items.count) strokes, image \(Int(img.size.width))×\(Int(img.size.height))")
        EditorViewController.recognize(img) { [weak self] lines in
            guard let self = self else { return }
            let text = lines.map { $0.0 }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            SelfTest.log("write to text: read \"\(text)\", still \(ids.compactMap { self.model.objects[$0] }.count)/\(items.count)")
            // erased or changed meanwhile: leave it
            let still = ids.compactMap { self.model.objects[$0] }
            guard still.count == items.count else { return }
            guard !text.isEmpty else { self.showToast(quiet ? "Couldn't read that writing · it stays as ink" : "No writing recognised"); return }
            let n = CGFloat(max(1, lines.count))
            var data = self.textDefaults()
            if let f = EditorViewController.writeFont { data["font"] = f }
            // as tall as the writing: the words' letters in this font, measured, match the ink's height
            // (capitals to capitals, x-height and descenders the same way), per line
            let pen = CGFloat(still.map { num($0.data["size"], 2) }.max() ?? 2)
            let inkH = max(8, b.height - 24 - pen)
            let perLine = inkH / (n + 0.3 * (n - 1))
            let bold = data["bold"] as? Bool ?? false
            var size = EditorViewController.textSize(matching: perLine, lines: lines.map { $0.0 }, font: data["font"] as? String, bold: bold)
            // no wider than the page from where it starts
            let probe = EditorViewController.uiFont(data["font"] as? String, size: size, bold: bold, italic: false)
            let widest = lines.map { ($0.0 as NSString).size(withAttributes: [.font: probe]).width }.max() ?? 0
            let room = CGFloat(page.page.width) - b.minX - 12
            if widest > room, widest > 0 { size *= room / widest }
            size = min(240, max(10, size.rounded()))
            let font = EditorViewController.uiFont(data["font"] as? String, size: size, bold: bold, italic: false)
            let textW = (lines.map { ($0.0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? b.width) + 24
            // the letters' tops line up with the writing's top
            let firstTop = EditorViewController.glyphTop(lines.first?.0 ?? text, font: font)
            // the colour most of the writing is in
            var counts: [String: Int] = [:]
            for o in still { counts[o.data["color"] as? String ?? "#1d1d1f", default: 0] += 1 }
            let color = counts.max { $0.value < $1.value }?.key ?? "#1d1d1f"
            data["variant"] = "text"
            data["text"] = text
            data["fontSize"] = Double(size)
            data["color"] = color
            data.removeValue(forKey: "items")
            if let l = still.first?.data["layer"] { data["layer"] = l }
            let now = isoNow()
            let owner = page.page.ownerId
            let pad = CGFloat(EditorViewController.textPad["text"] ?? 4)
            let lh = size * TextDraw.lineHeight
            let lineTopToGlyph = max(0, (lh - font.lineHeight) / 2) + (font.ascender - firstTop)
            let y = b.minY + 12 + pen / 2 - pad - lineTopToGlyph
            let d: [String: Any] = ["id": newId(), "ownerId": owner, "type": "text", "x": Double(b.minX + 12 - pad), "y": Double(max(0, y)),
                                    "width": Double(min(max(60, textW), max(60, CGFloat(page.page.width) - b.minX))), "height": 40, "rotation": 0, "z": self.model.nextZ(owner), "locked": false,
                                    "data": data, "createdAt": now, "updatedAt": now]
            guard var t = EdObject(d) else { return }
            t.height = TextDraw.fitHeight(t)
            self.model.commit(still.map { ($0.id, nil) } + [(t.id, t)])
            if !quiet { self.showToast("Converted to text · Undo brings the writing back") }
        }
    }

    /// the font size whose letters are `height` tall for these words (measured at 100 pt, then scaled)
    static func textSize(matching height: CGFloat, lines: [String], font: String?, bold: Bool) -> CGFloat {
        let probe: CGFloat = 100
        let f = uiFont(font, size: probe, bold: bold, italic: false)
        let hs = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map { t -> CGFloat in
            let l = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.font: f]))
            return CTLineGetImageBounds(l, nil).height
        }.filter { $0 > 1 }
        guard !hs.isEmpty else { return height / 0.72 }
        let glyph = hs.reduce(0, +) / CGFloat(hs.count)
        return probe * height / glyph
    }

    /// how far above the baseline the tallest letter of these words reaches
    static func glyphTop(_ text: String, font: UIFont) -> CGFloat {
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let r = CTLineGetImageBounds(l, nil)
        return r.height > 0 ? r.maxY : font.capHeight
    }
}
