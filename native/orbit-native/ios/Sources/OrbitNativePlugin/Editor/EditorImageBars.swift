import UIKit

/// Pictures selected: the web's layout, natively — a bar with copy · duplicate · lock · forward · backward ·
/// delete · properties, a second bar with Crop · Replace · Opacity · Link, and an "Image properties" card
/// (arrange, rotation, lock, delete) that stays open while you work.
extension EditorViewController {
    static var imagePropsOpen = false

    func showImageBars(_ items: [EdObject]) {
        selectionBar?.removeFromSuperview()
        func iconButton(_ ic: String, _ label: String, danger: Bool = false, on: Bool = false, _ act: @escaping () -> Void) -> UIButton {
            var c = UIButton.Configuration.plain()
            c.image = icon(ic, size: 19)
            c.baseForegroundColor = danger ? UIColor(red: 1, green: 0.42, blue: 0.42, alpha: 1) : headerInk
            c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 9, bottom: 8, trailing: 9)
            if on { c.background.backgroundColor = accentSoft; c.background.cornerRadius = 18 }
            let b = UIButton(configuration: c)
            b.accessibilityLabel = label
            b.addAction(UIAction { _ in act() }, for: .touchUpInside)
            return b
        }
        func sep() -> UIView {
            let v = UIView()
            v.backgroundColor = headerInk.withAlphaComponent(0.16)
            v.widthAnchor.constraint(equalToConstant: 1).isActive = true
            v.heightAnchor.constraint(equalToConstant: 24).isActive = true
            return v
        }
        func pill(_ views: [UIView]) -> UIVisualEffectView {
            let g = glass(24)
            let row = UIStackView(arrangedSubviews: views)
            row.spacing = 4
            row.alignment = .center
            row.translatesAutoresizingMaskIntoConstraints = false
            g.contentView.addSubview(row)
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: g.contentView.leadingAnchor, constant: 12), row.trailingAnchor.constraint(equalTo: g.contentView.trailingAnchor, constant: -8),
                row.topAnchor.constraint(equalTo: g.contentView.topAnchor, constant: 4), row.bottomAnchor.constraint(equalTo: g.contentView.bottomAnchor, constant: -4),
            ])
            return g
        }
        let count = UILabel()
        count.text = "\(items.count) selected"
        count.textColor = headerInk
        count.font = .systemFont(ofSize: 15, weight: .semibold)
        let top = pill([
            count, sep(),
            iconButton("copy", "Copy") { [weak self] in self?.copySelection(); self?.showToast("Copied") },
            iconButton("files", "Duplicate") { [weak self] in self?.duplicateSelection() },
            iconButton("rectangle.on.rectangle.angled", "Flash card") { [weak self] in self?.makeFlashcard() },
            iconButton("lock", "Lock") { [weak self] in self?.setLocked(true) },
            iconButton("arrow-up", "Bring forward") { [weak self] in self?.stepZ(up: true) },
            iconButton("arrow-down", "Send backward") { [weak self] in self?.stepZ(up: false) },
            iconButton("trash-2", "Delete", danger: true) { [weak self] in self?.deleteSelection() },
            sep(),
            iconButton("sliders-horizontal", "Image properties", on: EditorViewController.imagePropsOpen) { [weak self] in
                EditorViewController.imagePropsOpen.toggle()
                self?.showImageBars(self?.selected() ?? [])
            },
        ])
        // second bar: crop · replace · opacity · link
        var second: [UIView] = []
        if items.count == 1, let img = items.first {
            for (t, ic, act) in [("Crop", "crop", { [weak self] in self?.openCrop(img) }), ("Replace", "image-plus", { [weak self] in self?.replaceImage(img) }),
                                 ("Text", "scan-text", { [weak self] in if let s = self, let p = s.selPage { s.readTextInPicture(img, on: p) } })] as [(String, String, () -> Void)] {
                var c = UIButton.Configuration.gray()
                c.title = t
                c.image = icon(ic, size: 17)
                c.imagePadding = 6
                c.cornerStyle = .capsule
                c.baseForegroundColor = headerInk
                c.baseBackgroundColor = headerInk.withAlphaComponent(0.12)
                let b = UIButton(configuration: c)
                b.addAction(UIAction { _ in act() }, for: .touchUpInside)
                second.append(b)
            }
            // background remover (iPadOS 17+): Cut out on a cream chip, then Fix once it has been cut
            if Cutout.available {
                var c = UIButton.Configuration.gray()
                c.title = "Cut out"
                c.image = UIImage(systemName: "person.and.background.dotted", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium))
                c.imagePadding = 6
                c.cornerStyle = .capsule
                c.baseForegroundColor = UIColor(red: 0.184, green: 0.243, blue: 0.322, alpha: 1)
                c.baseBackgroundColor = UIColor(red: 0.941, green: 0.925, blue: 0.894, alpha: 1)
                let cut = UIButton(configuration: c)
                cut.addAction(UIAction { [weak self] _ in self?.removeBackground(img) }, for: .touchUpInside)
                second.append(cut)
                if img.data["originalFileId"] != nil {
                    var f = UIButton.Configuration.gray()
                    f.title = "Fix"
                    f.image = UIImage(systemName: "paintbrush.pointed", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium))
                    f.imagePadding = 6
                    f.cornerStyle = .capsule
                    f.baseForegroundColor = headerInk
                    f.baseBackgroundColor = headerInk.withAlphaComponent(0.12)
                    let fix = UIButton(configuration: f)
                    fix.addAction(UIAction { [weak self] _ in self?.openCutoutFix(img) }, for: .touchUpInside)
                    second.append(fix)
                }
            }
        }
        let ol = UILabel()
        ol.text = "Opacity"
        ol.textColor = headerInk.withAlphaComponent(0.75)
        ol.font = .systemFont(ofSize: 14, weight: .medium)
        second.append(ol)
        let op = UISlider()
        op.minimumValue = 0.1
        op.maximumValue = 1
        op.value = Float(num(items.first?.data["opacity"], 1))
        op.minimumTrackTintColor = accent
        op.isContinuous = false
        op.accessibilityLabel = "Opacity"
        op.widthAnchor.constraint(equalToConstant: 130).isActive = true
        op.addAction(UIAction { [weak self, weak op] _ in self?.setOpacity(Double(op?.value ?? 1)) }, for: .valueChanged)
        second.append(op)
        second.append(sep())
        second.append(iconButton("link-2", "Link") { [weak self] in self?.editLink() })
        let bottom = pill(second)
        let col = UIStackView(arrangedSubviews: [top, bottom])
        col.axis = .vertical
        col.spacing = 8
        col.alignment = .center
        col.accessibilityIdentifier = "selection-bar"
        view.addSubview(col)
        selectionBar = col
        layoutSelectionBar()
        showImageProps(items)
    }

    /// the card on the right: arrange, rotation, lock, delete
    func showImageProps(_ items: [EdObject]) {
        view.viewWithTag(7310)?.removeFromSuperview()
        guard EditorViewController.imagePropsOpen, let first = items.first else { return }
        let card = glass(26)
        card.tag = 7310
        let title = UILabel()
        title.text = "IMAGE PROPERTIES"
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = headerInk.withAlphaComponent(0.7)
        let close = UIButton(type: .system)
        close.setImage(icon("x", size: 18), for: .normal)
        close.tintColor = headerInk
        close.accessibilityLabel = "Close"
        close.addAction(UIAction { [weak self] _ in
            EditorViewController.imagePropsOpen = false
            self?.showImageBars(self?.selected() ?? [])
        }, for: .touchUpInside)
        let head = UIStackView(arrangedSubviews: [title, UIView(), close])
        func label(_ t: String) -> UILabel {
            let l = UILabel()
            l.text = t
            l.font = .systemFont(ofSize: 14, weight: .medium)
            l.textColor = headerInk.withAlphaComponent(0.75)
            return l
        }
        func arrange(_ ic: String, _ name: String, _ act: @escaping () -> Void) -> UIButton {
            let b = UIButton(type: .system)
            b.setImage(icon(ic, size: 20), for: .normal)
            b.tintColor = headerInk
            b.accessibilityLabel = name
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
            b.addAction(UIAction { _ in act() }, for: .touchUpInside)
            return b
        }
        let arr = UIStackView(arrangedSubviews: [
            arrange("bring-to-front", "Bring to front") { [weak self] in self?.reorder(front: true) },
            arrange("arrow-up", "Bring forward") { [weak self] in self?.stepZ(up: true) },
            arrange("arrow-down", "Send backward") { [weak self] in self?.stepZ(up: false) },
            arrange("send-to-back", "Send to back") { [weak self] in self?.reorder(front: false) },
        ])
        arr.distribution = .fillEqually
        // rotation: -180…180°, applied when you let go (one undo step)
        let deg = UILabel()
        deg.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        deg.textColor = headerInk
        var r = first.rotation.truncatingRemainder(dividingBy: 360)
        if r > 180 { r -= 360 } else if r < -180 { r += 360 }
        deg.text = "\(Int(r.rounded()))°"
        deg.widthAnchor.constraint(equalToConstant: 46).isActive = true
        deg.textAlignment = .right
        let rot = UISlider()
        rot.minimumValue = -180
        rot.maximumValue = 180
        rot.accessibilityLabel = "Rotation"
        rot.value = Float(r)
        rot.minimumTrackTintColor = accent
        rot.addAction(UIAction { [weak deg, weak rot] _ in deg?.text = "\(Int((rot?.value ?? 0).rounded()))°" }, for: .valueChanged)
        rot.addAction(UIAction { [weak self, weak rot] _ in self?.setRotation(Double(rot?.value ?? 0)) }, for: [.touchUpInside, .touchUpOutside])
        let rotRow = UIStackView(arrangedSubviews: [rot, deg])
        rotRow.spacing = 10
        rotRow.alignment = .center
        func big(_ t: String, _ ic: String, _ act: @escaping () -> Void) -> UIButton {
            var c = UIButton.Configuration.filled()
            c.title = t
            c.image = icon(ic, size: 17)
            c.imagePadding = 8
            c.cornerStyle = .capsule
            c.baseBackgroundColor = UIColor(white: 0, alpha: 0.28)
            c.baseForegroundColor = headerInk
            let b = UIButton(configuration: c)
            b.heightAnchor.constraint(equalToConstant: 46).isActive = true
            b.addAction(UIAction { _ in act() }, for: .touchUpInside)
            return b
        }
        let actions = UIStackView(arrangedSubviews: [big("Lock", "lock") { [weak self] in self?.setLocked(true) }, big("Delete", "trash-2") { [weak self] in self?.deleteSelection() }])
        actions.spacing = 10
        actions.distribution = .fillEqually
        let col = UIStackView(arrangedSubviews: [head, label("Arrange"), arr, label("Rotation"), rotRow, actions])
        col.axis = .vertical
        col.spacing = 12
        col.setCustomSpacing(18, after: arr)
        col.setCustomSpacing(18, after: rotRow)
        col.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(col)
        NSLayoutConstraint.activate([
            col.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: 18), col.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -18),
            col.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: 16), col.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -18),
        ])
        let w: CGFloat = 320
        let size = card.systemLayoutSizeFitting(CGSize(width: w, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        card.frame = CGRect(x: view.bounds.width - w - 16 - view.safeAreaInsets.right, y: chromeTop + 14, width: w, height: size.height)
        card.autoresizingMask = [.flexibleLeftMargin]
        view.addSubview(card)
    }

    /// one step up / down among the page's items
    func stepZ(up: Bool) {
        guard let owner = selectionOwner else { return }
        let sel = Set(selection)
        let others = model.on(owner).filter { !sel.contains($0.id) }.map { $0.z }.sorted()
        let mine = selected().map { $0.z }
        guard let lo = mine.min(), let hi = mine.max() else { return }
        let target: Double
        if up {
            guard let next = others.first(where: { $0 > hi }) else { return }
            target = next + 0.5
        } else {
            guard let prev = others.last(where: { $0 < lo }) else { return }
            target = prev - 0.5
        }
        var z = target
        let items = selected().sorted { $0.z < $1.z }
        model.commit(items.map { o in var n = o; n.z = z; z += 0.01; n.touch(); return (o.id, n) })
        drawSelection()
    }

    /// turn the selection to an angle (about its centre)
    func setRotation(_ deg: Double) {
        let items = selected()
        guard let first = items.first else { return }
        let c = CGPoint(x: selectionBounds().midX, y: selectionBounds().midY)
        let by = deg - first.rotation
        guard abs(by) > 0.01 else { return }
        model.commit(items.map { ($0.id, $0.rotated(by, about: c)) })
        drawSelection()
    }
}
