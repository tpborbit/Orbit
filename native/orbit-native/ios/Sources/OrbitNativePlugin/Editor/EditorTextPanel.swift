import UIKit

/// The Text tool's panel (tap T again, or ⋯): one screen. A live preview and your saved styles on top, then kind,
/// font, size, style, lists, colour and My handwriting. Font and My handwriting open as pages inside it (‹ goes
/// back). It stays open until the page is tapped; a selected text box changes as you go.
extension EditorViewController {
    func openTextToolPanel(from: UIView?) {
        presentOptionPanel(TextPanel(host: self), from: from)
        SamutWalk.arrived("handwrite")
    }

    /// My handwriting on (the one used last, else the default) or off
    func turnHandwriting(_ on: Bool) {
        if on {
            guard SamutPlan.ask(.handwriting) else { return }
            let list = EditorViewController.handwritings
            let last = UserDefaults.standard.string(forKey: "orbit-hw-last") ?? ""
            let has = { (id: String) in list.contains { $0.str("id") == id } }
            handwritingId = has(last) ? last : (has(ShellHandwriting.defaultId) ? ShellHandwriting.defaultId : list.first?.str("id"))
        } else {
            if let id = handwritingId { UserDefaults.standard.set(id, forKey: "orbit-hw-last") }
            handwritingId = nil
        }
        rebuildTools()
    }
}

final class TextPanel: OptionPanel {
    enum Page { case main, font, hand }
    private weak var host: EditorViewController?
    private(set) var page: Page = .main
    static let sample = "Mast cells ยาแก้แพ้"
    private let card = UIView()
    private let words = UILabel()
    private(set) var ink = HandwritingPreview()
    private var inkTimer: Timer?
    override var panelWidth: CGFloat { 344 }

    init(host: EditorViewController) {
        self.host = host
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "text-panel"
        view.tintColor = host?.accent
        card.layer.cornerRadius = 12
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.separator.cgColor
        card.clipsToBounds = true
        card.heightAnchor.constraint(equalToConstant: 78).isActive = true
        words.numberOfLines = 1
        words.adjustsFontSizeToFitWidth = true
        words.minimumScaleFactor = 0.4
        words.accessibilityIdentifier = "text-preview"
        ink.backgroundColor = .clear
        ink.layer.borderWidth = 0
        ink.isUserInteractionEnabled = false
        for v in [words, ink] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(v)
        }
        NSLayoutConstraint.activate([
            words.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16), words.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            words.topAnchor.constraint(equalTo: card.topAnchor), words.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            ink.leadingAnchor.constraint(equalTo: card.leadingAnchor), ink.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            ink.topAnchor.constraint(equalTo: card.topAnchor, constant: 4), ink.bottomAnchor.constraint(equalTo: card.bottomAnchor),
        ])
        show(.main)
    }

    /// (re)builds a page with the settings as they are now
    func show(_ p: Page) {
        loadViewIfNeeded()
        let moved = p != page
        page = p
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if moved { scroller.contentOffset = .zero }
        switch p {
        case .main: buildMain()
        case .font: buildFonts()
        case .hand: buildHand()
        }
        drawPreview()
        view.setNeedsLayout()
    }

    // MARK: small pieces

    private var accent: UIColor { host?.accent ?? .tintColor }

    private func tile(_ title: String?, image: String? = nil, lit: Bool = false, height: CGFloat = 38, font: UIFont? = nil, id: String? = nil, label: String? = nil, _ tap: @escaping () -> Void) -> UIButton {
        var c = UIButton.Configuration.plain()
        if let t = title { c.attributedTitle = AttributedString(t, attributes: AttributeContainer([.font: font ?? UIFont.systemFont(ofSize: 13, weight: .medium)])) }
        if let i = image { c.image = UIImage(systemName: i, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)); c.imagePadding = 5 }
        c.baseForegroundColor = lit ? accent : .label
        c.background.backgroundColor = lit ? accent.withAlphaComponent(0.16) : .secondarySystemFill
        c.background.strokeColor = lit ? accent : .clear
        c.background.strokeWidth = lit ? 1.5 : 0
        c.background.cornerRadius = 10
        c.titleLineBreakMode = .byTruncatingTail
        c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 5, bottom: 4, trailing: 5)
        let b = UIButton(configuration: c)
        b.heightAnchor.constraint(equalToConstant: height).isActive = true
        b.accessibilityIdentifier = id
        b.accessibilityLabel = label ?? title
        b.accessibilityTraits = lit ? [.button, .selected] : .button
        b.addAction(UIAction { _ in tap() }, for: .touchUpInside)
        return b
    }

    private func row(_ v: [UIView], equal: Bool = true, spacing: CGFloat = 6) -> UIStackView {
        let r = UIStackView(arrangedSubviews: v)
        r.spacing = spacing
        r.alignment = .center
        r.distribution = equal ? .fillEqually : .fill
        return r
    }

    private func small(_ t: String) -> UILabel {
        let l = UILabel()
        l.text = t
        l.font = .systemFont(ofSize: 15)
        return l
    }

    /// ‹ Text · the page's name
    private func addHeader(_ title: String) {
        let back = UIButton(type: .system)
        back.setImage(UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal)
        back.setTitle(" Text", for: .normal)
        back.titleLabel?.font = .systemFont(ofSize: 16)
        back.tintColor = accent
        back.accessibilityIdentifier = "text-panel-back"
        back.addAction(UIAction { [weak self] _ in self?.show(.main) }, for: .touchUpInside)
        let l = UILabel()
        l.text = title
        l.font = .systemFont(ofSize: 16, weight: .semibold)
        l.textAlignment = .center
        let space = UIView()
        // the same room on both sides, so the title is in the middle and never cut
        back.widthAnchor.constraint(equalToConstant: 76).isActive = true
        space.widthAnchor.constraint(equalToConstant: 76).isActive = true
        let r = row([back, l, space], equal: false)
        back.contentHorizontalAlignment = .leading
        r.heightAnchor.constraint(equalToConstant: 32).isActive = true
        add(r)
    }

    /// a setting changed: the tool (and a selected box) has it; the panel shows it
    private func set(_ key: String, _ v: Any) {
        host?.setTextOpt(key, v)
        show(page)
    }

    // MARK: the preview

    private var writesInk: Bool { host?.handwritingId != nil && (page == .hand || (host?.config.text["variant"] as? String ?? "text") == "text") }

    private func drawPreview() {
        guard let h = host else { return }
        let s = h.shownTextStyle()
        let variant = h.config.text["variant"] as? String ?? "text"
        let paper: UIColor = variant == "sticky" ? UIColor(red: 1, green: 0.95, blue: 0.7, alpha: 1) : (h.config.invert ? UIColor(white: 0.12, alpha: 1) : .white)
        card.backgroundColor = paper
        ink.isHidden = !writesInk
        words.isHidden = writesInk
        if writesInk { askInk(); return }
        let size = CGFloat(min(44, max(13, s.size)))
        let para = NSMutableParagraphStyle()
        para.alignment = ["center": .center, "right": .right][align] ?? .left
        var a: [NSAttributedString.Key: Any] = [
            .font: EditorViewController.uiFont(h.config.text["font"] as? String, size: size, bold: s.bold || variant == "heading", italic: s.italic),
            .foregroundColor: Invert.show(s.color, h.config.invert && variant != "sticky"),
            .paragraphStyle: para,
        ]
        if s.underline { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        words.attributedText = NSAttributedString(string: (variant == "checklist" ? "☐ " : "") + TextPanel.sample, attributes: a)
        words.textAlignment = para.alignment
    }

    private var align: String {
        guard let h = host else { return "left" }
        let typed = h.textView != nil ? h.editingText.flatMap { h.model.objects[$0] }?.data["align"] as? String : nil
        if let k = h.selectedInkStyle() { return k.align }
        return typed ?? h.config.text["align"] as? String ?? "left"
    }

    /// the same strokes the page would get
    private func askInk() {
        guard let h = host, let id = h.handwritingId else { return }
        let pg = h.config.pages[min(max(0, h.currentPage), h.config.pages.count - 1)]
        let width = Double(panelWidth) - 24
        h.handwrite(text: TextPanel.sample, ownerId: pg.ownerId, x: 0, y: 0, width: width, size: 27, color: "#1d1d1f", handwritingId: id,
                    replaceId: nil, seed: "panel", preview: { [weak self] items, _ in
            guard let self = self else { return }
            self.ink.set(items, width: width)
            self.ink.color = Invert.show(h.shownTextStyle().color, h.config.invert)
        })
    }
    /// while a slider moves: a moment after it rests, not on every step
    private func askInkSoon() {
        inkTimer?.invalidate()
        inkTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { [weak self] _ in self?.askInk() }
    }

    // MARK: the first page

    private func buildMain() {
        guard let h = host else { return }
        let s = h.shownTextStyle()
        add(card)
        addStyles()
        // kind
        let variant = h.config.text["variant"] as? String ?? "text"
        let kinds: [(String, String)] = [("text", "Text"), ("heading", "Heading"), ("sticky", "Note"), ("callout", "Callout")]
        add(row(kinds.map { k in
            tile(k.1, lit: variant == k.0, id: "text-kind-\(k.0)") { [weak self] in
                self?.host?.config.text["variant"] = k.0
                self?.host?.rebuildTools()
                self?.show(.main)
            }
        }))
        // font
        let key = h.config.text["font"] as? String
        var fc = UIButton.Configuration.plain()
        fc.background.backgroundColor = .secondarySystemFill
        fc.background.cornerRadius = 10
        let fb = UIButton(configuration: fc)
        fb.accessibilityIdentifier = "text-font"
        fb.accessibilityLabel = "Font: \(OrbitFonts.label(key))"
        fb.heightAnchor.constraint(equalToConstant: 42).isActive = true
        fb.addAction(UIAction { [weak self] _ in self?.show(.font) }, for: .touchUpInside)
        let name = UILabel()
        name.text = OrbitFonts.label(key)
        name.font = EditorViewController.uiFont(key, size: 16, bold: false, italic: false)
        name.textAlignment = .right
        let chev = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        chev.tintColor = .secondaryLabel
        chev.setContentHuggingPriority(.required, for: .horizontal)
        let fr = row([small("Font"), name, chev], equal: false, spacing: 8)
        fr.isUserInteractionEnabled = false
        fr.translatesAutoresizingMaskIntoConstraints = false
        fb.addSubview(fr)
        NSLayoutConstraint.activate([fr.leadingAnchor.constraint(equalTo: fb.leadingAnchor, constant: 12), fr.trailingAnchor.constraint(equalTo: fb.trailingAnchor, constant: -12),
                                     fr.centerYAnchor.constraint(equalTo: fb.centerYAnchor)])
        add(fb)
        // size: − 20 +, then S M L XL
        let step = { (v: Double) -> Double in v < 24 ? 1 : (v < 48 ? 2 : 4) }
        let to = { [weak self] (v: Double) in self?.set("fontSize", min(200, max(6, v.rounded()))) ?? () }
        let bold = UIFont.systemFont(ofSize: 18, weight: .semibold)
        let minus = tile("−", font: bold, id: "text-size-down", label: "Smaller") { to(s.size - step(s.size - 1)) }
        let number = tile("\(Int(s.size.rounded()))", font: .monospacedDigitSystemFont(ofSize: 16, weight: .semibold), id: "text-size", label: "Size \(Int(s.size)), tap to type") { [weak self] in self?.typeSize(s.size) }
        number.configuration?.background.backgroundColor = .clear
        let plus = tile("+", font: bold, id: "text-size-up", label: "Bigger") { to(s.size + step(s.size)) }
        let sizes: [(String, Double)] = [("S", 14), ("M", 20), ("L", 28), ("XL", 40)]
        let named = sizes.map { x in tile(x.0, lit: abs(x.1 - s.size) < 0.5, id: "text-size-\(x.0)", label: "Size \(Int(x.1))") { to(x.1) } }
        let sizeRow = row([row([minus, number, plus], spacing: 2), row(named)], spacing: 10)
        add(sizeRow)
        // bold, italic, underline · left, middle, right
        let base = UIFont.systemFont(ofSize: 15)
        let italic = UIFont.italicSystemFont(ofSize: 15)
        let styles = [
            tile("B", lit: s.bold, font: .systemFont(ofSize: 15, weight: .bold), id: "text-bold", label: "Bold") { [weak self] in self?.set("bold", !s.bold) },
            tile("I", lit: s.italic, font: italic, id: "text-italic", label: "Italic") { [weak self] in self?.set("italic", !s.italic) },
            tile("U", lit: s.underline, font: base, id: "text-underline", label: "Underline") { [weak self] in self?.set("underline", !s.underline) },
        ]
        styles[2].configuration?.attributedTitle = AttributedString("U", attributes: AttributeContainer([.font: base, .underlineStyle: NSUnderlineStyle.single.rawValue]))
        let now = align
        let aligns = [("left", "Left"), ("center", "Mid"), ("right", "Right")].map { a in
            tile(a.1, lit: now == a.0, id: "text-align-\(a.0)", label: "Align \(a.1.lowercased())") { [weak self] in self?.set("align", a.0) }
        }
        add(row([row(styles), row(aligns)], spacing: 10))
        // lists
        add(row([
            tile("Bullets", image: "list.bullet", id: "text-list-bullets") { [weak self] in self?.host?.toggleTextList(numbered: false) },
            tile("Numbers", image: "list.number", id: "text-list-numbers") { [weak self] in self?.host?.toggleTextList(numbered: true) },
            tile("Checklist", image: "checklist", lit: variant == "checklist", id: "text-list-check") { [weak self] in
                self?.host?.config.text["variant"] = variant == "checklist" ? "text" : "checklist"
                self?.host?.rebuildTools()
                self?.show(.main)
            },
        ]))
        addColours(h.config.inkPalette, selected: s.color, invert: h.config.invert) { [weak self] c in self?.set("color", c) }
        addHandRow()
    }

    /// your saved styles, by name; ☆ saves the one in use
    private func addStyles() {
        let line = UIStackView()
        line.spacing = 6
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        line.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor), line.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            line.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor), line.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            line.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
            scroll.heightAnchor.constraint(equalToConstant: 34),
        ])
        for (i, f) in EditorViewController.textFavourites.enumerated() {
            let name = EditorViewController.textFavName(f)
            let heading = f["variant"] as? String == "heading"
            let font = EditorViewController.uiFont(f["font"] as? String, size: 14, bold: (f["bold"] as? Bool ?? false) || heading, italic: f["italic"] as? Bool ?? false)
            let b = tile(name, height: 34, font: font, id: "text-fav", label: "Style \(name)") { [weak self] in
                self?.host?.applyTextFavourite(f)
                self?.show(.main)
            }
            b.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
            // its colour as a dot (a pale colour's name stays readable)
            b.configuration?.image = UIImage(systemName: "circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 8))?.withTintColor(Invert.show(f["color"] as? String ?? "#1d1d1f", host?.config.darkUI ?? false), renderingMode: .alwaysOriginal)
            b.configuration?.imagePadding = 6
            b.menu = UIMenu(children: [
                UIAction(title: "Rename…", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.rename(i, name) },
                UIAction(title: "Remove", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                    var all = EditorViewController.textFavourites
                    if all.indices.contains(i) { all.remove(at: i) }
                    EditorViewController.textFavourites = all
                    self?.host?.rebuildTools()
                    self?.show(.main)
                },
            ])
            line.addArrangedSubview(b)
        }
        if EditorViewController.textFavourites.count < 8 {
            let save = tile("Save style", image: "star", height: 34, id: "text-fav-add", label: "Save this text style") { [weak self] in
                self?.host?.saveTextFavourite()
                self?.show(.main)
            }
            save.configuration?.background.backgroundColor = .clear
            save.configuration?.baseForegroundColor = accent
            save.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8)
            // first, so it's always in reach
            line.insertArrangedSubview(save, at: 0)
        }
        add(scroll)
    }

    private func rename(_ i: Int, _ name: String) {
        ask("Rename style", text: name, keyboard: .default) { [weak self] t in
            var all = EditorViewController.textFavourites
            guard all.indices.contains(i) else { return }
            all[i]["name"] = t.trimmingCharacters(in: .whitespacesAndNewlines)
            EditorViewController.textFavourites = all
            self?.show(.main)
        }
    }

    private func typeSize(_ now: Double) {
        ask("Text size", text: "\(Int(now.rounded()))", keyboard: .decimalPad) { [weak self] t in
            guard let v = Double(t.replacingOccurrences(of: ",", with: ".")), v > 0 else { return }
            self?.set("fontSize", min(200, max(6, v)))
        }
    }

    private func ask(_ title: String, text: String, keyboard: UIKeyboardType, _ done: @escaping (String) -> Void) {
        let a = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        a.addTextField { f in f.text = text; f.keyboardType = keyboard; f.clearButtonMode = .whileEditing }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "OK", style: .default) { [weak a] _ in done(a?.textFields?.first?.text ?? "") })
        present(a, animated: true)
    }

    /// My handwriting: its name opens the settings, the switch turns it on
    private func addHandRow() {
        guard let h = host else { return }
        let list = EditorViewController.handwritings
        let none = list.isEmpty
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: "signature"), for: .normal)
        b.setTitle(none ? "  Make my handwriting…" : "  My handwriting ›", for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        b.tintColor = none ? accent : .label
        b.contentHorizontalAlignment = .leading
        b.accessibilityIdentifier = none ? "hw-make" : "hw-settings"
        b.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            if none { self.leave { ShellHandwriting.open(id: nil, from: $0) } } else {
                if self.host?.handwritingId == nil { self.host?.turnHandwriting(true) }
                self.show(.hand)
            }
        }, for: .touchUpInside)
        var views: [UIView] = [b]
        if !none {
            let sw = UISwitch()
            sw.isOn = h.handwritingId != nil
            sw.onTintColor = accent
            sw.accessibilityIdentifier = "hw-switch"
            sw.accessibilityLabel = "My handwriting"
            sw.addAction(UIAction { [weak self, weak sw] _ in
                self?.host?.turnHandwriting(sw?.isOn ?? false)
                self?.drawPreview()
            }, for: .valueChanged)
            sw.setContentHuggingPriority(.required, for: .horizontal)
            views.append(sw)
        }
        let r = row(views, equal: false)
        r.heightAnchor.constraint(equalToConstant: 40).isActive = true
        add(r)
    }

    /// closes, then goes on from the page
    private func leave(_ then: @escaping (EditorViewController) -> Void) {
        let h = host
        dismiss(animated: true) { if let h = h { then(h) } }
    }

    // MARK: fonts

    private func buildFonts() {
        guard let h = host else { return }
        addHeader("Font")
        add(card)
        let now = h.config.text["font"] as? String ?? "sans"
        let pick = { [weak self] (k: String) -> Void in
            OrbitFonts.used(k)
            self?.set("font", k)
        }
        let recent = OrbitFonts.recent.filter { !$0.hasPrefix("ps:") || UIFont(name: String($0.dropFirst(3)), size: 12) != nil }.prefix(3)
        if !recent.isEmpty {
            addSection("Recent")
            add(row(recent.map { k in
                tile(OrbitFonts.label(k), lit: k == now, font: EditorViewController.uiFont(k, size: 14, bold: false, italic: false), id: "text-font-recent") { pick(k) }
            }))
        }
        addSection("All fonts")
        var all = EditorViewController.fontNames.map { ($0.0, $0.1) }
        // one from More fonts… in use: in the list too
        if !all.contains(where: { $0.0 == now }) { all.insert((now, OrbitFonts.label(now)), at: 0) }
        let list = UIStackView()
        list.axis = .vertical
        for (k, label) in all {
            var c = UIButton.Configuration.plain()
            c.attributedTitle = AttributedString(label, attributes: AttributeContainer([.font: EditorViewController.uiFont(k, size: 17, bold: false, italic: false)]))
            c.baseForegroundColor = .label
            c.background.backgroundColor = k == now ? accent.withAlphaComponent(0.14) : .clear
            c.background.cornerRadius = 10
            c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
            let b = UIButton(configuration: c)
            b.contentHorizontalAlignment = .leading
            b.accessibilityIdentifier = "text-font-\(k)"
            b.heightAnchor.constraint(equalToConstant: 36).isActive = true
            b.addAction(UIAction { _ in pick(k) }, for: .touchUpInside)
            if k == now {
                b.accessibilityTraits = [.button, .selected]
                let tick = UIImageView(image: UIImage(systemName: "checkmark"))
                tick.tintColor = accent
                tick.translatesAutoresizingMaskIntoConstraints = false
                b.addSubview(tick)
                NSLayoutConstraint.activate([tick.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -12), tick.centerYAnchor.constraint(equalTo: b.centerYAnchor)])
            }
            list.addArrangedSubview(b)
        }
        add(list)
        let more = UIButton(type: .system)
        more.setTitle("More fonts…", for: .normal)
        more.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        more.tintColor = accent
        more.contentHorizontalAlignment = .leading
        more.accessibilityIdentifier = "text-font-more"
        more.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.host?.openFontPicker(current: now, over: self) { pick($0) }
        }, for: .touchUpInside)
        add(more)
    }

    // MARK: my handwriting

    private func buildHand() {
        guard let h = host else { return }
        addHeader("My handwriting")
        add(card)
        let list = EditorViewController.handwritings
        guard let id = h.handwritingId, let cur = list.first(where: { $0.str("id") == id }) ?? list.first else { return }
        // which one
        let which = UIButton(type: .system)
        which.setTitle(cur.str("name") + (list.count > 1 ? " ▾" : ""), for: .normal)
        which.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        which.tintColor = accent
        which.contentHorizontalAlignment = .trailing
        which.accessibilityIdentifier = "hw-which"
        which.showsMenuAsPrimaryAction = true
        which.menu = UIMenu(children: list.map { x in
            UIAction(title: x.str("name"), state: x.str("id") == id ? .on : .off) { [weak self] _ in
                self?.host?.handwritingId = x.str("id")
                UserDefaults.standard.set(x.str("id"), forKey: "orbit-hw-last")
                self?.host?.rebuildTools()
                self?.show(.hand)
            }
        })
        let wr = row([small("Handwriting"), which], equal: false)
        wr.heightAnchor.constraint(equalToConstant: 34).isActive = true
        add(wr)
        addSection("Letter spacing")
        addSlider(value: h.handwritingSpace, range: EditorViewController.spaceRange, format: { EditorViewController.spaceName($0) }, live: true) { [weak self] v in
            self?.host?.config.text["hwSpace"] = v.rounded()
            self?.host?.liveInk?.sync()
            self?.askInkSoon()
        }
        addSection("Messiness")
        addSlider(value: h.handwritingMess * 100, range: 0...100, format: { "\(Int($0))%" }, live: true) { [weak self] v in
            self?.host?.config.text["hwMess"] = v / 100
            self?.host?.liveInk?.sync()
            self?.askInkSoon()
        }
        addToggle("Sit on the page's lines", on: h.handwritingLines) { [weak self] v in
            self?.host?.config.text["hwLines"] = v
            self?.host?.liveInk?.sync()
        }
        let learned = cur["learned"] as? Bool ?? false
        let learn = tile(learned ? "Learn from my words again" : "Learn from my words", image: "scribble.variable", height: 42, id: "hw-learn") { [weak self] in
            self?.leave { HandwritingLearnController.open(id: id, from: $0) }
        }
        learn.configuration?.baseForegroundColor = accent
        add(learn)
        if learned {
            addNote("Samut learned your spacing from the words you wrote.")
            let undo = UIButton(type: .system)
            undo.setTitle("Use the normal spacing instead", for: .normal)
            undo.titleLabel?.font = .systemFont(ofSize: 13)
            undo.tintColor = accent
            undo.contentHorizontalAlignment = .leading
            undo.accessibilityIdentifier = "hw-learn-reset"
            undo.addAction(UIAction { [weak self] _ in
                OrbitShell.command("handwritingLearn", ["id": id, "reset": true])
                // the list with "learned" off comes back a moment later
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in if self?.page == .hand { self?.show(.hand) } }
            }, for: .touchUpInside)
            add(undo)
        } else {
            addNote("Write a few short lines and Samut copies how your letters sit together.")
        }
        add(row([
            tile("Convert text…", id: "hw-convert") { [weak self] in self?.leave { $0.openHandwritingConvert() } },
            tile("Edit letters…", id: "hw-edit") { [weak self] in self?.leave { ShellHandwriting.open(id: id, name: cur.str("name"), from: $0) } },
        ]))
    }
}

// MARK: the simulator's self-test

extension EditorViewController {
    func textPanelSelfTestSteps() -> [(String, () -> Void)] {
        /// everything on the page is in view without scrolling
        func fits(_ p: TextPanel) -> Bool { p.view.layoutIfNeeded(); return p.preferredContentSize.height < 640 && p.scroller.contentSize.height > 100 }
        return [
            ("text panel: one screen", { [weak self] in
                guard let self = self else { return }
                self.handwritingId = nil
                self.setTool(.text)
                self.openTextToolPanel(from: nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                    guard let self = self, let p = self.presentedViewController as? TextPanel else { SelfTest.log("text panel FAIL (not open)"); return }
                    let before = num(self.config.text["fontSize"], 20)
                    func find(_ id: String, _ v: UIView) -> UIView? { v.accessibilityIdentifier == id ? v : v.subviews.lazy.compactMap { find(id, $0) }.first }
                    (find("text-size-up", p.view) as? UIButton)?.sendActions(for: .touchUpInside)
                    let grew = num(self.config.text["fontSize"], 20) > before
                    (find("text-size-M", p.view) as? UIButton)?.sendActions(for: .touchUpInside)
                    let all = ["text-fav-add", "text-kind-text", "text-font", "text-bold", "text-align-left", "text-list-check", "hw-settings"].filter { find($0, p.view) == nil }
                    let still = self.presentedViewController === p
                    SelfTest.log(fits(p) && grew && still && all.isEmpty ? "text panel PASS (height \(Int(p.preferredContentSize.height)), no scrolling)" : "text panel FAIL (height \(Int(p.preferredContentSize.height)), + works \(grew), open \(still), missing \(all))")
                    SelfTest.picture("text-panel")
                }
            }),
            ("text panel: fonts", { [weak self] in
                guard let self = self else { return }
                // (the runner closes what was open between steps)
                self.openTextToolPanel(from: nil)
                guard let p = self.presentedViewController as? TextPanel else { SelfTest.log("text panel fonts FAIL (not open)"); return }
                p.show(.font)
                let old = self.config.text["font"] as? String
                func find(_ id: String, _ v: UIView) -> UIView? { v.accessibilityIdentifier == id ? v : v.subviews.lazy.compactMap { find(id, $0) }.first }
                (find("text-font-serif", p.view) as? UIButton)?.sendActions(for: .touchUpInside)
                let ok = self.config.text["font"] as? String == "serif" && self.presentedViewController === p && p.page == .font
                SelfTest.log(ok ? "text panel fonts PASS (picked, still open)" : "text panel fonts FAIL")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                    SelfTest.picture("text-panel-font")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.setTextOpt("font", old ?? "sans") }
                }
            }),
            ("text panel: my handwriting", { [weak self] in
                guard let self = self else { return }
                // (the runner closes what was open between steps)
                self.openTextToolPanel(from: nil)
                guard let p = self.presentedViewController as? TextPanel else { SelfTest.log("text panel hand FAIL (not open)"); return }
                self.handwritingId = "test-hand"
                p.show(.hand)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                    SelfTest.log(p.ink.strokeCount > 4 && fits(p) ? "text panel hand PASS (\(p.ink.strokeCount) strokes)" : "text panel hand FAIL (strokes \(p.ink.strokeCount), height \(Int(p.preferredContentSize.height)))")
                    SelfTest.picture("text-panel-hand")
                }
            }),
            ("learn my spacing", { [weak self] in
                guard let self = self else { return }
                self.presentedViewController?.dismiss(animated: false)
                HandwritingLearnController.open(id: "test-hand", from: self)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { HandwritingLearnController.shown?.selfTest(self) }
            }),
            ("learn my spacing: closed", { [weak self] in
                HandwritingLearnController.shown?.dismiss(animated: false)
                self?.handwritingId = nil
            }),
        ]
    }
}

extension SelfTest {
    /// the app draws its own window (popovers and sheets too) right now, for the workflow to collect
    static func picture(_ n: String) {
        guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }).first else { return }
        let img = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in _ = w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tour", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? img.jpegData(compressionQuality: 0.8)?.write(to: dir.appendingPathComponent(n + ".jpg"))
    }
}
