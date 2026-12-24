import UIKit

/*
 * Hide a colour, to test yourself: everything written, typed or drawn in the colours you choose is covered on every
 * page, word by word. Tap a cover to look, tap again to cover it. Nothing in the notebook changes, and it all comes
 * back with "Show all" or when the notebook is opened again.
 */

/// one covered word (or line, or drawing) on a page
struct ColourCover {
    var rect: CGRect
    let color: UIColor
    var ids: [String]

    /// things in one colour, put together when they're close enough to be one word
    static func group(_ items: [(id: String, rect: CGRect, color: String)]) -> [ColourCover] {
        var out: [ColourCover] = []
        let sorted = items.sorted { $0.rect.minX < $1.rect.minX }
        for color in Set(items.map { $0.color }).sorted() {
            var mine: [ColourCover] = []
            for x in sorted where x.color == color {
                let r = x.rect
                // on the same line: their heights overlap; close: about a letter apart
                let near = max(9, min(26, r.height * 0.45))
                let i = mine.firstIndex { c in
                    let gap = max(r.minX - c.rect.maxX, c.rect.minX - r.maxX)
                    let shared = min(r.maxY, c.rect.maxY) - max(r.minY, c.rect.minY)
                    return gap < near && shared > -4
                }
                if let i = i {
                    mine[i].rect = mine[i].rect.union(r)
                    mine[i].ids.append(x.id)
                } else { mine.append(ColourCover(rect: r, color: parseColor(color), ids: [x.id])) }
            }
            out += mine
        }
        return out
    }
}

extension EditorViewController {
    /// the colour you see something in ("" for pictures and the rest)
    static func inkColour(_ o: EdObject) -> String {
        let c: String
        if o.isStroke { c = o.color }
        else if o.type == "text" { c = o.data["color"] as? String ?? "" }
        else if o.type == "shape", !["tape", "washi"].contains(o.data["kind"] as? String ?? "") { c = o.data["stroke"] as? String ?? "" }
        else { return "" }
        return c.hasPrefix("#") && c.count >= 7 ? String(c.lowercased().prefix(7)) : ""
    }

    /// a colour in words
    static func colourName(_ hex: String) -> String {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard parseColor(hex).getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return "Colour" }
        if b < 0.22 { return "Black" }
        if s < 0.12 { return b > 0.92 ? "White" : "Grey" }
        let d = h * 360
        if d < 14 || d >= 345 { return b < 0.55 ? "Dark red" : "Red" }
        if d < 42 { return b < 0.6 ? "Brown" : "Orange" }
        if d < 68 { return "Yellow" }
        if d < 165 { return "Green" }
        if d < 195 { return "Teal" }
        if d < 255 { return b < 0.5 ? "Dark blue" : "Blue" }
        if d < 290 { return "Purple" }
        return "Pink"
    }

    /// the notebook's colours, the most used first
    func quizPalette() -> [(hex: String, count: Int)] {
        var n: [String: Int] = [:]
        for p in config.pages { for o in model.on(p.ownerId) { let c = EditorViewController.inkColour(o); if !c.isEmpty { n[c, default: 0] += 1 } } }
        let list = n.map { (hex: $0.key, count: $0.value) }
        return Array(list.sorted { $0.count != $1.count ? $0.count > $1.count : $0.hex < $1.hex }.prefix(14))
    }

    /// ⋯ › Hide a colour (made when the menu opens: the colours are the ones on the pages now)
    func quizMenu() -> UIMenu {
        let items = UIDeferredMenuElement.uncached { [weak self] done in
            guard let self = self else { done([]); return }
            let palette = self.quizPalette()
            if palette.isEmpty {
                done([UIAction(title: "Nothing written yet", attributes: .disabled) { _ in }])
                return
            }
            let dot = UIImage(systemName: "circle.fill")
            var out: [UIMenuElement] = palette.map { c -> UIMenuElement in
                let hex = c.hex
                let on = self.quizColours.contains(hex)
                let picture = dot?.withTintColor(Invert.show(hex, self.config.invert), renderingMode: .alwaysOriginal)
                return UIAction(title: EditorViewController.colourName(hex), image: picture, state: on ? .on : .off) { [weak self] _ in self?.quizToggle(hex) }
            }
            if !self.quizColours.isEmpty { out.append(UIAction(title: "Show all", image: UIImage(systemName: "eye")) { [weak self] _ in self?.quizEnd() }) }
            done(out)
        }
        return UIMenu(title: "Hide a colour", image: UIImage(systemName: "eye.slash"), children: [items])
    }

    func quizToggle(_ hex: String) {
        endTextEditing()
        clearSelection()
        if quizColours.contains(hex) { quizColours.remove(hex) } else { quizColours.insert(hex) }
        quizPeeked = []
        if quizColours.isEmpty { quizEnd(); return }
        // covered writing must not be rubbed out by accident, and a tap looks instead of writing
        setTool(.hand)
        quizDraw()
        quizBar()
    }

    func quizEnd() {
        quizColours = []
        quizPeeked = []
        quizDraw()
        if let p = quizPill { quizPill = nil; OrbitMotion.fade(0.2, { p.alpha = 0 }, done: { p.removeFromSuperview() }) }
    }

    /// the covers of a page (asked by the page each time it draws)
    func quizCovers(_ objects: [EdObject]) -> [ColourCover] {
        guard !quizColours.isEmpty else { return [] }
        var items: [(id: String, rect: CGRect, color: String)] = []
        for o in objects {
            let c = EditorViewController.inkColour(o)
            if quizColours.contains(c) { items.append((id: o.id, rect: o.pageBounds, color: c)) }
        }
        return ColourCover.group(items)
    }

    private func quizDraw() {
        for v in pageViews {
            v.covers = quizColours.isEmpty ? nil : { [weak self] list in self?.quizCovers(list) ?? [] }
            v.showCovers(peeked: quizPeeked)
        }
        quizCount()
    }

    /// a tap on a cover: look, or cover it again
    func quizTap(_ page: PageView, _ p: CGPoint) -> Bool {
        guard !quizColours.isEmpty else { return false }
        guard let c = page.coverList.first(where: { $0.rect.insetBy(dx: -8, dy: -8).contains(p) }) else { return false }
        if c.ids.allSatisfy({ quizPeeked.contains($0) }) { quizPeeked.subtract(c.ids) } else { quizPeeked.formUnion(c.ids) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        page.showCovers(peeked: quizPeeked)
        quizCount()
        return true
    }

    /// at the bottom while something is hidden: how many you've looked at, cover them again, show all
    private func quizBar() {
        if quizPill != nil { quizCount(); return }
        let g = glass(24)
        g.accessibilityIdentifier = "colour-quiz"
        let l = UILabel()
        l.tag = 71
        l.font = .systemFont(ofSize: 15, weight: .medium)
        l.textColor = config.darkUI ? .white : UIColor(white: 0.1, alpha: 1)
        func button(_ title: String, _ act: @escaping () -> Void) -> UIButton {
            var c = UIButton.Configuration.plain()
            c.title = title
            c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
            let b = UIButton(configuration: c)
            b.tintColor = config.darkUI ? .white : accent
            b.addAction(UIAction { _ in act() }, for: .touchUpInside)
            return b
        }
        let again = button("Cover again") { [weak self] in
            self?.quizPeeked = []
            self?.quizDraw()
        }
        let all = button("Show all") { [weak self] in self?.quizEnd() }
        let row = UIStackView(arrangedSubviews: [l, again, all])
        row.alignment = .center
        row.spacing = 2
        row.translatesAutoresizingMaskIntoConstraints = false
        g.translatesAutoresizingMaskIntoConstraints = false
        g.contentView.addSubview(row)
        view.addSubview(g)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: g.contentView.leadingAnchor, constant: 18), row.trailingAnchor.constraint(equalTo: g.contentView.trailingAnchor, constant: -6),
            row.topAnchor.constraint(equalTo: g.contentView.topAnchor, constant: 4), row.bottomAnchor.constraint(equalTo: g.contentView.bottomAnchor, constant: -4),
            g.centerXAnchor.constraint(equalTo: view.centerXAnchor), g.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: toolbarSide == "bottom" ? -84 : -20),
        ])
        quizPill = g
        quizCount()
        OrbitMotion.arrive(g)
    }

    private func quizCount() {
        guard let l = quizPill?.viewWithTag(71) as? UILabel else { return }
        var all = 0, seen = 0
        for p in config.pages {
            for c in quizCovers(model.on(p.ownerId)) {
                all += 1
                if c.ids.allSatisfy({ quizPeeked.contains($0) }) { seen += 1 }
            }
        }
        l.text = seen == 0 ? "\(all) hidden · tap to look" : "Looked at \(seen) of \(all)"
    }

    /// the simulator's check
    func colourQuizStep() {
        guard let page = pageViews.first else { SelfTest.log("colour quiz FAIL (no page)"); return }
        let owner = page.page.ownerId
        func ink(_ x: Double, _ color: String) -> EdObject {
            EdObject.newStroke(ownerId: owner, z: model.nextZ(owner), abs: [x, 600, 0.5, x + 14, 620, 0.5, x + 26, 600, 0.5], tool: .ballpoint, color: color, size: 3, pressure: false)
        }
        // one word of two strokes, one further away, and one in another colour
        let red = [ink(100, "#12a4b6"), ink(130, "#12a4b6"), ink(300, "#12a4b6")], other = ink(420, "#7a5c11")
        model.commit((red + [other]).map { ($0.id, $0) })
        let was = model.objects.count
        quizToggle("#12a4b6")
        let two = page.coverList.count == 2
        let hidden = red.allSatisfy { page.layer(for: $0.id)?.isHidden == true } && page.layer(for: other.id)?.isHidden == false
        let tapped = quizTap(page, CGPoint(x: 120, y: 610))
        let looked = page.layer(for: red[0].id)?.isHidden == false && page.layer(for: red[2].id)?.isHidden == true
        SelfTest.picture("colour-quiz")
        quizEnd()
        let back = red.allSatisfy { page.layer(for: $0.id)?.isHidden == false } && model.objects.count == was
        let good: Bool = [two, hidden, tapped, looked, back].allSatisfy { $0 }
        SelfTest.log(good ? "colour quiz PASS" : "colour quiz FAIL (two \(two) of \(page.coverList.count), hidden \(hidden), tapped \(tapped), looked \(looked), back \(back))")
        model.commit((red + [other]).map { ($0.id, nil) })
    }
}
