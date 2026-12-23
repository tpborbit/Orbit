import UIKit

/// Words typed in My handwriting can be opened again: the ink keeps the text box it came from (on a few of its
/// strokes, `data.typed`), so the Text tool (or the lasso's ⋯ › Edit words) shows the words, and writes them again
/// when you're done. Moved, resized or recoloured ink opens where and how it is now.
enum TypedInk {
    struct Edit {
        let boxId: String
        let old: [EdObject]
        let before: [String: Any]
        /// the Text tool's handwriting before this (put back after)
        let tool: String?
    }

    /// the words this stroke carries
    static func words(_ o: EdObject) -> String? {
        guard let t = o.data["typed"] as? [String: Any], let d = t["d"] as? [String: Any] else { return nil }
        return d["text"] as? String
    }

    static func box(text: String, ownerId: String, x: Double, y: Double, width: Double, size: Double, color: String) -> EdObject? {
        EdObject(["id": newId(), "ownerId": ownerId, "type": "text", "x": x, "y": y, "width": width, "height": size * 1.3 + 8, "rotation": 0, "z": 0, "locked": false,
                  "data": ["variant": "text", "text": text, "fontSize": size, "color": color, "fill": "", "align": "left", "bold": false]])
    }

    /// the text box written into the three biggest strokes, each with its own size and place then
    static func remember(_ box: EdObject?, _ hid: String, in ink: [EdObject], on owner: String) -> [EdObject] {
        guard let b = box else { return ink }
        let carriers = Set(ink.filter { $0.isStroke && $0.ownerId == owner }.sorted { $0.width + $0.height > $1.width + $1.height }.prefix(3).map { $0.id })
        return ink.map { o in
            guard carriers.contains(o.id) else { return o }
            var n = o
            n.setData("typed", ["x": b.x, "y": b.y, "w": b.width, "h": b.height, "d": b.data, "hw": hid, "b": [o.x, o.y, o.width, o.height], "n": o.points.count] as [String: Any])
            return n
        }
    }

    /// the words of this ink, as a text box where the ink is now
    static func info(_ ink: [EdObject]) -> (box: [String: Any], hw: String)? {
        for o in ink where o.isStroke {
            guard let t = o.data["typed"] as? [String: Any], let d = t["d"] as? [String: Any], let b = (t["b"] as? [Any])?.map({ num($0) }), b.count == 4,
                  Int(num(t["n"], 0)) == o.points.count, b[2] > 0, b[3] > 0 else { continue }
            let sx = o.width / b[2], sy = o.height / b[3]
            guard sx > 0.02, sy > 0.02, sx < 50, sy < 50 else { continue }
            var data = d
            data["fontSize"] = (num(d["fontSize"], 20) * sy * 10).rounded() / 10
            if let c = o.data["color"] as? String { data["color"] = c }
            return (["x": o.x + (num(t["x"]) - b[0]) * sx, "y": o.y + (num(t["y"]) - b[1]) * sy, "width": max(20, num(t["w"], 200) * sx), "height": num(t["h"], 30) * sy, "data": data],
                    t["hw"] as? String ?? "")
        }
        return nil
    }
}

extension EditorViewController {
    /// typed handwriting under a tap (its strokes, or between them)
    func typedInk(at p: CGPoint, on page: PageView) -> [String]? {
        let near = CGFloat(10 / zoom)
        var seen = Set<String>()
        for o in model.on(page.page.ownerId).reversed() {
            // a text box or anything else on top of it comes first
            if o.type == "text", !o.locked, o.groupId == nil, o.pageBounds.contains(p) { return nil }
            guard o.isStroke, !o.locked, let g = o.groupId, !seen.contains(g), o.pageBounds.insetBy(dx: -300, dy: -300).contains(p) else { continue }
            seen.insert(g)
            let all = model.objects.values.filter { $0.groupId == g }
            let here = all.filter { $0.ownerId == page.page.ownerId }
            guard TypedInk.info(here) != nil else { continue }
            let area = here.reduce(CGRect.null) { $0.union($1.pageBounds) }
            if area.insetBy(dx: -near, dy: -near).contains(p) { return all.map { $0.id } }
        }
        return nil
    }

    /// opens the words: a text box stands in for the ink while you type (the saved page keeps the ink until you're done)
    func editTypedInk(_ ids: [String]) {
        endTextEditing()
        guard typedEdit == nil else { return }
        let old = ids.compactMap { model.objects[$0] }
        guard let t = TypedInk.info(old), let owner = old.first(where: { $0.isStroke && $0.data["typed"] != nil })?.ownerId else { return }
        if tool != .text { setTool(.text) }
        let id = newId(), now = isoNow()
        var raw = t.box
        raw.merge(["id": id, "ownerId": owner, "type": "text", "rotation": 0, "z": model.nextZ(owner), "locked": false, "createdAt": now, "updatedAt": now]) { a, _ in a }
        guard let box = EdObject(raw) else { return }
        typedEdit = TypedInk.Edit(boxId: id, old: old, before: box.data, tool: handwritingId)
        if EditorViewController.handwritings.contains(where: { $0.str("id") == t.hw }) { handwritingId = t.hw }
        model.swapQuietly(put: [box], del: old.map { $0.id })
        beginTextEditing(id)
        // could not open (its page isn't on screen): as it was
        if editingText != id { model.swapQuietly(put: old, del: [id]); handwritingId = typedEdit?.tool; typedEdit = nil }
    }

    /// done typing: unchanged → the same ink; changed → written again; emptied → gone; My handwriting off → plain text
    func endTypedInk(_ o: EdObject, text: String, styles: [CharStyle]) {
        guard let e = typedEdit else { return }
        let hid = handwritingId
        defer { handwritingId = e.tool }
        func back() { model.swapQuietly(put: e.old, del: [e.boxId]); typedEdit = nil }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            back()
            model.commit(e.old.map { ($0.id, nil) })
            return
        }
        var n = o.updatingData { d in
            d["text"] = text
            let sp = RichText.spans(styles, base: RichText.base(d))
            d["spans"] = sp.isEmpty ? nil : sp
        }
        n.height = TextDraw.fitHeight(n)
        let same = ["text", "font", "fontSize", "color", "align", "bold", "italic"].allSatisfy { k in
            String(describing: n.data[k] ?? "") == String(describing: e.before[k] ?? "")
        }
        guard let h = hid else {
            back()
            model.commit(e.old.map { ($0.id, nil) } + [(n.id, n)])
            return
        }
        if same && h == TypedInk.info(e.old)?.hw { back(); return }
        model.swapQuietly(put: [n], del: [])
        handwrite(text: text, ownerId: n.ownerId, x: n.x, y: n.y, width: max(40, n.width), size: num(n.data["fontSize"], 20), color: n.data["color"] as? String ?? "#1d1d1f",
                  handwritingId: h, replaceId: n.id, seed: n.id, box: TextDraw.place(n), source: n, done: { [weak self] ok in
            guard let self = self, self.typedEdit?.boxId == n.id else { return }
            if ok {
                // the new ink came another way (it's on other pages only): the old one still goes
                self.model.swapQuietly(put: e.old, del: [n.id])
                self.model.commit(e.old.map { ($0.id, nil) })
                self.typedEdit = nil
                return
            }
            // not written: the ink as it was, nothing lost
            self.model.swapQuietly(put: e.old, del: [n.id])
            self.typedEdit = nil
            self.showToast("Couldn't write that; your handwriting is unchanged")
        })
    }
}
