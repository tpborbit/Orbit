import UIKit

// MARK: Customise washi tape: one dropdown panel with everything (parts, pattern, colours, edges, ends, width,
// opacity, stickers, Save to My tapes). Changes show in the preview at the top and on selected washi tapes.

final class TapePanelController: UIViewController {
    weak var host: EditorViewController?
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let preview = UIImageView()
    private var editingBottom = false
    private let opacityLabel = UILabel()

    init(host: EditorViewController) {
        self.host = host
        super.init(nibName: nil, bundle: nil)
        editingBottom = host.washiEditingBottomRaw
    }
    required init?(coder: NSCoder) { fatalError() }

    private var style: WashiStyle {
        get { host?.washiStyleRaw ?? WashiStyle() }
        set { host?.washiStyleRaw = newValue }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.accessibilityIdentifier = "tape-panel"
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -16),
        ])
        rebuild()
    }

    // MARK: building

    private func rebuild() {
        let y = scroll.contentOffset.y
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let st = style
        let part = editingBottom ? (st.bottom ?? st.top) : st.top

        preview.contentMode = .scaleAspectFit
        preview.heightAnchor.constraint(equalToConstant: Self.previewHeight).isActive = true
        refreshPreview()
        stack.addArrangedSubview(preview)
        addMyTapes()

        header("Parts")
        stack.addArrangedSubview(seg(["One part", "Two parts"], selected: st.bottom == nil ? 0 : 1, id: "tape-parts") { [weak self] i in
            guard let self = self else { return }
            var s = self.style
            if i == 0 { s.bottom = nil; self.editingBottom = false } else if s.bottom == nil {
                var b = s.top; b.pattern = "plain"; b.base = "#cfe8ff"; s.bottom = b
                if s.edgeBottom == "straight" { s.edgeBottom = "scallop" }
                self.editingBottom = true
            }
            self.change(s, rebuild: true)
        })
        if st.bottom != nil {
            stack.addArrangedSubview(seg(["Top part", "Bottom part"], selected: editingBottom ? 1 : 0, id: "tape-which") { [weak self] i in
                self?.editingBottom = i == 1; self?.host?.washiEditingBottomRaw = i == 1; self?.rebuild()
            })
            let splits: [(Double, String)] = [(0.35, "Top takes ⅓"), (0.5, "½"), (0.65, "⅔")]
            stack.addArrangedSubview(seg(splits.map { $0.1 }, selected: splits.firstIndex { abs($0.0 - st.split) < 0.05 } ?? -1, id: "tape-split") { [weak self] i in
                guard let self = self else { return }
                var s = self.style; s.split = splits[i].0; self.change(s, rebuild: true)
            })
        }

        header(st.bottom == nil ? "Pattern" : (editingBottom ? "Bottom part · pattern" : "Top part · pattern"), key: "Pattern")
        var pats = WashiStyle.patterns.map { k, t in
            tile(WashiStyle.swatch(k, base: part.base, ink: part.ink), on: part.pattern == k, label: t) { [weak self] in self?.changePart { $0.pattern = k } }
        }
        pats.append(tile(UIImage(systemName: "photo"), on: part.pattern == "photo", label: "From a photo") { [weak self] in
            guard let h = self?.host, SamutPlan.ask(.tape) else { return }
            h.pickTapePhoto(onDone: { [weak self] in self?.rebuild() })
        })
        flow(pats, perRow: 5)

        header("Base colour")
        flow(colourRow(part.base) { [weak self] c in self?.changePart { $0.base = c } }, perRow: 9)
        header("Pattern colour")
        flow(colourRow(part.ink) { [weak self] c in self?.changePart { $0.ink = c } }, perRow: 9)

        header("Top edge")
        flow(WashiStyle.edges.map { k, t in tile(edgeImage(k, flip: false), on: st.edgeTop == k, label: t) { [weak self] in self?.changeStyle { $0.edgeTop = k } } }, perRow: 6)
        header("Bottom edge")
        flow(WashiStyle.edges.map { k, t in tile(edgeImage(k, flip: true), on: st.edgeBottom == k, label: t) { [weak self] in self?.changeStyle { $0.edgeBottom = k } } }, perRow: 6)
        header("Ends")
        stack.addArrangedSubview(seg(WashiStyle.endsList.map { $0.1 }, selected: WashiStyle.endsList.firstIndex { $0.0 == st.ends } ?? 0, id: "tape-ends") { [weak self] i in
            self?.changeStyle { $0.ends = WashiStyle.endsList[i].0 }
        })
        header("Width")
        stack.addArrangedSubview(seg(WashiStyle.widths.map { $0.1 }, selected: WashiStyle.widths.firstIndex { abs($0.0 - st.width) < 1 } ?? -1, id: "tape-width") { [weak self] i in
            self?.setWidth(WashiStyle.widths[i].0, final: true, rebuild: true)
        })
        stack.addArrangedSubview(widthRow(st.width))

        header("Opacity")
        stack.addArrangedSubview(opacityRow(st.opacity))

        header("Stickers on the tape")
        let stick = [("none", "None"), ("few", "A few"), ("many", "Many")]
        stack.addArrangedSubview(seg(stick.map { $0.1 }, selected: stick.firstIndex { $0.0 == st.stickers } ?? 0, id: "tape-stickers") { [weak self] i in
            self?.changeStyle { $0.stickers = stick[i].0 }
        })

        var cfg = UIButton.Configuration.filled()
        cfg.title = "Save to My tapes"
        cfg.cornerStyle = .large
        let save = UIButton(configuration: cfg, primaryAction: UIAction { [weak self] _ in
            guard let self = self, SamutPlan.ask(.tape) else { return }
            EditorViewController.myTapes = EditorViewController.myTapes + [self.style.dict]
            self.host?.showToast("Saved to My tapes")
            self.rebuild()
        })
        save.accessibilityIdentifier = "tape-save"
        save.heightAnchor.constraint(equalToConstant: 44).isActive = true
        stack.setCustomSpacing(16, after: stack.arrangedSubviews.last ?? stack)
        stack.addArrangedSubview(save)

        view.layoutIfNeeded()
        scroll.contentOffset.y = min(y, max(0, scroll.contentSize.height - scroll.bounds.height))
    }

    /// your saved tapes as a grid: tap to use, hold to remove
    private func addMyTapes() {
        let mine = EditorViewController.myTapes
        if mine.isEmpty { return }
        header("My tapes · hold to remove")
        let views: [UIView] = mine.enumerated().map { (i: Int, d: [String: Any]) -> UIView in
            let saved = WashiStyle(d)
            let b = UIButton(type: .custom)
            b.setImage(saved.thumb(w: 104, h: 34, seed: "m\(i)"), for: .normal)
            b.imageView?.contentMode = .scaleAspectFit
            b.backgroundColor = .secondarySystemBackground
            b.layer.cornerRadius = 8
            b.accessibilityLabel = "My tape \(i + 1)"
            b.accessibilityIdentifier = "tape-mine-\(i)"
            b.addAction(UIAction { [weak self] _ in self?.use(saved) }, for: .touchUpInside)
            let remove = UIAction(title: "Remove", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                var m = EditorViewController.myTapes
                if m.indices.contains(i) { m.remove(at: i) }
                EditorViewController.myTapes = m
                self?.rebuild()
            }
            // (a menu that isn't the main action opens on a hold)
            b.menu = UIMenu(title: "My tape \(i + 1)", children: [remove])
            b.heightAnchor.constraint(equalToConstant: 44).isActive = true
            return b
        }
        flow(views, perRow: 3)
    }

    private func use(_ s: WashiStyle) {
        if s.bottom == nil { editingBottom = false; host?.washiEditingBottomRaw = false }
        style = s
        host?.applyWashiToSelection(width: true)
        rebuild()
    }

    /// (walkthrough) a part of the panel by its heading: the heading and what is under it, up to the next one
    func part(_ key: String) -> [UIView] {
        let all = stack.arrangedSubviews
        guard let i = all.firstIndex(where: { $0.accessibilityIdentifier == "tape-head-" + key }) else { return [] }
        var out: [UIView] = [all[i]]
        for v in all[(i + 1)...] {
            if v.accessibilityIdentifier?.hasPrefix("tape-head-") == true || v is UIButton { break }
            out.append(v)
        }
        return out
    }

    /// (walkthrough) scrolled so that these parts can be seen together
    func bringPart(_ keys: [String]) {
        view.layoutIfNeeded()
        let r = keys.flatMap { part($0) }.reduce(CGRect.null) { $0.union($1.convert($1.bounds, to: scroll)) }
        guard !r.isNull else { return }
        let far = max(0, scroll.contentSize.height - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: 0, y: min(max(0, r.midY - scroll.bounds.height / 2), far)), animated: true)
    }

    private func header(_ t: String, key: String? = nil) {
        let l = UILabel()
        l.accessibilityIdentifier = "tape-head-" + (key ?? t)
        l.text = t.uppercased()
        l.font = .systemFont(ofSize: 12, weight: .semibold)
        l.textColor = .secondaryLabel
        if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(14, after: last) }
        stack.addArrangedSubview(l)
    }

    private func seg(_ items: [String], selected: Int, id: String, _ f: @escaping (Int) -> Void) -> UISegmentedControl {
        let s = UISegmentedControl(items: items)
        s.selectedSegmentIndex = selected
        s.accessibilityIdentifier = id
        s.addAction(UIAction { a in f((a.sender as? UISegmentedControl)?.selectedSegmentIndex ?? 0) }, for: .valueChanged)
        s.heightAnchor.constraint(equalToConstant: 34).isActive = true
        return s
    }

    private func tile(_ img: UIImage?, on: Bool, label: String, _ f: @escaping () -> Void) -> UIView {
        let b = UIButton(type: .custom)
        b.setImage(img, for: .normal)
        b.imageView?.contentMode = .scaleAspectFit
        b.backgroundColor = .secondarySystemBackground
        b.layer.cornerRadius = 7
        b.layer.borderWidth = on ? 2.5 : 0.5
        b.layer.borderColor = (on ? UIColor.systemBlue : UIColor.separator).cgColor
        b.clipsToBounds = true
        b.accessibilityLabel = label
        if on { b.accessibilityTraits.insert(.selected) }
        b.addAction(UIAction { _ in f() }, for: .touchUpInside)
        b.heightAnchor.constraint(equalToConstant: 38).isActive = true
        return b
    }

    private func flow(_ views: [UIView], perRow: Int) {
        var i = 0
        while i < views.count {
            let row = UIStackView(arrangedSubviews: Array(views[i..<min(views.count, i + perRow)]))
            row.spacing = 7
            row.distribution = .fillEqually
            // keep the last row's items the same size as the others
            for _ in 0..<max(0, perRow - row.arrangedSubviews.count) { row.addArrangedSubview(UIView()) }
            stack.addArrangedSubview(row)
            i += perRow
        }
    }

    private func colourRow(_ current: String, _ set: @escaping (String) -> Void) -> [UIView] {
        let cols = ["#ffffff", "#fff6c9", "#ffe39a", "#f9c6d6", "#e58fb3", "#cfe8ff", "#7cc4e8", "#d9f0cf", "#7bbf6a", "#e6dcff", "#8e7cc3", "#f3efe6", "#c9ccd2", "#e04557", "#f5a623", "#5b6470", "#1f2430"]
        var v: [UIView] = cols.map { c in
            let b = UIButton(type: .custom)
            b.backgroundColor = parseColor(c)
            b.layer.cornerRadius = 15
            b.layer.borderWidth = 0.5
            b.layer.borderColor = UIColor.separator.cgColor
            if c.lowercased() == current.lowercased() {
                b.setImage(UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)), for: .normal)
                b.tintColor = tapeTickDark(c) ? .black : .white
                b.layer.borderWidth = 2.5
                b.layer.borderColor = UIColor.systemBlue.cgColor
            }
            b.accessibilityLabel = "Colour \(c)"
            b.addAction(UIAction { _ in set(c) }, for: .touchUpInside)
            b.heightAnchor.constraint(equalToConstant: 30).isActive = true
            b.widthAnchor.constraint(equalTo: b.heightAnchor).isActive = true
            return b
        }
        let any = UIButton(type: .system)
        any.setImage(UIImage(systemName: "plus.circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22)), for: .normal)
        any.accessibilityLabel = "Any colour"
        any.addAction(UIAction { [weak self] _ in
            let p = UIColorPickerViewController()
            p.selectedColor = parseColor(current)
            p.supportsAlpha = false
            let d = TapeColourDelegate { c in set(c) }
            self?.host?.tapeColourDelegate = d
            p.delegate = d
            self?.present(p, animated: true)
        }, for: .touchUpInside)
        v.append(any)
        return v
    }

    private let widthLabel = UILabel()
    static let maxWidth = 400.0

    /// any width: a slider (2 to 400 pt) with − and + (2 pt at a time)
    private func widthRow(_ value: Double) -> UIView {
        let minus = UIButton(type: .system), plus = UIButton(type: .system)
        let slider = UISlider()
        // a curve, so thin tapes are easy to set and very wide ones still reachable
        slider.minimumValue = 0
        slider.maximumValue = 1
        slider.value = Float(sqrt((value - 2) / (Self.maxWidth - 2)))
        slider.accessibilityIdentifier = "tape-width-slider"
        slider.accessibilityLabel = "Width"
        let toWidth: (Float) -> Double = { v in (2 + Double(v * v) * (Self.maxWidth - 2)).rounded() }
        widthLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        widthLabel.textAlignment = .right
        widthLabel.text = "\(Int(value.rounded())) pt"
        widthLabel.widthAnchor.constraint(equalToConstant: 58).isActive = true
        for (b, sym, d) in [(minus, "minus", -2.0), (plus, "plus", 2.0)] {
            b.setImage(UIImage(systemName: sym, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
            b.backgroundColor = .secondarySystemBackground
            b.layer.cornerRadius = 8
            b.accessibilityLabel = d < 0 ? "Narrower" : "Wider"
            b.widthAnchor.constraint(equalToConstant: 36).isActive = true
            b.heightAnchor.constraint(equalToConstant: 34).isActive = true
            b.addAction(UIAction { [weak self, weak slider] _ in
                guard let self = self else { return }
                let v = min(Self.maxWidth, max(2, self.style.width + d))
                slider?.value = Float(sqrt((v - 2) / (Self.maxWidth - 2)))
                self.setWidth(v, final: true, rebuild: false)
            }, for: .touchUpInside)
        }
        slider.addAction(UIAction { [weak self] a in
            guard let s = a.sender as? UISlider else { return }
            self?.setWidth(toWidth(s.value), final: false, rebuild: false)
        }, for: .valueChanged)
        slider.addAction(UIAction { [weak self] a in
            guard let s = a.sender as? UISlider else { return }
            self?.setWidth(toWidth(s.value), final: true, rebuild: true)
        }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        let row = UIStackView(arrangedSubviews: [minus, slider, plus, widthLabel])
        row.spacing = 10
        row.alignment = .center
        return row
    }

    func setWidth(_ v: Double, final: Bool, rebuild again: Bool) {
        var s = style
        s.width = max(2, min(Self.maxWidth, v))
        widthLabel.text = "\(Int(s.width.rounded())) pt"
        style = s
        refreshPreview()
        if final { host?.applyWashiToSelection(width: true) }
        if again { rebuild() }
    }

    private func opacityRow(_ value: Double) -> UIView {
        let minus = UIButton(type: .system), plus = UIButton(type: .system)
        let slider = UISlider()
        slider.minimumValue = 0.1
        slider.maximumValue = 1
        slider.value = Float(value)
        slider.accessibilityIdentifier = "tape-opacity"
        slider.accessibilityLabel = "Opacity"
        opacityLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        opacityLabel.textAlignment = .right
        opacityLabel.text = "\(Int((value * 100).rounded()))%"
        opacityLabel.widthAnchor.constraint(equalToConstant: 46).isActive = true
        for (b, s, d) in [(minus, "minus", -0.05), (plus, "plus", 0.05)] {
            b.setImage(UIImage(systemName: s, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
            b.backgroundColor = .secondarySystemBackground
            b.layer.cornerRadius = 8
            b.accessibilityLabel = d < 0 ? "Less opaque" : "More opaque"
            b.widthAnchor.constraint(equalToConstant: 36).isActive = true
            b.heightAnchor.constraint(equalToConstant: 34).isActive = true
            b.addAction(UIAction { [weak self, weak slider] _ in
                guard let self = self, let slider = slider else { return }
                let v = min(1, max(0.1, (Double(slider.value) + d) * 20).rounded() / 20)
                slider.value = Float(v)
                self.setOpacity(v, final: true)
            }, for: .touchUpInside)
        }
        // while dragging only the preview changes; on letting go the tapes change too
        slider.addAction(UIAction { [weak self] a in
            guard let s = a.sender as? UISlider else { return }
            self?.setOpacity((Double(s.value) * 20).rounded() / 20, final: false)
        }, for: .valueChanged)
        slider.addAction(UIAction { [weak self] a in
            guard let s = a.sender as? UISlider else { return }
            self?.setOpacity((Double(s.value) * 20).rounded() / 20, final: true)
        }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        let row = UIStackView(arrangedSubviews: [minus, slider, plus, opacityLabel])
        row.spacing = 10
        row.alignment = .center
        return row
    }

    // MARK: changes

    func setOpacity(_ v: Double, final: Bool) {
        var s = style
        s.opacity = max(0.1, min(1, v))
        opacityLabel.text = "\(Int((s.opacity * 100).rounded()))%"
        style = s
        refreshPreview()
        if final { host?.applyWashiToSelection() }
    }

    private func change(_ s: WashiStyle, rebuild again: Bool) {
        style = s
        host?.applyWashiToSelection()
        if again { rebuild() } else { refreshPreview() }
    }
    private func changeStyle(_ f: (inout WashiStyle) -> Void) { var s = style; f(&s); change(s, rebuild: true) }
    private func changePart(_ f: (inout WashiPart) -> Void) {
        var s = style
        if editingBottom, var b = s.bottom { f(&b); s.bottom = b } else { f(&s.top) }
        change(s, rebuild: true)
    }

    static let previewHeight: CGFloat = 80

    private func refreshPreview() {
        let st = style
        // drawn at the size it is shown, at the screen's scale
        let w: CGFloat = view.bounds.width > 100 ? view.bounds.width - 32 : 368
        let box: CGFloat = Self.previewHeight
        let h: CGFloat = CGFloat(min(56, max(14, st.width)))
        let img = st.image(w: w - 24, h: h, seed: "panel", scale: UIScreen.main.scale)
        let f = UIGraphicsImageRendererFormat()
        f.scale = UIScreen.main.scale
        f.preferredRange = .standard
        // see-through shown over faint lines, like on a page
        preview.image = UIGraphicsImageRenderer(size: CGSize(width: w, height: box), format: f).image { _ in
            UIColor.secondarySystemBackground.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: box), cornerRadius: 10).fill()
            UIColor.systemGray3.setStroke()
            for y in stride(from: CGFloat(10), to: box, by: 12) { let p = UIBezierPath(); p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: w, y: y)); p.lineWidth = 0.6; p.stroke() }
            img.draw(in: CGRect(x: 12, y: (box - h) / 2, width: w - 24, height: h), blendMode: .normal, alpha: CGFloat(st.opacity))
        }
        preview.accessibilityLabel = "Tape preview, \(Int((st.opacity * 100).rounded()))% opacity"
    }

    private func edgeImage(_ kind: String, flip: Bool) -> UIImage {
        var s = WashiStyle()
        s.top.pattern = "plain"; s.top.base = "#9fc3e6"; s.ends = "straight"
        if flip { s.edgeBottom = kind } else { s.edgeTop = kind }
        return s.image(w: 54, h: 22, seed: "edge", scale: UIScreen.main.scale)
    }
}


/// a light colour gets a dark tick
private func tapeTickDark(_ hex: String) -> Bool { var w: CGFloat = 0, a: CGFloat = 0; parseColor(hex).getWhite(&w, alpha: &a); return w > 0.7 }
