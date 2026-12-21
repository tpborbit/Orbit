import UIKit

// MARK: Eraser, Laser, Text and Shapes (redesign): each bar keeps only what you change often, so it fits without
// scrolling; everything else is in the tool's panel, opened by tapping the tool again or with ⋯ at the end of the bar.
// In a narrow window (Split View) the least-used item moves into ⋯ instead of the bar scrolling.

extension EditorViewController {

    /// when a bar is wider than its room, its least-used items go (first tag 7701, then 7702): they're all in the panel
    func foldOptionsToFit() {
        view.layoutIfNeeded()
        let room = chrome.optionsScroll.bounds.width
        guard room > 0 else { return }
        for tag in [7701, 7702] {
            if optionStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width <= room + 1 { return }
            for v in optionStack.arrangedSubviews where v.tag == tag { optionStack.removeArrangedSubview(v); v.removeFromSuperview() }
        }
    }

    // MARK: parts

    /// ⋯ at the end of a bar: the tool's panel
    func moreButton(_ label: String, _ open: @escaping (UIButton) -> Void) -> UIButton {
        let b = optionIconButton(sym("ellipsis", 17), label: label, on: false, width: 38) {}
        b.accessibilityIdentifier = "tool-more"
        b.addAction(UIAction { [weak b] _ in if let b = b { open(b) } }, for: .touchUpInside)
        return b
    }

    /// three size dots, like the pen's: the one in use is lit; tap it again to change its size
    func sizeDots(_ diameters: [CGFloat], selected: Int?, colour: UIColor, id: String, _ tap: @escaping (Int, Bool, UIButton) -> Void) -> [UIView] {
        diameters.enumerated().map { i, d in
            let active = i == selected
            let b = UIButton(type: .custom)
            b.widthAnchor.constraint(equalToConstant: 36).isActive = true
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
            b.layer.cornerRadius = 12
            b.backgroundColor = active ? accentSoft : .clear
            let dot = UIView(frame: CGRect(x: (36 - d) / 2, y: (40 - d) / 2, width: d, height: d))
            dot.backgroundColor = colour
            dot.layer.cornerRadius = d / 2
            dot.isUserInteractionEnabled = false
            b.addSubview(dot)
            b.accessibilityLabel = "Size \(i + 1)"
            b.accessibilityTraits = active ? [.button, .selected] : .button
            b.accessibilityIdentifier = "\(id)-\(i)"
            b.addAction(UIAction { [weak b] _ in if let b = b { tap(i, active, b) } }, for: .touchUpInside)
            return b
        }
    }

    /// a small panel with one slider (a size dot tapped again)
    func openSizeSlider(title: String, value: Double, range: ClosedRange<Double>, step: Double, from: UIView?, _ changed: @escaping (Double) -> Void) {
        let p = OptionPanel()
        p.addSection(title)
        p.addSlider(value: value, range: range, format: { step < 1 ? String(format: "%.1f", $0) : "\(Int($0))" }, step: step, changed)
        presentOptionPanel(p, from: from)
    }

    // MARK: eraser

    /// the eraser's three sizes (in points)
    var eraserSizes: [Double] {
        get { (UserDefaults.standard.array(forKey: "orbit-eraser-sizes") as? [Double]).flatMap { $0.count == 3 ? $0 : nil } ?? [10, 24, 48] }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-eraser-sizes") }
    }
    /// after erasing: stay on the eraser, or go back to the pen
    var eraserAfter: String {
        get { UserDefaults.standard.string(forKey: "orbit-eraser-after") ?? "stay" }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-eraser-after") }
    }
    static let eraseOnly: [(String, String, String)] = [("all", "All", "square.stack.3d.up"), ("pen", "Pen", "pencil.tip"), ("pencil", "Pencil", "pencil"),
                                                       ("highlighter", "Highlighter", "highlighter"), ("shapes", "Shapes", "square.on.circle"),
                                                       ("text", "Text", "textformat"), ("pictures", "Pictures", "photo")]

    func buildEraserOptions() {
        optionStack.addArrangedSubview(segment([("stroke", "Stroke"), ("partial", "Partial")], selected: config.eraserMode) { [weak self] v in self?.config.eraserMode = v })
        optionStack.addArrangedSubview(divider())
        let sizes = eraserSizes
        let on = sizes.firstIndex { abs($0 - config.eraserSize) < 0.5 }
        sizeDots(sizes.map { min(24, max(6, CGFloat($0) * 0.45)) }, selected: on, colour: chromeInk.withAlphaComponent(0.75), id: "eraser-size") { [weak self] i, active, b in
            guard let self = self else { return }
            if active { self.openEraserSizeEditor(slot: i, from: b) } else { self.config.eraserSize = sizes[i]; self.rebuildTools() }
        }.forEach { optionStack.addArrangedSubview($0) }
        // what it erases (lit when it's not everything); when there's no room it's in ⋯
        do {
            let d = divider()
            d.tag = 7701
            optionStack.addArrangedSubview(d)
            let only = EditorViewController.eraseOnly.first { $0.0 == config.eraserOnly } ?? EditorViewController.eraseOnly[0]
            var oc = UIButton.Configuration.plain()
            oc.title = only.1 + " ▾"
            oc.baseForegroundColor = chromeInk
            oc.background.backgroundColor = config.eraserOnly == "all" ? chromeInk.withAlphaComponent(0.08) : accentSoft
            oc.background.cornerRadius = 10
            let ob = UIButton(configuration: oc)
            ob.accessibilityLabel = "Erase only: \(only.1)"
            ob.accessibilityIdentifier = "eraser-only"
            ob.heightAnchor.constraint(equalToConstant: 36).isActive = true
            ob.menu = UIMenu(title: "Erase", children: EditorViewController.eraseOnly.map { k, n, s in
                UIAction(title: n, image: UIImage(systemName: s), state: k == config.eraserOnly ? .on : .off) { [weak self] _ in self?.config.eraserOnly = k; self?.rebuildTools() }
            })
            ob.showsMenuAsPrimaryAction = true
            ob.tag = 7701
            optionStack.addArrangedSubview(ob)
        }
        optionStack.addArrangedSubview(moreButton("Eraser options") { [weak self] b in self?.openEraserPanel(from: b) })
        foldOptionsToFit()
    }

    func openEraserSizeEditor(slot: Int, from: UIView?) {
        openSizeSlider(title: "Eraser · size \(slot + 1)", value: eraserSizes[slot], range: 4...120, step: 1, from: from) { [weak self] v in
            guard let self = self else { return }
            var s = self.eraserSizes
            s[slot] = v
            self.eraserSizes = s
            self.config.eraserSize = v
        }
    }

    /// the Eraser tapped again (or ⋯)
    func openEraserPanel(from: UIView?) {
        let p = OptionPanel()
        p.memoryKey = "eraser"
        p.addSection("Mode")
        let modes = ["stroke", "partial"]
        p.addTiles([(sym("scribble.variable", 22), "Whole stroke"), (sym("scissors", 22), "Partial")], selected: Set([modes.firstIndex(of: config.eraserMode) ?? 0]), perRow: 2, height: 64,
                   ids: ["eraser-mode-stroke", "eraser-mode-partial"]) { [weak self] i, _ in self?.config.eraserMode = modes[i]; self?.rebuildTools() }
        p.addNote("Whole stroke removes a line you touch · Partial rubs out only where you go")
        p.addSection("Size")
        p.addSlider(value: config.eraserSize, range: 4...120) { [weak self] v in
            guard let self = self else { return }
            // the size dot in use takes the new size
            var s = self.eraserSizes
            if let i = s.firstIndex(where: { abs($0 - self.config.eraserSize) < 0.5 }) { s[i] = v; self.eraserSizes = s }
            self.config.eraserSize = v
        }
        p.addSection("Erase only")
        let kinds = EditorViewController.eraseOnly
        p.addTiles(kinds.map { (sym($0.2, 15), $0.1) }, selected: Set([kinds.firstIndex { $0.0 == config.eraserOnly } ?? 0]), perRow: 3, height: 38,
                   ids: kinds.map { "eraser-only-\($0.0)" }) { [weak self] i, _ in self?.config.eraserOnly = kinds[i].0 }
        p.addSection("After erasing")
        p.addSegments(["Stay on eraser", "Back to pen"], selected: eraserAfter == "pen" ? 1 : 0) { [weak self] i in self?.eraserAfter = i == 1 ? "pen" : "stay" }
        p.addSection("This page")
        var cc = UIButton.Configuration.gray()
        cc.title = "Clear this page…"
        cc.image = UIImage(systemName: "trash")
        cc.imagePadding = 8
        cc.baseForegroundColor = .systemRed
        let clear = UIButton(configuration: cc)
        clear.accessibilityIdentifier = "clear-page"
        clear.heightAnchor.constraint(equalToConstant: 40).isActive = true
        clear.addAction(UIAction { [weak self, weak p] _ in
            p?.dismiss(animated: true) { self?.askClearPage(from: from) }
        }, for: .touchUpInside)
        p.add(clear)
        presentOptionPanel(p, from: from)
    }

    // MARK: laser

    var laserColour: String {
        get { UserDefaults.standard.string(forKey: "orbit-laser-colour") ?? "#ff2d55" }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-laser-colour") }
    }
    /// how thick the dot and its trail are (×)
    var laserSize: Double {
        get { let v = UserDefaults.standard.double(forKey: "orbit-laser-size"); return v > 0 ? v : 1 }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-laser-size") }
    }
    /// how long the trail lasts (seconds)
    var laserTrail: Double {
        get { let v = UserDefaults.standard.double(forKey: "orbit-laser-trail"); return v > 0 ? v : 0.7 }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-laser-trail") }
    }
    var spotlightDark: Double {
        get { let v = UserDefaults.standard.double(forKey: "orbit-spotlight-dark"); return v > 0 ? v : 0.55 }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-spotlight-dark") }
    }
    var spotlightSize: Double {
        get { let v = UserDefaults.standard.double(forKey: "orbit-spotlight-size"); return v > 0 ? v : 0.16 }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-spotlight-size") }
    }
    /// the pointer arrow's colour as a hex (for the bar's dot)
    var pointerHex: String {
        switch pointerColour {
        case "white": return "#ffffff"
        case "pen": return config.ink[config.penType]?.color ?? "#1d3a8a"
        default: return "#5e6b70"
        }
    }

    func buildLaserOptions() {
        // the three looks as pictures (their names are in the panel)
        let looks: [(String, String, String)] = [("dot", "scribble", "Dot"), ("pointer", "cursorarrow", "Pointer"), ("spotlight", "circle.dashed.inset.filled", "Spotlight")]
        optionStack.addArrangedSubview(optionGroup(looks.map { k, s, n in
            let b = optionIconButton(sym(s, 16), label: n, on: laserLook == k, width: 38) { [weak self] in self?.laserLook = k; self?.rebuildTools() }
            b.accessibilityIdentifier = "laser-bar-\(k)"
            return b
        }))
        optionStack.addArrangedSubview(divider())
        if laserLook == "spotlight" {
            // the spotlight has no colour: its darkness instead
            optionStack.addArrangedSubview(optionPill(sym("circle.lefthalf.filled", 15), "\(Int(spotlightDark * 100))%", label: "Spotlight darkness") { [weak self] b in self?.openLaserPanel(from: b) })
        } else {
            let dot = optionDot(laserLook == "pointer" ? pointerHex : laserColour, label: laserLook == "pointer" ? "Pointer colour" : "Laser colour") { [weak self] b in self?.openLaserPanel(from: b) }
            dot.accessibilityIdentifier = "laser-colour"
            optionStack.addArrangedSubview(dot)
        }
        if laserLook == "dot" {
            let fs = segment([("fade", "Fade"), ("stay", "Stay")], selected: laserStay ? "stay" : "fade") { [weak self] v in self?.laserStay = v == "stay" }
            fs.tag = 7701
            optionStack.addArrangedSubview(fs)
        }
        optionStack.addArrangedSubview(moreButton("Laser options") { [weak self] b in self?.openLaserPanel(from: b) })
        foldOptionsToFit()
    }

    /// the Laser tapped again (or ⋯)
    func openLaserPanel(from: UIView?) {
        let p = OptionPanel()
        p.memoryKey = "laser"
        p.addSection("Look")
        let looks = ["dot", "pointer", "spotlight"]
        p.addTiles([(sym("scribble", 22), "Dot"), (sym("cursorarrow", 22), "Pointer"), (sym("circle.dashed.inset.filled", 22), "Spotlight")],
                   selected: Set([looks.firstIndex(of: laserLook) ?? 0]), perRow: 3, height: 64, ids: looks.map { "laser-look-\($0)" }) { [weak self, weak p] i, _ in
            guard let self = self else { return }
            self.laserLook = looks[i]
            self.rebuildTools()
            // the panel's sections follow the look
            let anchor = from
            p?.dismiss(animated: false) { self.openLaserPanel(from: anchor) }
        }
        switch laserLook {
        case "pointer":
            p.addSection("Colour")
            let cs = ["grey", "white", "pen"]
            p.addSegments(["Grey", "White", "Pen colour"], selected: cs.firstIndex(of: pointerColour)) { [weak self] i in
                self?.pointerColour = cs[i]
                PointerLayer.layer?.removeFromSuperlayer(); PointerLayer.layer = nil
            }
        case "spotlight":
            p.addSection("Darkness")
            p.addSlider(value: spotlightDark * 100, range: 20...90, format: { "\(Int($0))%" }, step: 5) { [weak self] v in self?.spotlightDark = v / 100 }
            p.addSection("Circle size")
            p.addSegments(["Small", "Medium", "Large"], selected: [0.1, 0.16, 0.24].firstIndex { abs($0 - spotlightSize) < 0.01 }) { [weak self] i in self?.spotlightSize = [0.1, 0.16, 0.24][i] }
        default:
            p.addSection("Colour")
            var pal = ["#ff2d55", "#ff9f0a", "#30d158", "#0a84ff", "#bf5af2", "#ffffff"]
            if !pal.contains(laserColour.lowercased()) { pal[pal.count - 1] = laserColour.lowercased() }
            p.addColours(pal, selected: laserColour, invert: false) { [weak self] c in self?.laserColour = c }
            p.addSection("Size")
            p.addSegments(["Thin", "Medium", "Bold"], selected: [0.7, 1, 1.6].firstIndex { abs($0 - laserSize) < 0.01 }) { [weak self] i in self?.laserSize = [0.7, 1, 1.6][i] }
            p.addSection("Trail")
            p.addSegments(["Fade", "Stay"], selected: laserStay ? 1 : 0) { [weak self] i in self?.laserStay = i == 1 }
            p.addSlider(value: laserTrail, range: 0.3...3, format: { String(format: "%.1f s", $0) }, step: 0.1) { [weak self] v in self?.laserTrail = v }
            p.addNote("How long the line lasts behind the dot when it fades")
        }
        presentOptionPanel(p, from: from)
    }

    // MARK: text

    /// the Text tool tapped again (or ⋯): favourites, kind, style, alignment and lists, size, colour, fonts
    func openTextToolPanel(from: UIView?) {
        let s = shownTextStyle()
        let p = OptionPanel()
        p.memoryKey = "text"
        // favourites (hold one to remove it)
        p.addSection("Favourites")
        let favs = EditorViewController.textFavourites
        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 8
        rows.alignment = .leading
        var row = UIStackView()
        func add(_ v: UIView) {
            if row.arrangedSubviews.count >= 6 || row.superview == nil {
                row = UIStackView(); row.spacing = 8; row.alignment = .center; rows.addArrangedSubview(row)
            }
            row.addArrangedSubview(v)
        }
        for (i, f) in favs.enumerated() {
            let b = UIButton(type: .custom)
            b.setImage(EditorViewController.textFavImage(f, size: 42, dark: config.darkUI), for: .normal)
            b.widthAnchor.constraint(equalToConstant: 42).isActive = true
            b.heightAnchor.constraint(equalToConstant: 42).isActive = true
            b.accessibilityLabel = "\(OrbitFonts.label(f["font"] as? String)), size \(Int(num(f["fontSize"], 20)))"
            b.accessibilityIdentifier = "text-fav"
            b.addAction(UIAction { [weak self, weak p] _ in
                self?.applyTextFavourite(f)
                p?.dismiss(animated: true)
            }, for: .touchUpInside)
            b.menu = UIMenu(children: [UIAction(title: "Remove favourite", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak p] _ in
                var all = EditorViewController.textFavourites
                if all.indices.contains(i) { all.remove(at: i) }
                EditorViewController.textFavourites = all
                p?.dismiss(animated: true)
            }])
            add(b)
        }
        if favs.count < 8 {
            var c = UIButton.Configuration.gray()
            c.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
            c.cornerStyle = .capsule
            if favs.isEmpty { c.title = "Save this text style"; c.imagePadding = 6 }
            let plus = UIButton(configuration: c)
            plus.accessibilityLabel = "Save this text style as a favourite"
            plus.accessibilityIdentifier = "text-fav-add"
            plus.heightAnchor.constraint(equalToConstant: 40).isActive = true
            if !favs.isEmpty { plus.widthAnchor.constraint(equalToConstant: 40).isActive = true }
            plus.addAction(UIAction { [weak self, weak p] _ in
                self?.saveTextFavourite()
                p?.dismiss(animated: true)
            }, for: .touchUpInside)
            add(plus)
        }
        p.add(rows)
        // kind
        p.addSection("Kind")
        let variant = config.text["variant"] as? String ?? "text"
        let kinds: [(String, String, String)] = [("text", "textformat", "Text"), ("heading", "textformat.size.larger", "Heading"), ("sticky", "note.text", "Note"), ("callout", "text.bubble", "Callout")]
        p.addTiles(kinds.map { (sym($0.1, 18), $0.2) }, selected: Set(kinds.firstIndex { $0.0 == variant }.map { [$0] } ?? []), perRow: 4, height: 58,
                   ids: kinds.map { "text-kind-\($0.0)" }) { [weak self] i, _ in self?.config.text["variant"] = kinds[i].0; self?.rebuildTools() }
        // style
        p.addSection("Style")
        var on = Set<Int>()
        if s.bold { on.insert(0) }
        if s.italic { on.insert(1) }
        if s.underline { on.insert(2) }
        p.addTiles([(nil, "Bold"), (nil, "Italic"), (nil, "Underline")], selected: on, perRow: 3, height: 38, multi: true) { [weak self] i, lit in
            self?.setTextOpt(["bold", "italic", "underline"][i], lit)
        }
        // alignment and lists
        p.addSection("Align & lists")
        let align = (textView != nil ? editingText.flatMap { model.objects[$0] }?.data["align"] as? String : nil) ?? config.text["align"] as? String ?? "left"
        let aligns = ["left", "center", "right"]
        p.addTiles([(sym("text.alignleft", 16), nil), (sym("text.aligncenter", 16), nil), (sym("text.alignright", 16), nil)],
                   selected: Set(aligns.firstIndex(of: align).map { [$0] } ?? []), perRow: 3, height: 38) { [weak self] i, _ in self?.setTextOpt("align", aligns[i]) }
        p.addTiles([(sym("list.bullet", 16), "Bullets"), (sym("list.number", 16), "Numbers"), (sym("checklist", 16), "Checklist")],
                   selected: variant == "checklist" ? [2] : [], perRow: 3, height: 38, ids: ["text-list-bullets", "text-list-numbers", "text-list-check"]) { [weak self] i, _ in
            guard let self = self else { return }
            if i == 2 { self.config.text["variant"] = variant == "checklist" ? "text" : "checklist"; self.rebuildTools() } else { self.toggleTextList(numbered: i == 1) }
        }
        // size and colour
        p.addSection("Size")
        let sizes: [(String, Double)] = [("S 14", 14), ("M 20", 20), ("L 28", 28), ("XL 40", 40)]
        p.addSegments(sizes.map { $0.0 }, selected: sizes.firstIndex { abs($0.1 - s.size) < 0.5 }) { [weak self] i in self?.setTextOpt("fontSize", sizes[i].1) }
        p.addSlider(value: s.size, range: 8...120) { [weak self] v in self?.setTextOpt("fontSize", v.rounded()) }
        p.addSection("Colour")
        p.addColours(config.inkPalette, selected: s.color, invert: config.invert) { [weak self] c in self?.setTextOpt("color", c) }
        // My handwriting: what you type becomes your ink
        addHandwritingSection(p)
        // fonts, each in its own look
        p.addSection("Font")
        let fontKey = config.text["font"] as? String ?? "sans"
        for (k, label) in EditorViewController.fontNames {
            var c = UIButton.Configuration.plain()
            c.attributedTitle = AttributedString(label, attributes: AttributeContainer([.font: EditorViewController.uiFont(k, size: 17, bold: false, italic: false)]))
            c.baseForegroundColor = .label
            c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
            if k == fontKey { c.image = UIImage(systemName: "checkmark"); c.imagePlacement = .trailing; c.imagePadding = 8 }
            let b = UIButton(configuration: c)
            b.contentHorizontalAlignment = .leading
            b.backgroundColor = k == fontKey ? accent.withAlphaComponent(0.16) : .clear
            b.layer.cornerRadius = 10
            b.addAction(UIAction { [weak self, weak p] _ in
                self?.setTextOpt("font", k)
                p?.dismiss(animated: true)
            }, for: .touchUpInside)
            p.add(b)
        }
        var mc = UIButton.Configuration.plain()
        mc.title = "More fonts…"
        mc.image = UIImage(systemName: "textformat")
        mc.imagePadding = 8
        let more = UIButton(configuration: mc)
        more.contentHorizontalAlignment = .leading
        more.addAction(UIAction { [weak self, weak p] _ in
            p?.dismiss(animated: true) {
                guard let self = self else { return }
                self.openFontPicker(current: self.config.text["font"] as? String) { [weak self] k in self?.setTextOpt("font", k) }
            }
        }, for: .touchUpInside)
        p.add(more)
        presentOptionPanel(p, from: from)
    }

    // MARK: shapes

    static let shapeKinds: [(String, String, String)] = [("rect", "rectangle", "Rectangle"), ("rounded", "app", "Rounded rectangle"), ("ellipse", "oval", "Oval"),
                                                         ("triangle", "triangle", "Triangle"), ("star", "star", "Star"), ("bubble", "bubble.left", "Speech bubble"),
                                                         ("line", "line.diagonal", "Line"), ("arrow", "arrow.up.right", "Arrow")]

    /// the three line sizes on the Shapes bar
    var shapeLineSizes: [Double] {
        get { (config.shape["swSizes"] as? [Any]).map { $0.map { num($0) } }.flatMap { $0.count == 3 ? $0 : nil } ?? [1, 2, 4] }
        set { config.shape["swSizes"] = newValue }
    }

    func openShapeSizeEditor(slot: Int, from: UIView?) {
        openSizeSlider(title: "Line · size \(slot + 1)", value: shapeLineSizes[slot], range: 0.5...16, step: 0.5, from: from) { [weak self] v in
            guard let self = self else { return }
            var s = self.shapeLineSizes
            s[slot] = v
            self.shapeLineSizes = s
            self.config.shape["strokeWidth"] = v
        }
    }

    /// Shapes tapped again (or ⋯): every shape, line, fill, corners, arrow heads, drawing
    func openShapeToolPanel(from: UIView?) {
        let kind = config.shape["kind"] as? String ?? "rect"
        let isLine = kind == "line" || kind == "arrow"
        let stroke = (config.shape["stroke"] as? String ?? "#1d1d1f").lowercased()
        let fill = config.shape["fill"] as? String ?? ""
        let p = OptionPanel()
        p.memoryKey = "shapes"
        p.addSection("Shape")
        let kinds = EditorViewController.shapeKinds
        p.addTiles(kinds.map { (sym($0.1, 20), nil) }, selected: Set(kinds.firstIndex { $0.0 == kind }.map { [$0] } ?? []), perRow: 4, height: 46,
                   ids: kinds.map { "shape-kind-\($0.0)" }) { [weak self, weak p] i, _ in
            guard let self = self else { return }
            self.setShapeOpt("kind", kinds[i].0)
            // fill / corners / arrow heads follow the shape
            p?.dismiss(animated: false) { self.openShapeToolPanel(from: from) }
        }
        p.addSection("Line")
        p.addColours(config.inkPalette, selected: stroke, invert: config.invert) { [weak self] c in
            guard let self = self else { return }
            let f = self.config.shape["fill"] as? String ?? ""
            if !f.isEmpty { self.config.shape["fill"] = f.count > 7 ? c + "33" : c }
            self.setShapeOpt("stroke", c)
        }
        p.addSlider(value: num(config.shape["strokeWidth"], 2), range: 0.5...16, format: { String(format: "%.1f", $0) }, step: 0.5) { [weak self] v in self?.setShapeOpt("strokeWidth", v) }
        let styles = ["solid", "dashed", "dotted"]
        p.addSegments(["Solid", "Dashed", "Dotted"], selected: styles.firstIndex(of: config.shape["lineStyle"] as? String ?? "solid")) { [weak self] i in self?.setShapeOpt("lineStyle", styles[i]) }
        if !isLine {
            p.addSection("Fill")
            p.addSegments(["None", "Light", "Solid"], selected: fill.isEmpty ? 0 : fill.count > 7 ? 1 : 2) { [weak self] i in
                guard let self = self else { return }
                let c = self.config.shape["stroke"] as? String ?? "#1d1d1f"
                self.setShapeOpt("fill", i == 0 ? "" : i == 1 ? c + "33" : c)
            }
        }
        if kind == "rect" {
            p.addSection("Corners")
            let radii: [Double] = [0, 6, 12, 20, 999]
            let r = num(config.shape["radius"], 6)
            p.addSegments(["Square", "6", "12", "20", "Round"], selected: radii.firstIndex { abs($0 - r) < 0.5 }) { [weak self] i in self?.setShapeOpt("radius", radii[i]) }
        }
        if kind == "arrow" {
            p.addSection("Arrow heads")
            let heads = ["end", "both", "none"]
            p.addTiles([(sym("arrow.right", 16), "End"), (sym("arrow.left.and.right", 16), "Both"), (sym("minus", 16), "None")],
                       selected: Set([heads.firstIndex(of: config.shape["heads"] as? String ?? "end") ?? 0]), perRow: 3, height: 38,
                       ids: heads.map { "arrow-heads-\($0)" }) { [weak self] i, _ in self?.config.shape["heads"] = heads[i] }
        }
        p.addSection("Drawing")
        if isLine {
            p.addToggle("Snap ends to items", on: config.shape["snap"] as? Bool ?? true) { [weak self] v in self?.config.shape["snap"] = v }
        }
        p.addSegments(["Stay on Shapes", "Back to pen"], selected: config.shape["after"] as? String == "pen" ? 1 : 0) { [weak self] i in self?.config.shape["after"] = i == 1 ? "pen" : "stay" }
        p.addNote("Drag to draw · a tap makes one at the standard size")
        presentOptionPanel(p, from: from)
    }
}
