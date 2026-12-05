import UIKit
import OrbitInk

/// The colour panel from the palette's rainbow + (or the selected colour tapped again), like the web's
/// PalettePanel: palette sets (switch, new = copy, rename, delete), 33 presets (✓ = in the palette),
/// ready-made palettes (tap: a new set from it), your custom colours (newest first, all of them) and a custom picker (with the eyedropper).
/// Opened on a colour: those choices change that colour; Save replaces it, Remove deletes it.
final class PalettePanelController: UIViewController {
    /// Invert colours on: the panel shows every colour the way it looks on the page (stored colours don't change)
    static var invertShown = false
    static func shown(_ hex: String) -> UIColor { invertShown ? Invert.show(hex, true) : parseColor(hex) }
    static let presets = [
        "#1d1d1f", "#48484a", "#8e8e93", "#c7c7cc", "#ffffff", "#7a5230",
        "#ff3b30", "#ff9500", "#ffcc00", "#34c759", "#00c7be", "#0a84ff", "#5e5ce6", "#bf5af2", "#ff2d55",
        "#a3123f", "#b3261e", "#c4651a", "#8a5a00", "#2f8a3a", "#0b6b78", "#1f4fa8", "#3a2d8a", "#6a1b9a",
        "#ffadad", "#ffd6a5", "#fdffb6", "#caffbf", "#9bf6ff", "#a0c4ff", "#bdb2ff", "#ffc6ff", "#e4c1f9",
    ]

    /// ready-made palettes: tap one to make it a palette set of your own (then rename / change it)
    /// a palette's colours as overlapping dots (for the drop-down)
    static func dotsImage(_ colors: [String]) -> UIImage {
        let d: CGFloat = 16, step: CGFloat = 11
        let size = CGSize(width: d + step * CGFloat(max(0, colors.count - 1)) + 2, height: d + 2)
        let img = UIGraphicsImageRenderer(size: size).image { r in
            for (i, c) in colors.enumerated() {
                let rect = CGRect(x: 1 + CGFloat(i) * step, y: 1, width: d, height: d)
                r.cgContext.setFillColor(PalettePanelController.shown(c).cgColor)
                r.cgContext.fillEllipse(in: rect)
                r.cgContext.setStrokeColor(UIColor(white: 0.15, alpha: 1).cgColor)
                r.cgContext.setLineWidth(1.2)
                r.cgContext.strokeEllipse(in: rect)
            }
        }
        return img.withRenderingMode(.alwaysOriginal)
    }

    static let readyMade: [(String, [String])] = [
        ("Classic", ["#1d1d1f", "#ff3b30", "#0a84ff", "#34c759", "#ff9500", "#bf5af2"]),
        ("Pastel", ["#ffadad", "#ffd6a5", "#fdffb6", "#caffbf", "#9bf6ff", "#a0c4ff", "#bdb2ff", "#ffc6ff"]),
        ("Vivid", ["#ff2d55", "#ff9500", "#ffcc00", "#34c759", "#00c7be", "#0a84ff", "#5e5ce6", "#bf5af2"]),
        ("Study", ["#1d1d1f", "#1f4fa8", "#b3261e", "#2f8a3a", "#c4651a", "#6a1b9a"]),
        ("Earth", ["#7a5230", "#8a5a00", "#c4651a", "#2f8a3a", "#0b6b78", "#48484a"]),
        ("Ocean", ["#0b6b78", "#00c7be", "#9bf6ff", "#0a84ff", "#1f4fa8", "#3a2d8a"]),
        ("Mono", ["#1d1d1f", "#48484a", "#8e8e93", "#c7c7cc", "#ffffff"]),
    ]
    static let readyMadeHighlight: [(String, [String])] = [
        ("Highlighters", ["#ffe94d", "#7cf5a0", "#7cc8ff", "#ff9ad5", "#ffb347"]),
        ("Soft", ["#fdffb6", "#caffbf", "#9bf6ff", "#ffc6ff", "#ffd6a5"]),
    ]

    weak var host: EditorViewController?
    let tool: InkTool
    let editIndex: Int?
    private var draft: String
    private let stack = UIStackView()

    init(host: EditorViewController, tool: InkTool, editIndex: Int?) {
        self.host = host
        self.tool = tool
        self.editIndex = editIndex
        PalettePanelController.invertShown = host.config.invert && tool != .highlighter
        let pal = host.palette(tool)
        draft = editIndex.flatMap { pal.indices.contains($0) ? pal[$0] : nil } ?? host.config.ink[tool]?.color ?? "#1d1d1f"
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var key: String { tool == .highlighter ? "highlighter" : "ink" }
    private var sets: [[String: Any]] {
        get { (host?.config.options["paletteSets"] as? [String: Any])?[key] as? [[String: Any]] ?? [["id": "default", "name": "My palette", "colors": host?.palette(tool) ?? []]] }
        set {
            var all = host?.config.options["paletteSets"] as? [String: Any] ?? [:]
            all[key] = newValue
            host?.config.options["paletteSets"] = all
        }
    }
    private var activeId: String {
        get { (host?.config.options["activeSet"] as? [String: Any])?[key] as? String ?? (sets.first?["id"] as? String ?? "default") }
        set {
            var a = host?.config.options["activeSet"] as? [String: Any] ?? [:]
            a[key] = newValue
            host?.config.options["activeSet"] = a
        }
    }

    private let header = UIView()
    var startDraft: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        if let d = startDraft { draft = d; if editIndex != nil { applyNow() } }
        // the header stays put at the top: the colour being made, Remove (editing) and Save in the corner
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12), header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6), scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -14),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -28),
        ])
        build()
    }

    private func heading(_ s: String) -> UILabel {
        let l = UILabel()
        l.text = s.uppercased()
        l.font = .systemFont(ofSize: 11, weight: .semibold)
        l.textColor = .tertiaryLabel
        return l
    }

    private func swatchGrid(_ colors: [String], mark: Set<String>, columns: Int = 9, removable: Bool = false, remove: ((String) -> Void)? = nil, plus: (() -> Void)? = nil, tap: @escaping (String) -> Void) -> UIView {
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 6
        var row: UIStackView?
        for (i, c) in colors.enumerated() {
            if i % columns == 0 {
                row = UIStackView()
                row!.spacing = 6
                grid.addArrangedSubview(row!)
            }
            let b = UIButton(type: .custom)
            b.backgroundColor = PalettePanelController.shown(c)
            b.layer.cornerRadius = 14
            let on = c.lowercased() == draft.lowercased()
            b.layer.borderWidth = on ? 2.5 : 0.5
            b.layer.borderColor = (on ? (host?.accent ?? .systemPink) : UIColor(white: 0.5, alpha: 0.4)).cgColor
            b.widthAnchor.constraint(equalToConstant: 28).isActive = true
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
            b.accessibilityLabel = c
            if removable {
                let x = UIImageView(image: Lucide.image("x", size: 14, weight: 3))
                x.tintColor = PalettePanelController.shown(c).isLight ? .black : .white
                x.frame = CGRect(x: 7, y: 7, width: 14, height: 14)
                b.addSubview(x)
                b.accessibilityLabel = "Remove \(c) from presets"
            } else if mark.contains(c.lowercased()) || on {
                let ck = UIImageView(image: Lucide.image("check", size: 14, weight: 3))
                ck.tintColor = PalettePanelController.shown(c).isLight ? .black : .white
                ck.frame = CGRect(x: 7, y: 7, width: 14, height: 14)
                b.addSubview(ck)
            }
            b.addAction(UIAction { _ in tap(c) }, for: .touchUpInside)
            // hold a swatch: Delete
            if let remove = remove, !removable {
                b.menu = UIMenu(title: c.uppercased(), children: [UIAction(title: "Delete", image: Lucide.image("trash-2"), attributes: .destructive) { _ in remove(c) }])
            }
            row?.addArrangedSubview(b)
        }
        // "+" at the end: adds the colour being made in the picker below (same as the web panel)
        if let plus = plus {
            if colors.count % columns == 0 || row == nil {
                row = UIStackView()
                row!.spacing = 6
                grid.addArrangedSubview(row!)
            }
            let b = UIButton(type: .system)
            b.setImage(Lucide.image("plus", size: 14, weight: 2.5), for: .normal)
            b.tintColor = .secondaryLabel
            b.layer.cornerRadius = 14
            b.layer.borderWidth = 1
            b.layer.borderColor = UIColor.secondaryLabel.cgColor
            b.widthAnchor.constraint(equalToConstant: 28).isActive = true
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
            b.accessibilityLabel = "Add the colour from the picker below"
            b.addAction(UIAction { _ in plus() }, for: .touchUpInside)
            row?.addArrangedSubview(b)
        }
        return grid
    }

    /// the fixed header: swatch · title · Remove · Save (top-right corner)
    private func buildHeader() {
        header.subviews.forEach { $0.removeFromSuperview() }
        guard let host = host else { return }
        let card = UIView()
        card.backgroundColor = .secondarySystemFill
        card.layer.cornerRadius = 16
        card.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(card)
        let sw = UIView()
        sw.backgroundColor = PalettePanelController.shown(draft)
        sw.layer.cornerRadius = 18
        sw.layer.borderWidth = 0.5
        sw.layer.borderColor = UIColor(white: 0.5, alpha: 0.4).cgColor
        sw.widthAnchor.constraint(equalToConstant: 36).isActive = true
        sw.heightAnchor.constraint(equalToConstant: 36).isActive = true
        let t = UILabel()
        t.text = editIndex == nil ? "Add a colour" : "Edit colour"
        t.font = .systemFont(ofSize: 15, weight: .semibold)
        let sub = UILabel()
        let isNew = !host.presetColors.contains { $0.lowercased() == draft.lowercased() }
        sub.text = editIndex == nil ? (isNew ? "New colour: Save adds it to your presets" : "Tap a colour to use it") : (isNew ? "Changed · Save also keeps it in presets" : "Changes apply right away")
        sub.font = .systemFont(ofSize: 12)
        sub.textColor = .secondaryLabel
        sub.numberOfLines = 2
        let texts = UIStackView(arrangedSubviews: [t, sub])
        texts.axis = .vertical
        texts.spacing = 2
        var row: [UIView] = [sw, texts, UIView()]
        if let ei = editIndex {
            var rc = UIButton.Configuration.plain()
            rc.title = "Remove"
            rc.baseForegroundColor = .systemRed
            let remove = UIButton(configuration: rc)
            remove.isEnabled = host.palette(tool).count > 1
            remove.addAction(UIAction { [weak self] _ in self?.remove(ei) }, for: .touchUpInside)
            row.append(remove)
        }
        // Save only for a new colour (one that isn't in your presets yet): it goes into the presets
        if isNew {
        var sc = UIButton.Configuration.filled()
        sc.title = "Save"
        sc.cornerStyle = .capsule
        sc.baseBackgroundColor = host.accent
        sc.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 18, bottom: 8, trailing: 18)
        let save = UIButton(configuration: sc)
        save.accessibilityLabel = editIndex == nil ? "Save: add this colour" : "Save this colour"
        save.accessibilityLabel = "Save: add this colour to presets"
        save.addAction(UIAction { [weak self] _ in self?.save() }, for: .touchUpInside)
        row.append(save)
        }
        let h = UIStackView(arrangedSubviews: row)
        h.spacing = 10
        h.alignment = .center
        h.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(h)
        texts.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: header.leadingAnchor), card.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            card.topAnchor.constraint(equalTo: header.topAnchor), card.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            h.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12), h.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            h.topAnchor.constraint(equalTo: card.topAnchor, constant: 10), h.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
        ])
    }

    /// Save = a new colour into your presets (and in use on the toolbar)
    private func save() {
        guard let host = host else { return }
        if !host.presetColors.contains(where: { $0.lowercased() == draft.lowercased() }) { host.presetColors = host.presetColors + [draft] }
        applyNow()
        build()
    }

    /// the toolbar colour changes as you pick — no Save needed; its dot is recoloured in place right away
    private func applyNow() {
        guard let host = host else { return }
        if let i = editIndex {
            var p = host.palette(tool)
            if p.indices.contains(i) { p[i] = draft }
            host.setPalette(p, tool)
            host.config.ink[tool]?.color = draft
            host.livePaletteColor(tool, index: i, draft)
        } else {
            host.addColor(draft, tool, custom: false)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // a colour made with the picker (not saved to presets) is still kept under Your custom colours
        guard let host = host, editIndex != nil || host.palette(tool).contains(where: { $0.lowercased() == draft.lowercased() }) else { return }
        if !host.presetColors.contains(where: { $0.lowercased() == draft.lowercased() }) { host.rememberCustom(draft) }
    }

    private func build() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        buildHeader()
        guard let host = host else { return }
        let palette = host.palette(tool)
        let inPalette = Set(palette.map { $0.lowercased() })

        if editIndex == nil {
            // palettes: your top three as rows (you choose them); everything else — your other sets, the
            // ready-made ones, a new set — in the "More palettes" drop-down
            stack.addArrangedSubview(heading("Palettes"))
            let all = paletteEntries()
            let pins = pinnedIds(all)
            let list = UIStackView()
            list.axis = .vertical
            list.spacing = 6
            for e in pins.compactMap({ id in all.first { $0.id == id } }) { list.addArrangedSubview(paletteRow(e)) }
            var mc = UIButton.Configuration.gray()
            let activeHidden = !pins.contains("set:\(activeId)")
            mc.title = "More palettes"
            if activeHidden, let cur = all.first(where: { $0.id == "set:\(activeId)" }) { mc.subtitle = "Using “\(cur.name)”" }
            mc.image = UIImage(systemName: "chevron.down")
            mc.imagePlacement = .trailing
            mc.imagePadding = 6
            mc.cornerStyle = .large
            let more = UIButton(configuration: mc)
            more.contentHorizontalAlignment = .leading
            more.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            let others = all.filter { !pins.contains($0.id) }
            let use = UIMenu(title: "", options: .displayInline, children: others.map { e in
                UIAction(title: e.name, subtitle: e.isSet ? nil : "Ready-made", image: PalettePanelController.dotsImage(Array(e.colors.prefix(8))), state: e.id == "set:\(activeId)" ? .on : .off) { [weak self] _ in self?.usePalette(e) }
            })
            let make = UIMenu(title: "", options: .displayInline, children: [
                UIAction(title: "New set…", image: UIImage(systemName: "plus")) { [weak self] _ in self?.newSet() },
            ])
            // tick your top three (a fourth tick replaces the oldest)
            let pick = UIMenu(title: "Choose top three", image: UIImage(systemName: "pin"), children: all.map { e in
                UIAction(title: e.name, subtitle: e.isSet ? nil : "Ready-made", image: PalettePanelController.dotsImage(Array(e.colors.prefix(8))), state: pins.contains(e.id) ? .on : .off) { [weak self] _ in self?.togglePin(e.id, all) }
            })
            more.menu = UIMenu(children: [use, make, pick])
            more.showsMenuAsPrimaryAction = true
            more.accessibilityIdentifier = "more-palettes"
            list.addArrangedSubview(more)
            stack.addArrangedSubview(list)

            // the colours in the palette now: tap to use or remove
            stack.addArrangedSubview(heading("In this palette · tap to use or remove"))
            stack.addArrangedSubview(swatchGrid(palette, mark: [], columns: 9) { [weak self] c in self?.paletteColorTapped(c) })
        }

        // presets: yours to change — Edit: tap one to remove it, + adds the colour you're making, Reset = Orbit's own
        let ph = UIStackView()
        ph.alignment = .center
        ph.addArrangedSubview(heading(editingPresets ? "Presets · tap one to delete it" : "Presets · hold one to delete"))
        ph.addArrangedSubview(UIView())
        if editingPresets {
            var rc = UIButton.Configuration.plain()
            rc.title = "Reset"
            rc.baseForegroundColor = .secondaryLabel
            rc.buttonSize = .small
            let reset = UIButton(configuration: rc)
            reset.addAction(UIAction { [weak self] _ in self?.resetPresets() }, for: .touchUpInside)
            ph.addArrangedSubview(reset)
        }
        var ec = UIButton.Configuration.plain()
        ec.title = editingPresets ? "Done" : "Edit"
        ec.buttonSize = .small
        let edit = UIButton(configuration: ec)
        edit.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.editingPresets.toggle()
            self.build()
        }, for: .touchUpInside)
        ph.addArrangedSubview(edit)
        stack.addArrangedSubview(ph)
        let presets = host.presetColors
        if editingPresets {
            stack.addArrangedSubview(swatchGrid(presets, mark: [], removable: true) { [weak self] c in
                guard let host = self?.host else { return }
                host.presetColors = host.presetColors.filter { $0.lowercased() != c.lowercased() }
                self?.build()
            })
            var ac = UIButton.Configuration.gray()
            ac.title = "Add the colour above to presets"
            ac.image = Lucide.image("plus", size: 14)
            ac.imagePadding = 6
            ac.cornerStyle = .capsule
            let add = UIButton(configuration: ac)
            add.isEnabled = !presets.contains { $0.lowercased() == draft.lowercased() }
            add.addAction(UIAction { [weak self] _ in
                guard let self = self, let host = self.host else { return }
                host.presetColors = host.presetColors + [self.draft]
                self.build()
            }, for: .touchUpInside)
            stack.addArrangedSubview(add)
        } else {
            stack.addArrangedSubview(swatchGrid(presets, mark: inPalette, remove: { [weak self] c in
                guard let host = self?.host else { return }
                host.presetColors = host.presetColors.filter { $0.lowercased() != c.lowercased() }
                self?.build()
            }, plus: { [weak self] in
                guard let self = self, let host = self.host, !host.presetColors.contains(where: { $0.lowercased() == self.draft.lowercased() }) else { return }
                host.presetColors = host.presetColors + [self.draft]
                self.build()
            }) { [weak self] c in self?.choose(c) })
        }
        let recent = host.config.options["recentColors"] as? [String] ?? []
        do {
            stack.addArrangedSubview(heading(recent.isEmpty ? "Your custom colours" : "Your custom colours · hold one to delete"))
            stack.addArrangedSubview(swatchGrid(recent, mark: inPalette, remove: { [weak self] c in
                guard let host = self?.host else { return }
                host.config.options["recentColors"] = recent.filter { $0.lowercased() != c.lowercased() }
                self?.build()
            }, plus: { [weak self] in
                guard let self = self, let host = self.host, !recent.contains(where: { $0.lowercased() == self.draft.lowercased() }) else { return }
                host.config.options["recentColors"] = recent + [self.draft]
                self.build()
            }) { [weak self] c in self?.choose(c) })
        }
        // custom: the colour square, the hue bar, the code, and picking a colour off the page
        stack.addArrangedSubview(heading("Custom"))
        let picker = HSVPicker(hex: draft) { [weak self] hex in self?.draftChanged(hex) }
        picker.heightAnchor.constraint(equalToConstant: 250).isActive = true
        stack.addArrangedSubview(picker)
        hsv = picker
        let prev = UIView()
        prev.backgroundColor = PalettePanelController.shown(draft)
        prev.layer.cornerRadius = 20
        prev.widthAnchor.constraint(equalToConstant: 40).isActive = true
        prev.heightAnchor.constraint(equalToConstant: 40).isActive = true
        preview = prev
        let field = UITextField()
        field.text = draft.uppercased()
        field.font = .monospacedSystemFont(ofSize: 15, weight: .regular)
        field.backgroundColor = .secondarySystemFill
        field.layer.cornerRadius = 12
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        field.leftViewMode = .always
        field.autocapitalizationType = .allCharacters
        field.autocorrectionType = .no
        field.heightAnchor.constraint(equalToConstant: 40).isActive = true
        field.addAction(UIAction { [weak self, weak field] _ in
            guard let t = field?.text?.trimmingCharacters(in: .whitespaces), let hex = PalettePanelController.normalHex(t) else { return }
            self?.draft = hex
            if self?.editIndex != nil { self?.applyNow() }
            self?.hsv?.set(hex: hex)
            self?.preview?.backgroundColor = PalettePanelController.shown(hex)
            self?.buildHeader()
        }, for: .editingChanged)
        hexField = field
        let hrow = UIStackView(arrangedSubviews: [prev, field])
        hrow.spacing = 10
        hrow.alignment = .center
        stack.addArrangedSubview(hrow)
        var eyeC = UIButton.Configuration.gray()
        eyeC.title = "Pick the new colour from the page"
        eyeC.image = Lucide.image("pipette", size: 16)
        eyeC.imagePadding = 8
        eyeC.cornerStyle = .capsule
        let eye = UIButton(configuration: eyeC)
        eye.addAction(UIAction { [weak self] _ in self?.pickFromPage() }, for: .touchUpInside)
        stack.addArrangedSubview(eye)
    }

    private var editingPresets = false

    private func resetPresets() {
        let a = UIAlertController(title: "Bring back Orbit's presets?", message: "Your own preset colours will be replaced.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
            self?.host?.config.options["presetColors"] = [String]() // empty = Orbit's own
            self?.build()
        })
        present(a, animated: true)
    }

    private weak var hsv: HSVPicker?
    private weak var preview: UIView?
    private weak var hexField: UITextField?

    /// a swatch tapped: it becomes the colour being made (Save adds / replaces)
    private func choose(_ c: String) {
        draft = c
        applyNow()
        build()
    }

    private func draftChanged(_ hex: String) {
        draft = hex
        // editing a toolbar colour: it follows the picker live
        if editIndex != nil { applyNow() }
        preview?.backgroundColor = PalettePanelController.shown(hex)
        if hexField?.isFirstResponder != true { hexField?.text = hex.uppercased() }
        buildHeader()
    }

    static func normalHex(_ t: String) -> String? {
        var h = t.hasPrefix("#") ? String(t.dropFirst()) : t
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard h.count == 6, h.allSatisfy({ $0.isHexDigit }) else { return nil }
        return "#" + h.lowercased()
    }

    /// close for a moment, tap anywhere on the page, come back with that colour
    private func pickFromPage() {
        guard let host = host else { return }
        let t = tool, ei = editIndex
        dismiss(animated: true) {
            host.samplePageColor { hex in
                guard let hex = hex else { return }
                host.openPalettePanel(t, editIndex: ei, from: host.chrome.paletteStack, draft: hex)
            }
        }
    }

    /// a swatch: in edit mode it becomes the draft; otherwise it's added to the palette and used
    private func pick(_ c: String, custom: Bool) {
        if editIndex != nil {
            draft = c
            applyNow()
            build()
            return
        }
        // stays open so you can add several colours to your palette in a row
        host?.addColor(c, tool, custom: custom)
        host?.rebuildTools()
        build()
    }

    /// a colour of the palette tapped in the panel: use it or take it out
    private func paletteColorTapped(_ c: String) {
        guard let host = host else { return }
        let a = UIAlertController(title: c.uppercased(), message: nil, preferredStyle: .actionSheet)
        a.addAction(UIAlertAction(title: "Use this colour", style: .default) { [weak self] _ in
            guard let self = self else { return }
            host.config.ink[self.tool]?.color = c
            host.rebuildTools()
            self.build()
        })
        a.addAction(UIAlertAction(title: "Remove from palette", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            var p = host.palette(self.tool)
            guard p.count > 1 else { return }
            p.removeAll { $0.lowercased() == c.lowercased() }
            host.setPalette(p, self.tool)
            if host.config.ink[self.tool].map({ i in !p.contains { $0.lowercased() == i.color.lowercased() } }) == true, let f = p.first { host.config.ink[self.tool]?.color = f }
            host.rebuildTools()
            self.build()
        })
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.popoverPresentationController?.sourceView = view
        a.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        present(a, animated: true)
    }

    private func replace(_ i: Int) {
        guard let host = host else { return }
        var p = host.palette(tool)
        if p.indices.contains(i) { p[i] = draft }
        host.setPalette(p, tool)
        if !host.presetColors.contains(where: { $0.lowercased() == draft.lowercased() }) { host.rememberCustom(draft) }
        host.config.ink[tool]?.color = draft
        dismiss(animated: true) { host.rebuildTools() }
    }

    private func remove(_ i: Int) {
        guard let host = host else { return }
        var p = host.palette(tool)
        guard p.count > 1, p.indices.contains(i) else { return }
        p.remove(at: i)
        host.setPalette(p, tool)
        if let first = p.first, host.config.ink[tool].map({ c in !p.contains { $0.lowercased() == c.color.lowercased() } }) == true { host.config.ink[tool]?.color = first }
        dismiss(animated: true) { host.rebuildTools() }
    }

    private func switchSet(_ id: String) {
        activeId = id
        if let colors = sets.first(where: { $0["id"] as? String == id })?["colors"] as? [String], let host = host {
            var pals = host.config.options["palettes"] as? [String: Any] ?? [:]
            pals[key] = colors
            host.config.options["palettes"] = pals
        }
        build()
        host?.rebuildTools()
    }

    /// one palette in the list: one of your sets, or a ready-made one you haven't made a set from yet
    struct PaletteEntry { let id: String; let name: String; let colors: [String]; let isSet: Bool }

    private func paletteEntries() -> [PaletteEntry] {
        let mine = sets.map { PaletteEntry(id: "set:\($0["id"] as? String ?? "")", name: $0["name"] as? String ?? "Palette", colors: $0["colors"] as? [String] ?? [], isSet: true) }
        let have = Set(mine.map { $0.colors.map { $0.lowercased() } })
        let ready = ((tool == .highlighter ? PalettePanelController.readyMadeHighlight : []) + PalettePanelController.readyMade)
            .filter { !have.contains($0.1.map { $0.lowercased() }) }
            .map { PaletteEntry(id: "rm:\($0.0)", name: $0.0, colors: $0.1, isSet: false) }
        return mine + ready
    }

    /// your top three (ids); none chosen yet: the palette in use, then the first others
    private func pinnedIds(_ all: [PaletteEntry]) -> [String] {
        // each pen keeps its own top three (pen ≠ highlighter)
        let saved = (((host?.config.options["pinnedPalettes"] as? [String: Any])?[key] as? [String]) ?? (key == "ink" ? host?.config.options["pinnedPalettes"] as? [String] : nil) ?? [])
            .map { $0.hasPrefix("set:") || $0.hasPrefix("rm:") ? $0 : "rm:\($0)" } // (older: ready-made names)
            .filter { id in all.contains { $0.id == id } }
        if !saved.isEmpty { return Array(saved.prefix(3)) }
        var out = ["set:\(activeId)"].filter { id in all.contains { $0.id == id } }
        for e in all where out.count < 3 && !out.contains(e.id) { out.append(e.id) }
        return out
    }

    private func setPins(_ pins: [String]) {
        var all = host?.config.options["pinnedPalettes"] as? [String: Any] ?? [:]
        all[key] = pins
        host?.config.options["pinnedPalettes"] = all
    }

    private func togglePin(_ id: String, _ all: [PaletteEntry]) {
        var pins = pinnedIds(all)
        if let i = pins.firstIndex(of: id) {
            guard pins.count > 1 else { return } // keep at least one
            pins.remove(at: i)
        } else {
            pins.append(id)
            if pins.count > 3 { pins.removeFirst() }
        }
        setPins(pins)
        build()
    }

    private func usePalette(_ e: PaletteEntry) {
        if e.isSet { switchSet(String(e.id.dropFirst(4))) } else { useReadyMade(e.name, e.colors) }
    }

    /// a row: name and colours, ✓ when in use; your sets also get delete and rename
    private func paletteRow(_ e: PaletteEntry) -> UIView {
        guard let host = host else { return UIView() }
        let on = e.id == "set:\(activeId)"
        let row = UIButton(type: .system)
        row.backgroundColor = on ? host.accentSoft : .secondarySystemFill
        row.layer.cornerRadius = 14
        row.heightAnchor.constraint(equalToConstant: 50).isActive = true
        let check = UIImageView(image: on ? Lucide.image("check", size: 15, weight: 2.5) : nil)
        check.tintColor = host.accent
        check.widthAnchor.constraint(equalToConstant: 18).isActive = true
        let name = UILabel()
        name.text = e.name
        name.font = .systemFont(ofSize: 15, weight: .medium)
        let dots = UIImageView(image: PalettePanelController.dotsImage(Array(e.colors.prefix(12))))
        dots.contentMode = .left
        let col = UIStackView(arrangedSubviews: [name, dots])
        col.axis = .vertical
        col.spacing = 4
        col.alignment = .leading
        var trailing: [UIView] = []
        if e.isSet {
            let id = String(e.id.dropFirst(4))
            if id != "default" && sets.count > 1 {
                let bin = UIButton(type: .system)
                bin.setImage(Lucide.image("trash-2", size: 16), for: .normal)
                bin.tintColor = .systemRed
                bin.accessibilityLabel = "Delete \(e.name)"
                bin.addAction(UIAction { [weak self] _ in self?.deleteSet(id) }, for: .touchUpInside)
                bin.widthAnchor.constraint(equalToConstant: 34).isActive = true
                trailing.append(bin)
            }
            let edit = UIButton(type: .system)
            edit.setImage(Lucide.image("pencil", size: 16), for: .normal)
            edit.tintColor = .secondaryLabel
            edit.accessibilityLabel = "Rename \(e.name)"
            edit.addAction(UIAction { [weak self] _ in self?.renameSet(id) }, for: .touchUpInside)
            edit.widthAnchor.constraint(equalToConstant: 34).isActive = true
            trailing.append(edit)
        } else {
            let tag = UILabel()
            tag.text = "Ready-made"
            tag.font = .systemFont(ofSize: 11, weight: .medium)
            tag.textColor = .secondaryLabel
            trailing.append(tag)
        }
        // the name and colours don't take the touch (so a tap anywhere on the row uses the palette);
        // only the rename / delete buttons on the right do
        let buttons = trailing.filter { $0 is UIButton }
        let labels = trailing.filter { !($0 is UIButton) }
        let inner = UIStackView(arrangedSubviews: ([check, col, UIView()] as [UIView]) + labels)
        inner.spacing = 8
        inner.alignment = .center
        inner.isUserInteractionEnabled = false
        inner.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(inner)
        let side = UIStackView(arrangedSubviews: buttons)
        side.spacing = 4
        side.alignment = .center
        side.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(side)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12), inner.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            side.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8), side.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            inner.trailingAnchor.constraint(equalTo: buttons.isEmpty ? row.trailingAnchor : side.leadingAnchor, constant: buttons.isEmpty ? -8 : -6),
        ])
        row.accessibilityLabel = "Use the palette \(e.name)"
        row.addAction(UIAction { [weak self] _ in self?.usePalette(e) }, for: .touchUpInside)
        return row
    }

    /// a ready-made palette becomes one of your sets (or switches to it if you already have it)
    private func useReadyMade(_ name: String, _ colors: [String]) {
        if let same = sets.first(where: { ($0["colors"] as? [String])?.map { $0.lowercased() } == colors.map { $0.lowercased() } }), let id = same["id"] as? String {
            switchSet(id)
            return
        }
        let id = newId()
        var s = sets
        s.append(["id": id, "name": name, "colors": colors])
        sets = s
        // a pinned ready-made palette stays pinned as the set made from it
        var pins = pinnedIds(paletteEntries())
        if let i = pins.firstIndex(where: { $0 == "rm:\(name)" }) {
            pins[i] = "set:\(id)"
            setPins(pins)
        }
        switchSet(id)
        if let first = colors.first, host.map({ h in !colors.contains { $0.lowercased() == (h.config.ink[tool]?.color ?? "").lowercased() } }) == true { host?.config.ink[tool]?.color = first }
    }

    /// your own palette: name it, start from just one colour (then add yours) or from a copy of this one
    private func newSet() {
        let a = UIAlertController(title: "New palette", message: "Name it, then add your colours.", preferredStyle: .alert)
        a.addTextField { $0.placeholder = "Palette \(self.sets.count + 1)"; $0.autocapitalizationType = .words }
        let make: (Bool) -> Void = { [weak self, weak a] copy in
            guard let self = self else { return }
            let typed = a?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            let cur = self.host?.config.ink[self.tool]?.color ?? "#1d1d1f"
            let id = newId()
            var s = self.sets
            s.append(["id": id, "name": typed.isEmpty ? "Palette \(s.count + 1)" : typed, "colors": copy ? (self.host?.palette(self.tool) ?? [cur]) : [cur]])
            self.sets = s
            self.switchSet(id)
        }
        a.addAction(UIAlertAction(title: "Start with 1 colour", style: .default) { _ in make(false) })
        a.addAction(UIAlertAction(title: "Copy this palette", style: .default) { _ in make(true) })
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(a, animated: true)
    }

    private func renameSet(_ id: String) {
        let a = UIAlertController(title: "Rename palette", message: nil, preferredStyle: .alert)
        a.addTextField { $0.text = self.sets.first { $0["id"] as? String == id }?["name"] as? String }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak a] _ in
            guard let self = self, let name = a?.textFields?.first?.text, !name.isEmpty else { return }
            self.sets = self.sets.map { s in var s = s; if s["id"] as? String == id { s["name"] = name }; return s }
            self.build()
        })
        present(a, animated: true)
    }

    private func deleteSet(_ id: String) {
        let name = sets.first { $0["id"] as? String == id }?["name"] as? String ?? "this palette"
        let a = UIAlertController(title: "Delete “\(name)”?", message: "Ink already on your pages keeps its colour.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            let rest = self.sets.filter { $0["id"] as? String != id }
            guard let first = rest.first?["id"] as? String else { return }
            self.sets = rest
            self.switchSet(first)
        })
        present(a, animated: true)
    }

}

extension UIColor {
    var hex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
    }
    var isLight: Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.6
    }
}

/// Toolbar settings (the sliders button): show / hide and reorder tools, and how fingers behave —
/// the same choices as the web app's toolbar settings and Settings → Toolbar.
final class ToolbarSettingsController: UITableViewController {
    weak var host: EditorViewController?
    private var items: [(String, String, String)] = []
    private var shown = Set<String>()

    init(host: EditorViewController) {
        self.host = host
        super.init(style: .insetGrouped)
        let order = host.config.toolbar.isEmpty ? EditorViewController.allToolbarItems.map { $0.0 } : host.config.toolbar
        shown = Set(order)
        // your tools in your order, then the hidden ones
        items = order.compactMap { k in EditorViewController.allToolbarItems.first { $0.0 == k } } + EditorViewController.allToolbarItems.filter { !shown.contains($0.0) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.isEditing = true
        tableView.allowsSelectionDuringEditing = true
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 3 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { ["Pencil & touch", "Toolbar size", "Toolbar — drag to reorder"][section] }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 1 ? "How many tools the toolbar shows at once; the rest scroll inside it. Minimise: the toolbar becomes one round button showing your tool — tap it to bring the toolbar back, hold it to switch tools." : nil
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 3 : section == 1 ? 2 : items.count }

    private let modes = [("pencil-write-finger-nav", "Pencil writes, finger navigates"), ("pencil-only", "Pencil only"), ("finger-draw", "Finger draws too")]

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        if ip.section == 0 {
            cell.textLabel?.text = modes[ip.row].1
            // (the list is in edit mode for the reorder section: there the tick is the *editing* accessory —
            // the plain one never showed, so it looked as if choosing did nothing)
            let on = host?.config.inputMode == modes[ip.row].0
            cell.accessoryType = on ? .checkmark : .none
            cell.editingAccessoryType = on ? .checkmark : .none
            cell.tintColor = host?.accent
            return cell
        }
        if ip.section == 1 && ip.row == 1 {
            // minimise: the toolbar becomes one round button (tap it to bring the toolbar back)
            cell.textLabel?.text = "Minimise toolbar"
            cell.imageView?.image = UIImage(systemName: "arrow.down.right.and.arrow.up.left")
            cell.textLabel?.textColor = host?.accent
            cell.imageView?.tintColor = host?.accent
            return cell
        }
        if ip.section == 1 {
            // tools seen at once (the rest scroll)
            let total = max(2, shown.count)
            let n = host?.visibleToolCount ?? total
            cell.textLabel?.text = n >= total ? "Tools seen at once: all (\(total))" : "Tools seen at once: \(n) of \(total)"
            let st = UIStepper()
            st.minimumValue = 3
            st.maximumValue = Double(total)
            st.value = Double(min(n, total))
            st.addAction(UIAction { [weak self, weak st, weak cell] _ in
                guard let self = self, let st = st, let host = self.host else { return }
                let v = Int(st.value)
                host.config.options["toolbarVisibleTools"] = v >= total ? 0 : v
                cell?.textLabel?.text = v >= total ? "Tools seen at once: all (\(total))" : "Tools seen at once: \(v) of \(total)"
                host.view.setNeedsLayout()
                UIView.animate(withDuration: 0.2) { host.view.layoutIfNeeded() }
            }, for: .valueChanged)
            cell.accessoryView = st
            cell.editingAccessoryView = st
            cell.selectionStyle = .none
            return cell
        }
        let it = items[ip.row]
        cell.textLabel?.text = it.1
        cell.imageView?.image = host?.icon(it.2, size: 20)
        cell.imageView?.tintColor = .label
        let sw = UISwitch()
        sw.isOn = shown.contains(it.0)
        sw.onTintColor = host?.accent
        // pen, eraser and select always stay (you'd be stuck without them)
        sw.isEnabled = !["pen", "eraser", "select"].contains(it.0)
        sw.addAction(UIAction { [weak self, weak sw] _ in
            guard let self = self, let sw = sw else { return }
            if sw.isOn { self.shown.insert(it.0) } else { self.shown.remove(it.0) }
            self.save()
        }, for: .valueChanged)
        cell.accessoryView = sw
        cell.editingAccessoryView = sw
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        if ip.section == 1 && ip.row == 1, let host = host {
            dismiss(animated: true) { host.setToolbarMinimized(true) }
            return
        }
        guard ip.section == 0, let host = host else { return }
        host.config.inputMode = modes[ip.row].0
        host.applyInputMode()
        tableView.reloadSections([0], with: .none)
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle { .none }
    override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool { false }
    override func tableView(_ tableView: UITableView, canMoveRowAt ip: IndexPath) -> Bool { ip.section == 2 }
    override func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath, toProposedIndexPath proposed: IndexPath) -> IndexPath {
        proposed.section == 2 ? proposed : IndexPath(row: 0, section: 2)
    }
    override func tableView(_ tableView: UITableView, moveRowAt from: IndexPath, to: IndexPath) {
        let m = items.remove(at: from.row)
        items.insert(m, at: to.row)
        save()
    }

    private func save() {
        host?.config.toolbar = items.map { $0.0 }.filter { shown.contains($0) }
        host?.rebuildTools()
        tableView.reloadSections([1], with: .none)
    }
}

/// Choose a task / project / goal / note for a card (search, or "New") — native, the document stays on screen.
final class RefPickerController: UITableViewController, UISearchResultsUpdating {
    let kind: String
    var items: [(id: String, title: String, subtitle: String)] = []
    private var shown: [(id: String, title: String, subtitle: String)] = []
    var onPick: ((String) -> Void)?
    var onCreate: ((String) -> Void)?
    private let search = UISearchController(searchResultsController: nil)

    init(kind: String) {
        self.kind = kind
        super.init(style: .insetGrouped)
        title = "Choose a \(kind)"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        if ["task", "project", "note"].contains(kind) {
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "New", primaryAction: UIAction { [weak self] _ in
                guard let self = self else { return }
                let q = self.search.searchBar.text ?? ""
                self.dismiss(animated: true) { self.onCreate?(q) }
            })
        }
    }

    func setItems(_ list: [[String: Any]]) {
        items = list.map { ($0["id"] as? String ?? "", $0["title"] as? String ?? "", $0["subtitle"] as? String ?? "") }
        updateSearchResults(for: search)
    }

    func updateSearchResults(for searchController: UISearchController) {
        let q = (searchController.searchBar.text ?? "").lowercased()
        shown = q.isEmpty ? items : items.filter { $0.title.lowercased().contains(q) }
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { max(1, shown.count) }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if shown.isEmpty {
            cell.textLabel?.text = kind == "goal" ? "No goals yet — create them in Projects → Goals." : "Nothing here yet."
            cell.textLabel?.textColor = .secondaryLabel
            cell.selectionStyle = .none
            return cell
        }
        cell.textLabel?.text = shown[ip.row].title
        cell.detailTextLabel?.text = shown[ip.row].subtitle
        cell.detailTextLabel?.textColor = .secondaryLabel
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        guard shown.indices.contains(ip.row) else { return }
        let id = shown[ip.row].id
        dismiss(animated: true) { [weak self] in self?.onPick?(id) }
    }
}

/// the custom colour picker like the web's: a saturation / brightness square and a hue bar (drag either)
final class HSVPicker: UIView {
    private var h: CGFloat = 0, s: CGFloat = 1, v: CGFloat = 1
    private let square = UIView()
    private let hueLayer = CALayer()
    private let whiteGrad = CAGradientLayer()
    private let blackGrad = CAGradientLayer()
    private let hueBar = UIView()
    private let rainbow = CAGradientLayer()
    private let sqThumb = UIView()
    private let hueThumb = UIView()
    private let onChange: (String) -> Void

    init(hex: String, onChange: @escaping (String) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        square.layer.cornerRadius = 14
        square.clipsToBounds = true
        square.layer.addSublayer(hueLayer)
        whiteGrad.colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0).cgColor]
        whiteGrad.startPoint = CGPoint(x: 0, y: 0.5)
        whiteGrad.endPoint = CGPoint(x: 1, y: 0.5)
        square.layer.addSublayer(whiteGrad)
        blackGrad.colors = [UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.cgColor]
        square.layer.addSublayer(blackGrad)
        addSubview(square)
        rainbow.colors = stride(from: 0.0, through: 1.0, by: 1.0 / 6).map { UIColor(hue: $0, saturation: 1, brightness: 1, alpha: 1).cgColor }
        rainbow.startPoint = CGPoint(x: 0, y: 0.5)
        rainbow.endPoint = CGPoint(x: 1, y: 0.5)
        hueBar.layer.addSublayer(rainbow)
        hueBar.layer.cornerRadius = 14
        hueBar.clipsToBounds = true
        addSubview(hueBar)
        for t in [sqThumb, hueThumb] {
            t.layer.borderColor = UIColor.white.cgColor
            t.layer.borderWidth = 3
            t.layer.shadowColor = UIColor.black.cgColor
            t.layer.shadowOpacity = 0.3
            t.layer.shadowRadius = 3
            t.layer.shadowOffset = .zero
            t.isUserInteractionEnabled = false
            addSubview(t)
        }
        square.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragSquare(_:))))
        square.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dragSquare(_:))))
        hueBar.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragHue(_:))))
        hueBar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dragHue(_:))))
        isAccessibilityElement = false
        set(hex: hex)
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(hex: String) {
        var a: CGFloat = 0
        parseColor(hex).getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        square.frame = CGRect(x: 0, y: 0, width: w, height: bounds.height - 46)
        hueBar.frame = CGRect(x: 0, y: bounds.height - 30, width: w, height: 28)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in [hueLayer, whiteGrad, blackGrad] { l.frame = square.bounds }
        rainbow.frame = hueBar.bounds
        hueLayer.backgroundColor = UIColor(hue: h, saturation: 1, brightness: 1, alpha: 1).cgColor
        CATransaction.commit()
        sqThumb.frame = CGRect(x: s * square.bounds.width - 13, y: (1 - v) * square.bounds.height - 13, width: 26, height: 26)
        sqThumb.layer.cornerRadius = 13
        sqThumb.backgroundColor = UIColor(hue: h, saturation: s, brightness: v, alpha: 1)
        hueThumb.frame = CGRect(x: h * w - 16, y: hueBar.frame.midY - 16, width: 32, height: 32)
        hueThumb.layer.cornerRadius = 16
        hueThumb.backgroundColor = UIColor(hue: h, saturation: 1, brightness: 1, alpha: 1)
    }

    @objc private func dragSquare(_ g: UIGestureRecognizer) {
        let p = g.location(in: square)
        s = min(1, max(0, p.x / max(1, square.bounds.width)))
        v = 1 - min(1, max(0, p.y / max(1, square.bounds.height)))
        changed()
    }

    @objc private func dragHue(_ g: UIGestureRecognizer) {
        h = min(0.999, max(0, g.location(in: hueBar).x / max(1, hueBar.bounds.width)))
        changed()
    }

    private func changed() {
        setNeedsLayout()
        layoutIfNeeded()
        onChange(UIColor(hue: h, saturation: s, brightness: v, alpha: 1).hex)
    }
}

extension EditorViewController {
    /// "pick the colour from the page": the next tap anywhere on screen gives its colour
    func samplePageColor(_ done: @escaping (String?) -> Void) {
        let cover = UIView(frame: view.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor = UIColor.black.withAlphaComponent(0.001)
        let hint = PaddedLabel()
        hint.text = "Tap the colour you want"
        hint.font = .systemFont(ofSize: 15, weight: .semibold)
        hint.textColor = .white
        hint.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        hint.layer.cornerRadius = 16
        hint.clipsToBounds = true
        let size = hint.intrinsicContentSize
        hint.frame = CGRect(x: (view.bounds.width - size.width) / 2, y: chromeTop + 16, width: size.width, height: size.height + 8)
        cover.addSubview(hint)
        view.addSubview(cover)
        let tap = UITapGestureRecognizer()
        tap.addTarget(self, action: #selector(samplerTapped(_:)))
        cover.addGestureRecognizer(tap)
        sampleDone = { [weak self, weak cover] p in
            cover?.removeFromSuperview()
            guard let self = self, let p = p else { done(nil); return }
            done(self.colorOnScreen(at: p))
        }
    }

    @objc func samplerTapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: view)
        let f = sampleDone
        sampleDone = nil
        g.view?.isHidden = true
        DispatchQueue.main.async { f?(p) }
    }

    /// the colour drawn at a point on screen (pages, PDFs, pictures, ink)
    func colorOnScreen(at p: CGPoint) -> String? {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let img = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: fmt).image { ctx in
            ctx.cgContext.translateBy(x: -p.x, y: -p.y)
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
        }
        guard let cg = img.cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return String(format: "#%02x%02x%02x", px[0], px[1], px[2])
    }
}
