import UIKit

// MARK: Text favourites, like the pen's: a text style (font, size, colour, bold, italic, kind) saved and back in one tap.
// The Text tool tapped again opens them; the font menu on the bar shows them at the top. A selected text box (also
// one made from handwriting) takes the favourite too.

extension EditorViewController {
    static let textFavKeys = ["font", "fontSize", "color", "bold", "italic", "underline", "variant"]

    static var textFavourites: [[String: Any]] {
        get { UserDefaults.standard.array(forKey: "orbit-text-favs") as? [[String: Any]] ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(8)), forKey: "orbit-text-favs") }
    }

    /// the Text tool's style now, as a favourite
    func currentTextFavourite() -> [String: Any] {
        var f: [String: Any] = ["fontSize": num(config.text["fontSize"], 20), "color": config.text["color"] as? String ?? "#1d1d1f",
                                "variant": config.text["variant"] as? String ?? "text"]
        if let font = config.text["font"] as? String { f["font"] = font }
        for k in ["bold", "italic", "underline"] where config.text[k] as? Bool == true { f[k] = true }
        return f
    }

    /// its name: yours, or its kind / font and size ("Title 32", "Serif 20")
    static func textFavName(_ f: [String: Any]) -> String {
        if let n = f["name"] as? String, !n.isEmpty { return n }
        let kind = ["heading": "Title", "sticky": "Note", "callout": "Callout", "checklist": "Checklist"][f["variant"] as? String ?? ""]
        let font = f["font"] as? String ?? "sans"
        return "\(kind ?? (font == "sans" ? "Text" : OrbitFonts.label(font))) \(Int(num(f["fontSize"], 20)))"
    }

    /// use a favourite: the Text tool takes it, and so do selected (or the typed-in) text boxes
    func applyTextFavourite(_ f: [String: Any]) {
        for k in EditorViewController.textFavKeys {
            let v: Any
            switch k {
            case "bold", "italic", "underline": v = f[k] as? Bool ?? false
            case "font": guard let s = f[k] as? String else { config.text.removeValue(forKey: "font"); continue }; v = s
            default: guard let x = f[k] else { continue }; v = x
            }
            // the kind is a Text tool choice; the rest also reach a selected box
            if k == "variant" { config.text[k] = v } else { setTextOpt(k, v) }
        }
        rebuildTools()
    }

    /// "Aa" (or "H" for a heading) drawn in the favourite's font and colour
    static func textFavImage(_ f: [String: Any], size: CGFloat = 40, dark: Bool) -> UIImage {
        let heading = f["variant"] as? String == "heading"
        let font = uiFont(f["font"] as? String, size: size * 0.42, bold: (f["bold"] as? Bool ?? false) || heading, italic: f["italic"] as? Bool ?? false)
        let col = parseColor(f["color"] as? String ?? "#1d1d1f")
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
            (dark ? UIColor(white: 0.22, alpha: 1) : UIColor(white: 0.92, alpha: 1)).setFill()
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: size, height: size)).fill()
            // a very dark colour on the dark circle (or a very light one on the light) gets a faint ring to stay visible
            let s = (heading ? "H" : "Aa") as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: col]
            let sz = s.size(withAttributes: attrs)
            s.draw(at: CGPoint(x: (size - sz.width) / 2, y: (size - sz.height) / 2), withAttributes: attrs)
        }.withRenderingMode(.alwaysOriginal)
    }

    /// the favourites at the top of the font menu
    func textFavouritesMenu() -> UIMenu {
        let favs = EditorViewController.textFavourites
        var items: [UIMenuElement] = favs.map { f in
            let name = OrbitFonts.label(f["font"] as? String)
            return UIAction(title: "\(name) · \(Int(num(f["fontSize"], 20)))", image: EditorViewController.textFavImage(f, size: 30, dark: config.darkUI)) { [weak self] _ in self?.applyTextFavourite(f) }
        }
        if favs.count < 8 {
            items.append(UIAction(title: "Save this text style", image: UIImage(systemName: "plus")) { [weak self] _ in self?.saveTextFavourite() })
        }
        return UIMenu(title: "Favourites", options: .displayInline, children: items)
    }

    func saveTextFavourite() {
        var all = EditorViewController.textFavourites
        guard all.count < 8 else { showToast("Up to 8 saved styles · hold one to remove it"); return }
        all.append(currentTextFavourite())
        EditorViewController.textFavourites = all
        showToast("Style saved")
        rebuildTools()
    }

    /// the Text tool tapped again: favourites, then fonts
    func openTextFavouritesPanel(from anchor: UIView?) {
        let vc = UIViewController()
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        func head(_ s: String) -> UILabel {
            let l = UILabel()
            l.text = s
            l.font = .systemFont(ofSize: 12, weight: .semibold)
            l.textColor = .secondaryLabel
            return l
        }
        let favHead = head("FAVOURITES")
        stack.addArrangedSubview(favHead)
        stack.setCustomSpacing(10, after: favHead)
        let favs = EditorViewController.textFavourites
        let row = UIStackView()
        row.spacing = 10
        row.alignment = .center
        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 10
        rows.alignment = .leading
        var current = row
        func add(_ v: UIView) {
            if current.arrangedSubviews.count >= 5 { current = UIStackView(); current.spacing = 10; current.alignment = .center; rows.addArrangedSubview(current) }
            current.addArrangedSubview(v)
        }
        rows.addArrangedSubview(row)
        for (i, f) in favs.enumerated() {
            let b = UIButton(type: .custom)
            b.setImage(EditorViewController.textFavImage(f, size: 44, dark: config.darkUI), for: .normal)
            b.widthAnchor.constraint(equalToConstant: 44).isActive = true
            b.heightAnchor.constraint(equalToConstant: 44).isActive = true
            b.accessibilityLabel = "\(OrbitFonts.label(f["font"] as? String)), size \(Int(num(f["fontSize"], 20)))"
            b.accessibilityIdentifier = "text-fav"
            b.addAction(UIAction { [weak self, weak vc] _ in
                self?.applyTextFavourite(f)
                vc?.dismiss(animated: true)
            }, for: .touchUpInside)
            b.menu = UIMenu(children: [UIAction(title: "Remove favourite", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak vc] _ in
                var all = EditorViewController.textFavourites
                if all.indices.contains(i) { all.remove(at: i) }
                EditorViewController.textFavourites = all
                vc?.dismiss(animated: true)
            }])
            add(b)
        }
        if favs.count < 8 {
            var c = UIButton.Configuration.gray()
            c.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
            c.cornerStyle = .capsule
            if favs.isEmpty {
                c.title = "Save this text style"
                c.imagePadding = 6
                c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 16)
            }
            let plus = UIButton(configuration: c)
            plus.accessibilityLabel = "Save this text style as a favourite"
            plus.accessibilityIdentifier = "text-fav-add"
            plus.heightAnchor.constraint(equalToConstant: 40).isActive = true
            if !favs.isEmpty { plus.widthAnchor.constraint(equalToConstant: 40).isActive = true }
            plus.addAction(UIAction { [weak self, weak vc] _ in
                self?.saveTextFavourite()
                vc?.dismiss(animated: true)
            }, for: .touchUpInside)
            add(plus)
        }
        stack.addArrangedSubview(rows)
        let note = UILabel()
        note.text = favs.isEmpty ? "Keeps the font, size, colour, bold / italic and kind — one tap to get it back" : "Tap one to use it · hold to remove · up to 8"
        note.font = .systemFont(ofSize: 12)
        note.textColor = .secondaryLabel
        note.numberOfLines = 0
        stack.setCustomSpacing(8, after: rows)
        stack.addArrangedSubview(note)
        stack.setCustomSpacing(20, after: note)
        stack.addArrangedSubview(head("FONT"))
        let fontKey = config.text["font"] as? String ?? "sans"
        for (k, label) in EditorViewController.fontNames {
            var c = UIButton.Configuration.plain()
            c.attributedTitle = AttributedString(label, attributes: AttributeContainer([.font: EditorViewController.uiFont(k, size: 17, bold: false, italic: false)]))
            c.baseForegroundColor = .label
            c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 6)
            if k == fontKey { c.image = UIImage(systemName: "checkmark"); c.imagePlacement = .trailing; c.imagePadding = 8 }
            let b = UIButton(configuration: c)
            b.contentHorizontalAlignment = .leading
            b.backgroundColor = k == fontKey ? accent.withAlphaComponent(0.16) : .clear
            b.layer.cornerRadius = 10
            b.addAction(UIAction { [weak self, weak vc] _ in
                self?.setTextOpt("font", k)
                vc?.dismiss(animated: true)
            }, for: .touchUpInside)
            stack.addArrangedSubview(b)
        }
        var mc = UIButton.Configuration.plain()
        mc.title = "More fonts…"
        mc.image = UIImage(systemName: "textformat")
        mc.imagePadding = 8
        let more = UIButton(configuration: mc)
        more.contentHorizontalAlignment = .leading
        more.addAction(UIAction { [weak self, weak vc] _ in
            vc?.dismiss(animated: true) {
                guard let self = self else { return }
                self.openFontPicker(current: self.config.text["font"] as? String) { [weak self] k in self?.setTextOpt("font", k) }
            }
        }, for: .touchUpInside)
        stack.addArrangedSubview(more)
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        vc.view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor), scroll.bottomAnchor.constraint(equalTo: vc.view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -18),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -36),
        ])
        let fit = stack.systemLayoutSizeFitting(CGSize(width: 274, height: UIView.layoutFittingCompressedSize.height),
                                                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        vc.preferredContentSize = CGSize(width: 310, height: min(620, ceil(fit.height) + 40))
        popover(vc, from: anchor) { [weak self] in self?.rebuildTools() }
    }
}
