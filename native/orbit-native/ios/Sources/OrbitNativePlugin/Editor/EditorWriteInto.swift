import UIKit

// MARK: Write into text boxes: select a text box (finger tap), then write on it with any pen (not the highlighter); a
// moment after you stop, the words go into that box where you wrote them, in the box's own font, size and
// colour. Scratching out words in a box deletes them. One step: Undo brings the ink back.

extension EditorViewController {
    /// pen panel › Write into text boxes (on unless switched off)
    static var writeIntoBoxes: Bool {
        get { UserDefaults.standard.object(forKey: "orbit-write-into-boxes") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-write-into-boxes") }
    }

    /// the text box a stroke starting at `p` is written on (plain kinds; not a checklist, not locked, not turned)
    func textBoxUnder(_ p: CGPoint, on page: PageView) -> EdObject? {
        model.on(page.page.ownerId).reversed().first { o in
            guard o.type == "text", !o.locked, abs(o.rotation) < 0.5 else { return false }
            let v = o.data["variant"] as? String ?? "text"
            guard v != "checklist" else { return false }
            let h = max(o.height, TextDraw.fitHeight(o))
            return CGRect(x: o.x, y: o.y, width: o.width, height: h).insetBy(dx: -4, dy: -4).contains(p)
        }
    }

    func queueWriteInto(_ id: String, _ page: PageView, box: String) {
        if writeTarget != box || (writePage != nil && writePage !== page) { flushWriteToText() }
        writeTarget = box
        queueWriteToText(id, page)
        // a soft blue edge on the box while you write
        if let o = model.objects[box] {
            page.overlay.path = UIBezierPath(roundedRect: CGRect(x: o.x - 3, y: o.y - 3, width: o.width + 6, height: max(o.height, TextDraw.fitHeight(o)) + 6), cornerRadius: 6).cgPath
            page.overlay.strokeColor = UIColor.systemBlue.withAlphaComponent(0.5).cgColor
            page.overlay.fillColor = UIColor.systemBlue.withAlphaComponent(0.05).cgColor
        }
    }

    /// a zig-zag across words (4+ turns left and right, fairly flat): scratch-out
    static func isScratch(_ o: EdObject) -> Bool {
        let p = o.points
        guard p.count >= 12 else { return false }
        var turns = 0, dir = 0
        var minY = CGFloat.infinity, maxY = -CGFloat.infinity, minX = CGFloat.infinity, maxX = -CGFloat.infinity
        var i = 0
        while i + 1 < p.count {
            let x = CGFloat(p[i]), y = CGFloat(p[i + 1])
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            if i >= 3 {
                let dx = x - CGFloat(p[i - 3])
                let d = dx > 0.8 ? 1 : dx < -0.8 ? -1 : 0
                if d != 0 && dir != 0 && d != dir { turns += 1 }
                if d != 0 { dir = d }
            }
            i += 3
        }
        return turns >= 4 && (maxX - minX) > 14 && (maxY - minY) < (maxX - minX) * 1.2
    }

    /// layout of the box's text, to find letters by position (box-local, inside the padding)
    private func boxLayout(_ o: EdObject) -> (NSLayoutManager, NSTextContainer, NSTextStorage, CGFloat)? {
        let d = o.data
        let s = TextDraw.style(d)
        let text = d["text"] as? String ?? ""
        let a: NSAttributedString = RichText.hasStyles(d)
            ? RichText.attributed(text, styles: RichText.styles(d, length: (text as NSString).length), d: d, scale: 1, color: { parseColor($0) })
            : NSAttributedString(string: text, attributes: TextDraw.attributes(s, color: .black))
        let storage = NSTextStorage(attributedString: a)
        let lm = NSLayoutManager()
        let tc = NSTextContainer(size: CGSize(width: max(10, CGFloat(o.width) - s.pad * 2), height: .greatestFiniteMagnitude))
        tc.lineFragmentPadding = 0
        lm.addTextContainer(tc)
        storage.addLayoutManager(lm)
        lm.ensureLayout(for: tc)
        return (lm, tc, storage, s.pad)
    }

    /// new text and spans after replacing `range` with `insert` (styles after it move along)
    private func edited(_ o: EdObject, range: NSRange, insert: String) -> EdObject {
        var n = o
        let text = (o.data["text"] as? String ?? "") as NSString
        let newText = text.replacingCharacters(in: range, with: insert)
        let delta = (insert as NSString).length - range.length
        var spans: [[String: Any]] = []
        for case let sp as [String: Any] in (o.data["spans"] as? [Any]) ?? [] {
            var s = Int(num(sp["s"], 0)), e = Int(num(sp["e"], 0))
            let a = range.location, b = range.location + range.length
            if s >= b { s += delta; e += delta } else if e > a { e = max(s, e + delta) }
            if e > s { var c = sp; c["s"] = s; c["e"] = e; spans.append(c) }
        }
        n = n.updatingData { d in d["text"] = newText; if !spans.isEmpty || d["spans"] != nil { d["spans"] = spans } }
        n.height = max(n.height, TextDraw.fitHeight(n))
        n.touch()
        return n
    }

    /// the ink in `ids` into box `boxId` (or, for a scratch, the words under it out of the box)
    func writeInkIntoBox(_ ids: [String], on page: PageView, boxId: String) {
        page.overlay.path = nil
        let items = ids.compactMap { model.objects[$0] }
        guard let box = model.objects[boxId], !items.isEmpty else { return }
        guard let (lm, tc, storage, pad) = boxLayout(box) else { return }
        let origin = CGPoint(x: box.x + Double(pad), y: box.y + Double(pad))
        var inkBox = CGRect.null
        for o in items { inkBox = inkBox.union(o.pageBounds) }
        let local = inkBox.offsetBy(dx: -origin.x, dy: -origin.y)

        // scratch-out: delete the words it crosses
        if items.count == 1, EditorViewController.isScratch(items[0]) {
            let glyphs = lm.glyphRange(forBoundingRect: local, in: tc)
            var chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            let ns = storage.string as NSString
            // whole words, and one space with them
            while chars.location > 0, !CharacterSet.whitespacesAndNewlines.contains(ns.character(at: chars.location - 1).unicodeScalar) { chars.location -= 1; chars.length += 1 }
            while chars.location + chars.length < ns.length, !CharacterSet.whitespacesAndNewlines.contains(ns.character(at: chars.location + chars.length).unicodeScalar) { chars.length += 1 }
            if chars.location + chars.length < ns.length, ns.character(at: chars.location + chars.length) == 32 { chars.length += 1 }
            guard chars.length > 0 else { return }
            let n = edited(box, range: chars, insert: "")
            model.commit(items.map { ($0.id, nil) } + [(n.id, n)])
            return
        }

        guard let (img, b) = inkImage(items, on: page) else { return }
        _ = b
        EditorViewController.recognize(img) { [weak self] lines in
            guard let self = self else { return }
            let words = lines.map { $0.0 }.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            SelfTest.log("write into: read \"\(words)\"")
            let still = ids.compactMap { self.model.objects[$0] }
            guard still.count == items.count, let box = self.model.objects[boxId] else { return }
            guard !words.isEmpty else { self.showToast("Couldn't read that writing · it stays as ink"); return }
            let ns = storage.string as NSString
            // where it was written: below the text → a new line at the end; otherwise at the nearest word gap
            var at = ns.length
            var lead = "", trail = ""
            let used = lm.usedRect(for: tc)
            if local.midY > used.maxY + 4 || ns.length == 0 {
                at = ns.length
                lead = ns.length == 0 ? "" : (local.minX < used.width * 0.4 ? "\n" : " ")
            } else {
                let pt = CGPoint(x: local.minX, y: local.midY)
                var frac: CGFloat = 0
                let g = lm.glyphIndex(for: pt, in: tc, fractionOfDistanceThroughGlyph: &frac)
                at = min(ns.length, lm.characterIndexForGlyph(at: g) + (frac > 0.5 ? 1 : 0))
                // snap to a word boundary
                while at > 0, at < ns.length, !CharacterSet.whitespacesAndNewlines.contains(ns.character(at: at - 1).unicodeScalar) { at += 1 }
                if at > 0, !CharacterSet.whitespacesAndNewlines.contains(ns.character(at: at - 1).unicodeScalar) { lead = " " }
                if at < ns.length, !CharacterSet.whitespacesAndNewlines.contains(ns.character(at: at).unicodeScalar) { trail = " " }
            }
            // the box was changed while the writing was being read (undo, another window): never past its end
            at = min(at, ((box.data["text"] as? String ?? "") as NSString).length)
            let n = self.edited(box, range: NSRange(location: at, length: 0), insert: lead + words + trail)
            self.model.commit(still.map { ($0.id, nil) } + [(n.id, n)])
            self.showToast("Added “\(words.count > 30 ? String(words.prefix(30)) + "…" : words)” · Undo puts the ink back")
        }
    }
}

private extension unichar {
    var unicodeScalar: Unicode.Scalar { Unicode.Scalar(self) ?? " " }
}
