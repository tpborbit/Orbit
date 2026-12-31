import UIKit
import OrbitInk

/// Selection like the classic editor: a finger tap selects a shape, picture, text box or card in any
/// tool; the style bar under the selection edits it; press and hold opens the item menu.
extension EditorViewController {

    /// the topmost item under a page point (not ink: a finger tap on ink keeps scrolling simple)
    func itemAt(_ page: PageView, _ p: CGPoint, includeInk: Bool = false) -> EdObject? {
        model.on(page.page.ownerId).reversed().first { o in
            guard o.type != "connector", includeInk || !o.isStroke else { return false }
            if o.isStroke { return o.hit(p, r: 6) }
            return o.pageBounds.insetBy(dx: -4, dy: -4).contains(p)
        }
    }

    /// finger tap: select the item (with its group); returns false when nothing was hit
    func fingerSelect(_ page: PageView, _ p: CGPoint) -> Bool {
        if singlePicture != nil, selectionOwner == page.page.ownerId, selHit(p) == .remove { deleteSelection(); return true }
        // shaped or lined pen and highlight too (not freehand ink): a finger tap selects them with the lasso's handles
        // ink: only lines drawn along the ruler / straightened highlights; held shapes are shape items already
        guard let o = model.on(page.page.ownerId).reversed().first(where: { o in
            guard o.type != "connector" else { return false }
            if o.isStroke { return o.data["lined"] as? Bool == true && o.hit(p, r: 6) }
            return o.pageBounds.insetBy(dx: -4, dy: -4).contains(p)
        }), o.raw["link"] == nil || (o.raw["link"] as? [String: Any])?.isEmpty == true else {
            if !selection.isEmpty { clearSelection(); return true }
            return false
        }
        if o.type == "comment" { openComment(o); return true }
        if o.locked { showItemMenu(o, page: page, at: p); return true }
        var ids = [o.id]
        if let g = o.groupId { ids = model.on(page.page.ownerId).filter { $0.groupId == g }.map { $0.id } }
        selection = ids
        selectionOwner = page.page.ownerId
        drawSelection()
        return true
    }

    /// checkboxes on cards and checklists work with a finger tap, like the classic editor
    func cardTap(_ page: PageView, _ p: CGPoint) -> Bool {
        guard let o = itemAt(page, p), !o.locked else { return false }
        let l = o.local(p)
        switch o.type {
        case "task":
            guard hypot(l.x - 28, l.y - 30) < 20, let ref = o.data["refId"] as? String else { return false }
            onCommand?(["cmd": "task-toggle", "refId": ref])
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            return true
        case "habits":
            let row = Int(floor((l.y - 50) / 32))
            guard row >= 0, hypot(l.x - 28, l.y - (50 + CGFloat(row) * 32 + 12)) < 16 else { return false }
            onCommand?(["cmd": "habit-toggle", "row": row])
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            return true
        case "text":
            guard o.data["variant"] as? String == "checklist", var items = o.data["items"] as? [[String: Any]] else { return false }
            let fs = CGFloat(num(o.data["fontSize"], 20)), pad: CGFloat = 10
            let rowH = fs * 1.7
            let row = Int(floor((l.y - pad) / rowH))
            guard items.indices.contains(row), l.x < pad + fs * 0.95 + 14 else { return false }
            items[row]["done"] = !(items[row]["done"] as? Bool ?? false)
            model.commit([(o.id, o.updatingData { $0["items"] = items })])
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            return true
        default:
            return false
        }
    }

    func selected() -> [EdObject] { selection.compactMap { model.objects[$0] } }

    func change(_ f: (EdObject) -> EdObject?) {
        model.commit(selected().compactMap { o in f(o).map { (o.id, $0) } })
        drawSelection()
    }

    // MARK: the style bar (under the selection)

    func showSelectionBar() {
        let fresh = selectionBar == nil
        selectionBar?.removeFromSuperview()
        let items = selected()
        let types = Set(items.map { $0.type })
        // only pictures: the web's layout (two bars + the properties card)
        if types == ["image"] { showImageBars(items); return }
        view.viewWithTag(7310)?.removeFromSuperview()
        let bar = glass(22)
        bar.accessibilityIdentifier = "selection-bar"
        func button(_ title: String?, _ ic: String, danger: Bool = false, label: String? = nil, menu: UIMenu? = nil, _ act: (() -> Void)? = nil) -> UIButton {
            var c = UIButton.Configuration.plain()
            c.title = title
            c.image = icon(ic, size: 17)
            c.imagePadding = 5
            c.baseForegroundColor = danger ? UIColor(red: 1, green: 0.42, blue: 0.42, alpha: 1) : headerInk
            // (tall enough for a fingertip: the whole height of the bar)
            c.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 8, bottom: 12, trailing: 8)
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = .systemFont(ofSize: 13, weight: .semibold); return a }
            let b = UIButton(configuration: c)
            // (a picture on its own says nothing to VoiceOver)
            if let l = label { b.accessibilityLabel = l }
            if let m = menu { b.menu = m; b.showsMenuAsPrimaryAction = true }
            if let act = act { b.addAction(UIAction { _ in act() }, for: .touchUpInside) }
            return b
        }
        func colours(_ title: String, _ apply: @escaping (String) -> Void, none: Bool = false) -> UIMenu {
            var acts: [UIMenuElement] = (config.inkPalette + presetColors.prefix(12)).reduce(into: [String]()) { r, c in if !r.contains(c) { r.append(c) } }.map { c in
                UIAction(title: c, image: UIImage(systemName: "circle.fill")?.withTintColor(parseColor(c), renderingMode: .alwaysOriginal)) { _ in apply(c) }
            }
            if none { acts.insert(UIAction(title: "None", image: UIImage(systemName: "circle.slash")) { _ in apply("") }, at: 0) }
            return UIMenu(title: title, children: acts)
        }
        var views: [UIView] = []

        // ink: colour
        if types.contains("stroke") {
            // the same colours as the toolbar (the palette of the pen you use / the selected ink), as swatches
            let inkTool: InkTool = { if case .ink(let t) = tool { return t == .highlighter ? .pen : t }; return items.first { $0.isStroke }?.tool ?? .pen }()
            let selColors = Set(items.filter { $0.isStroke }.map { $0.color.lowercased() })
            let strip = UIStackView()
            strip.spacing = 2
            strip.alignment = .center
            for c in palette(inkTool) {
                let b = UIButton(type: .custom)
                b.widthAnchor.constraint(equalToConstant: 30).isActive = true
                b.heightAnchor.constraint(equalToConstant: 34).isActive = true
                let dot = UIView(frame: CGRect(x: 4, y: 6, width: 22, height: 22))
                dot.backgroundColor = parseColor(c)
                dot.layer.cornerRadius = 11
                dot.layer.borderWidth = 0.5
                dot.layer.borderColor = UIColor(white: 0, alpha: 0.15).cgColor
                dot.isUserInteractionEnabled = false
                b.addSubview(dot)
                if selColors.count == 1 && selColors.contains(c.lowercased()) {
                    let ring = UIView(frame: CGRect(x: 1, y: 3, width: 28, height: 28))
                    ring.layer.cornerRadius = 14
                    ring.layer.borderWidth = 2
                    ring.layer.borderColor = accent.cgColor
                    ring.isUserInteractionEnabled = false
                    b.addSubview(ring)
                }
                b.accessibilityLabel = "Ink colour \(c)"
                b.addAction(UIAction { [weak self] _ in self?.change { $0.isStroke ? $0.recoloured(c) : nil } }, for: .touchUpInside)
                strip.addArrangedSubview(b)
            }
            // more colours: the full colour panel (it adds to the palette, then tap the swatch here)
            let more = UIButton(type: .system)
            more.setImage(icon("plus", size: 15), for: .normal)
            more.tintColor = headerInk
            more.widthAnchor.constraint(equalToConstant: 30).isActive = true
            more.accessibilityLabel = "More colours"
            more.addAction(UIAction { [weak self, weak more] _ in self?.openPalettePanel(inkTool, editIndex: nil, from: more) }, for: .touchUpInside)
            strip.addArrangedSubview(more)
            let sc = UIScrollView()
            sc.showsHorizontalScrollIndicator = false
            strip.translatesAutoresizingMaskIntoConstraints = false
            sc.addSubview(strip)
            let fit = CGFloat(palette(inkTool).count + 1) * 32
            NSLayoutConstraint.activate([
                strip.leadingAnchor.constraint(equalTo: sc.contentLayoutGuide.leadingAnchor), strip.trailingAnchor.constraint(equalTo: sc.contentLayoutGuide.trailingAnchor),
                strip.topAnchor.constraint(equalTo: sc.contentLayoutGuide.topAnchor), strip.bottomAnchor.constraint(equalTo: sc.contentLayoutGuide.bottomAnchor),
                strip.heightAnchor.constraint(equalTo: sc.frameLayoutGuide.heightAnchor),
                sc.heightAnchor.constraint(equalToConstant: 34), sc.widthAnchor.constraint(equalToConstant: min(fit, 8 * 32)),
            ])
            views.append(sc)
            // size: thinner / thicker (each stroke keeps its own proportion), or one size for all
            let cur = items.filter { $0.isStroke }.map { $0.size }
            let avg = cur.isEmpty ? 2 : cur.reduce(0, +) / Double(cur.count)
            views.append(button(nil, "minus", label: "Thinner") { [weak self] in self?.change { $0.isStroke ? $0.withInkSize($0.size * 0.8) : nil } })
            let sizes: [Double] = [0.5, 1, 1.5, 2, 3, 4, 6, 8, 12]
            views.append(button(String(format: avg < 10 ? "%.1f" : "%.0f", avg), "pen-line", label: "Ink size", menu: UIMenu(title: "Ink size", children: sizes.map { v in
                UIAction(title: v < 1 ? String(format: "%.1f", v) : String(format: v.truncatingRemainder(dividingBy: 1) == 0 ? "%.0f" : "%.1f", v), state: abs(v - avg) < 0.05 ? .on : .off) { [weak self] _ in self?.change { $0.isStroke ? $0.withInkSize(v) : nil } }
            })))
            views.append(button(nil, "plus", label: "Thicker") { [weak self] in self?.change { $0.isStroke ? $0.withInkSize($0.size * 1.25) : nil } })
        }
        // underlines (and plain lines): style, height, spacing, colour, thickness in one panel
        let looks = types.contains("shape") ? underlineLooks(items) : []
        let underlineIds = Set(looks.filter { !$0.adopted }.flatMap { $0.parts.map { $0.id } })
        if !looks.isEmpty {
            var ub: UIButton?
            ub = button("Underline", "underline", label: "Underline style") { [weak self] in
                guard let self = self else { return }
                self.openUnderlinePanel(from: ub ?? self.selectionBar ?? self.view, forSelection: true)
            }
            ub?.accessibilityIdentifier = "sel-underline"
            if let ub = ub { views.append(ub) }
        }
        // shapes: line colour, fill, width, dashed, opacity
        if types.contains("shape") && !items.allSatisfy({ underlineIds.contains($0.id) }) {
            views.append(button("Line", "pencil-line", menu: colours("Line colour") { [weak self] c in self?.change { $0.type == "shape" ? $0.updatingData { $0["stroke"] = c } : nil } }))
            views.append(button("Fill", "droplet", menu: colours("Fill", { [weak self] c in self?.change { $0.type == "shape" ? $0.updatingData { $0["fill"] = c.isEmpty ? "" : c + "55" } : nil } }, none: true)))
            let widths: [Double] = [1, 2, 3, 4, 6, 8, 12]
            let widthActions: [UIAction] = widths.map { (w: Double) -> UIAction in
                UIAction(title: String(Int(w))) { [weak self] _ in self?.setShapeWidth(w) }
            }
            views.append(button(nil, "minus", label: "Line width", menu: UIMenu(title: "Line width", children: widthActions)))
            let dashed = items.contains { $0.type == "shape" && ($0.data["dash"] as? Bool ?? false) }
            views.append(button(nil, "square-dashed", label: "Dashed line") { [weak self] in self?.change { $0.type == "shape" ? $0.updatingData { $0["dash"] = !dashed } : nil } })
        }
        // text: font, size, colour
        if types.contains("text") {
            let setFont: (String) -> Void = { [weak self] k in self?.change { $0.type == "text" ? $0.updatingData { $0["font"] = k } : nil } }
            let curFont = items.first { $0.type == "text" }?.data["font"] as? String
            views.append(button(nil, "type", label: "Font", menu: UIMenu(title: "Font", children: EditorViewController.fontNames.map { k, label in
                UIAction(title: label) { _ in setFont(k) }
            } + [UIMenu(options: .displayInline, children: [UIAction(title: "More fonts…", image: UIImage(systemName: "textformat")) { [weak self] _ in
                self?.openFontPicker(current: curFont, setFont)
            }])])))
            views.append(button(nil, "minus", label: "Smaller text") { [weak self] in self?.bumpTextSize(-2) })
            views.append(button(nil, "plus", label: "Larger text") { [weak self] in self?.bumpTextSize(2) })
            views.append(button(nil, "palette", label: "Text colour", menu: colours("Text colour") { [weak self] c in self?.change { $0.type == "text" ? $0.updatingData { $0["color"] = c } : nil } }))
        }
        // a picture: crop, replace
        if items.count == 1, let img = items.first, img.type == "image" {
            views.append(button("Crop", "crop") { [weak self] in self?.openCrop(img) })
            // a quarter turn each tap
            let rot = button(nil, "rotate-cw") { [weak self] in
                self?.change { o in
                    guard o.type == "image" else { return nil }
                    var n = o
                    n.rotation = (o.rotation + 90).truncatingRemainder(dividingBy: 360)
                    n.touch()
                    return n
                }
            }
            rot.accessibilityLabel = "Rotate 90°"
            views.append(rot)
            views.append(button("Replace", "replace") { [weak self] in self?.replaceImage(img) })
            if Cutout.available {
                // (as designed: Cut out on a cream chip, Fix beside it)
                let cut = button("Cut out", "person.and.background.dotted") { [weak self] in self?.removeBackground(img) }
                if var c = cut.configuration {
                    c.baseForegroundColor = UIColor(red: 0.184, green: 0.243, blue: 0.322, alpha: 1)
                    c.background.backgroundColor = UIColor(red: 0.941, green: 0.925, blue: 0.894, alpha: 1)
                    c.background.cornerRadius = 10
                    c.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
                    cut.configuration = c
                }
                views.append(cut)
                if img.data["originalFileId"] != nil { views.append(button("Fix", "paintbrush.pointed") { [weak self] in self?.openCutoutFix(img) }) }
            }
        }
        // pictures, shapes: opacity
        if types.contains("image") || types.contains("shape") {
            let levels: [Double] = [1, 0.75, 0.5, 0.25]
            let opacityActions: [UIAction] = levels.map { (v: Double) -> UIAction in
                UIAction(title: String(Int(v * 100)) + "%") { [weak self] _ in self?.setOpacity(v) }
            }
            views.append(button(nil, "contrast", label: "Opacity", menu: UIMenu(title: "Opacity", children: opacityActions)))
        }
        let single = items.count == 1 ? items.first : nil
        let hasLink = single.flatMap { $0.raw["link"] as? [String: Any] }.map { !$0.isEmpty } ?? false
        let grouped = Set(items.compactMap { $0.groupId }).count == 1 && items.allSatisfy { $0.groupId != nil }
        // handwriting → text (any language the iPad reads): shown to check and edit, then copy; the writing stays
        let hasInk = items.contains { $0.isStroke && $0.tool != .highlighter }
        let convert: [UIMenuElement] = hasInk ? [UIAction(title: "Read text", image: icon("scan-text", size: 18)) { [weak self] _ in self?.convertInkToText() },
                                                 UIAction(title: "Convert to text", image: UIImage(systemName: "character.textbox")) { [weak self] _ in self?.convertSelectionInPlace() }] : []
        // typed text boxes → my handwriting (the default one), each replaced in one undo step
        let typed = items.filter { $0.type == "text" && ($0.data["variant"] as? String ?? "text") == "text" }
        let toHand: [UIMenuElement] = !typed.isEmpty && !EditorViewController.handwritings.isEmpty
            ? [UIAction(title: "Turn into my handwriting", image: UIImage(systemName: "signature")) { [weak self] _ in self?.turnIntoHandwriting(typed) }] : []
        if hasInk {
            // lasso round your writing: Read text one tap away
            let readB = button(nil, "scan-text") { [weak self] in self?.convertInkToText() }
            readB.accessibilityLabel = "Read text"
            readB.accessibilityIdentifier = "sel-read-text"
            views.append(readB)
        }
        // washi tapes picked: their look in the Customise panel (opacity, pattern, edges…)
        if let tape = items.first(where: { ($0.data["kind"] as? String) == "washi" }) {
            var tb: UIButton?
            tb = button(nil, TapeIcon.roll.rawValue) { [weak self] in
                guard let self = self else { return }
                if let w = tape.data["washi"] as? [String: Any] { var st = WashiStyle(w); st.width = tape.height; self.washiStyleRaw = st }
                self.washiEditingBottomRaw = false
                self.openTapePanel(from: tb ?? self.selectionBar ?? self.view)
            }
            tb?.accessibilityLabel = "Customise washi"
            tb?.accessibilityIdentifier = "sel-customise-tape"
            if let tb = tb { views.append(tb) }
        }
        // Move to layer (when the notebook has layers)
        let layerMove: [UIMenuElement] = config.layers.count > 1 ? [UIMenu(title: "Move to layer", image: UIImage(systemName: "square.3.layers.3d"), children: config.layers.map { l in
            let lid = l["id"] as? String ?? ""
            return UIAction(title: l["name"] as? String ?? "Layer", state: items.allSatisfy { $0.layer == lid } ? .on : .off) { [weak self] _ in
                guard let self = self else { return }
                self.model.commit(items.compactMap { o in
                    guard var n = self.model.objects[o.id] else { return nil }
                    n.setData("layer", lid.isEmpty ? nil : lid)
                    n.touch()
                    return (n.id, n)
                })
                self.showToast("Moved to \(l["name"] as? String ?? "layer")")
            }
        })] : []
        // words typed in My handwriting open again; other writing is read first, then checked
        let canEditWords = TypedInk.info(items) != nil || (hasInk && !EditorViewController.handwritings.isEmpty)
        let editInk: [UIMenuElement] = !canEditWords ? [] : [UIAction(title: "Edit words", image: UIImage(systemName: "character.cursor.ibeam")) { [weak self] _ in
            guard let self = self else { return }
            self.clearSelection()
            self.openInkWords(items.map { $0.id })
        }]
        let toSticker: [UIMenuElement] = items.contains { canBeSticker($0) } ? [stickerMenu(items.map { $0.id })] : []
        let more = UIMenu(children: toSticker + editInk + convert + toHand + layerMove + [
            UIAction(title: "Cut", image: icon("scissors", size: 18)) { [weak self] _ in self?.copySelection(); self?.deleteSelection() },
            UIAction(title: "Copy", image: icon("copy", size: 18)) { [weak self] _ in self?.copySelection() },
            UIAction(title: "Duplicate", image: icon("files", size: 18)) { [weak self] _ in self?.duplicateSelection() },
            UIAction(title: hasLink ? "Edit link…" : "Add link…", image: icon("link-2", size: 18)) { [weak self] _ in self?.editLink() },
            UIAction(title: grouped ? "Ungroup" : "Group", image: icon(grouped ? "ungroup" : "group", size: 18)) { [weak self] _ in self?.groupSelection(!grouped) },
            UIAction(title: "Bring to front", image: icon("bring-to-front", size: 18)) { [weak self] _ in self?.reorder(front: true) },
            UIAction(title: "Send to back", image: icon("send-to-back", size: 18)) { [weak self] _ in self?.reorder(front: false) },
            UIAction(title: "Lock", image: icon("lock", size: 18)) { [weak self] _ in self?.setLocked(true) },
            UIAction(title: "Flash card…", image: UIImage(systemName: "rectangle.on.rectangle.angled")) { [weak self] _ in self?.makeFlashcard() },
            UIMenu(title: "Screenshot", image: icon("camera", size: 18), children: [
                UIAction(title: "Copy", image: icon("copy", size: 18)) { [weak self] _ in if let i = self?.screenshot() { UIPasteboard.general.image = i } },
                UIAction(title: "Save / Share…", image: icon("share", size: 18)) { [weak self] _ in self?.shareScreenshot(from: self?.selectionBar) },
                UIAction(title: "Paste into page", image: icon("clipboard-paste", size: 18)) { [weak self] _ in self?.pasteScreenshotIntoPage() },
            ]),
        ])
        // copy, cut and duplicate one tap away (no "n selected" label: more room)
        let copyB = button(nil, "copy") { [weak self] in self?.copySelection(); self?.showToast("Copied") }
        copyB.accessibilityLabel = "Copy"
        let cutB = button(nil, "scissors") { [weak self] in self?.copySelection(); self?.deleteSelection() }
        cutB.accessibilityLabel = "Cut"
        let dupB = button(nil, "files") { [weak self] in self?.duplicateSelection() }
        dupB.accessibilityLabel = "Duplicate"
        views += [copyB, cutB, dupB]
        views.append(button(nil, "ellipsis", label: "More for the selection", menu: more))
        views.append(button(nil, "trash-2", danger: true, label: "Delete") { [weak self] in self?.deleteSelection() })
        views.append(button(nil, "check", label: "Done") { [weak self] in self?.clearSelection() })
        let row = UIStackView(arrangedSubviews: views)
        row.spacing = 0
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        bar.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor, constant: -6),
            row.topAnchor.constraint(equalTo: bar.contentView.topAnchor, constant: 2),
            row.bottomAnchor.constraint(equalTo: bar.contentView.bottomAnchor, constant: -2),
        ])
        view.addSubview(bar)
        selectionBar = bar
        layoutSelectionBar()
        if fresh { OrbitMotion.arrive(bar, dy: -8, scale: 0.97) }
        offerSticker()
    }

    func setShapeWidth(_ w: Double) {
        // underlines are made again at the new width; other shapes just take it (one undo step for both)
        var changes: [(String, EdObject?)] = []
        var done = Set<String>()
        var added: [String] = []
        for look in underlineLooks(selected()) where !look.adopted {
            let made = underlineChanges(look, editedLook(look, .width(w)))
            changes += made.changes
            added += made.ids
            look.parts.forEach { done.insert($0.id) }
        }
        for o in selected() where o.type == "shape" && !done.contains(o.id) { changes.append((o.id, o.updatingData { $0["strokeWidth"] = w })) }
        selection = selection.filter { !done.contains($0) } + added
        model.commit(changes)
        drawSelection()
    }

    func bumpTextSize(_ by: Double) {
        change { (o: EdObject) -> EdObject? in
            guard o.type == "text" else { return nil }
            let size = num(o.data["fontSize"], 20)
            let next = min(200, max(8, size + by))
            return o.updatingData { $0["fontSize"] = next }
        }
    }

    func setOpacity(_ v: Double) {
        change { (o: EdObject) -> EdObject? in o.type == "image" || o.type == "shape" ? o.updatingData { $0["opacity"] = v } : nil }
    }

    func reorder(front: Bool) {
        guard let owner = selectionOwner else { return }
        let all = model.on(owner)
        var z = front ? (all.map { $0.z }.max() ?? 0) + 1 : (all.map { $0.z }.min() ?? 0) - Double(selection.count)
        let items = selected().sorted { $0.z < $1.z }
        model.commit(items.map { o in var n = o; n.z = z; z += 1; n.touch(); return (o.id, n) })
        drawSelection()
    }

    func setLocked(_ on: Bool, ids: [String]? = nil) {
        let list = (ids ?? selection).compactMap { model.objects[$0] }
        model.commit(list.map { o in var n = o; n.raw["locked"] = on; n.touch(); return (o.id, n) })
        if on { clearSelection() }
    }

    // MARK: links & comments

    func editLink(_ target: EdObject? = nil) {
        guard let o = target ?? selected().first else { return }
        let link = o.raw["link"] as? [String: Any] ?? [:]
        let a = UIAlertController(title: "Link", message: "A web address, or a page number of this document", preferredStyle: .alert)
        a.addTextField { tf in
            tf.placeholder = "https://… or page number"
            if let u = link["url"] as? String { tf.text = u } else if let pid = link["pageId"] as? String, let i = self.config.pages.firstIndex(where: { $0.id == pid }) { tf.text = "\(i + 1)" }
            tf.keyboardType = .URL
            tf.autocapitalizationType = .none
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if !link.isEmpty {
            a.addAction(UIAlertAction(title: "Remove link", style: .destructive) { [weak self] _ in
                self?.model.commit(self?.idsWithGroup(o).compactMap { id in self?.model.objects[id].map { var n = $0; n.raw.removeValue(forKey: "link"); n.touch(); return (id, n) } } ?? [])
            })
        }
        a.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak a] _ in
            guard let self = self, let s = a?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return }
            var l: [String: Any]
            if let n = Int(s), self.config.pages.indices.contains(n - 1) { l = ["pageId": self.config.pages[n - 1].id] } else { l = ["url": s.contains("://") ? s : "https://" + s] }
            self.model.commit(self.idsWithGroup(o).compactMap { id in self.model.objects[id].map { var n = $0; n.raw["link"] = l; n.touch(); return (id, n) } })
            if !self.selection.isEmpty { self.drawSelection() }
        })
        present(a, animated: true)
    }

    func idsWithGroup(_ o: EdObject) -> [String] {
        if let g = o.groupId { return model.on(o.ownerId).filter { $0.groupId == g }.map { $0.id } }
        return [o.id]
    }

    /// a comment pin: read, edit or delete it
    func openComment(_ o: EdObject) {
        let d = o.data
        let quote = (d["quote"] as? String).map { "“\($0)”" }
        let a = UIAlertController(title: "Comment", message: quote, preferredStyle: .alert)
        a.addTextField { $0.text = d["text"] as? String; $0.placeholder = "Comment" }
        a.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in self?.model.commit([(o.id, nil)]) })
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak a] _ in
            let text = a?.textFields?.first?.text ?? ""
            self?.model.commit([(o.id, o.updatingData { $0["text"] = text })])
        })
        present(a, animated: true)
    }

    func addComment(_ page: PageView, at p: CGPoint, quote: String? = nil) {
        let a = UIAlertController(title: "Add comment", message: quote.map { "“\($0)”" }, preferredStyle: .alert)
        a.addTextField { $0.placeholder = "Comment" }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Add", style: .default) { [weak self, weak a] _ in
            guard let self = self else { return }
            let text = a?.textFields?.first?.text ?? ""
            if text.trimmingCharacters(in: .whitespaces).isEmpty && quote == nil { return }
            let now = isoNow()
            var data: [String: Any] = ["text": text, "color": "#ffcc00"]
            if let q = quote { data["quote"] = q }
            let d: [String: Any] = ["id": newId(), "ownerId": page.page.ownerId, "type": "comment", "x": Double(p.x), "y": Double(p.y), "width": 30, "height": 30,
                                    "rotation": 0, "z": self.model.nextZ(page.page.ownerId), "locked": false, "data": data, "createdAt": now, "updatedAt": now]
            if let o = EdObject(d) { self.model.commit([(o.id, o)]) }
        })
        present(a, animated: true)
    }

    // MARK: press and hold (finger)

    @objc func held(_ g: UILongPressGestureRecognizer) {
        // a word was picked from PDF text: keep holding and drag to select more
        if g.state != .began {
            guard let t = textSelection, t.fromHold else { return }
            if g.state == .changed { t.extend(to: g.location(in: content)) } else { t.endHold() }
            return
        }
        endTextEditing()
        let cp = g.location(in: content)
        guard let page = pageViews.first(where: { $0.frame.contains(cp) }) else { return }
        let p = g.location(in: page)
        textSelection?.clear()
        let o = itemAt(page, p, includeInk: true)
        // ink over PDF text (a highlight, an underline): holding selects the text under it, like GoodNotes;
        // pictures, text boxes and cards keep their menu, and ink on blank paper too
        if (o == nil || o!.isStroke), beginTextSelection(page, at: p) { textSelection?.fromHold = true; return }
        if let o = o { showItemMenu(o, page: page, at: p) } else if !readingOnly { showPageMenu(page, at: p) }
    }

    func menuSheet(_ title: String?, at p: CGPoint, in page: PageView, _ actions: [(String, UIAlertAction.Style, () -> Void)]) {
        let a = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        for (t, st, f) in actions { a.addAction(UIAlertAction(title: t, style: st) { _ in f() }) }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.popoverPresentationController?.sourceView = page
        a.popoverPresentationController?.sourceRect = CGRect(x: p.x - 1, y: p.y - 1, width: 2, height: 2)
        present(a, animated: true)
    }

    /// on an item: Cut, Copy, Duplicate, Add / Edit link, Comment, Delete (+ Open link, Look Up, Unlock)
    func showItemMenu(_ o: EdObject, page: PageView, at p: CGPoint) {
        if readingOnly { showReadingMenu(o, page: page, at: p); return }
        let ids = idsWithGroup(o)
        let selectIt = { [weak self] in
            guard let self = self else { return }
            self.selection = ids
            self.selectionOwner = page.page.ownerId
        }
        var acts: [(String, UIAlertAction.Style, () -> Void)] = []
        if o.locked {
            acts.append(("Unlock", .default, { [weak self] in self?.setLocked(false, ids: ids) }))
        } else {
            acts += [
                ("Cut", .default, { [weak self] in selectIt(); self?.copySelection(); self?.deleteSelection() }),
                ("Copy", .default, { [weak self] in selectIt(); self?.copySelection(); self?.clearSelection() }),
                ("Duplicate", .default, { [weak self] in selectIt(); self?.duplicateSelection() }),
            ]
        }
        let link = o.raw["link"] as? [String: Any] ?? [:]
        if let u = link["url"] as? String, let url = URL(string: u) { acts.append(("Open link", .default, { UIApplication.shared.open(url) })) }
        if let pid = link["pageId"] as? String, let i = config.pages.firstIndex(where: { $0.id == pid }) { acts.append(("Go to linked page \(i + 1)", .default, { [weak self] in self?.go(to: i, animated: true) })) }
        if !o.locked { acts.append((link.isEmpty ? "Add link…" : "Edit link…", .default, { [weak self] in self?.editLink(o) })) }
        if o.type == "comment" { acts.append(("Open comment", .default, { [weak self] in self?.openComment(o) })) }
        if canBeSticker(o) {
            acts.append(("Save as sticker…", .default, { [weak self, weak page] in
                guard let self = self, let page = page else { return }
                DispatchQueue.main.async { self.askSticker(ids, at: p, in: page) }
            }))
        }
        if o.type == "image" {
            acts.append(("Text in picture (OCR)", .default, { [weak self] in self?.readTextInPicture(o, on: page) }))
            if !o.locked {
                acts.append(("Crop…", .default, { [weak self] in self?.openCrop(o) }))
                acts.append(("Replace…", .default, { [weak self] in self?.replaceImage(o) }))
                if Cutout.available {
                    acts.append(("Remove background", .default, { [weak self] in self?.removeBackground(o) }))
                    if o.data["originalFileId"] != nil { acts.append(("Fix cut-out…", .default, { [weak self] in self?.openCutoutFix(o) })) }
                }
            }
        }
        acts.append(("Comment", .default, { [weak self] in self?.addComment(page, at: CGPoint(x: o.pageBounds.maxX + 4, y: o.pageBounds.minY - 30)) }))
        if o.type == "text", let t = o.data["text"] as? String, !t.isEmpty {
            acts.append(("Look Up", .default, { [weak self] in self?.lookUp(t) }))
        }
        if !o.locked {
            acts.append(("Lock", .default, { [weak self] in self?.setLocked(true, ids: ids) }))
            acts.append(("Delete", .destructive, { [weak self] in self?.model.commit(ids.map { ($0, nil) }) }))
        }
        menuSheet(nil, at: p, in: page, acts)
    }

    /// on empty paper: Paste (items, or copied text as a text box), Add comment
    func showPageMenu(_ page: PageView, at p: CGPoint) {
        var acts: [(String, UIAlertAction.Style, () -> Void)] = []
        if EditorViewController.hasOrbitClipboard {
            acts.append(("Paste", .default, { [weak self] in self?.pasteClipboard(at: p, on: page) }))
        } else if let kind = systemPasteKind {
            acts.append((kind == "picture" ? "Paste picture" : "Paste", .default, { [weak self] in self?.pasteSystem(at: p, on: page) }))
        }
        acts.append(("Add comment", .default, { [weak self] in self?.addComment(page, at: p) }))
        if EditorViewController.hasOrbitClipboard || acts.count > 1 || true { menuSheet(nil, at: p, in: page, acts) }
    }

    func pasteClipboard(at p: CGPoint, on page: PageView) {
        let items = EditorViewController.clipboard
        guard !items.isEmpty else { return }
        var b = CGRect.null
        for o in items { b = b.union(o.pageBounds) }
        clearSelection()
        selection = paste(items, owner: page.page.ownerId, dx: Double(p.x - b.midX), dy: Double(p.y - b.midY))
        selectionOwner = page.page.ownerId
        drawSelection()
    }

    /// copied text becomes a text box (like the classic editor)
    func pasteText(_ text: String, at p: CGPoint, on page: PageView) {
        let now = isoNow()
        var data = textDefaults()
        data["variant"] = "text"
        data["text"] = text
        data.removeValue(forKey: "items")
        let d: [String: Any] = ["id": newId(), "ownerId": page.page.ownerId, "type": "text", "x": Double(p.x), "y": Double(p.y), "width": 320, "height": 40,
                                "rotation": 0, "z": model.nextZ(page.page.ownerId), "locked": false, "data": data, "createdAt": now, "updatedAt": now]
        if let o = EdObject(d) { model.commit([(o.id, o)]) }
    }

    /// Apple's dictionary (like Look Up on iPad)
    /// Orbit's Look Up (dictionary, Wikipedia, search, Google Translate), native
    /// Look Up; given where the word is (in this view), it opens beside it — above or below, never over it
    func lookUp(_ term: String, from rect: CGRect? = nil) {
        LookUpController.canShow(term) { [weak self] ours in
            let word = term.trimmingCharacters(in: .whitespacesAndNewlines)
            self?.showLookUp(ours ? nil : UIReferenceLibraryViewController(term: word), term, from: rect)
        }
    }

    private func showLookUp(_ system: UIViewController?, _ term: String, from rect: CGRect?) {
        let vc: UIViewController = system ?? LookUpController(term: term, host: self)
        if let r = rect, !r.isNull, r.width > 0 {
            vc.modalPresentationStyle = .popover
            vc.preferredContentSize = CGSize(width: 420, height: min(560, max(320, view.bounds.height - r.maxY - 40, r.minY - 40)))
            if let p = vc.popoverPresentationController {
                p.sourceView = view
                p.sourceRect = r.insetBy(dx: -4, dy: -6)
                p.permittedArrowDirections = [.up, .down]
                p.delegate = PopoverCloser.keeper
            }
        }
        present(vc, animated: true)
    }

    /// the lasso screenshot as a picture on the page, next to where it came from
    func pasteScreenshotIntoPage() {
        guard let img = screenshot(), let page = selPage else { return }
        let r = (captureArea?.boundingBoxOfPath ?? selectionBounds()).insetBy(dx: -8, dy: -8)
        sendImage(img, name: "Screenshot.png", at: CGPoint(x: r.midX + 16, y: r.midY + 16), on: page, width: Double(r.width))
    }

    /// select everything on the page you're on
    func selectAllOnPage() {
        guard pageViews.indices.contains(currentPage) else { return }
        let owner = pageViews[currentPage].page.ownerId
        setTool(.lasso)
        selection = model.on(owner).filter { !$0.locked && $0.type != "connector" }.map { $0.id }
        selectionOwner = owner
        drawSelection()
    }
}

// MARK: native card picker
extension EditorViewController {
    static let cardSizes: [String: (Double, Double)] = ["task": (300, 92), "project": (300, 128), "goal": (300, 120), "note": (280, 180)]

    func openRefPicker(_ kind: String) {
        let picker = RefPickerController(kind: kind)
        picker.onPick = { [weak self] id in self?.placeRef(kind, id) }
        picker.onCreate = { [weak self] title in self?.onCommand?(["cmd": "create-ref", "kind": kind, "title": title]) }
        refPicker = picker
        let nav = UINavigationController(rootViewController: picker)
        nav.modalPresentationStyle = .formSheet
        nav.overrideUserInterfaceStyle = config.darkUI ? .dark : .light
        present(nav, animated: true)
        onCommand?(["cmd": "list-refs", "kind": kind])
    }

    /// a card for a task / project / goal / note, in the middle of the screen, selected
    func placeRef(_ kind: String, _ refId: String) {
        guard pageViews.indices.contains(currentPage) else { return }
        let page = pageViews[currentPage]
        let visible = scroll.convert(scroll.bounds, to: page).intersection(page.bounds)
        let c = visible.isNull ? CGPoint(x: page.bounds.midX, y: page.bounds.midY) : CGPoint(x: visible.midX, y: visible.midY)
        let (w, h) = EditorViewController.cardSizes[kind] ?? (300, 120)
        let now = isoNow()
        addObjects([["id": newId(), "ownerId": page.page.ownerId, "type": kind, "x": Double(c.x) - w / 2, "y": Double(c.y) - h / 2, "width": w, "height": h,
                     "rotation": 0, "z": model.nextZ(page.page.ownerId), "locked": false, "data": ["refId": refId], "createdAt": now, "updatedAt": now]])
    }
}
