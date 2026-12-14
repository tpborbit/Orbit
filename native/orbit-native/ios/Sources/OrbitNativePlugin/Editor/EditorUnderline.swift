import UIKit

// MARK: Underline tool: drag under words; the line goes straight and takes the chosen style, in the shape
// tool's line colour and width. Made of ordinary shapes (grouped), so it saves, syncs, exports and selects
// like any shape.

typealias UnderlinePart = (kind: String, pts: [CGPoint], rect: CGRect, filled: Bool, extra: [String: Any])

enum UnderlineStyle: String, CaseIterable {
    case straight, double, wavy, dashed, dotted, swoosh, diamond, ring, star, marker, arrow, bracket
    var title: String {
        switch self {
        case .straight: return "Straight"
        case .double: return "Double"
        case .wavy: return "Wavy"
        case .dashed: return "Dashed"
        case .dotted: return "Dotted"
        case .swoosh: return "Swoosh"
        case .diamond: return "Diamond ends"
        case .ring: return "Ring centre"
        case .star: return "Star centre"
        case .marker: return "Marker band"
        case .arrow: return "Arrow"
        case .bracket: return "Bracket"
        }
    }

    /// the parts, in page coordinates: (kind, points or rect, filled, extra data)
    func parts(x0: CGFloat, x1: CGFloat, y: CGFloat, sw: CGFloat) -> [UnderlinePart] {
        let L = max(8, x1 - x0)
        let cx = x0 + L / 2
        func line(_ a: CGFloat, _ b: CGFloat, _ yy: CGFloat, _ extra: [String: Any] = [:]) -> UnderlinePart {
            (kind: "line", pts: [CGPoint(x: a, y: yy), CGPoint(x: b, y: yy)], rect: .zero, filled: false, extra: extra)
        }
        switch self {
        case .straight: return [line(x0, x1, y)]
        case .double:
            let g = max(3, sw * 1.6)
            return [line(x0, x1, y - g / 2), line(x0, x1, y + g / 2)]
        case .wavy:
            let amp = max(2.2, sw * 1.2), wl = max(9, sw * 5)
            let n = max(8, Int(L / wl * 10))
            let pts = (0...n).map { i -> CGPoint in let x = x0 + L * CGFloat(i) / CGFloat(n); return CGPoint(x: x, y: y - amp * sin((x - x0) / wl * 2 * .pi)) }
            return [(kind: "line", pts: pts, rect: .zero, filled: false, extra: [:])]
        case .dashed: return [line(x0, x1, y, ["dash": true])]
        case .dotted: return [line(x0, x1, y, ["dotted": true])]
        case .swoosh:
            let amp = max(3, sw * 1.6)
            let pts = (0...28).map { i -> CGPoint in
                let t = CGFloat(i) / 28, u = 1 - t
                let px = u * u * u * x0 + 3 * u * u * t * (x0 + L / 3) + 3 * u * t * t * (x0 + 2 * L / 3) + t * t * t * x1
                let py = u * u * u * y + 3 * u * u * t * (y - amp * 2) + 3 * u * t * t * (y + amp * 2) + t * t * t * y
                return CGPoint(x: px, y: py)
            }
            return [(kind: "line", pts: pts, rect: .zero, filled: false, extra: [:])]
        case .diamond:
            let s = max(8, sw * 3.6)
            func dia(_ c: CGFloat) -> UnderlinePart {
                (kind: "polygon", pts: [CGPoint(x: c - s, y: y), CGPoint(x: c, y: y - s * 0.45), CGPoint(x: c + s, y: y), CGPoint(x: c, y: y + s * 0.45)], rect: .zero, filled: true, extra: [:])
            }
            return [line(x0 + s * 2, x1 - s * 2, y), dia(x0 + s), dia(x1 - s)]
        case .ring:
            let r = max(5.5, sw * 2.6), gap = r + max(3, sw)
            let o: UnderlinePart = (kind: "ellipse", pts: [], rect: CGRect(x: cx - r, y: y - r, width: r * 2, height: r * 2), filled: false, extra: [:])
            let i: UnderlinePart = (kind: "ellipse", pts: [], rect: CGRect(x: cx - r / 3, y: y - r / 3, width: r / 1.5, height: r / 1.5), filled: true, extra: [:])
            return [line(x0, cx - gap, y), line(cx + gap, x1, y), o, i]
        case .star:
            let s = max(8, sw * 4), k = s * 0.28, d = max(2.4, sw * 1.1)
            let star = [CGPoint(x: cx, y: y - s), CGPoint(x: cx + k, y: y - k), CGPoint(x: cx + s, y: y), CGPoint(x: cx + k, y: y + k),
                        CGPoint(x: cx, y: y + s), CGPoint(x: cx - k, y: y + k), CGPoint(x: cx - s, y: y), CGPoint(x: cx - k, y: y - k)]
            let st: UnderlinePart = (kind: "polygon", pts: star, rect: .zero, filled: true, extra: [:])
            let e1: UnderlinePart = (kind: "ellipse", pts: [], rect: CGRect(x: x0, y: y - d, width: d * 2, height: d * 2), filled: true, extra: [:])
            let e2: UnderlinePart = (kind: "ellipse", pts: [], rect: CGRect(x: x1 - d * 2, y: y - d, width: d * 2, height: d * 2), filled: true, extra: [:])
            return [line(x0 + d * 2, x1 - d * 2, y), st, e1, e2]
        case .marker: return [line(x0, x1, y, ["strokeWidth": Double(max(8, sw * 4)), "opacity": 0.4])]
        case .arrow:
            let h = max(7, sw * 3.4)
            let head: UnderlinePart = (kind: "polygon", pts: [CGPoint(x: x1, y: y), CGPoint(x: x1 - h * 1.4, y: y - h * 0.6), CGPoint(x: x1 - h * 1.1, y: y), CGPoint(x: x1 - h * 1.4, y: y + h * 0.6)], rect: .zero, filled: true, extra: [:])
            return [line(x0, x1 - h, y), head]
        case .bracket:
            let h = max(6, sw * 3)
            return [(kind: "line", pts: [CGPoint(x: x0, y: y - h), CGPoint(x: x0, y: y), CGPoint(x: x1, y: y), CGPoint(x: x1, y: y - h)], rect: .zero, filled: false, extra: [:])]
        }
    }

    /// a small picture of the style for the menu
    func preview(_ color: UIColor, sw base: CGFloat = 1.6, width: CGFloat = 64, height: CGFloat = 18) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: width, height: height)).image { ctx in
            let c = ctx.cgContext
            c.setStrokeColor(color.cgColor); c.setFillColor(color.cgColor)
            c.setLineCap(.round); c.setLineJoin(.round)
            for p in parts(x0: 4, x1: width - 4, y: height / 2, sw: base) {
                let sw = CGFloat((p.extra["strokeWidth"] as? Double).map { min($0, height * 0.4) } ?? Double(base))
                c.setLineWidth(sw)
                c.setAlpha(CGFloat(p.extra["opacity"] as? Double ?? 1))
                if p.extra["dash"] as? Bool == true { c.setLineDash(phase: 0, lengths: [5, 3]) } else if p.extra["dotted"] as? Bool == true { c.setLineDash(phase: 0, lengths: [0, 4]) } else { c.setLineDash(phase: 0, lengths: []) }
                if p.kind == "ellipse" { if p.filled { c.fillEllipse(in: p.rect) } else { c.strokeEllipse(in: p.rect) }; continue }
                guard let f = p.pts.first else { continue }
                c.beginPath(); c.move(to: f)
                for q in p.pts.dropFirst() { c.addLine(to: q) }
                if p.kind == "polygon" { c.closePath(); c.fillPath() } else { c.strokePath() }
            }
        }
    }
}

extension EditorViewController {
    var underlineStyle: UnderlineStyle {
        get { UnderlineStyle(rawValue: config.shape["underline"] as? String ?? "") ?? .straight }
        set { config.shape["underline"] = newValue.rawValue; rebuildTools() }
    }
    var isUnderlineTool: Bool { tool == .shape && (config.shape["kind"] as? String) == "underline" }

    func setUnderlineTool() {
        if !["underline", "tape", "washi"].contains(config.shape["kind"] as? String ?? "") { config.shape["lastKind"] = config.shape["kind"] as? String ?? "rect" }
        config.shape["kind"] = "underline"
        setTool(.shape)
        rebuildTools()
    }

    /// the shapes button when the underline tool was last: back to the last shape kind
    func leaveUnderlineKind() {
        if ["underline", "tape", "washi"].contains(config.shape["kind"] as? String ?? "") { config.shape["kind"] = config.shape["lastKind"] as? String ?? "rect" }
    }

    func underlineStyleMenu() -> UIMenu {
        let c = UIColor.label
        return UIMenu(title: "Underline style", children: UnderlineStyle.allCases.map { s in
            UIAction(title: s.title, image: s.preview(c).withRenderingMode(.alwaysTemplate), state: s == underlineStyle ? .on : .off) { [weak self] _ in self?.underlineStyle = s }
        })
    }

    /// three sizes like the pen, kept for each style (thin · medium · thick)
    static let underlineDefaultSizes: [Double] = [1.5, 3, 5]
    var underlineSizes: [Double] {
        get {
            let all = config.shape["ulSizes"] as? [String: Any] ?? [:]
            let v = (all[underlineStyle.rawValue] as? [Any])?.map { num($0, 2) } ?? []
            return v.count == 3 ? v : EditorViewController.underlineDefaultSizes
        }
        set {
            var all = config.shape["ulSizes"] as? [String: Any] ?? [:]
            all[underlineStyle.rawValue] = newValue
            config.shape["ulSizes"] = all
        }
    }
    var underlineSizeIndex: Int {
        get { min(2, max(0, Int(num(config.shape["ulSize"], 1)))) }
        set { config.shape["ulSize"] = newValue }
    }
    var underlineWidth: Double { underlineSizes[underlineSizeIndex] }

    /// the three size dots on the underline bar: tap one to use it, tap the one in use to set its size
    func underlineSizeButtons() -> [UIView] {
        let colour = config.shape["stroke"] as? String ?? "#1d1d1f"
        return underlineSizes.enumerated().map { i, sz in
            let active = i == underlineSizeIndex
            let b = UIButton(type: .custom)
            b.widthAnchor.constraint(equalToConstant: 36).isActive = true
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
            b.layer.cornerRadius = 12
            b.backgroundColor = active ? accentSoft : .clear
            let d = min(22, max(3, CGFloat(sz) * 3))
            let dot = UIView(frame: CGRect(x: (36 - d) / 2, y: (40 - d) / 2, width: d, height: d))
            dot.backgroundColor = Invert.show(colour, config.invert)
            dot.layer.cornerRadius = d / 2
            dot.isUserInteractionEnabled = false
            b.addSubview(dot)
            b.accessibilityLabel = String(format: "Underline size %d (%.1f)", i + 1, sz)
            b.accessibilityIdentifier = "underline-size-\(i)"
            b.addAction(UIAction { [weak self, weak b] _ in
                guard let self = self else { return }
                if active { self.openUnderlineSizeEditor(slot: i, from: b) } else { self.underlineSizeIndex = i; self.rebuildTools() }
            }, for: .touchUpInside)
            return b
        }
    }

    func openUnderlineSizeEditor(slot: Int, from anchor: UIView?) {
        let vc = UIViewController()
        vc.preferredContentSize = CGSize(width: 290, height: 150)
        let title = UILabel()
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.text = "\(underlineStyle.title) · size \(slot + 1)"
        let value = UILabel()
        value.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        value.textColor = .secondaryLabel
        let preview = UIImageView()
        preview.backgroundColor = UIColor.secondarySystemFill
        preview.layer.cornerRadius = 12
        preview.contentMode = .center
        let slider = UISlider()
        slider.minimumValue = 0.5
        slider.maximumValue = 12
        slider.minimumTrackTintColor = accent
        let colour = parseColor(config.shape["stroke"] as? String ?? "#1d1d1f")
        func show() {
            let v = underlineSizes[slot]
            value.text = String(format: "%.1f", v)
            slider.value = Float(v)
            preview.image = underlineStyle.preview(colour, sw: CGFloat(v), width: 220, height: 44)
        }
        slider.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            var s = self.underlineSizes
            s[slot] = Double((slider.value * 2).rounded() / 2)
            self.underlineSizes = s
            show()
        }, for: .valueChanged)
        let head = UIStackView(arrangedSubviews: [title, UIView(), value])
        let stack = UIStackView(arrangedSubviews: [head, preview, slider])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor, constant: 14),
            preview.heightAnchor.constraint(equalToConstant: 48),
        ])
        show()
        popover(vc, from: anchor) { [weak self] in self?.rebuildTools() }
    }

    /// the drag from `a` to `b`: horizontal at the start's height, ending where you lift.
    /// A tap (or a very short drag) underlines the text box under it, or draws nothing.
    func addUnderline(page: PageView, from a: CGPoint, to b: CGPoint) {
        var x0 = min(a.x, b.x)
        var x1 = max(a.x, b.x)
        var y = a.y
        if x1 - x0 < 12 {
            guard let box = model.on(page.page.ownerId).first(where: { $0.type == "text" && $0.rotation == 0 && CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height).insetBy(dx: -4, dy: -6).contains(a) }) else { return }
            x0 = CGFloat(box.x) + 4
            x1 = CGFloat(box.x + box.width) - 4
            y = CGFloat(box.y + box.height) + 2
        }
        let sw = CGFloat(underlineWidth)
        let colour = config.shape["stroke"] as? String ?? "#1d1d1f"
        let owner = page.page.ownerId
        let parts = underlineStyle.parts(x0: x0, x1: x1, y: y, sw: sw)
        let gid: String? = parts.count > 1 ? newId() : nil
        let now = isoNow()
        var changes: [(String, EdObject?)] = []
        var z = model.nextZ(owner)
        for p in parts {
            var data: [String: Any] = ["kind": p.kind, "stroke": colour, "fill": p.filled ? colour : "", "strokeWidth": Double(p.kind == "polygon" ? 0.8 : sw)]
            for (k, v) in p.extra { data[k] = v }
            let r: CGRect
            if p.kind == "ellipse" { r = p.rect } else {
                let xs = p.pts.map { $0.x }, ys = p.pts.map { $0.y }
                r = CGRect(x: xs.min() ?? x0, y: ys.min() ?? y, width: (xs.max() ?? x1) - (xs.min() ?? x0), height: (ys.max() ?? y) - (ys.min() ?? y))
                data["points"] = p.pts.flatMap { [Double($0.x - r.minX), Double($0.y - r.minY)] }
            }
            var d: [String: Any] = ["id": newId(), "ownerId": owner, "type": "shape", "x": Double(r.minX), "y": Double(r.minY),
                                    "width": Double(max(2, r.width)), "height": Double(max(2, r.height)), "rotation": 0, "z": z,
                                    "locked": false, "data": data, "createdAt": now, "updatedAt": now]
            if let g = gid { d["groupId"] = g }
            z += 1
            if let o = EdObject(d) { changes.append((o.id, o)) }
        }
        model.commit(changes)
    }
}
