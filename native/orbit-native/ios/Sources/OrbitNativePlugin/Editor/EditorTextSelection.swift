import UIKit
import PDFKit

/// Selecting a PDF's own text, like the web (TextSelection.tsx): press and hold on a word, drag the two
/// handles (across pages too), then Look Up, Copy, Highlight, Link, Comment, Select All, All Pages.
/// Uses Apple's PDFKit on the same PDF file the page is drawn from.
final class TextSelectionController {
    struct Spot: Comparable {
        var page: Int // index in config.pages
        var char: Int
        static func < (a: Spot, b: Spot) -> Bool { a.page != b.page ? a.page < b.page : a.char < b.char }
    }
    struct Part { let page: Int; let range: NSRange; let selection: PDFSelection; let rects: [CGRect] }

    weak var host: EditorViewController?
    var anchor: Spot
    var focus: Spot
    private(set) var parts: [Part] = []
    private var layers: [CAShapeLayer] = []
    private let startHandle = UIView()
    private let endHandle = UIView()
    private let menu: UIVisualEffectView
    private let menuStack = UIStackView()
    private var dragging: UIView?
    static var docs: [String: PDFDocument] = [:]

    init(host: EditorViewController, anchor: Spot, focus: Spot) {
        self.host = host
        self.anchor = anchor
        self.focus = focus
        menu = host.glass(22)
        menuStack.spacing = 0
        menuStack.frame = .zero
        menu.contentView.addSubview(menuStack)
        for h in [startHandle, endHandle] {
            h.backgroundColor = .clear
            let dot = CALayer()
            dot.backgroundColor = UIColor.systemBlue.cgColor
            dot.cornerRadius = 6
            dot.name = "dot"
            h.layer.addSublayer(dot)
            let bar = CALayer()
            bar.backgroundColor = UIColor.systemBlue.cgColor
            bar.name = "bar"
            h.layer.addSublayer(bar)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(dragHandle(_:)))
            h.addGestureRecognizer(pan)
            h.accessibilityLabel = h === startHandle ? "Selection start" : "Selection end"
        }
        refresh()
    }

    // MARK: PDFKit helpers

    static func pdfPage(_ host: EditorViewController, _ i: Int) -> PDFPage? {
        guard host.config.pages.indices.contains(i) else { return nil }
        let p = host.config.pages[i]
        guard let id = p.fileId else { return nil }
        if docs[id] == nil { docs[id] = PDFDocument(url: OrbitPdf.pdfURL(id)) }
        return docs[id]?.page(at: p.pdfIndex)
    }

    /// PDF page space → Orbit page units (top-left origin), the same mapping the page is drawn with
    static func mapping(_ host: EditorViewController, _ i: Int) -> CGAffineTransform? {
        guard let pg = pdfPage(host, i), let cg = pg.pageRef else { return nil }
        let ep = host.config.pages[i]
        let box = cg.getBoxRect(.cropBox)
        let rot = abs(cg.rotationAngle) % 180 == 90
        let dw = rot ? box.height : box.width, dh = rot ? box.width : box.height
        let draw = cg.getDrawingTransform(.cropBox, rect: CGRect(x: 0, y: 0, width: dw, height: dh), rotate: 0, preserveAspectRatio: true)
        let flip = CGAffineTransform(a: CGFloat(ep.width) / dw, b: 0, c: 0, d: -CGFloat(ep.height) / dh, tx: 0, ty: CGFloat(ep.height))
        return draw.concatenating(flip)
    }

    /// every character's box on a page, in Orbit page units (cached per PDF page)
    private static var boxes: [String: [CGRect]] = [:]

    static func charBoxes(_ host: EditorViewController, _ i: Int) -> [CGRect] {
        guard let pg = pdfPage(host, i), let m = mapping(host, i) else { return [] }
        let ep = host.config.pages[i]
        let key = "\(ep.fileId ?? ""):\(ep.pdfIndex):\(ep.width)x\(ep.height)"
        if let b = boxes[key] { return b }
        let n = pg.numberOfCharacters
        var out = [CGRect](repeating: .null, count: n)
        for k in 0..<n {
            let r = pg.characterBounds(at: k)
            if r.width > 0 || r.height > 0 { out[k] = r.applying(m).standardized }
        }
        boxes[key] = out
        return out
    }

    /// the character under an Orbit point, or the nearest one (same line first) within `tol` page units
    static func charAt(_ host: EditorViewController, _ i: Int, _ p: CGPoint, tol: CGFloat) -> Int? {
        let b = charBoxes(host, i)
        guard !b.isEmpty else { return nil }
        var best: Int?
        var bestD = CGFloat.greatestFiniteMagnitude
        // maths (Word equations) has characters with huge boxes (invisible ones spanning the whole formula): the
        // first box under the finger was often one of those, far from where you held. Of the boxes under the finger
        // the smallest wins, and blanks only when nothing else is there.
        let text = (pdfPage(host, i)?.string ?? "") as NSString
        func blank(_ k: Int) -> Bool {
            guard k < text.length, let u = UnicodeScalar(text.character(at: k)) else { return true }
            return CharacterSet.whitespacesAndNewlines.union(.controlCharacters).contains(u)
        }
        // PDFKit's own hit-testing first (it knows the real glyph layout): the character it finds is used when its
        // box is really under or right next to the finger
        if let pg = pdfPage(host, i), let m = mapping(host, i) {
            let k = pg.characterIndex(at: p.applying(m.inverted()))
            if k >= 0, k < b.count, !blank(k), !b[k].isNull {
                let r = b[k]
                let d = max(r.minX - p.x, 0, p.x - r.maxX) + max(r.minY - p.y, 0, p.y - r.maxY)
                if d <= max(6, tol * 0.5) { return k }
            }
        }
        var under: (k: Int, area: CGFloat)?
        for (k, r) in b.enumerated() where !r.isNull && r.width > 0.01 && r.height > 0.01 {
            guard r.insetBy(dx: -0.5, dy: -0.5).contains(p) else { continue }
            let area = r.width * r.height * (blank(k) ? 1000 : 1)
            if under == nil || area < under!.area { under = (k, area) }
        }
        if let u = under { return u.k }
        for (k, r) in b.enumerated() where !r.isNull && !blank(k) {
            // distance to the box, rows count 3× so the line you're on wins
            let dx = max(r.minX - p.x, 0, p.x - r.maxX)
            let dy = max(r.minY - p.y, 0, p.y - r.maxY)
            let d = dx + dy * 3
            if d < bestD { bestD = d; best = k }
        }
        return bestD <= tol * 3 ? best : nil
    }

    /// the boxes of characters a...b merged into one rectangle per line
    static func lineRects(_ host: EditorViewController, _ i: Int, _ a: Int, _ b: Int) -> [CGRect] {
        // PDFKit's own line boxes for exactly these characters: the highlight sits on the words that are selected
        // (character boxes alone can drift on maths, superscripts and mixed fonts)
        if a <= b, let pg = pdfPage(host, i), let m = mapping(host, i), let sel = pg.selection(for: NSRange(location: a, length: b - a + 1)) {
            let lines = sel.selectionsByLine().map { $0.bounds(for: pg).applying(m).standardized }.filter { $0.width > 0.5 && $0.height > 0.5 }
            if !lines.isEmpty { return lines }
        }
        let boxes = charBoxes(host, i)
        guard a <= b, b < boxes.count else { return [] }
        var out: [CGRect] = []
        for k in a...b {
            let r = boxes[k]
            if r.isNull || r.width <= 0.01 || r.height <= 0.01 { continue }
            if let last = out.last {
                let overlap = min(last.maxY, r.maxY) - max(last.minY, r.minY)
                if overlap > min(last.height, r.height) * 0.5 && r.minX >= last.minX - 2 && r.minX - last.maxX < max(r.height, last.height) * 3 {
                    out[out.count - 1] = last.union(r)
                    continue
                }
            }
            out.append(r)
        }
        return out
    }

    static func wordRange(_ host: EditorViewController, _ i: Int, _ c: Int) -> NSRange? {
        guard let pg = pdfPage(host, i), let s = pg.string as NSString? else { return nil }
        let isWord: (Int) -> Bool = { k in
            guard k >= 0, k < s.length, let u = UnicodeScalar(s.character(at: k)) else { return false }
            return CharacterSet.alphanumerics.contains(u) || (0x0E00...0x0E7F).contains(Int(u.value)) // Thai has no spaces
        }
        guard isWord(c) else { return NSRange(location: c, length: 1) }
        var a = c, b = c
        while isWord(a - 1) { a -= 1 }
        while isWord(b + 1) { b += 1 }
        // Thai: let PDFKit pick the word, a run of Thai letters is a whole phrase
        if let u = UnicodeScalar(s.character(at: c)), (0x0E00...0x0E7F).contains(Int(u.value)),
           let w = pg.selectionForWord(at: pg.characterBounds(at: c).origin.applying(.init(translationX: 0.5, y: 0.5))), let r = w.range(at: 0, on: pg) as NSRange?, r.length > 0 {
            return r
        }
        return NSRange(location: a, length: b - a + 1)
    }

    // MARK: building the selection

    func refresh() {
        guard let host = host else { return }
        let lo = min(anchor, focus), hi = max(anchor, focus)
        parts = []
        for i in lo.page...hi.page {
            guard let pg = TextSelectionController.pdfPage(host, i), let m = TextSelectionController.mapping(host, i), pg.numberOfCharacters > 0 else { continue }
            let a = i == lo.page ? lo.char : 0
            let b = i == hi.page ? hi.char : pg.numberOfCharacters - 1
            guard b >= a else { continue }
            let r = NSRange(location: a, length: b - a + 1)
            guard let sel = pg.selection(for: r) else { continue }
            _ = m
            parts.append(Part(page: i, range: r, selection: sel, rects: TextSelectionController.lineRects(host, i, a, b)))
        }
        draw()
    }

    /// the text of what's highlighted: read from the page's text by the same character positions as the highlight
    /// (PDFKit's own selection text could come from elsewhere on the page — Look Up showed another word)
    var text: String {
        guard let host = host else { return "" }
        return parts.compactMap { part -> String? in
            guard let pg = TextSelectionController.pdfPage(host, part.page) else { return part.selection.string }
            if let s = pg.string as NSString?, s.length == pg.numberOfCharacters, NSMaxRange(part.range) <= s.length {
                return s.substring(with: part.range).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // otherwise: the text under the highlighted boxes themselves
            if let m = TextSelectionController.mapping(host, part.page) {
                let inv = m.inverted()
                let lines = part.rects.compactMap { r -> String? in pg.selection(for: r.applying(inv).standardized)?.string }
                if !lines.isEmpty { return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
            }
            return part.selection.string
        }.joined(separator: "\n\n")
    }

    private func draw() {
        guard let host = host else { return }
        layers.forEach { $0.removeFromSuperlayer() }
        layers = []
        for part in parts {
            guard let v = host.pageViews.first(where: { $0.page.id == host.config.pages[part.page].id }) else { continue }
            let l = CAShapeLayer()
            l.frame = v.bounds
            l.fillColor = UIColor.systemBlue.withAlphaComponent(0.25).cgColor
            let p = CGMutablePath()
            part.rects.forEach { p.addRect($0) }
            l.path = p
            v.layer.addSublayer(l)
            layers.append(l)
        }
        placeHandles()
        layoutMenu()
    }

    func placeHandles() {
        guard let host = host, let f = parts.first, let l = parts.last, let fr = f.rects.first, let lr = l.rects.last,
              let fv = host.pageViews.first(where: { $0.page.id == host.config.pages[f.page].id }),
              let lv = host.pageViews.first(where: { $0.page.id == host.config.pages[l.page].id }) else {
            startHandle.removeFromSuperview()
            endHandle.removeFromSuperview()
            return
        }
        let z = CGFloat(host.zoom)
        let w = 30 / z
        // the page views ignore touches, so the handles live on the content (page units → content points)
        if startHandle.superview !== host.content { host.content.addSubview(startHandle) }
        if endHandle.superview !== host.content { host.content.addSubview(endHandle) }
        let f0 = fv.convert(fr, to: host.content), l0 = lv.convert(lr, to: host.content)
        startHandle.frame = CGRect(x: f0.minX - w / 2, y: f0.minY - w * 0.6, width: w, height: f0.height + w * 0.6 + w / 3)
        endHandle.frame = CGRect(x: l0.maxX - w / 2, y: l0.minY - w / 3, width: w, height: l0.height + w * 0.6 + w / 3)
        let fh = f0.height, lh = l0.height
        for (h, top) in [(startHandle, true), (endHandle, false)] {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let d = 12 / z
            for s in h.layer.sublayers ?? [] {
                if s.name == "dot" {
                    s.frame = CGRect(x: (w - d) / 2, y: top ? w * 0.6 - d : h.bounds.height - w * 0.6 + 0, width: d, height: d)
                    s.cornerRadius = d / 2
                } else if s.name == "bar" {
                    s.frame = CGRect(x: w / 2 - 1 / z, y: top ? w * 0.6 - d / 2 : w / 3, width: 2 / z, height: (top ? fh : lh) + d / 2)
                }
            }
            CATransaction.commit()
        }
    }

    @objc func dragHandle(_ g: UIPanGestureRecognizer) {
        guard let host = host else { return }
        let isStart = g.view === startHandle
        switch g.state {
        case .began:
            // the handle you drag becomes the moving end
            let lo = min(anchor, focus), hi = max(anchor, focus)
            holdWord = nil
            if isStart { anchor = hi; focus = lo } else { anchor = lo; focus = hi }
            menu.isHidden = true
            host.scroll.isScrollEnabled = false
        case .changed:
            let cp = g.location(in: host.content)
            guard let v = host.pageViews.first(where: { $0.frame.insetBy(dx: 0, dy: -10).contains(cp) }),
                  let i = host.config.pages.firstIndex(where: { $0.id == v.page.id }) else { return }
            let p = g.location(in: v)
            // the finger sits on the handle's knob, a little away from the text
            let aim = CGPoint(x: p.x, y: p.y + (isStart ? 14 : -14) / CGFloat(host.zoom))
            if let c = TextSelectionController.charAt(host, i, aim, tol: 40 / CGFloat(host.zoom)) {
                let s = Spot(page: i, char: c)
                if s != focus { focus = s; refresh(); UISelectionFeedbackGenerator().selectionChanged() }
            }
        default:
            host.scroll.isScrollEnabled = true
            menu.isHidden = false
            layoutMenu()
        }
    }

    // MARK: the action menu

    func layoutMenu() {
        guard let host = host, let f = parts.first, let fr = f.rects.first,
              let fv = host.pageViews.first(where: { $0.page.id == host.config.pages[f.page].id }) else { menu.removeFromSuperview(); return }
        if menu.superview == nil { host.view.addSubview(menu) }
        menuStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let multi = parts.count > 1
        let wholeFirst = !multi && f.range.location == 0 && f.range.length >= (TextSelectionController.pdfPage(host, f.page)?.numberOfCharacters ?? 0)
        var items: [(String, String, () -> Void)] = []
        if !multi { items.append(("Look Up", "book-open", { [weak self] in self?.lookUp() })) }
        items.append(("Copy", "copy", { [weak self] in self?.copy() }))
        if !multi { items.append(("Flashcard", "rectangle.on.rectangle.angled", { [weak self] in self?.makeCard() })) }
        items.append(("Highlight", "highlighter", { [weak self] in self?.highlight() }))
        items.append(("Link", "link-2", { [weak self] in self?.link() }))
        if !multi { items.append(("Comment", "message-square-plus", { [weak self] in self?.comment() })) }
        if !wholeFirst && !multi { items.append(("Select All", "file-text", { [weak self] in self?.selectAll(page: f.page) })) }
        items.append(("All Pages", "files", { [weak self] in self?.selectAll(page: nil) }))
        for (t, ic, f) in items {
            var c = UIButton.Configuration.plain()
            c.title = t
            c.image = host.icon(ic, size: 16)
            c.imagePlacement = .top
            c.imagePadding = 3
            c.baseForegroundColor = host.headerInk
            c.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = .systemFont(ofSize: 11, weight: .medium); return a }
            let b = UIButton(configuration: c)
            b.addAction(UIAction { _ in f() }, for: .touchUpInside)
            menuStack.addArrangedSubview(b)
        }
        let size = menuStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        menuStack.frame = CGRect(origin: .zero, size: size)
        let top = fv.convert(fr, to: host.view)
        let last = parts.last.flatMap { l in host.pageViews.first(where: { $0.page.id == host.config.pages[l.page].id }).map { ($0, l.rects.last ?? fr) } }
        let bottom = last.map { $0.0.convert($0.1, to: host.view).maxY } ?? top.maxY
        let vh = host.view.bounds.height
        var y = top.minY - size.height - 22
        if y < 150 { y = bottom + 30 < vh - size.height - 20 ? bottom + 30 : 150 }
        let x = min(max(12, top.midX - size.width / 2), host.view.bounds.width - size.width - 12)
        menu.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
        menu.layer.cornerRadius = 18
    }

    /// the hold that made this selection is still down: dragging the finger extends it
    var fromHold = false
    /// the word the hold picked first (stays selected whichever way you drag)
    var holdWord: (Spot, Spot)?

    func extend(to cp: CGPoint) {
        guard let host = host,
              let v = host.pageViews.first(where: { $0.frame.insetBy(dx: 0, dy: -10).contains(cp) }),
              let i = host.config.pages.firstIndex(where: { $0.id == v.page.id }) else { return }
        let p = host.content.convert(cp, to: v)
        guard let c = TextSelectionController.charAt(host, i, p, tol: 30 / CGFloat(host.zoom)) else { return }
        var s = Spot(page: i, char: c)
        // keep the first word whole while extending either way
        if let w = holdWord {
            if s < w.0 { anchor = w.1 } else { anchor = w.0; if s < w.1 { s = w.1 } }
        }
        if s != focus { focus = s; menu.isHidden = true; refresh(); UISelectionFeedbackGenerator().selectionChanged() }
    }

    func endHold() {
        fromHold = false
        menu.isHidden = false
        layoutMenu()
    }

    func clear() {
        layers.forEach { $0.removeFromSuperlayer() }
        startHandle.removeFromSuperview()
        endHandle.removeFromSuperview()
        menu.removeFromSuperview()
        host?.textSelection = nil
    }

    private func lookUp() {
        let t = text
        // where the highlighted words are on screen, so the Look Up panel opens beside them
        var r = CGRect.null
        if let host = host {
            for part in parts where host.pageViews.indices.contains(part.page) {
                for x in part.rects { r = r.union(host.pageViews[part.page].convert(x, to: host.view)) }
            }
        }
        clear()
        host?.lookUp(String(t.prefix(400)), from: r.isNull ? nil : r)
    }

    /// a flashcard from the selected words: they're the answer; you write the question (deck: this notebook)
    private func makeCard() {
        guard let host = host else { return }
        let answer = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000))
        // the page it's from, for "Where is this from?" while studying
        let at = parts.first?.page ?? anchor.page
        let pageId = host.config.pages.indices.contains(at) ? host.config.pages[at].id : ""
        clear()
        let a = UIAlertController(title: "New flashcard", message: "The selected text is the answer. Write the question; the card goes in the deck “\(host.config.title)”.", preferredStyle: .alert)
        a.addTextField { f in
            f.placeholder = "Question"
            f.autocapitalizationType = .sentences
        }
        a.addTextField { f in
            f.text = answer
            f.placeholder = "Answer"
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Add", style: .default) { [weak host] _ in
            let q = (a.textFields?[0].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let ans = (a.textFields?[1].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty, !ans.isEmpty else { return }
            host?.onCommand?(["cmd": "card-add", "front": q, "back": ans, "pageId": pageId])
        })
        host.present(a, animated: true)
    }

    private func copy() {
        UIPasteboard.general.string = text
        let n = parts.count
        clear()
        host?.showToast(n > 1 ? "Text of \(n) pages copied" : "Text copied")
    }

    /// the selected lines as rectangles on the page (grouped when there are several), like the web
    private func rectObjects(fill: String, opacity: Double, link: [String: Any]? = nil) -> [(String, EdObject?)] {
        guard let host = host else { return [] }
        var out: [(String, EdObject?)] = []
        for part in parts {
            let owner = host.config.pages[part.page].ownerId
            let gid: String? = part.rects.count > 1 ? newId() : nil
            var z = host.model.nextZ(owner)
            for r in part.rects {
                let now = isoNow()
                var d: [String: Any] = ["id": newId(), "ownerId": owner, "type": "shape", "x": Double(r.minX - 1), "y": Double(r.minY), "width": Double(r.width + 2), "height": Double(r.height),
                                        "rotation": 0, "z": z, "locked": false,
                                        "data": ["kind": "rect", "stroke": "", "fill": fill, "strokeWidth": 0, "opacity": opacity], "createdAt": now, "updatedAt": now]
                z += 1
                if let g = gid { d["groupId"] = g }
                if let l = link { d["link"] = l }
                if let o = EdObject(d) { out.append((o.id, o)) }
            }
        }
        return out
    }

    private func highlight() {
        let objs = rectObjects(fill: "#ffd60a", opacity: 0.42)
        host?.model.commit(objs)
        clear()
    }

    private func link() {
        guard let host = host else { return }
        let a = UIAlertController(title: "Link", message: "A web address, or a page number of this document", preferredStyle: .alert)
        a.addTextField { tf in
            tf.placeholder = "https://… or page number"
            tf.keyboardType = .URL
            tf.autocapitalizationType = .none
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak a] _ in
            guard let self = self, let host = self.host, let s = a?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return }
            let l: [String: Any]
            if let n = Int(s), host.config.pages.indices.contains(n - 1) { l = ["pageId": host.config.pages[n - 1].id] } else { l = ["url": s.contains("://") ? s : "https://" + s] }
            host.model.commit(self.rectObjects(fill: "#0a84ff", opacity: 0.14, link: l))
            self.clear()
        })
        host.present(a, animated: true)
    }

    private func comment() {
        guard let host = host, let last = parts.last, let lr = last.rects.last,
              let v = host.pageViews.first(where: { $0.page.id == host.config.pages[last.page].id }) else { return }
        let t = text
        clear()
        host.addComment(v, at: CGPoint(x: lr.maxX + 4, y: lr.minY - 30), quote: t.count > 280 ? String(t.prefix(280)) + "…" : t)
    }

    private func selectAll(page: Int?) {
        guard let host = host else { return }
        let range = page.map { [$0] } ?? Array(host.config.pages.indices)
        let withText = range.filter { (TextSelectionController.pdfPage(host, $0)?.numberOfCharacters ?? 0) > 0 }
        guard let a = withText.first, let b = withText.last, let lp = TextSelectionController.pdfPage(host, b) else { return }
        anchor = Spot(page: a, char: 0)
        focus = Spot(page: b, char: lp.numberOfCharacters - 1)
        refresh()
        if page == nil { host.showToast("Selected the text of \(parts.count) page\(parts.count == 1 ? "" : "s")") }
    }
}

extension EditorViewController {
    /// press and hold on a PDF's words: select the word. false when there's no text there.
    func beginTextSelection(_ page: PageView, at p: CGPoint) -> Bool {
        guard page.page.fileId != nil, let i = config.pages.firstIndex(where: { $0.id == page.page.id }) else { return false }
        guard let pg = TextSelectionController.pdfPage(self, i) else { return false }
        if pg.numberOfCharacters == 0 || (pg.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            showToast("This page has no selectable text — its words are part of the picture (scanned or flattened PDF).")
            return false
        }
        guard let c = TextSelectionController.charAt(self, i, p, tol: 22 / CGFloat(zoom)),
              var w = TextSelectionController.wordRange(self, i, c) else { return false }
        // PDFKit's word at that character when it covers it (its words follow the PDF's own spacing)
        if let m = TextSelectionController.mapping(self, i) {
            let q = pg.characterBounds(at: c)
            let mid = CGPoint(x: q.midX, y: q.midY)
            if let sel = pg.selectionForWord(at: mid), let r = sel.range(at: 0, on: pg) as NSRange?, r.length > 0, r.length < 80,
               NSLocationInRange(c, r) { w = r }
            _ = m
        }
        textSelection?.clear()
        textSelection = TextSelectionController(host: self, anchor: .init(page: i, char: w.location), focus: .init(page: i, char: w.location + w.length - 1))
        textSelection?.holdWord = (.init(page: i, char: w.location), .init(page: i, char: w.location + w.length - 1))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        return true
    }

    /// a short message at the bottom (like the web's toasts)
    func showToast(_ text: String, action: (String, () -> Void)? = nil, more: [(String, () -> Void)] = []) {
        SelfTest.log("toast \(text)")
        let actions = (action.map { [$0] } ?? []) + more
        // (one message at a time: they lay on top of each other)
        view.subviews.filter { $0.accessibilityIdentifier == "message" }.forEach { $0.removeFromSuperview() }
        let v = glass(18)
        v.accessibilityIdentifier = "message"
        let l = UILabel()
        l.text = text
        l.textColor = headerInk
        l.font = .systemFont(ofSize: 14, weight: .medium)
        l.numberOfLines = 2
        l.textAlignment = .center
        let extra: CGFloat = CGFloat(actions.count) * 72
        let w = min(view.bounds.width - 40, l.sizeThatFits(CGSize(width: 520, height: 80)).width + 36 + extra)
        let h = l.sizeThatFits(CGSize(width: w - 36 - extra, height: 80)).height + 22
        v.frame = CGRect(x: (view.bounds.width - w) / 2, y: view.bounds.height - view.safeAreaInsets.bottom - h - 24, width: w, height: h)
        l.frame = CGRect(x: 18, y: 11, width: w - 36 - extra, height: h - 22)
        v.contentView.addSubview(l)
        for (i, a) in actions.enumerated() {
            let run = a.1
            var c = UIButton.Configuration.plain()
            c.title = a.0
            c.baseForegroundColor = accent
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { var t = $0; t.font = .systemFont(ofSize: 15, weight: .semibold); return t }
            let b = UIButton(configuration: c)
            b.frame = CGRect(x: w - extra - 8 + CGFloat(i) * 72, y: 0, width: 72, height: h)
            b.addAction(UIAction { [weak v] _ in run(); v?.removeFromSuperview() }, for: .touchUpInside)
            v.contentView.addSubview(b)
        }
        view.addSubview(v)
        OrbitMotion.arrive(v, dy: 18)
        // the fade starts only after the wait (a fade with a delay made the toast count as gone, so its buttons took no taps)
        DispatchQueue.main.asyncAfter(deadline: .now() + (actions.isEmpty ? 2.6 : 8)) { [weak v] in
            guard let v = v, v.superview != nil else { return }
            UIView.animate(withDuration: 0.3) { v.alpha = 0 } completion: { _ in v.removeFromSuperview() }
        }
    }
}

extension EditorViewController {
    /// a PDF page's own links (planner tabs, contents, web links), found here with PDFKit the first time the
    /// page is tapped — the web app used to open the whole PDF a second time for them when a notebook opened
    func pdfLinks(_ pageId: String) -> [PageLink]? {
        if let l = model.links[pageId] { return l }
        guard let i = config.pages.firstIndex(where: { $0.id == pageId }), let fid = config.pages[i].fileId,
              let pg = TextSelectionController.pdfPage(self, i), let m = TextSelectionController.mapping(self, i) else { return nil }
        var out: [PageLink] = []
        for a in pg.annotations where a.type == "Link" || a.type == PDFAnnotationSubtype.link.rawValue {
            let rect = a.bounds.applying(m).standardized
            var url = a.url?.absoluteString
            if url == nil, let act = a.action as? PDFActionURL { url = act.url?.absoluteString }
            var target: String? = nil
            let dest = a.destination ?? (a.action as? PDFActionGoTo)?.destination
            if let dp = dest?.page, let doc = pg.document {
                let idx = doc.index(for: dp)
                target = config.pages.first(where: { $0.fileId == fid && $0.pdfIndex == idx })?.id
            }
            if url != nil || target != nil { out.append(PageLink(rect: rect, url: url, pageId: target)) }
        }
        model.links[pageId] = out
        return out
    }
}
