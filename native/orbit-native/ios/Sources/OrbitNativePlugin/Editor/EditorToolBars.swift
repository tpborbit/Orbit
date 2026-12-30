import UIKit

/// The text and shapes tools' options (redesigned): kinds as icons, buttons that show what's on, and one panel
/// for size / colours / line that opens from the value it changes.
extension EditorViewController {

    // MARK: small parts

    func optionIconButton(_ image: UIImage?, title: String? = nil, font: UIFont? = nil, label: String, on: Bool, width: CGFloat = 40, _ action: @escaping () -> Void) -> UIButton {
        var c = UIButton.Configuration.plain()
        c.image = image
        if let t = title {
            c.attributedTitle = AttributedString(t, attributes: AttributeContainer([.font: font ?? UIFont.systemFont(ofSize: 16, weight: .semibold)]))
        }
        c.baseForegroundColor = chromeInk
        c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
        c.background.backgroundColor = on ? accentSoft : .clear
        c.background.cornerRadius = 10
        let b = UIButton(configuration: c)
        b.accessibilityLabel = label
        b.accessibilityTraits = on ? [.button, .selected] : .button
        b.widthAnchor.constraint(equalToConstant: width).isActive = true
        b.heightAnchor.constraint(equalToConstant: 36).isActive = true
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return b
    }

    func optionGroup(_ views: [UIView]) -> UIView {
        let s = UIStackView(arrangedSubviews: views)
        s.spacing = 2
        s.alignment = .center
        s.layoutMargins = UIEdgeInsets(top: 2, left: 2, bottom: 2, right: 2)
        s.isLayoutMarginsRelativeArrangement = true
        s.backgroundColor = chromeInk.withAlphaComponent(0.08)
        s.layer.cornerRadius = 12
        return s
    }

    func optionDot(_ hex: String, label: String, light: Bool = false, _ action: @escaping (UIButton) -> Void) -> UIButton {
        let b = UIButton(type: .custom)
        b.backgroundColor = light ? Invert.show(hex, config.invert).withAlphaComponent(0.25) : Invert.show(hex, config.invert)
        b.layer.cornerRadius = 14
        b.layer.borderWidth = 2.5
        b.layer.borderColor = (light ? Invert.show(hex, config.invert) : chromeInk.withAlphaComponent(0.85)).cgColor
        b.widthAnchor.constraint(equalToConstant: 28).isActive = true
        b.heightAnchor.constraint(equalToConstant: 28).isActive = true
        b.accessibilityLabel = label
        b.addAction(UIAction { _ in action(b) }, for: .touchUpInside)
        return b
    }

    func optionCaption(_ t: String) -> UILabel {
        let l = UILabel()
        l.text = t
        l.font = .systemFont(ofSize: 12, weight: .medium)
        l.textColor = chromeInk.withAlphaComponent(0.7)
        return l
    }

    func optionPill(_ image: UIImage?, _ title: String, label: String, _ action: @escaping (UIButton) -> Void) -> UIButton {
        var c = UIButton.Configuration.plain()
        c.image = image
        c.imagePadding = 6
        c.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium)]))
        c.baseForegroundColor = chromeInk
        c.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
        c.background.backgroundColor = chromeInk.withAlphaComponent(0.08)
        c.background.cornerRadius = 10
        let b = UIButton(configuration: c)
        b.accessibilityLabel = label
        b.heightAnchor.constraint(equalToConstant: 36).isActive = true
        b.addAction(UIAction { _ in action(b) }, for: .touchUpInside)
        return b
    }

    func sym(_ name: String, _ size: CGFloat = 17) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .medium))
    }

    /// a line of the chosen width, for the width button
    func widthImage(_ w: Double) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 24, height: 14)).image { _ in
            let h = CGFloat(min(8, max(1, w)))
            UIColor.white.setFill()
            UIBezierPath(roundedRect: CGRect(x: 1, y: 7 - h / 2, width: 22, height: h), cornerRadius: h / 2).fill()
        }.withRenderingMode(.alwaysTemplate)
    }

    func presentOptionPanel(_ vc: UIViewController, from: UIView?) {
        if let p = presentedViewController { p.dismiss(animated: false) }
        // pinned to the spot on screen (the bar is rebuilt while it's open), and the bar catches up when it closes
        popover(vc, from: from) { [weak self] in self?.rebuildTools() }
    }

    // MARK: text

    func buildTextOptions() {
        let shown = shownTextStyle()
        // while typing: which the bar changes, the selected words or the whole box
        if textView != nil {
            let tag = UILabel()
            tag.text = textHasSelection ? "  Selection  " : "  Whole box  "
            tag.font = .systemFont(ofSize: 11, weight: .semibold)
            tag.textColor = textHasSelection ? .white : chromeInk
            tag.backgroundColor = textHasSelection ? UIColor(red: 0.184, green: 0.549, blue: 1, alpha: 1) : chromeInk.withAlphaComponent(0.12)
            tag.layer.cornerRadius = 8
            tag.layer.masksToBounds = true
            tag.heightAnchor.constraint(equalToConstant: 24).isActive = true
            tag.tag = 7702
            optionStack.addArrangedSubview(tag)
        }
        // font, written in its own font (favourites at the top of its menu)
        let fontKey = config.text["font"] as? String
        var fc = UIButton.Configuration.plain()
        fc.attributedTitle = AttributedString(OrbitFonts.label(fontKey) + " ▾", attributes: AttributeContainer([.font: EditorViewController.uiFont(fontKey, size: 15, bold: false, italic: false)]))
        fc.baseForegroundColor = chromeInk
        fc.background.backgroundColor = chromeInk.withAlphaComponent(0.08)
        fc.background.cornerRadius = 10
        fc.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
        fc.titleLineBreakMode = .byTruncatingTail
        let font = UIButton(configuration: fc)
        font.accessibilityLabel = "Font"
        font.heightAnchor.constraint(equalToConstant: 36).isActive = true
        font.widthAnchor.constraint(lessThanOrEqualToConstant: 120).isActive = true
        font.menu = UIMenu(children: [textFavouritesMenu()] + EditorViewController.fontNames.map { k, label in
            UIAction(title: label, state: k == (fontKey ?? "sans") ? .on : .off) { [weak self] _ in self?.setTextOpt("font", k) }
        } + [UIMenu(options: .displayInline, children: [UIAction(title: "More fonts…", image: UIImage(systemName: "textformat")) { [weak self] _ in
            guard let self = self else { return }
            self.openFontPicker(current: self.config.text["font"] as? String) { [weak self] k in self?.setTextOpt("font", k) }
        }])])
        font.showsMenuAsPrimaryAction = true
        optionStack.addArrangedSubview(font)
        // size: − n +, the number opens sizes and a slider
        let size = shown.size
        let minus = optionIconButton(sym("minus"), label: "Smaller text", on: false, width: 34) { [weak self] in self?.setTextOpt("fontSize", max(8, size - 2)) }
        let plus = optionIconButton(sym("plus"), label: "Bigger text", on: false, width: 34) { [weak self] in self?.setTextOpt("fontSize", min(200, size + 2)) }
        var nc = UIButton.Configuration.plain()
        nc.attributedTitle = AttributedString(size == size.rounded() ? "\(Int(size))" : String(format: "%.1f", size), attributes: AttributeContainer([.font: UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)]))
        nc.baseForegroundColor = chromeInk
        nc.background.backgroundColor = chromeInk.withAlphaComponent(0.1)
        nc.background.cornerRadius = 9
        nc.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6)
        let num = UIButton(configuration: nc)
        num.accessibilityLabel = "Text size \(Int(size)), sizes and colours"
        num.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        num.heightAnchor.constraint(equalToConstant: 36).isActive = true
        num.addAction(UIAction { [weak self, weak num] _ in if let n = num { self?.openTextPanel(from: n) } }, for: .touchUpInside)
        optionStack.addArrangedSubview(optionGroup([minus, num, plus]))
        // colour: one dot, opens the colours
        optionStack.addArrangedSubview(optionDot(shown.color, label: "Text colour") { [weak self] b in self?.openTextPanel(from: b) })
        // bold · italic · underline: show which are on (when there's no room they're in ⋯)
        do {
            let biu = optionGroup([
                optionIconButton(nil, title: "B", font: .systemFont(ofSize: 16, weight: .heavy), label: "Bold", on: shown.bold, width: 36) { [weak self] in self?.setTextOpt("bold", !shown.bold) },
                optionIconButton(nil, title: "I", font: .italicSystemFont(ofSize: 16), label: "Italic", on: shown.italic, width: 36) { [weak self] in self?.setTextOpt("italic", !shown.italic) },
                optionIconButton(sym("underline", 15), label: "Underline", on: shown.underline, width: 36) { [weak self] in self?.setTextOpt("underline", !shown.underline) },
            ])
            biu.tag = 7701
            optionStack.addArrangedSubview(biu)
        }
        // while typing: the strip of symbols (x², α, →…)
        if textView != nil {
            let symbols = optionIconButton(nil, title: "x²", font: .systemFont(ofSize: 16, weight: .medium), label: "Symbols", on: symbolStrip != nil, width: 38) { [weak self] in self?.toggleSymbols() }
            symbols.accessibilityIdentifier = "text-symbols"
            optionStack.addArrangedSubview(symbols)
        }
        // everything else: the Text tool's panel (also: tap Text again)
        optionStack.addArrangedSubview(moreButton("Text options") { [weak self] b in self?.openTextToolPanel(from: b) })
        foldOptionsToFit()
    }

    func openTextPanel(from: UIView) {
        let s = shownTextStyle()
        let p = OptionPanel()
        p.addSection("Size")
        let sizes: [(String, Double)] = [("S 14", 14), ("M 20", 20), ("L 28", 28), ("XL 40", 40)]
        p.addSegments(sizes.map { $0.0 }, selected: sizes.firstIndex { abs($0.1 - s.size) < 0.5 }) { [weak self] i in self?.setTextOpt("fontSize", sizes[i].1) }
        p.addSlider(value: s.size, range: 8...120) { [weak self] v in self?.setTextOpt("fontSize", v.rounded()) }
        p.addSection("Colour")
        p.addColours(config.inkPalette, selected: s.color, invert: config.invert) { [weak self] c in self?.setTextOpt("color", c) }
        presentOptionPanel(p, from: from)
    }

    // MARK: shapes

    func buildShapeOptions() {
        let kind = config.shape["kind"] as? String ?? "rect"
        if kind == "tape" || kind == "washi" { buildTapeOptions(); return }
        if kind == "underline" {
            // like the shape options: style, line colour, line width
            optionStack.addArrangedSubview(optionCaption("Style"))
            let style = optionPill(underlineStyle.preview(chromeInk).withRenderingMode(.alwaysTemplate), underlineStyle.title, label: "Underline style") { [weak self] b in
                self?.openUnderlinePanel(from: b, forSelection: false)
            }
            style.accessibilityIdentifier = "underline-style"
            optionStack.addArrangedSubview(style)
            optionStack.addArrangedSubview(divider())
            let stroke = (config.shape["stroke"] as? String ?? "#1d1d1f").lowercased()
            optionStack.addArrangedSubview(optionCaption("Line"))
            optionStack.addArrangedSubview(optionDot(stroke, label: "Line colour") { [weak self] b in self?.openShapePanel(from: b) })
            optionStack.addArrangedSubview(divider())
            underlineSizeButtons().forEach { optionStack.addArrangedSubview($0) }
            optionStack.addArrangedSubview(divider())
            optionStack.addArrangedSubview(hint("Drag under words"))
            return
        }
        let isLine = kind == "line" || kind == "arrow"
        // the shape in use; tap it for all of them
        let current = EditorViewController.shapeKinds.first { $0.0 == kind } ?? EditorViewController.shapeKinds[0]
        let pick = optionPill(sym(current.1), "▾", label: "Shape: \(current.2)") { _ in }
        pick.accessibilityIdentifier = "shape-kind"
        let items = EditorViewController.shapeKinds.map { k, s, label in
            UIAction(title: label, image: sym(s), state: k == kind ? .on : .off) { [weak self] _ in self?.setShapeOpt("kind", k) }
        }
        if #available(iOS 16.0, *) {
            pick.menu = UIMenu(title: "Shape", options: .displayInline, preferredElementSize: .small, children: items)
        } else {
            pick.menu = UIMenu(title: "Shape", children: items)
        }
        pick.showsMenuAsPrimaryAction = true
        optionStack.addArrangedSubview(pick)
        optionStack.addArrangedSubview(divider())
        let stroke = (config.shape["stroke"] as? String ?? "#1d1d1f").lowercased()
        optionStack.addArrangedSubview(optionDot(stroke, label: "Line colour") { [weak self] b in self?.openShapePanel(from: b) })
        if !isLine {
            let fill = config.shape["fill"] as? String ?? ""
            let dot = optionDot(fill.isEmpty ? stroke : String(fill.prefix(7)), label: "Fill", light: fill.count > 7) { [weak self] b in self?.openShapePanel(from: b) }
            if fill.isEmpty {
                dot.backgroundColor = .clear
                dot.layer.borderColor = chromeInk.withAlphaComponent(0.45).cgColor
                dot.setImage(sym("slash.circle", 14), for: .normal)
                dot.tintColor = chromeInk.withAlphaComponent(0.6)
            }
            dot.tag = 7701
            optionStack.addArrangedSubview(dot)
        }
        optionStack.addArrangedSubview(divider())
        // three line sizes, like the pen; tap the one in use to change it
        let sizes = shapeLineSizes
        let sw = num(config.shape["strokeWidth"], 2)
        let on = sizes.firstIndex { abs($0 - sw) < 0.01 }
        sizeDots(sizes.map { min(22, max(3, CGFloat($0) * 2.4)) }, selected: on, colour: Invert.show(stroke, config.invert), id: "shape-size") { [weak self] i, active, b in
            guard let self = self else { return }
            if active { self.openShapeSizeEditor(slot: i, from: b) } else { self.setShapeOpt("strokeWidth", sizes[i]) }
        }.forEach { optionStack.addArrangedSubview($0) }
        optionStack.addArrangedSubview(moreButton("Shape options") { [weak self] b in self?.openShapeToolPanel(from: b) })
        foldOptionsToFit()
    }

    func openShapePanel(from: UIView) {
        let kind = config.shape["kind"] as? String ?? "rect"
        let isLine = kind == "line" || kind == "arrow" || kind == "underline"
        let stroke = (config.shape["stroke"] as? String ?? "#1d1d1f").lowercased()
        let fill = config.shape["fill"] as? String ?? ""
        let p = OptionPanel()
        p.addSection(kind == "tape" ? "Colour" : "Line colour")
        p.addColours(config.inkPalette, selected: stroke, invert: config.invert) { [weak self] c in
            guard let self = self else { return }
            // the fill keeps its kind (light / solid) in the new colour
            let f = self.config.shape["fill"] as? String ?? ""
            if !f.isEmpty { self.config.shape["fill"] = f.count > 7 ? c + "33" : c }
            self.setShapeOpt("stroke", c)
        }
        if kind == "tape" { presentOptionPanel(p, from: from); return }
        if !isLine {
            p.addSection("Fill")
            p.addSegments(["None", "Light", "Solid"], selected: fill.isEmpty ? 0 : fill.count > 7 ? 1 : 2) { [weak self] i in
                guard let self = self else { return }
                let c = self.config.shape["stroke"] as? String ?? "#1d1d1f"
                self.setShapeOpt("fill", i == 0 ? "" : i == 1 ? c + "33" : c)
            }
        }
        p.addSection("Line")
        let widths: [Double] = [1, 2, 4, 8]
        let sw = num(config.shape["strokeWidth"], 2)
        p.addSegments(widths.map { "\(Int($0))" }, selected: widths.firstIndex { abs($0 - sw) < 0.01 }) { [weak self] i in self?.setShapeOpt("strokeWidth", widths[i]) }
        let styles = ["solid", "dashed", "dotted"]
        if kind != "underline" { p.addSegments(["Solid", "Dashed", "Dotted"], selected: styles.firstIndex(of: config.shape["lineStyle"] as? String ?? "solid")) { [weak self] i in self?.setShapeOpt("lineStyle", styles[i]) } }
        if kind == "rect" {
            p.addSection("Corners")
            let radii: [Double] = [0, 6, 12, 20, 999]
            let r = num(config.shape["radius"], 6)
            p.addSegments(["Square", "6", "12", "20", "Round"], selected: radii.firstIndex { abs($0 - r) < 0.5 }) { [weak self] i in self?.setShapeOpt("radius", radii[i]) }
        }
        presentOptionPanel(p, from: from)
    }

    /// line style chosen for new shapes (dash / dotted in the item's data)
    func applyLineStyle(_ data: inout [String: Any]) {
        switch config.shape["lineStyle"] as? String {
        case "dashed": data["dash"] = true
        case "dotted": data["dotted"] = true
        default: break
        }
    }
}

/// popovers stay popovers on iPad and in split view
final class OptionPanelPopover: NSObject, UIPopoverPresentationControllerDelegate {
    static let shared = OptionPanelPopover()
    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }
}

/// the panel opened from a value on a tool's bar, or by tapping the tool again: sections of sizes, colours and
/// choices. It scrolls when it's taller than the screen and opens where you left it (per tool).
class OptionPanel: UIViewController, UIColorPickerViewControllerDelegate {
    let stack = UIStackView()
    let scroller = UIScrollView()
    /// the width of its rows
    var panelWidth: CGFloat { 300 }
    private var colourDone: ((String) -> Void)?
    /// where its scroll is kept between openings ("eraser", "laser", "text", "shapes")
    var memoryKey: String?
    private var restored = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroller.translatesAutoresizingMaskIntoConstraints = false
        scroller.alwaysBounceVertical = false
        view.addSubview(scroller)
        scroller.addSubview(stack)
        NSLayoutConstraint.activate([
            scroller.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroller.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroller.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), scroller.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroller.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroller.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: scroller.contentLayoutGuide.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: scroller.contentLayoutGuide.bottomAnchor, constant: -16),
            stack.widthAnchor.constraint(equalToConstant: panelWidth),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let h = stack.systemLayoutSizeFitting(CGSize(width: panelWidth, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        let want = CGSize(width: panelWidth + 32, height: min(640, h + 30))
        if preferredContentSize != want { preferredContentSize = want }
        if !restored, let k = memoryKey, scroller.contentSize.height > scroller.bounds.height + 1 {
            restored = true
            let y = CGFloat(UserDefaults.standard.double(forKey: "orbit-panel-scroll-" + k))
            scroller.contentOffset.y = min(max(0, y), scroller.contentSize.height - scroller.bounds.height)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let k = memoryKey { UserDefaults.standard.set(Double(scroller.contentOffset.y), forKey: "orbit-panel-scroll-" + k) }
    }

    /// any row
    func add(_ v: UIView) { pending(v) }

    /// a short grey line under a section
    func addNote(_ t: String) {
        let l = UILabel()
        l.text = t
        l.font = .systemFont(ofSize: 12)
        l.textColor = .secondaryLabel
        l.numberOfLines = 0
        pending(l)
    }

    /// on / off with its words
    func addToggle(_ title: String, on: Bool, _ changed: @escaping (Bool) -> Void) {
        let row = UIStackView()
        row.alignment = .center
        let l = UILabel()
        l.text = title
        l.font = .systemFont(ofSize: 15)
        l.numberOfLines = 0
        let sw = UISwitch()
        sw.isOn = on
        sw.accessibilityLabel = title
        sw.addAction(UIAction { _ in changed(sw.isOn) }, for: .valueChanged)
        row.addArrangedSubview(l)
        row.addArrangedSubview(sw)
        pending(row)
    }

    /// choices as tiles (a picture and / or words), several to a row; the one in use is lit.
    /// `multi`: each tile turns on and off by itself (B / I / U)
    @discardableResult
    func addTiles(_ items: [(UIImage?, String?)], selected: Set<Int>, perRow: Int, height: CGFloat = 44, multi: Bool = false, ids: [String]? = nil, _ changed: @escaping (Int, Bool) -> Void) -> [UIButton] {
        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 6
        var buttons: [UIButton] = []
        var on = selected
        func paint() {
            for (i, b) in buttons.enumerated() {
                let lit = on.contains(i)
                b.configuration?.background.backgroundColor = lit ? UIColor.tintColor.withAlphaComponent(0.18) : UIColor.secondarySystemFill
                b.configuration?.background.strokeColor = lit ? UIColor.tintColor : .clear
                b.configuration?.background.strokeWidth = lit ? 1.5 : 0
                b.accessibilityTraits = lit ? [.button, .selected] : .button
            }
        }
        var row: UIStackView?
        for (i, it) in items.enumerated() {
            if i % perRow == 0 {
                let r = UIStackView()
                r.spacing = 6
                r.distribution = .fillEqually
                rows.addArrangedSubview(r)
                row = r
            }
            var c = UIButton.Configuration.plain()
            c.image = it.0
            if let t = it.1 {
                c.attributedTitle = AttributedString(t, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 13, weight: .medium)]))
                c.titleLineBreakMode = .byTruncatingTail
            }
            c.imagePlacement = height > 50 ? .top : .leading
            c.imagePadding = 5
            c.baseForegroundColor = .label
            c.background.cornerRadius = 10
            c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
            let b = UIButton(configuration: c)
            // one word never breaks in two ("Highlight-er"): a little smaller instead
            b.titleLabel?.numberOfLines = 1
            b.titleLabel?.adjustsFontSizeToFitWidth = true
            b.titleLabel?.minimumScaleFactor = 0.7
            b.accessibilityLabel = it.1
            if let ids = ids, ids.indices.contains(i) { b.accessibilityIdentifier = ids[i] }
            b.heightAnchor.constraint(equalToConstant: height).isActive = true
            b.addAction(UIAction { _ in
                if multi { if on.contains(i) { on.remove(i) } else { on.insert(i) } } else { on = [i] }
                paint()
                changed(i, on.contains(i))
            }, for: .touchUpInside)
            buttons.append(b)
            row?.addArrangedSubview(b)
        }
        // a short last row keeps its tiles the same width as the rows above
        if let r = row, items.count % perRow != 0 { for _ in 0..<(perRow - items.count % perRow) { r.addArrangedSubview(UIView()) } }
        loadViewIfNeeded()
        paint()
        pending(rows)
        return buttons
    }

    private func pending(_ v: UIView) {
        loadViewIfNeeded()
        stack.addArrangedSubview(v)
    }

    func addSection(_ t: String) {
        let l = UILabel()
        l.text = t.uppercased()
        l.font = .systemFont(ofSize: 12, weight: .semibold)
        l.textColor = .secondaryLabel
        loadViewIfNeeded()
        if !stack.arrangedSubviews.isEmpty { stack.setCustomSpacing(16, after: stack.arrangedSubviews.last!) }
        pending(l)
    }

    func addSegments(_ items: [String], selected: Int?, _ changed: @escaping (Int) -> Void) {
        let s = UISegmentedControl(items: items)
        s.selectedSegmentIndex = selected ?? UISegmentedControl.noSegment
        s.addAction(UIAction { _ in changed(s.selectedSegmentIndex) }, for: .valueChanged)
        s.heightAnchor.constraint(equalToConstant: 34).isActive = true
        pending(s)
    }

    func addSlider(value: Double, range: ClosedRange<Double>, format: ((Double) -> String)? = nil, step: Double = 1, live: Bool = false, _ changed: @escaping (Double) -> Void) {
        let row = UIStackView()
        row.spacing = 10
        row.alignment = .center
        let s = UISlider()
        s.minimumValue = Float(range.lowerBound)
        s.maximumValue = Float(range.upperBound)
        s.value = Float(value)
        let l = UILabel()
        l.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        let show = format ?? { "\(Int($0))" }
        let snap = { (v: Float) -> Double in (Double(v) / step).rounded() * step }
        l.text = show(value)
        l.textAlignment = .right
        l.widthAnchor.constraint(equalToConstant: format == nil ? 34 : 52).isActive = true
        s.addAction(UIAction { _ in l.text = show(snap(s.value)); if live { changed(snap(s.value)) } }, for: .valueChanged)
        // the text changes once the finger lets go (no new layout on every step)
        s.addAction(UIAction { _ in changed(snap(s.value)) }, for: [.touchUpInside, .touchUpOutside])
        row.addArrangedSubview(s)
        row.addArrangedSubview(l)
        pending(row)
    }

    func addColours(_ palette: [String], selected: String, invert: Bool, _ picked: @escaping (String) -> Void) {
        let row = UIStackView()
        row.spacing = 10
        row.alignment = .center
        row.layoutMargins = UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        row.isLayoutMarginsRelativeArrangement = true
        row.backgroundColor = UIColor(white: 0.13, alpha: 1)
        row.layer.cornerRadius = 12
        var dots: [UIButton] = []
        for c in palette.prefix(7) {
            let b = UIButton(type: .custom)
            b.backgroundColor = Invert.show(c, invert)
            b.layer.cornerRadius = 14
            let on = c.lowercased() == selected.lowercased()
            b.layer.borderWidth = on ? 3 : 1.5
            b.layer.borderColor = (on ? UIColor(red: 0.941, green: 0.925, blue: 0.894, alpha: 1) : UIColor(white: 1, alpha: 0.25)).cgColor
            b.widthAnchor.constraint(equalToConstant: 28).isActive = true
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
            b.accessibilityLabel = "Colour \(c)"
            b.addAction(UIAction { _ in
                dots.forEach { $0.layer.borderWidth = 1.5; $0.layer.borderColor = UIColor(white: 1, alpha: 0.25).cgColor }
                b.layer.borderWidth = 3
                b.layer.borderColor = UIColor(red: 0.941, green: 0.925, blue: 0.894, alpha: 1).cgColor
                picked(c)
            }, for: .touchUpInside)
            dots.append(b)
            row.addArrangedSubview(b)
        }
        // your own colour
        let more = UIButton(type: .custom)
        more.setImage(UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)), for: .normal)
        more.tintColor = .white
        more.layer.cornerRadius = 14
        more.layer.masksToBounds = true
        let g = CAGradientLayer()
        g.type = .conic
        g.colors = [UIColor.systemRed, .systemYellow, .systemGreen, .systemTeal, .systemPurple, .systemRed].map { $0.cgColor }
        g.startPoint = CGPoint(x: 0.5, y: 0.5)
        g.endPoint = CGPoint(x: 0.5, y: 0)
        g.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
        more.layer.insertSublayer(g, at: 0)
        more.widthAnchor.constraint(equalToConstant: 28).isActive = true
        more.heightAnchor.constraint(equalToConstant: 28).isActive = true
        more.accessibilityLabel = "Your own colour"
        more.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            let cp = UIColorPickerViewController()
            cp.selectedColor = parseColor(selected)
            cp.supportsAlpha = false
            cp.delegate = self
            self.colourDone = picked
            self.present(cp, animated: true)
        }, for: .touchUpInside)
        row.addArrangedSubview(more)
        row.addArrangedSubview(UIView())
        pending(row)
    }

    func colorPickerViewControllerDidFinish(_ vc: UIColorPickerViewController) {
        colourDone?(vc.selectedColor.hex)
    }
}
