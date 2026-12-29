import UIKit
import OrbitInk
import PhotosUI
import UniformTypeIdentifiers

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
        scrollView = scroll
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

    private func swatchGrid(_ colors: [String], mark: Set<String>, columns: Int = 9, removable: Bool = false, remove: ((String) -> Void)? = nil, plus: (() -> Void)? = nil, menu: ((String) -> UIMenu?)? = nil, tap: @escaping (String) -> Void) -> UIView {
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 6
        grid.alignment = .leading // rows keep their circles' size (not stretched to the panel's width)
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
            if let menu = menu, let m = menu(c) {
                b.menu = m
            } else if let remove = remove, !removable {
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

    /// which tab: Colours · Custom · Palettes (remembered; editing a toolbar colour opens Custom)
    private var tabNow: Int?
    private var colourTab: Int {
        get { tabNow ?? min(2, max(0, UserDefaults.standard.integer(forKey: "orbit-colour-tab"))) }
        set {
            saveScroll()
            tabNow = newValue
            UserDefaults.standard.set(newValue, forKey: "orbit-colour-tab")
            restoreScrollPending = true
        }
    }
    /// where each tab was scrolled to, kept between openings
    private weak var scrollView: UIScrollView?
    private var restoreScrollPending = true
    private func saveScroll() {
        guard let sv = scrollView else { return }
        UserDefaults.standard.set(Double(sv.contentOffset.y), forKey: "orbit-colour-scroll-\(tabNow ?? min(2, max(0, UserDefaults.standard.integer(forKey: "orbit-colour-tab"))))")
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard restoreScrollPending, let sv = scrollView, sv.contentSize.height > 0 else { return }
        restoreScrollPending = false
        let y = CGFloat(UserDefaults.standard.double(forKey: "orbit-colour-scroll-\(colourTab)"))
        sv.contentOffset.y = max(0, min(y, sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom))
    }
    /// a palette colour being edited (hold › Edit): Custom shows "Replace in …"
    private var replacing: (set: String, index: Int)?

    /// the palette the colour is in (the one on the toolbar first)
    private func whereSet(_ c: String) -> [String: Any]? {
        let l = c.lowercased()
        let all = sets
        if let a = all.first(where: { $0["id"] as? String == activeId }), (a["colors"] as? [String] ?? []).contains(where: { $0.lowercased() == l }) { return a }
        return all.first { ($0["colors"] as? [String] ?? []).contains { $0.lowercased() == l } }
    }

    /// the fixed header: the three tabs, then the colour, its code and which palette it's in
    private func buildHeader() {
        header.subviews.forEach { $0.removeFromSuperview() }
        guard let host = host else { return }
        let seg = UISegmentedControl(items: ["Colours", "Custom", "Palettes"])
        seg.selectedSegmentIndex = colourTab
        seg.accessibilityIdentifier = "colour-tabs"
        seg.addAction(UIAction { [weak self] a in
            guard let self = self, let s = a.sender as? UISegmentedControl else { return }
            self.colourTab = s.selectedSegmentIndex
            self.build()
        }, for: .valueChanged)
        let card = UIView()
        card.backgroundColor = .secondarySystemFill
        card.layer.cornerRadius = 16
        let sw = UIView()
        sw.backgroundColor = PalettePanelController.shown(draft)
        sw.layer.cornerRadius = 20
        sw.layer.borderWidth = 3
        sw.layer.borderColor = UIColor.white.cgColor
        sw.layer.shadowColor = UIColor.black.cgColor
        sw.layer.shadowOpacity = 0.25
        sw.layer.shadowRadius = 2
        sw.layer.shadowOffset = .zero
        sw.widthAnchor.constraint(equalToConstant: 40).isActive = true
        sw.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let t = UILabel()
        t.text = draft.uppercased()
        t.font = .monospacedSystemFont(ofSize: 16, weight: .semibold)
        let sub = UILabel()
        let inUse = host.config.ink[tool]?.color.lowercased() == draft.lowercased()
        if editIndex != nil {
            sub.text = "Editing a toolbar colour · changes apply at once"
        } else if let s = whereSet(draft) {
            sub.text = (inUse ? "In use · " : "") + "in “\(s["name"] as? String ?? "Palette")” palette"
        } else if host.presetColors.contains(where: { $0.lowercased() == draft.lowercased() }) {
            sub.text = (inUse ? "In use · " : "") + "a preset"
        } else {
            sub.text = "Not in a palette yet"
        }
        sub.accessibilityIdentifier = "colour-where"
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
        let h = UIStackView(arrangedSubviews: row)
        h.spacing = 12
        h.alignment = .center
        h.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(h)
        texts.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let outer = UIStackView(arrangedSubviews: [seg, card])
        outer.axis = .vertical
        outer.spacing = 10
        outer.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(outer)
        NSLayoutConstraint.activate([
            outer.leadingAnchor.constraint(equalTo: header.leadingAnchor), outer.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            outer.topAnchor.constraint(equalTo: header.topAnchor), outer.bottomAnchor.constraint(equalTo: header.bottomAnchor),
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
        saveScroll()
        // a colour made with the picker (not saved to presets) is still kept under Your custom colours
        guard let host = host, editIndex != nil || host.palette(tool).contains(where: { $0.lowercased() == draft.lowercased() }) else { return }
        if !host.presetColors.contains(where: { $0.lowercased() == draft.lowercased() }) { host.rememberCustom(draft) }
    }

    private func build() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        buildHeader()
        guard let host = host else { return }
        switch colourTab {
        case 1: buildCustom(host)
        case 2: buildPalettes(host)
        default: buildColours(host)
        }
    }

    private func note(_ s: String) -> UILabel {
        let l = UILabel()
        l.text = s
        l.font = .systemFont(ofSize: 11.5)
        l.textColor = .secondaryLabel
        l.numberOfLines = 0
        return l
    }

    // MARK: Colours tab: on your toolbar, presets, recent

    private func buildColours(_ host: EditorViewController) {
        let palette = host.palette(tool)
        let inPalette = Set(palette.map { $0.lowercased() })
        if editIndex == nil {
            let name = sets.first { $0["id"] as? String == activeId }?["name"] as? String ?? "My palette"
            stack.addArrangedSubview(heading("On your toolbar (\(name))"))
            stack.addArrangedSubview(swatchGrid(palette, mark: [], menu: { [weak self] c in self?.toolbarColourMenu(c) }) { [weak self] c in self?.paletteColorTapped(c) })
            stack.addArrangedSubview(note("Tap to use · tap the ringed one again to take it off the toolbar · hold to move"))
        }
        // presets: yours to change — Edit: tap one to remove it, Reset = Orbit's own
        let ph = UIStackView()
        ph.alignment = .center
        ph.addArrangedSubview(heading(editingPresets ? "Presets · tap one to delete it" : "Presets"))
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
        } else {
            stack.addArrangedSubview(swatchGrid(presets, mark: inPalette, remove: { [weak self] c in
                guard let host = self?.host else { return }
                host.presetColors = host.presetColors.filter { $0.lowercased() != c.lowercased() }
                self?.build()
            }) { [weak self] c in self?.choose(c) })
            if editIndex == nil { stack.addArrangedSubview(note("✓ = on your toolbar. Tap to use and add · tap a ticked one to take it off · hold to delete")) }
        }
        let recent = host.config.options["recentColors"] as? [String] ?? []
        if !recent.isEmpty {
            stack.addArrangedSubview(heading("Recent"))
            stack.addArrangedSubview(swatchGrid(Array(recent.prefix(9)), mark: inPalette) { [weak self] c in self?.choose(c) })
        }
    }

    /// hold a toolbar colour: move it along, or take it off
    private func toolbarColourMenu(_ c: String) -> UIMenu? {
        guard let host = host else { return nil }
        let p = host.palette(tool)
        guard let i = p.firstIndex(where: { $0.lowercased() == c.lowercased() }) else { return nil }
        func move(_ d: Int) {
            var q = p
            let j = i + d
            guard q.indices.contains(j) else { return }
            q.swapAt(i, j)
            host.setPalette(q, tool)
            host.rebuildTools()
            build()
        }
        return UIMenu(title: c.uppercased(), children: [
            UIAction(title: "Move left", image: UIImage(systemName: "arrow.left"), attributes: i > 0 ? [] : .disabled) { _ in move(-1) },
            UIAction(title: "Move right", image: UIImage(systemName: "arrow.right"), attributes: i < p.count - 1 ? [] : .disabled) { _ in move(1) },
            UIAction(title: "Take off the toolbar", image: UIImage(systemName: "minus.circle"), attributes: .destructive) { [weak self] _ in self?.removeFromPalette(c) },
        ])
    }

    // MARK: Custom tab: picker, code, from the page, Use, Add to presets, my colours (no limit)

    private func buildCustom(_ host: EditorViewController) {
        let picker = HSVPicker(hex: draft) { [weak self] hex in self?.draftChanged(hex) }
        picker.heightAnchor.constraint(equalToConstant: 250).isActive = true
        stack.addArrangedSubview(picker)
        hsv = picker
        let prev = UIView()
        prev.backgroundColor = PalettePanelController.shown(draft)
        prev.layer.cornerRadius = 20
        prev.layer.borderWidth = 2
        prev.layer.borderColor = UIColor.white.cgColor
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
        field.accessibilityLabel = "Colour code"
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
        var eyeC = UIButton.Configuration.gray()
        eyeC.title = "From page"
        eyeC.image = Lucide.image("pipette", size: 15)
        eyeC.imagePadding = 6
        eyeC.cornerStyle = .large
        let eye = UIButton(configuration: eyeC)
        eye.accessibilityLabel = "Pick the colour from the page"
        eye.setContentHuggingPriority(.required, for: .horizontal)
        eye.addAction(UIAction { [weak self] _ in self?.pickFromPage() }, for: .touchUpInside)
        let hrow = UIStackView(arrangedSubviews: [prev, field, eye])
        hrow.spacing = 8
        hrow.alignment = .center
        stack.addArrangedSubview(hrow)

        if let r = replacing, let s = sets.first(where: { $0["id"] as? String == r.set }) {
            var rc = UIButton.Configuration.filled()
            rc.title = "Replace in “\(s["name"] as? String ?? "palette")”"
            rc.cornerStyle = .large
            rc.baseBackgroundColor = host.accent
            let rb = UIButton(configuration: rc)
            rb.heightAnchor.constraint(equalToConstant: 44).isActive = true
            rb.addAction(UIAction { [weak self] _ in
                guard let self = self, let r = self.replacing else { return }
                var cs = self.colours(of: r.set)
                if cs.indices.contains(r.index) { cs[r.index] = self.draft }
                self.setColours(r.set, cs)
                self.replacing = nil
                self.colourTab = 2
                self.build()
            }, for: .touchUpInside)
            stack.addArrangedSubview(rb)
        }
        var uc = UIButton.Configuration.gray()
        uc.title = editIndex == nil ? "Use" : "Done"
        uc.cornerStyle = .large
        let use = UIButton(configuration: uc)
        use.accessibilityIdentifier = "colour-use"
        use.addAction(UIAction { [weak self] _ in self?.useDraft() }, for: .touchUpInside)
        var ac = UIButton.Configuration.filled()
        ac.title = "Add to presets"
        ac.image = UIImage(systemName: "plus")
        ac.imagePadding = 6
        ac.cornerStyle = .large
        ac.baseBackgroundColor = host.accent
        let add = UIButton(configuration: ac)
        add.accessibilityIdentifier = "colour-add-preset"
        let inPresets = host.presetColors.contains { $0.lowercased() == draft.lowercased() }
        add.isEnabled = !inPresets
        if inPresets { add.configuration?.title = "In presets" ; add.configuration?.image = UIImage(systemName: "checkmark") }
        add.addAction(UIAction { [weak self] _ in self?.addDraftToPresets() }, for: .touchUpInside)
        let brow = UIStackView(arrangedSubviews: [use, add])
        brow.spacing = 8
        brow.distribution = .fillEqually
        brow.heightAnchor.constraint(equalToConstant: 44).isActive = true
        stack.addArrangedSubview(brow)

        let recent = host.config.options["recentColors"] as? [String] ?? []
        stack.addArrangedSubview(heading("My colours · \(recent.count)"))
        stack.addArrangedSubview(swatchGrid(recent, mark: [], remove: { [weak self] c in
            guard let host = self?.host else { return }
            host.config.options["recentColors"] = recent.filter { $0.lowercased() != c.lowercased() }
            self?.build()
        }, plus: { [weak self] in
            guard let self = self, let host = self.host else { return }
            host.rememberCustom(self.draft)
            self.build()
        }) { [weak self] c in
            guard let self = self else { return }
            self.draft = c
            self.applyNow()
            self.host?.rebuildTools()
            self.build()
        })
        stack.addArrangedSubview(note("No limit — keeps growing. ＋ saves the colour above · tap one to use it · hold to delete"))
    }

    /// Use: the colour goes on the toolbar and the pen (a new one is also kept in My colours)
    private func useDraft() {
        guard let host = host else { return }
        if editIndex != nil { applyNow(); dismiss(animated: true) { host.rebuildTools() }; return }
        applyNow()
        if !host.presetColors.contains(where: { $0.lowercased() == draft.lowercased() }) { host.rememberCustom(draft) }
        host.rebuildTools()
        build()
    }

    private func addDraftToPresets() {
        guard let host = host, !host.presetColors.contains(where: { $0.lowercased() == draft.lowercased() }) else { return }
        host.presetColors = host.presetColors + [draft]
        host.showToast("Added to presets")
        build()
    }

    // MARK: Palettes tab: every palette as a card (no limit), made from anything

    private var hiddenExamples: [String] {
        get { host?.config.options["hiddenExamples"] as? [String] ?? [] }
        set { host?.config.options["hiddenExamples"] = newValue }
    }
    private var examples: [(String, [String])] {
        let have = Set(sets.map { ($0["colors"] as? [String] ?? []).map { $0.lowercased() } })
        let names = Set(sets.compactMap { $0["name"] as? String })
        let hidden = Set(hiddenExamples)
        return ((tool == .highlighter ? PalettePanelController.readyMadeHighlight : []) + PalettePanelController.readyMade)
            .filter { !have.contains($0.1.map { $0.lowercased() }) && !hidden.contains($0.0) && !names.contains($0.0) }
    }
    private var sourceDelegate: PaletteSourceDelegate?
    private var photoDelegate: TapePhotoDelegate?

    /// the colours a palette started with (kept when it's made; ready-made ones and the first palette are known by name)
    private func original(of set: [String: Any]) -> [String]? {
        if let o = set["original"] as? [String], !o.isEmpty { return o }
        let name = set["name"] as? String ?? ""
        if let r = (PalettePanelController.readyMadeHighlight + PalettePanelController.readyMade).first(where: { $0.0 == name }) { return r.1 }
        if set["id"] as? String == "default" || name == "My palette" { return tool == .highlighter ? host?.config.highlighterPalette : host?.config.inkPalette }
        return nil
    }

    private func revertAction(_ id: String, _ colors: [String]) -> UIAction {
        let set = sets.first { $0["id"] as? String == id } ?? [:]
        let o = original(of: set)
        var same = true
        if let o = o { same = o.map { $0.lowercased() } == colors.map { $0.lowercased() } }
        let sub: String = o == nil ? "No original kept for this palette" : (same ? "Already as it started" : "\(o?.count ?? 0) colours")
        return UIAction(title: "Revert to original", subtitle: sub, image: UIImage(systemName: "arrow.uturn.backward"), attributes: same ? .disabled : []) { [weak self] _ in self?.revert(id) }
    }

    private func revert(_ id: String) {
        guard let set = sets.first(where: { $0["id"] as? String == id }), let o = original(of: set) else { return }
        let name = set["name"] as? String ?? "palette"
        let a = UIAlertController(title: "Revert “\(name)” to original?", message: "It goes back to its \(o.count) original colours. Colours you added or changed in it are removed.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Revert", style: .destructive) { [weak self] _ in
            self?.revertNow(id)
            self?.host?.showToast("“\(name)” is back to its original colours")
        })
        present(a, animated: true)
    }

    func revertNow(_ id: String) {
        guard let set = sets.first(where: { $0["id"] as? String == id }), let o = original(of: set) else { return }
        setColours(id, o)
        build()
    }

    private func colours(of id: String) -> [String] { sets.first { $0["id"] as? String == id }?["colors"] as? [String] ?? [] }

    /// a palette's colours changed (the one on the toolbar changes the toolbar too)
    private func setColours(_ id: String, _ cs: [String]) {
        guard let host = host else { return }
        if id == activeId { host.setPalette(cs, tool) } else { sets = sets.map { s in var s = s; if s["id"] as? String == id { s["colors"] = cs }; return s } }
        host.rebuildTools()
    }

    func addSet(_ name: String, _ colors: [String]) {
        var seen = Set<String>(), cs: [String] = []
        for c in colors { let l = c.lowercased(); if !seen.contains(l) { seen.insert(l); cs.append(l) } }
        guard !cs.isEmpty else { host?.showToast("No colours found"); return }
        var s = sets
        s.append(["id": newId(), "name": name.isEmpty ? "Palette \(s.count + 1)" : name, "colors": cs, "original": cs])
        sets = s
        colourTab = 2
        build()
        host?.showToast("Added “\(name)” · \(cs.count) colours")
    }

    private func buildPalettes(_ host: EditorViewController) {
        let all = sets
        let top = UIStackView()
        top.alignment = .center
        let title = UILabel()
        title.text = "Your palettes · \(all.count)"
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        top.addArrangedSubview(title)
        top.addArrangedSubview(UIView())
        let plus = UIButton(type: .system)
        plus.setImage(UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)), for: .normal)
        plus.accessibilityLabel = "New palette"
        plus.accessibilityIdentifier = "palette-new"
        plus.menu = newPaletteMenu(from: plus)
        plus.showsMenuAsPrimaryAction = true
        top.addArrangedSubview(plus)
        stack.addArrangedSubview(top)
        let ringIn = whereSet(draft)?["id"] as? String
        for (i, s) in all.enumerated() {
            let id = s["id"] as? String ?? ""
            stack.addArrangedSubview(paletteCard(name: s["name"] as? String ?? "Palette", sub: id == activeId ? "on your toolbar" : nil, colors: s["colors"] as? [String] ?? [],
                                                 active: id == activeId, ring: id == ringIn, setId: id, index: i, count: all.count))
        }
        for e in examples {
            stack.addArrangedSubview(paletteCard(name: e.0, sub: "example", colors: e.1, active: false, ring: false, setId: nil, index: 0, count: 0))
        }
        stack.addArrangedSubview(note("Tap a palette to put it on your toolbar · tap a colour to use it · hold a colour to edit, copy, move or delete · ＋ adds the colour you're using"))
    }

    private func newPaletteMenu(from anchor: UIView) -> UIMenu {
        UIMenu(children: [
            UIAction(title: "Create new palette", image: UIImage(systemName: "square.grid.3x3")) { [weak self] _ in self?.newSet() },
            UIAction(title: "New from camera", image: UIImage(systemName: "camera"), attributes: UIImagePickerController.isSourceTypeAvailable(.camera) ? [] : .disabled) { [weak self] _ in self?.fromCamera() },
            UIAction(title: "New from photos", image: UIImage(systemName: "photo")) { [weak self] _ in self?.fromPhotos() },
            UIAction(title: "New from file", subtitle: "A picture, or .swatches, .ase, .gpl", image: UIImage(systemName: "folder")) { [weak self] _ in self?.fromFile() },
            UIAction(title: "From this page", subtitle: "Colours used on this page", image: UIImage(systemName: "doc.richtext")) { [weak self] _ in
                guard let self = self, let host = self.host else { return }
                self.addSet("Page \(host.currentPage + 1) colours", host.pageColours())
            },
            UIAction(title: "From my toolbar", image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in
                guard let self = self, let host = self.host else { return }
                let name = self.sets.first { $0["id"] as? String == self.activeId }?["name"] as? String ?? "My palette"
                self.addSet("\(name) copy", host.palette(self.tool))
            },
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Restore example palettes", image: UIImage(systemName: "arrow.counterclockwise"), attributes: hiddenExamples.isEmpty ? .disabled : []) { [weak self] _ in
                    self?.hiddenExamples = []
                    self?.build()
                },
            ]),
        ])
    }

    private func openMaker(_ img: UIImage, name: String, retake: (() -> Void)? = nil) {
        let m = PaletteMakerController(image: img, name: name, retake: retake) { [weak self] n, cs in self?.addSet(n, cs) }
        let nav = UINavigationController(rootViewController: m)
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 560, height: 760)
        present(nav, animated: true)
    }

    private func fromCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { host?.showToast("No camera here"); return }
        let p = UIImagePickerController()
        p.sourceType = .camera
        let d = PaletteSourceDelegate()
        d.image = { [weak self] img in self?.openMaker(img, name: "Camera colours", retake: { [weak self] in self?.fromCamera() }) }
        sourceDelegate = d
        p.delegate = d
        present(p, animated: true)
    }

    private func fromPhotos() {
        var c = PHPickerConfiguration()
        c.filter = .images
        c.selectionLimit = 1
        let p = PHPickerViewController(configuration: c)
        let d = TapePhotoDelegate { [weak self] img in
            guard let img = img else { return }
            self?.openMaker(img, name: "Photo colours")
        }
        photoDelegate = d
        p.delegate = d
        present(p, animated: true)
    }

    private func fromFile() {
        let types: [UTType] = [.image, .data, .plainText] + ["gpl", "ase", "swatches"].compactMap { UTType(filenameExtension: $0) }
        let p = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        let d = PaletteSourceDelegate()
        d.file = { [weak self] url in
            guard let self = self, let data = try? Data(contentsOf: url) else { self?.host?.showToast("Samut couldn't open that file"); return }
            let name = url.deletingPathExtension().lastPathComponent
            if let img = UIImage(data: data) { self.openMaker(img, name: name); return }
            if let (n, cs) = PaletteMakerController.readPaletteFile(data, name: name) { self.addSet(n, cs); return }
            self.host?.showToast("Samut can't read that file: use a picture, .swatches, .ase or .gpl")
        }
        sourceDelegate = d
        p.delegate = d
        present(p, animated: true)
    }

    /// one palette as a card: name, •••, its colours as squares (ring on the colour in use), ＋ at the end
    private func paletteCard(name: String, sub: String?, colors: [String], active: Bool, ring: Bool, setId: String?, index: Int, count: Int) -> UIView {
        guard let host = host else { return UIView() }
        let card = UIView()
        card.backgroundColor = .secondarySystemFill
        card.layer.cornerRadius = 13
        if active { card.layer.borderWidth = 2; card.layer.borderColor = host.accent.cgColor }
        card.accessibilityIdentifier = setId == nil ? "palette-example" : "palette-card"
        let t = UILabel()
        let txt = NSMutableAttributedString(string: (active ? "✓ " : "") + name, attributes: [.font: UIFont.systemFont(ofSize: 13.5, weight: .semibold), .foregroundColor: UIColor.label])
        if let s = sub { txt.append(NSAttributedString(string: " · \(s)", attributes: [.font: UIFont.systemFont(ofSize: 12.5), .foregroundColor: UIColor.secondaryLabel])) }
        t.attributedText = txt
        t.lineBreakMode = .byTruncatingTail
        let more = UIButton(type: .system)
        more.setImage(UIImage(systemName: "ellipsis.circle"), for: .normal)
        more.tintColor = .secondaryLabel
        more.accessibilityLabel = "\(name) options"
        more.showsMenuAsPrimaryAction = true
        more.setContentHuggingPriority(.required, for: .horizontal)
        if let id = setId {
            more.menu = UIMenu(title: name, children: [
                UIAction(title: "Use on my toolbar", image: UIImage(systemName: "checkmark.circle"), state: active ? .on : .off) { [weak self] _ in self?.switchSet(id) },
                UIAction(title: "Rename", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.renameSet(id) },
                UIAction(title: "Duplicate", image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in self?.addSet("\(name) copy", colors) },
                revertAction(id, colors),
                UIAction(title: "Share", image: UIImage(systemName: "square.and.arrow.up")) { [weak self, weak more] _ in self?.share(name, colors, from: more) },
                UIMenu(options: .displayInline, children: [
                    UIAction(title: "Move up", image: UIImage(systemName: "arrow.up"), attributes: index > 0 ? [] : .disabled) { [weak self] _ in self?.moveSet(id, -1) },
                    UIAction(title: "Move down", image: UIImage(systemName: "arrow.down"), attributes: index < count - 1 ? [] : .disabled) { [weak self] _ in self?.moveSet(id, 1) },
                ]),
                UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: count > 1 ? .destructive : [.destructive, .disabled]) { [weak self] _ in self?.deleteSet(id) },
            ])
        } else {
            more.menu = UIMenu(title: name, children: [
                UIAction(title: "Add to my palettes", image: UIImage(systemName: "plus")) { [weak self] _ in self?.addSet(name, colors) },
                UIAction(title: "Use on my toolbar", image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in self?.useReadyMade(name, colors); self?.build() },
                UIAction(title: "Hide", image: UIImage(systemName: "eye.slash")) { [weak self] _ in self?.hiddenExamples.append(name); self?.build() },
            ])
        }
        let top = UIStackView(arrangedSubviews: [t, UIView(), more])
        top.alignment = .center
        // the colours: squares, 12 to a row, as many rows as it takes
        let cols = 12, side: CGFloat = 26
        let grid = UIStackView()
        grid.axis = .vertical
        grid.alignment = .leading
        grid.layer.cornerRadius = 6
        grid.clipsToBounds = true
        var row: UIStackView?
        let items = colors.count + (setId == nil ? 0 : 1)
        for i in 0..<items {
            if i % cols == 0 { row = UIStackView(); grid.addArrangedSubview(row!) }
            let b = UIButton(type: .custom)
            b.widthAnchor.constraint(equalToConstant: side).isActive = true
            b.heightAnchor.constraint(equalToConstant: side).isActive = true
            if i < colors.count {
                let c = colors[i]
                b.backgroundColor = PalettePanelController.shown(c)
                b.accessibilityLabel = c
                if ring && c.lowercased() == draft.lowercased() {
                    let r = UIView(frame: CGRect(x: 2.5, y: 2.5, width: side - 5, height: side - 5))
                    r.isUserInteractionEnabled = false
                    r.layer.borderWidth = 2.5
                    r.layer.borderColor = UIColor.white.cgColor
                    r.layer.cornerRadius = 4
                    r.layer.shadowColor = UIColor.black.cgColor
                    r.layer.shadowOpacity = 0.7
                    r.layer.shadowRadius = 1
                    r.layer.shadowOffset = .zero
                    b.addSubview(r)
                    b.accessibilityTraits.insert(.selected)
                }
                b.addAction(UIAction { [weak self] _ in self?.useFromPalette(c, setId: setId, name: name, colors: colors) }, for: .touchUpInside)
                b.menu = colourMenu(c, index: i, setId: setId)
            } else {
                b.backgroundColor = .tertiarySystemFill
                b.setImage(UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)), for: .normal)
                b.tintColor = .secondaryLabel
                b.accessibilityLabel = "Add the colour in use to \(name)"
                b.addAction(UIAction { [weak self] _ in
                    guard let self = self, let id = setId else { return }
                    var cs = self.colours(of: id)
                    guard !cs.contains(where: { $0.lowercased() == self.draft.lowercased() }) else { self.host?.showToast("Already in “\(name)”"); return }
                    cs.append(self.draft)
                    self.setColours(id, cs)
                    self.build()
                }, for: .touchUpInside)
            }
            row?.addArrangedSubview(b)
        }
        let v = UIStackView(arrangedSubviews: [top, grid])
        v.axis = .vertical
        v.spacing = 6
        v.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(v)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 9), v.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -6),
            v.topAnchor.constraint(equalTo: card.topAnchor, constant: 6), v.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -9),
        ])
        // tap the card (not a colour): put this palette on the toolbar
        let tap = UITapGestureRecognizer(target: nil, action: nil)
        tap.cancelsTouchesInView = false
        card.addGestureRecognizer(tap)
        tap.addTarget(self, action: #selector(cardTapped(_:)))
        card.accessibilityValue = setId ?? "rm:\(name)"
        return card
    }

    @objc private func cardTapped(_ g: UITapGestureRecognizer) {
        guard let card = g.view, let key = card.accessibilityValue else { return }
        // a tap on a colour or ••• is theirs
        let p = g.location(in: card)
        if let hit = card.hitTest(p, with: nil), hit is UIButton || hit.superview is UIButton { return }
        if key.hasPrefix("rm:") {
            let n = String(key.dropFirst(3))
            if let e = examples.first(where: { $0.0 == n }) { useReadyMade(e.0, e.1); build() }
        } else if key != activeId { switchSet(key) }
    }

    /// a colour tapped in a palette: that palette goes on the toolbar and the pen uses the colour
    private func useFromPalette(_ c: String, setId: String?, name: String, colors: [String]) {
        guard let host = host else { return }
        if let id = setId { if id != activeId { switchSet(id) } } else { useReadyMade(name, colors) }
        draft = c
        host.config.ink[tool]?.color = c
        host.rebuildTools()
        build()
    }

    /// hold a palette colour: Edit, Copy code, Move to…, Delete
    private func colourMenu(_ c: String, index: Int, setId: String?) -> UIMenu {
        var items: [UIMenuElement] = []
        if let id = setId {
            items.append(UIAction(title: "Edit", image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in
                guard let self = self else { return }
                self.replacing = (id, index)
                self.draft = c
                self.colourTab = 1
                self.build()
            })
        }
        items.append(UIAction(title: "Copy code", subtitle: c.uppercased(), image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
            UIPasteboard.general.string = c.uppercased()
            self?.host?.showToast("Copied \(c.uppercased())")
        })
        if let id = setId {
            let others = sets.filter { $0["id"] as? String != id }
            if !others.isEmpty {
                items.append(UIMenu(title: "Move to…", image: UIImage(systemName: "arrow.right.square"), children: others.map { o in
                    let oid = o["id"] as? String ?? ""
                    return UIAction(title: o["name"] as? String ?? "Palette") { [weak self] _ in
                        guard let self = self else { return }
                        var from = self.colours(of: id)
                        guard from.count > 1 else { self.host?.showToast("A palette keeps at least one colour"); return }
                        from.removeAll { $0.lowercased() == c.lowercased() }
                        var to = self.colours(of: oid)
                        if !to.contains(where: { $0.lowercased() == c.lowercased() }) { to.append(c) }
                        self.setColours(id, from)
                        self.setColours(oid, to)
                        self.build()
                    }
                }))
            }
            items.append(UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                guard let self = self else { return }
                var cs = self.colours(of: id)
                guard cs.count > 1 else { self.host?.showToast("A palette keeps at least one colour"); return }
                if cs.indices.contains(index) { cs.remove(at: index) }
                self.setColours(id, cs)
                self.build()
            })
        }
        return UIMenu(title: c.uppercased(), children: items)
    }

    private func moveSet(_ id: String, _ d: Int) {
        var s = sets
        guard let i = s.firstIndex(where: { $0["id"] as? String == id }), s.indices.contains(i + d) else { return }
        s.swapAt(i, i + d)
        sets = s
        build()
    }

    /// a palette as a GIMP / Inkscape .gpl file (opens in most drawing apps)
    private func share(_ name: String, _ colors: [String], from: UIView?) {
        var t = "GIMP Palette\nName: \(name)\nColumns: 12\n#\n"
        for c in colors {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            parseColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
            t += String(format: "%3d %3d %3d\t%@\n", Int(r * 255), Int(g * 255), Int(b * 255), c.uppercased())
        }
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe.isEmpty ? "Palette" : safe).gpl")
        try? t.data(using: .utf8)?.write(to: url)
        let a = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        a.popoverPresentationController?.sourceView = from ?? view
        a.popoverPresentationController?.sourceRect = (from ?? view).bounds
        present(a, animated: true)
    }

    private var editingPresets = false

    private func resetPresets() {
        let a = UIAlertController(title: "Bring back Samut's presets?", message: "Your own preset colours will be replaced.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
            self?.host?.config.options["presetColors"] = [String]() // empty = Samut's own
            self?.build()
        })
        present(a, animated: true)
    }

    private weak var hsv: HSVPicker?
    private weak var preview: UIView?
    private weak var hexField: UITextField?

    /// a swatch tapped: it becomes the colour being made (Save adds / replaces)
    private func choose(_ c: String) {
        // a ticked colour is already in the palette: tapping it again takes it out
        if editIndex == nil, host?.palette(tool).contains(where: { $0.lowercased() == c.lowercased() }) == true { removeFromPalette(c); return }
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
    /// In this palette: tap a colour to use it; tap the ticked one (the colour in use) again to take it out
    private func paletteColorTapped(_ c: String) {
        guard let host = host else { return }
        let current = host.config.ink[tool]?.color.lowercased() == c.lowercased()
        if current { removeFromPalette(c); return }
        host.config.ink[tool]?.color = c
        host.rebuildTools()
        build()
    }

    /// out of this palette (it always keeps one colour); the pen moves to the first colour left if it was using it
    private func removeFromPalette(_ c: String) {
        guard let host = host else { return }
        var p = host.palette(tool)
        guard p.count > 1 else { host.showToast("A palette keeps at least one colour"); return }
        p.removeAll { $0.lowercased() == c.lowercased() }
        host.setPalette(p, tool)
        if host.config.ink[tool].map({ i in !p.contains { $0.lowercased() == i.color.lowercased() } }) == true, let f = p.first { host.config.ink[tool]?.color = f }
        host.rebuildTools()
        build()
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
        s.append(["id": id, "name": name, "colors": colors, "original": colors])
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
            s.append(["id": id, "name": typed.isEmpty ? "Palette \(s.count + 1)" : typed, "colors": copy ? (self.host?.palette(self.tool) ?? [cur]) : [cur], "original": copy ? (self.host?.palette(self.tool) ?? [cur]) : [cur]])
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

extension EditorViewController {
    /// every colour used on the page in view: ink, highlighter, shapes, text
    func pageColours() -> [String] {
        guard pageViews.indices.contains(currentPage) else { return [] }
        var out: [String] = []
        for o in model.on(pageViews[currentPage].page.ownerId) {
            for k in ["color", "stroke", "fill"] {
                guard let c = (o.data[k] as? String)?.lowercased(), c.hasPrefix("#"), c.count == 7, !out.contains(c) else { continue }
                out.append(c)
            }
        }
        return out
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
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { [OrbitDevice.phone ? "Fingers" : "Pencil & touch", "Toolbar size", "Toolbar — drag to reorder"][section] }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 1 ? "How many tools the toolbar shows at once; the rest scroll inside it. Minimise: the toolbar becomes one round button showing your tool — tap it to bring the toolbar back, hold it to switch tools." : nil
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? modes.count : section == 1 ? 2 : items.count }

    private let modes = OrbitDevice.phone ? [("finger-draw", "One finger writes, two move the page")] : [("pencil-write-finger-nav", "Pencil writes, finger navigates"), ("pencil-only", "Pencil only"), ("finger-draw", "Finger draws too")]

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
    /// pick a colour from the page with a magnifier: touch and move (finger or Pencil), let go to take it
    func samplePageColor(_ done: @escaping (String?) -> Void) {
        // the screen as it is now, once (the magnifier reads from this)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2
        let shot = UIGraphicsImageRenderer(bounds: view.bounds, format: fmt).image { _ in view.drawHierarchy(in: view.bounds, afterScreenUpdates: false) }
        let (px, pw, ph) = PaletteMakerController.rawPixels(shot)
        let cover = SamplerView(frame: view.bounds, shot: shot, pixels: px, width: pw, height: ph)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.hint.frame.origin.y = chromeTop + 16
        cover.onDone = { [weak cover] hex in
            cover?.removeFromSuperview()
            done(hex)
        }
        view.addSubview(cover)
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

/// the page with a magnifier on top: a loupe above the touch showing the spot enlarged, a crosshair on the pixel,
/// a ring in that colour and its code. Let go to take the colour; Cancel (or a tap on it) leaves it.
final class SamplerView: UIView {
    let hint = PaddedLabel()
    var onDone: ((String?) -> Void)?
    private let shot: UIImage
    private let px: [UInt8]
    private let pw: Int, ph: Int
    private let loupe = UIView()
    private let zoomed = UIImageView()
    private let ring = CAShapeLayer()
    private let cross = UIView()
    private let code = PaddedLabel()
    private var current: String?
    static let size: CGFloat = 132, zoom: CGFloat = 5

    init(frame: CGRect, shot: UIImage, pixels: [UInt8], width: Int, height: Int) {
        self.shot = shot
        px = pixels; pw = width; ph = height
        super.init(frame: frame)
        backgroundColor = UIColor.black.withAlphaComponent(0.001)
        accessibilityIdentifier = "colour-sampler"
        hint.text = "Touch and move to the colour, then let go"
        hint.font = .systemFont(ofSize: 15, weight: .semibold)
        hint.textColor = .white
        hint.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        hint.layer.cornerRadius = 16
        hint.clipsToBounds = true
        let sz = hint.intrinsicContentSize
        hint.frame = CGRect(x: (frame.width - sz.width) / 2, y: 16, width: sz.width, height: sz.height + 8)
        hint.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin]
        addSubview(hint)
        var cc = UIButton.Configuration.filled()
        cc.title = "Cancel"
        cc.cornerStyle = .capsule
        cc.baseBackgroundColor = UIColor.black.withAlphaComponent(0.75)
        let cancel = UIButton(configuration: cc)
        cancel.sizeToFit()
        cancel.frame.origin = CGPoint(x: (frame.width - cancel.frame.width) / 2, y: hint.frame.maxY + 10)
        cancel.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin]
        cancel.addAction(UIAction { [weak self] _ in self?.finish(nil) }, for: .touchUpInside)
        addSubview(cancel)

        let s = SamplerView.size
        loupe.frame = CGRect(x: 0, y: 0, width: s, height: s)
        loupe.isHidden = true
        loupe.isUserInteractionEnabled = false
        zoomed.frame = loupe.bounds
        zoomed.layer.cornerRadius = s / 2
        zoomed.clipsToBounds = true
        zoomed.layer.magnificationFilter = .nearest   // crisp pixels
        zoomed.contentMode = .scaleToFill
        zoomed.backgroundColor = .white
        loupe.addSubview(zoomed)
        ring.path = UIBezierPath(ovalIn: loupe.bounds.insetBy(dx: 6, dy: 6)).cgPath
        ring.fillColor = UIColor.clear.cgColor
        ring.lineWidth = 12
        loupe.layer.addSublayer(ring)
        let outline = CAShapeLayer()
        outline.path = UIBezierPath(ovalIn: loupe.bounds).cgPath
        outline.fillColor = UIColor.clear.cgColor
        outline.strokeColor = UIColor.white.cgColor
        outline.lineWidth = 1.5
        loupe.layer.addSublayer(outline)
        loupe.layer.shadowColor = UIColor.black.cgColor
        loupe.layer.shadowOpacity = 0.35
        loupe.layer.shadowRadius = 8
        loupe.layer.shadowOffset = CGSize(width: 0, height: 3)
        // the pixel being picked: a small square in the middle
        let cs = SamplerView.zoom + 4
        cross.frame = CGRect(x: (s - cs) / 2, y: (s - cs) / 2, width: cs, height: cs)
        cross.layer.borderColor = UIColor.white.cgColor
        cross.layer.borderWidth = 1.5
        cross.layer.shadowColor = UIColor.black.cgColor
        cross.layer.shadowOpacity = 0.8
        cross.layer.shadowRadius = 1
        cross.layer.shadowOffset = .zero
        loupe.addSubview(cross)
        code.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        code.textColor = .white
        code.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        code.layer.cornerRadius = 10
        code.clipsToBounds = true
        code.isHidden = true
        addSubview(loupe)
        addSubview(code)
        let press = UILongPressGestureRecognizer(target: self, action: #selector(track(_:)))
        press.minimumPressDuration = 0
        addGestureRecognizer(press)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func track(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began, .changed:
            show(at: p)
        case .ended:
            show(at: p)
            finish(current)
        default:
            finish(nil)
        }
    }

    private func finish(_ hex: String?) {
        let f = onDone
        onDone = nil
        f?(hex)
    }

    func show(at p: CGPoint) {
        let s = SamplerView.size, z = SamplerView.zoom
        // the enlarged spot: a (s / z)-point square around the touch from the snapshot
        let side = s / z
        let k = shot.scale
        if let cg = shot.cgImage?.cropping(to: CGRect(x: (p.x - side / 2) * k, y: (p.y - side / 2) * k, width: side * k, height: side * k)) {
            zoomed.image = UIImage(cgImage: cg, scale: k, orientation: .up)
        }
        let hex = colour(at: p)
        current = hex
        ring.strokeColor = parseColor(hex).cgColor
        // above the touch (below it near the top edge), kept on screen
        var c = CGPoint(x: p.x, y: p.y - s * 0.5 - 56)
        if c.y - s / 2 < safeAreaInsets.top + 8 { c.y = p.y + s * 0.5 + 56 }
        c.x = min(bounds.width - s / 2 - 8, max(s / 2 + 8, c.x))
        loupe.center = c
        loupe.isHidden = false
        code.text = hex.uppercased()
        let cz = code.intrinsicContentSize
        code.frame = CGRect(x: c.x - cz.width / 2, y: c.y + s / 2 + 6, width: cz.width, height: cz.height + 4)
        code.isHidden = false
        accessibilityValue = hex
    }

    func colour(at p: CGPoint) -> String {
        let x = min(pw - 1, max(0, Int(p.x * shot.scale))), y = min(ph - 1, max(0, Int(p.y * shot.scale)))
        let i = (y * pw + x) * 4
        guard i + 2 < px.count else { return "#000000" }
        return String(format: "#%02x%02x%02x", px[i], px[i + 1], px[i + 2])
    }
}

