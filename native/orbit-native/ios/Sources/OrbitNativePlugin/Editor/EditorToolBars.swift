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

    func presentOptionPanel(_ vc: UIViewController, from: UIView) {
        if let p = presentedViewController { p.dismiss(animated: false) }
        vc.modalPresentationStyle = .popover
        vc.popoverPresentationController?.sourceView = from
        vc.popoverPresentationController?.sourceRect = from.bounds
        vc.popoverPresentationController?.permittedArrowDirections = [.up, .down]
        vc.popoverPresentationController?.delegate = OptionPanelPopover.shared
        present(vc, animated: true)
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
            optionStack.addArrangedSubview(tag)
        }
        // kinds, as icons
        let variant = config.text["variant"] as? String ?? "text"
        let kinds: [(String, UIImage?, String?, String)] = [
            ("text", nil, "T", "Text"), ("heading", nil, "H", "Heading"), ("sticky", sym("note.text"), nil, "Sticky note"),
            ("callout", sym("text.bubble"), nil, "Callout"), ("checklist", sym("checklist"), nil, "Checklist"),
        ]
        optionStack.addArrangedSubview(optionGroup(kinds.map { k, img, t, label in
            optionIconButton(img, title: t, font: .systemFont(ofSize: k == "heading" ? 18 : 16, weight: .bold), label: label, on: k == variant) { [weak self] in
                self?.config.text["variant"] = k
                self?.rebuildTools()
            }
        }))
        // font, written in its own font
        let fontKey = config.text["font"] as? String
        var fc = UIButton.Configuration.plain()
        fc.attributedTitle = AttributedString(OrbitFonts.label(fontKey) + " ▾", attributes: AttributeContainer([.font: EditorViewController.uiFont(fontKey, size: 15, bold: false, italic: false)]))
        fc.baseForegroundColor = chromeInk
        fc.background.backgroundColor = chromeInk.withAlphaComponent(0.08)
        fc.background.cornerRadius = 10
        fc.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
        let font = UIButton(configuration: fc)
        font.accessibilityLabel = "Font"
        font.heightAnchor.constraint(equalToConstant: 36).isActive = true
        font.menu = UIMenu(children: EditorViewController.fontNames.map { k, label in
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
        // bold · italic · underline: show which are on
        optionStack.addArrangedSubview(optionGroup([
            optionIconButton(nil, title: "B", font: .systemFont(ofSize: 16, weight: .heavy), label: "Bold", on: shown.bold, width: 36) { [weak self] in self?.setTextOpt("bold", !shown.bold) },
            optionIconButton(nil, title: "I", font: .italicSystemFont(ofSize: 16), label: "Italic", on: shown.italic, width: 36) { [weak self] in self?.setTextOpt("italic", !shown.italic) },
            optionIconButton(sym("underline", 15), label: "Underline", on: shown.underline, width: 36) { [weak self] in self?.setTextOpt("underline", !shown.underline) },
        ]))
        // alignment: three buttons, the one in use lit
        let align = (textView != nil ? editingText.flatMap { model.objects[$0] }?.data["align"] as? String : nil) ?? config.text["align"] as? String ?? "left"
        optionStack.addArrangedSubview(optionGroup([("left", "text.alignleft", "Align left"), ("center", "text.aligncenter", "Centre"), ("right", "text.alignright", "Align right")].map { k, s, label in
            optionIconButton(sym(s, 15), label: label, on: align == k, width: 36) { [weak self] in self?.setTextOpt("align", k) }
        }))
        // lists: bullets or numbers on the lines you're in (Return carries the list on; Return on an empty item ends it)
        optionStack.addArrangedSubview(optionGroup([
            optionIconButton(sym("list.bullet", 15), label: "Bulleted list", on: false, width: 36) { [weak self] in self?.toggleTextList(numbered: false) },
            optionIconButton(sym("list.number", 15), label: "Numbered list", on: false, width: 36) { [weak self] in self?.toggleTextList(numbered: true) },
        ]))
        // colour: one dot, opens the colours
        optionStack.addArrangedSubview(divider())
        optionStack.addArrangedSubview(optionDot(shown.color, label: "Text colour") { [weak self] b in self?.openTextPanel(from: b) })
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
        if kind == "underline" {
            // like the shape options: style, line colour, line width
            optionStack.addArrangedSubview(optionCaption("Style"))
            let style = optionPill(underlineStyle.preview(chromeInk), underlineStyle.title, label: "Underline style") { _ in }
            style.menu = underlineStyleMenu()
            style.showsMenuAsPrimaryAction = true
            optionStack.addArrangedSubview(style)
            optionStack.addArrangedSubview(divider())
            let stroke = (config.shape["stroke"] as? String ?? "#1d1d1f").lowercased()
            optionStack.addArrangedSubview(optionCaption("Line"))
            optionStack.addArrangedSubview(optionDot(stroke, label: "Line colour") { [weak self] b in self?.openShapePanel(from: b) })
            let sw = num(config.shape["strokeWidth"], 2)
            optionStack.addArrangedSubview(optionPill(widthImage(sw), "\(Int(sw))", label: "Line width \(Int(sw))") { [weak self] b in self?.openShapePanel(from: b) })
            optionStack.addArrangedSubview(hint("Drag under words"))
            return
        }
        let kinds: [(String, String, String)] = [("rect", "rectangle", "Rectangle"), ("rounded", "app", "Rounded rectangle"), ("ellipse", "oval", "Oval"),
                                                 ("triangle", "triangle", "Triangle"), ("star", "star", "Star"), ("bubble", "bubble.left", "Speech bubble"), ("line", "line.diagonal", "Line"), ("arrow", "arrow.up.right", "Arrow"),
                                                 ("tape", "rectangle.dashed", "Study tape")]
        optionStack.addArrangedSubview(optionGroup(kinds.map { k, s, label in
            optionIconButton(sym(s), label: label, on: k == kind) { [weak self] in self?.setShapeOpt("kind", k) }
        }))
        optionStack.addArrangedSubview(divider())
        let stroke = (config.shape["stroke"] as? String ?? "#1d1d1f").lowercased()
        let isLine = kind == "line" || kind == "arrow"
        optionStack.addArrangedSubview(optionCaption(kind == "tape" ? "Colour" : "Line"))
        optionStack.addArrangedSubview(optionDot(stroke, label: "Line colour") { [weak self] b in self?.openShapePanel(from: b) })
        if !isLine && kind != "tape" {
            let fill = config.shape["fill"] as? String ?? ""
            optionStack.addArrangedSubview(optionCaption("Fill"))
            let dot = optionDot(fill.isEmpty ? stroke : String(fill.prefix(7)), label: "Fill", light: fill.count > 7) { [weak self] b in self?.openShapePanel(from: b) }
            if fill.isEmpty {
                dot.backgroundColor = .clear
                dot.layer.borderColor = chromeInk.withAlphaComponent(0.45).cgColor
                dot.setImage(sym("slash.circle", 14), for: .normal)
                dot.tintColor = chromeInk.withAlphaComponent(0.6)
            }
            optionStack.addArrangedSubview(dot)
        }
        if kind == "tape" {
            // every tape on this page at once: hide the answers again, or show them all
            optionStack.addArrangedSubview(divider())
            optionStack.addArrangedSubview(optionPill(UIImage(systemName: "eye.slash"), "Cover all", label: "Cover all tape on this page") { [weak self] _ in self?.setAllTape(revealed: false) })
            optionStack.addArrangedSubview(optionPill(UIImage(systemName: "eye"), "Reveal all", label: "Reveal all tape on this page") { [weak self] _ in self?.setAllTape(revealed: true) })
            return
        }
        optionStack.addArrangedSubview(divider())
        let sw = num(config.shape["strokeWidth"], 2)
        optionStack.addArrangedSubview(optionPill(widthImage(sw), "\(Int(sw))", label: "Line width \(Int(sw))") { [weak self] b in self?.openShapePanel(from: b) })
        if kind == "rect" {
            let r = num(config.shape["radius"], 6)
            optionStack.addArrangedSubview(optionPill(sym("square.dashed", 15), r >= 999 ? "Round" : r == 0 ? "Square" : "\(Int(r))", label: "Corners") { [weak self] b in self?.openShapePanel(from: b) })
        }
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

/// the panel opened from a value on the text / shapes bar: sections of sizes, colours and line choices
final class OptionPanel: UIViewController, UIColorPickerViewControllerDelegate {
    private let stack = UIStackView()
    private var colourDone: ((String) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
        ])
        stack.widthAnchor.constraint(equalToConstant: 300).isActive = true
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let h = stack.systemLayoutSizeFitting(CGSize(width: 300, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        let want = CGSize(width: 332, height: h + 30)
        if preferredContentSize != want { preferredContentSize = want }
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

    func addSlider(value: Double, range: ClosedRange<Double>, _ changed: @escaping (Double) -> Void) {
        let row = UIStackView()
        row.spacing = 10
        row.alignment = .center
        let s = UISlider()
        s.minimumValue = Float(range.lowerBound)
        s.maximumValue = Float(range.upperBound)
        s.value = Float(value)
        let l = UILabel()
        l.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        l.text = "\(Int(value))"
        l.widthAnchor.constraint(equalToConstant: 34).isActive = true
        s.addAction(UIAction { _ in l.text = "\(Int(s.value.rounded()))" }, for: .valueChanged)
        // the text changes once the finger lets go (no new layout on every step)
        s.addAction(UIAction { _ in changed(Double(s.value.rounded())) }, for: [.touchUpInside, .touchUpOutside])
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
