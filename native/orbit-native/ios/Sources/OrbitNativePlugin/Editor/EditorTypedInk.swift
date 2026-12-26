import UIKit

/// Words typed in My handwriting can be opened again: the ink keeps the text box it came from (on a few of its
/// strokes, `data.typed`), so the Text tool (or the lasso's ⋯ › Edit words) shows the words, and writes them again
/// when you're done. Moved, resized or recoloured ink opens where and how it is now.
enum TypedInk {
    struct Edit {
        let boxId: String
        let old: [EdObject]
        let before: [String: Any]
        /// the Text tool's handwriting and its settings before this (put back after)
        let tool: String?
        let settings: [String: Any]
        /// the handwriting it opened with, and how it was written (still the same when you're done: nothing to write)
        let hand: String?
        let look: Look
    }

    /// everything but the letters that decides how words are written: kept with the ink, so its words open looking the same
    struct Look: Equatable {
        var seed: Int
        var mess: Double
        var space: Double
        var lines: Bool
        /// wrapped at the box's width by the handwriting's own letters (typed), or line for line as a text box was
        var wrap: Bool

        var json: [String: Any] { ["seed": seed, "mess": mess, "space": space, "lines": lines, "wrap": wrap] }

        init(seed: Int, mess: Double, space: Double, lines: Bool, wrap: Bool) {
            self.seed = seed
            self.mess = mess
            self.space = space
            self.lines = lines
            self.wrap = wrap
        }
        init?(_ v: Any?) {
            guard let d = v as? [String: Any], d["seed"] != nil else { return nil }
            seed = Int(num(d["seed"], 1))
            mess = num(d["mess"], 0.35)
            space = num(d["space"], 0)
            lines = d["lines"] as? Bool ?? true
            wrap = d["wrap"] as? Bool ?? false
        }
    }

    static func seed(_ s: String) -> Int {
        var n = 0
        for u in s.unicodeScalars { n = (n &* 31 &+ Int(u.value)) & 0x7fffffff }
        return n
    }

    /// a change from the Text panel for selected typed handwriting
    struct Restyle {
        var ids: [String]
        var change: [String: Any]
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

    /// what the ink keeps of its text box
    static func record(_ b: EdObject, _ hid: String, _ look: Look) -> [String: Any] {
        ["x": b.x, "y": b.y, "w": b.width, "h": b.height, "d": b.data, "hw": hid, "look": look.json]
    }

    /// the text box written into the three biggest strokes, each with its own size and place then
    static func remember(_ box: EdObject?, _ hid: String, _ look: Look, in ink: [EdObject], on owner: String) -> [EdObject] {
        guard let b = box else { return ink }
        let carriers = Set(ink.filter { $0.isStroke && $0.ownerId == owner }.sorted { $0.width + $0.height > $1.width + $1.height }.prefix(3).map { $0.id })
        return ink.map { o in
            guard carriers.contains(o.id) else { return o }
            var n = o
            var t = record(b, hid, look)
            t["b"] = [o.x, o.y, o.width, o.height]
            t["n"] = o.points.count
            n.setData("typed", t)
            return n
        }
    }

    /// the words of this ink, as a text box where the ink is now
    static func info(_ ink: [EdObject]) -> (box: [String: Any], hw: String, look: Look?)? {
        for o in ink where o.isStroke {
            guard let t = o.data["typed"] as? [String: Any], let d = t["d"] as? [String: Any], let b = (t["b"] as? [Any])?.map({ num($0) }), b.count == 4,
                  Int(num(t["n"], 0)) == o.points.count, b[2] > 0, b[3] > 0 else { continue }
            let sx = o.width / b[2], sy = o.height / b[3]
            guard sx > 0.02, sy > 0.02, sx < 50, sy < 50 else { continue }
            var data = d
            data["fontSize"] = (num(d["fontSize"], 20) * sy * 10).rounded() / 10
            if let c = o.data["color"] as? String { data["color"] = c }
            // from the stroke's corner to the box's (turned ink: turned the same way)
            let dx = (num(t["x"]) - b[0]) * sx, dy = (num(t["y"]) - b[1]) * sy
            let a = o.rotation * .pi / 180
            let bx = o.x + dx * cos(a) - dy * sin(a)
            let by = o.y + dx * sin(a) + dy * cos(a)
            let w = max(20, num(t["w"], 200) * sx), h = num(t["h"], 30) * sy
            let box: [String: Any] = ["x": bx, "y": by, "width": w, "height": h, "rotation": o.rotation, "data": data]
            return (box, t["hw"] as? String ?? "", Look(t["look"]))
        }
        return nil
    }

    /// the stroke among these that carries the words
    static func carrier(_ items: [EdObject]) -> EdObject? { items.first { $0.isStroke && info([$0]) != nil } }

    /// written in one go: the web app gives all strokes of a call the same time (nobody writes six in two seconds,
    /// so pictures and Pencil writing grouped with the words are never taken for them)
    static func together(_ a: EdObject, _ b: EdObject) -> Bool { abs(a.createdMs - b.createdMs) < 2500 }

    /// each typed handwriting among these items, whole: its strokes (also on the next page) and the letters it
    /// shows in the plain font, and nothing else
    static func pieces(_ items: [EdObject], in all: [EdObject]) -> [[EdObject]] {
        var out: [[EdObject]] = []
        var used = Set<String>()
        for o in items where o.isStroke && !used.contains(o.id) && info([o]) != nil {
            let from: [EdObject] = o.groupId == nil ? items : all.filter { $0.groupId == o.groupId }
            let piece = from.filter { (x: EdObject) -> Bool in
                (x.isStroke || (x.type == "text" && x.groupId != nil)) && !used.contains(x.id) && !x.locked && together(x, o)
            }
            guard !piece.isEmpty else { continue }
            for x in piece { used.insert(x.id) }
            out.append(piece)
        }
        return out
    }

    /// typed handwriting from before the words were kept: one group of strokes only, at least six, written in one go
    static func unlabelled(_ items: [EdObject]) -> Bool {
        guard items.count >= 6, let f = items.first, let g = f.groupId, info(items) == nil else { return false }
        return items.allSatisfy { (o: EdObject) -> Bool in
            o.isStroke && !o.locked && !o.pressure && o.groupId == g && o.ownerId == f.ownerId && o.tool == f.tool && o.tool != .highlighter && together(o, f)
        }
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
            guard TypedInk.info(here) != nil || (TypedInk.unlabelled(all) && !EditorViewController.handwritings.isEmpty) else { continue }
            let area = here.reduce(CGRect.null) { $0.union($1.pageBounds) }
            if area.insetBy(dx: -near, dy: -near).contains(p) { return all.map { $0.id } }
        }
        return nil
    }

    /// a second tap on these opens their words
    func inkOpens(_ ids: [String]) -> Bool {
        let items = ids.compactMap { model.objects[$0] }
        return TypedInk.info(items) != nil || (TypedInk.unlabelled(items) && !EditorViewController.handwritings.isEmpty)
    }

    /// Edit words: typed handwriting opens where it is; other writing is read, and you check the words first
    func openInkWords(_ ids: [String]) {
        if TypedInk.info(ids.compactMap { model.objects[$0] }) != nil { editTypedInk(ids) } else { readInkWords(ids) }
    }

    /// the handwriting these words were written in, if it's still there, else the one used now
    func handFor(_ hw: String) -> String? {
        let list = EditorViewController.handwritings
        if list.contains(where: { $0.str("id") == hw }) { return hw }
        if let h = handwritingId, list.contains(where: { $0.str("id") == h }) { return h }
        let def = list.first { $0["isDefault"] as? Bool == true } ?? list.first
        return def?.str("id")
    }

    /// opens the words: a text box stands in for the ink while you type (the saved page keeps the ink until you're done)
    func editTypedInk(_ ids: [String]) {
        endTextEditing()
        restyleInkNow()
        // the last one is still being written: right after it
        whenInkSettled { [weak self] in self?.openTypedInk(ids) }
    }

    private func openTypedInk(_ ids: [String]) {
        guard typedEdit == nil, textView == nil else { return }
        let picked = ids.compactMap { model.objects[$0] }
        guard let old = TypedInk.pieces(picked, in: Array(model.objects.values)).first,
              let t = TypedInk.info(old), let owner = TypedInk.carrier(old)?.ownerId else { return }
        guard let hand = handFor(t.hw) else { showToast("Make your handwriting first: Settings › My handwriting"); return }
        if tool != .text { setTool(.text) }
        let id = newId(), now = isoNow()
        var raw = t.box
        raw.merge(["id": id, "ownerId": owner, "type": "text", "z": model.nextZ(owner), "locked": false, "createdAt": now, "updatedAt": now]) { a, _ in a }
        guard let box = EdObject(raw) else { return }
        let before = handwritingId, settings = config.text
        if let k = t.look {
            config.text["hwMess"] = k.mess
            config.text["hwSpace"] = k.space
            config.text["hwLines"] = k.lines
        }
        let look = currentLook(seed: t.look?.seed ?? TypedInk.seed(id), wrap: true)
        typedEdit = TypedInk.Edit(boxId: id, old: old, before: box.data, tool: before, settings: settings, hand: hand, look: look)
        handwritingId = hand
        model.openWords(box, for: old)
        beginTextEditing(id)
        // could not open (its page isn't on screen): as it was
        if editingText != id, let e = typedEdit { model.closeWords(); typedEdit = nil; giveBackTool(e) }
    }

    /// the Text tool writes the way it did before the words were opened
    func giveBackTool(_ e: TypedInk.Edit) {
        for k in ["hwMess", "hwSpace", "hwLines"] { config.text[k] = e.settings[k] }
        handwritingId = e.tool
    }

    /// done typing: unchanged → the same ink; changed → written again; emptied → gone; My handwriting off → plain text
    func endTypedInk(_ o: EdObject, text: String, styles: [CharStyle], ink: LiveInk?) {
        guard let e = typedEdit else { return }
        let hid = handwritingId
        let look = liveLook(o.id)
        defer { giveBackTool(e) }
        func back() { model.closeWords(); typedEdit = nil }
        let gone: [(String, EdObject?)] = e.old.map { (x: EdObject) -> (String, EdObject?) in (x.id, nil) }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            back()
            model.commit(gone)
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
        if same && hid == e.hand && look == e.look { back(); return }
        guard let h = hid else {
            back()
            model.commit(gone + [(n.id, n)])
            return
        }
        model.swapQuietly(put: [n], del: [])
        let letGo = holdInk(ink, for: n)
        handwrite(text: text, ownerId: n.ownerId, x: n.x, y: n.y, width: max(40, n.width), size: num(n.data["fontSize"], 20), color: n.data["color"] as? String ?? "#1d1d1f",
                  handwritingId: h, replaceId: n.id, replacing: e.old, seed: n.id, box: TextDraw.place(n), source: n, look: look, done: { [weak self] ok in
            letGo()
            guard !ok, let self = self, self.typedEdit?.boxId == n.id else { return }
            // not written: the ink as it was, nothing lost (your new words can be copied)
            self.model.closeWords()
            self.typedEdit = nil
            self.showToast("Couldn't write that; your handwriting is unchanged", action: ("Copy words", { UIPasteboard.general.string = text }))
        })
    }

    // MARK: typed handwriting selected (not open): the Text panel changes it like a text box

    /// its size, colour and alignment, for the bar and the panel (nil: none selected)
    func selectedInkStyle() -> (size: Double, color: String, align: String)? {
        guard textView == nil, editingText == nil, !selection.isEmpty else { return nil }
        let items = selection.compactMap { model.objects[$0] }
        // a text box in the selection shows the tool's own style, as before
        guard !items.contains(where: { $0.type == "text" && $0.groupId == nil }), let t = TypedInk.info(items) else { return nil }
        var d = t.box["data"] as? [String: Any] ?? [:]
        d.merge(restyleShown) { _, new in new }
        let color = (d["color"] as? String ?? "#1d1d1f").lowercased()
        return (num(d["fontSize"], 20), color, d["align"] as? String ?? "left")
    }

    func restyleSelectedInk(_ key: String, _ value: Any) {
        guard ["fontSize", "align", "color"].contains(key) else { return }
        let items = selection.compactMap { model.objects[$0] }.filter { !$0.locked }
        guard TypedInk.info(items) != nil else { return }
        let ids = selection
        if let r = restyle, Set(r.ids) != Set(ids) { restyleInkNow() }
        if restyle == nil { restyle = TypedInk.Restyle(ids: ids, change: [:]) }
        restyle?.change[key] = value
        restyleShown[key] = value
        restyleTimer?.invalidate()
        // a new colour needs no writing; quick taps on + are one step
        if let c = restyle?.change, c.count == 1, c["color"] != nil { restyleInkNow(); return }
        restyleTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { [weak self] _ in self?.restyleInkNow() }
    }

    /// writes selected typed handwriting again with its new size or alignment, in the same place (one undo step)
    func restyleInkNow() {
        restyleTimer?.invalidate()
        restyleTimer = nil
        guard restyle != nil else { return }
        guard inkWaiting.isEmpty else { afterInk.append { [weak self] in self?.restyleInkNow() }; return }
        guard let r = restyle else { return }
        restyle = nil
        let picked = r.ids.compactMap { model.objects[$0] }
        var recolour: [(String, EdObject?)] = []
        for old in TypedInk.pieces(picked, in: Array(model.objects.values)) {
            guard let t = TypedInk.info(old), let first = TypedInk.carrier(old), let hand = handFor(t.hw) else { continue }
            let was = t.box["data"] as? [String: Any] ?? [:]
            let d = was.merging(r.change) { _, new in new }
            let color = d["color"] as? String ?? "#1d1d1f"
            let sameSize = abs(num(d["fontSize"], 20) - num(was["fontSize"], 20)) < 0.05
            let sameAlign = (d["align"] as? String ?? "left") == (was["align"] as? String ?? "left")
            if sameSize && sameAlign {
                if color.lowercased() != (was["color"] as? String ?? "").lowercased() {
                    for o in old { recolour.append((o.id, o.recoloured(color))) }
                }
                continue
            }
            let now = isoNow()
            var raw = t.box
            raw.merge(["id": newId(), "ownerId": first.ownerId, "type": "text", "z": first.z, "locked": false, "createdAt": now, "updatedAt": now]) { a, _ in a }
            raw["data"] = d
            guard var box = EdObject(raw), let text = d["text"] as? String else { continue }
            box.height = TextDraw.fitHeight(box)
            handwrite(text: text, ownerId: box.ownerId, x: box.x, y: box.y, width: max(40, box.width), size: num(d["fontSize"], 20), color: color,
                      handwritingId: hand, replaceId: nil, replacing: old, seed: text, box: TextDraw.place(box), source: box, look: t.look, done: { [weak self] ok in
                guard let self = self else { return }
                if self.restyle == nil { self.restyleShown = [:] }
                if !ok { self.showToast("Couldn't write that; your handwriting is unchanged") }
                self.rebuildTools()
            })
        }
        if !recolour.isEmpty { model.commit(recolour) }
        if inkWaiting.isEmpty { restyleShown = [:] }
    }
}
