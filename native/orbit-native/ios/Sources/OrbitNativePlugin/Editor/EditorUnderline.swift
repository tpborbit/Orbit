import UIKit
import OrbitInk

// MARK: Underline tool: drag under words; the line goes straight and takes the chosen style, in the shape
// tool's line colour and width. Made of ordinary shapes (grouped), so it saves, syncs, exports and selects
// like any shape. Each part notes the line it was made from (data.ul) so its style can be changed later.
// The geometry is in OrbitInk (Underline.swift).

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

    var hasHeight: Bool { UnderlineGeometry.hasHeight(rawValue) }
    var hasSpacing: Bool { UnderlineGeometry.hasSpacing(rawValue) }

    /// a line through `pts` (x, y, x, y…): straight steps, or a smooth curve
    static func linePath(_ pts: [Double], curve: Bool) -> CGMutablePath {
        let path = CGMutablePath()
        if pts.count < 2 { return path }
        path.move(to: CGPoint(x: pts[0], y: pts[1]))
        if curve {
            let c: [Double] = UnderlineGeometry.bezier(pts)
            var i = 0
            while i + 5 < c.count {
                path.addCurve(to: CGPoint(x: c[i + 4], y: c[i + 5]), control1: CGPoint(x: c[i], y: c[i + 1]), control2: CGPoint(x: c[i + 2], y: c[i + 3]))
                i += 6
            }
        } else {
            var i = 2
            while i + 1 < pts.count { path.addLine(to: CGPoint(x: pts[i], y: pts[i + 1])); i += 2 }
        }
        return path
    }

    /// a small picture of the style (the tool bar, the panel's tiles and its preview)
    func preview(_ color: UIColor, sw base: CGFloat = 1.6, width: CGFloat = 64, height: CGFloat = 18, amount: Double = 1, spacing: Double = 1) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: width, height: height)).image { ctx in
            let c = ctx.cgContext
            c.setStrokeColor(color.cgColor); c.setFillColor(color.cgColor)
            c.setLineCap(.round); c.setLineJoin(.round)
            let shapes = UnderlineGeometry.parts(style: rawValue, start: 4, end: Double(width) - 4, y: 0, width: Double(base), height: amount, spacing: spacing)
            // tall ornaments are shown smaller so they fit the picture
            var reach: Double = 1
            for p in shapes {
                for i in stride(from: 1, to: p.points.count, by: 2) { reach = max(reach, abs(p.points[i])) }
                if p.box.count == 4 { reach = max(reach, abs(p.box[1]), abs(p.box[1] + p.box[3])) }
            }
            let k = min(1, (height / 2 - 2) / CGFloat(reach))
            c.translateBy(x: width / 2 * (1 - k), y: height / 2)
            c.scaleBy(x: k, y: k)
            for p in shapes {
                let sw = self == .marker ? min(CGFloat(p.strokeWidth), height * 0.4 / k) : CGFloat(p.strokeWidth)
                c.setLineWidth(sw)
                c.setAlpha(CGFloat(p.opacity))
                let gap = CGFloat(p.dashScale)
                if p.dash { c.setLineDash(phase: 0, lengths: [5 * gap, 3 * gap]) } else if p.dotted { c.setLineDash(phase: 0, lengths: [0, 4 * gap]) } else { c.setLineDash(phase: 0, lengths: []) }
                if p.kind == "ellipse" {
                    let r = CGRect(x: p.box[0], y: p.box[1], width: p.box[2], height: p.box[3])
                    if p.filled { c.fillEllipse(in: r) } else { c.strokeEllipse(in: r) }
                    continue
                }
                c.beginPath()
                c.addPath(UnderlineStyle.linePath(p.points, curve: p.curve))
                if p.kind == "polygon" { c.closePath(); c.fillPath() } else { c.strokePath() }
            }
        }
    }
}

/// one underline on the page, as much as is needed to make it again in another style
struct UnderlineLook {
    var parts: [EdObject]
    var id: String
    var style: UnderlineStyle
    var height: Double
    var spacing: Double
    var width: Double
    var colour: String
    /// where the drag started and ended, on the page
    var a: CGPoint
    var b: CGPoint
    /// a plain line from before underlines noted their style (or from the shape tool)
    var adopted: Bool
}

enum UnderlineEdit {
    case style(UnderlineStyle)
    case height(Double)
    case spacing(Double)
    case width(Double)
    case colour(String)
    case reset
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

    // MARK: height and spacing, remembered for each style (1 = the style's own look)

    func underlineAdjust(_ style: UnderlineStyle) -> (height: Double, spacing: Double) {
        let all = config.shape["ulAdjust"] as? [String: Any] ?? [:]
        let v: [Double] = (all[style.rawValue] as? [Any])?.map { num($0, 1) } ?? []
        return v.count == 2 ? (v[0], v[1]) : (1, 1)
    }

    func setUnderlineAdjust(_ style: UnderlineStyle, height: Double, spacing: Double) {
        var all = config.shape["ulAdjust"] as? [String: Any] ?? [:]
        if height == 1 && spacing == 1 { all.removeValue(forKey: style.rawValue) } else { all[style.rawValue] = [height, spacing] }
        config.shape["ulAdjust"] = all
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
        func refresh() {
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
            refresh()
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
        refresh()
        popover(vc, from: anchor) { [weak self] in self?.rebuildTools() }
    }

    // MARK: making the shapes

    /// one part as a page item. `turn` (radians) turns it about `pivot`; `a`, `b` are the underline's own line,
    /// noted as fractions of the part's box so they stay right when the part is moved, turned or resized
    private func underlineData(_ s: UnderlineShape, colour: String, turn: Double, pivot: CGPoint, a: CGPoint, b: CGPoint,
                               note: [String: Any]) -> (rect: CGRect, data: [String: Any]) {
        let spin = CGAffineTransform(translationX: pivot.x, y: pivot.y).rotated(by: CGFloat(turn)).translatedBy(x: -pivot.x, y: -pivot.y)
        var data: [String: Any] = ["kind": s.kind, "stroke": colour, "fill": s.filled ? colour : "", "strokeWidth": s.strokeWidth]
        if s.dash { data["dash"] = true }
        if s.dotted { data["dotted"] = true }
        if (s.dash || s.dotted) && s.dashScale != 1 { data["dashScale"] = s.dashScale }
        if s.curve { data["curve"] = true }
        if s.opacity != 1 { data["opacity"] = s.opacity }
        var rect = CGRect.zero
        var box = CGRect.zero // what the fractions are of
        if s.kind == "ellipse" {
            let c = CGPoint(x: s.box[0] + s.box[2] / 2, y: s.box[1] + s.box[3] / 2).applying(spin)
            rect = CGRect(x: Double(c.x) - s.box[2] / 2, y: Double(c.y) - s.box[3] / 2, width: s.box[2], height: s.box[3])
            box = CGRect(x: rect.minX, y: rect.minY, width: max(2, rect.width), height: max(2, rect.height))
        } else {
            let pts: [CGPoint] = stride(from: 0, to: s.points.count - 1, by: 2).map { i in CGPoint(x: s.points[i], y: s.points[i + 1]).applying(spin) }
            let xs: [CGFloat] = pts.map { $0.x }, ys: [CGFloat] = pts.map { $0.y }
            let minX = xs.min() ?? 0, minY = ys.min() ?? 0
            rect = CGRect(x: minX, y: minY, width: (xs.max() ?? 0) - minX, height: (ys.max() ?? 0) - minY)
            box = rect
            data["points"] = pts.flatMap { [Double($0.x - minX), Double($0.y - minY)] }
        }
        let bw: CGFloat = box.width > 0.01 ? box.width : 1
        let bh: CGFloat = box.height > 0.01 ? box.height : 1
        var ul = note
        ul["a"] = [Double((a.x - box.minX) / bw), Double((a.y - box.minY) / bh)]
        ul["b"] = [Double((b.x - box.minX) / bw), Double((b.y - box.minY) / bh)]
        data["ul"] = ul
        return (rect, data)
    }

    /// a noted point of an underline, back on the page
    private func underlinePoint(_ o: EdObject, _ f: [Double]) -> CGPoint {
        let pts: [Double] = EdObject.numbers(o.data["points"])
        var minX = 0.0, minY = 0.0, w = o.width, h = o.height
        if pts.count >= 2 {
            let xs: [Double] = stride(from: 0, to: pts.count - 1, by: 2).map { pts[$0] }
            let ys: [Double] = stride(from: 1, to: pts.count, by: 2).map { pts[$0] }
            minX = xs.min() ?? 0; minY = ys.min() ?? 0
            w = (xs.max() ?? 0) - minX; h = (ys.max() ?? 0) - minY
        }
        let p = CGPoint(x: minX + f[0] * (w > 0.01 ? w : 1), y: minY + f[1] * (h > 0.01 ? h : 1))
        return p.applying(o.transform)
    }

    /// the items of a new underline from x = `start` to x = `end` at height `y`, in the tool's style
    func underlineObjects(owner: String, start: CGFloat, end: CGFloat, y: CGFloat) -> [EdObject] {
        let style = underlineStyle
        let adjust = underlineAdjust(style)
        let colour = config.shape["stroke"] as? String ?? "#1d1d1f"
        let sw = underlineWidth
        let shapes = UnderlineGeometry.parts(style: style.rawValue, start: Double(start), end: Double(end), y: Double(y), width: sw,
                                             height: adjust.height, spacing: adjust.spacing)
        let uid = newId()
        let note: [String: Any] = ["id": uid, "style": style.rawValue, "h": adjust.height, "s": adjust.spacing, "sw": sw, "n": shapes.count]
        let now = isoNow()
        var z = model.nextZ(owner)
        var out: [EdObject] = []
        for s in shapes {
            let made = underlineData(s, colour: colour, turn: 0, pivot: .zero, a: CGPoint(x: start, y: y), b: CGPoint(x: end, y: y), note: note)
            var d: [String: Any] = ["id": newId(), "ownerId": owner, "type": "shape", "x": Double(made.rect.minX), "y": Double(made.rect.minY),
                                    "width": Double(max(2, made.rect.width)), "height": Double(max(2, made.rect.height)), "rotation": 0, "z": z,
                                    "locked": false, "data": made.data, "createdAt": now, "updatedAt": now]
            if shapes.count > 1 { d["groupId"] = uid }
            z += 1
            if let o = EdObject(d) { out.append(o) }
        }
        return out
    }

    /// while dragging: exactly the items that lifting would make, on the live layer only
    func drawUnderlinePreview(_ page: PageView, from a: CGPoint, to b: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        page.liveLayer.path = nil
        page.liveLayer.opacity = 1
        if abs(b.x - a.x) < 2 {
            page.liveLayer.sublayers = nil
        } else {
            let items = underlineObjects(owner: page.page.ownerId, start: a.x, end: b.x, y: a.y)
            page.liveLayer.sublayers = items.compactMap { page.makeLayer($0) }
        }
        CATransaction.commit()
    }

    /// the drag from `a` to `b`: horizontal at the start's height, ending where you lift.
    /// A tap (or a very short drag) underlines the text box under it, or draws nothing.
    func addUnderline(page: PageView, from a: CGPoint, to b: CGPoint) {
        var start = a.x
        var end = b.x
        var y = a.y
        if abs(end - start) < 12 {
            guard let box = model.on(page.page.ownerId).first(where: { $0.type == "text" && $0.rotation == 0 && CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height).insetBy(dx: -4, dy: -6).contains(a) }) else { return }
            start = CGFloat(box.x) + 4
            end = CGFloat(box.x + box.width) - 4
            y = CGFloat(box.y + box.height) + 2
        }
        let items = underlineObjects(owner: page.page.ownerId, start: start, end: end, y: y)
        model.commit(items.map { ($0.id, $0) })
    }

    // MARK: changing underlines already drawn

    /// the underlines among `items` (each with all its parts, though only one was picked)
    func underlineLooks(_ items: [EdObject]) -> [UnderlineLook] {
        var out: [UnderlineLook] = []
        var seen = Set<String>()
        for o in items where o.type == "shape" {
            var look: UnderlineLook?
            if let ul = o.data["ul"] as? [String: Any], let uid = ul["id"] as? String {
                var parts: [EdObject] = [o]
                if Int(num(ul["n"], 1)) > 1 {
                    parts = model.on(o.ownerId).filter { p in (p.data["ul"] as? [String: Any])?["id"] as? String == uid && p.groupId == o.groupId }
                }
                let base = parts.first { $0.data["kind"] as? String == "line" } ?? o
                let note = base.data["ul"] as? [String: Any] ?? ul
                let a: [Double] = EdObject.numbers(note["a"]), b: [Double] = EdObject.numbers(note["b"])
                if a.count == 2, b.count == 2, let style = UnderlineStyle(rawValue: note["style"] as? String ?? "") {
                    let stroke = base.data["stroke"] as? String ?? "#1d1d1f"
                    look = UnderlineLook(parts: parts, id: uid, style: style, height: num(note["h"], 1), spacing: num(note["s"], 1), width: num(note["sw"], 3),
                                         colour: stroke, a: underlinePoint(base, a), b: underlinePoint(base, b), adopted: false)
                }
            } else {
                look = adoptedUnderline(o)
            }
            guard let found = look, !found.parts.contains(where: { $0.locked || seen.contains($0.id) }) else { continue }
            found.parts.forEach { seen.insert($0.id) }
            out.append(found)
        }
        return out
    }

    /// a plain line, an old wavy, swoosh or double underline: read back from its points
    private func adoptedUnderline(_ o: EdObject) -> UnderlineLook? {
        let d = o.data
        let pts: [Double] = EdObject.numbers(d["points"])
        let sw = num(d["strokeWidth"], 2)
        let colour = d["stroke"] as? String ?? ""
        guard d["kind"] as? String == "line", pts.count >= 4, pts.count % 2 == 0, sw > 0, !colour.isEmpty else { return nil }
        func page(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y).applying(o.transform) }
        var parts: [EdObject] = [o]
        var style: UnderlineStyle = d["dotted"] as? Bool == true ? .dotted : d["dash"] as? Bool == true ? .dashed : .straight
        var height = 1.0, spacing = 1.0
        var a = page(pts[0], pts[1])
        var b = page(pts[pts.count - 2], pts[1])
        if let w = UnderlineGeometry.sampledWave(pts) {
            style = .wavy
            height = w.amp / max(2.2, sw * 1.2)
            spacing = w.length / max(9, sw * 5)
        } else if let amp = UnderlineGeometry.sampledSwoosh(pts) {
            style = .swoosh
            height = amp / max(3, sw * 1.6)
        } else if pts.count == 4 {
            b = page(pts[2], pts[3])
            if let g = o.groupId {
                // only a double line: the other groups are ornaments, not to be taken apart
                let group = model.on(o.ownerId).filter { $0.groupId == g }
                guard group.count == 2, let other = group.first(where: { $0.id != o.id }), other.data["ul"] == nil,
                      other.data["kind"] as? String == "line", abs(other.x - o.x) < 0.5, abs(other.width - o.width) < 0.5,
                      EdObject.numbers(other.data["points"]).count == 4 else { return nil }
                parts = group
                style = .double
                height = abs(other.y - o.y) / max(3, sw * 1.6)
                let shift = CGFloat((other.y - o.y) / 2)
                a.y += shift
                b.y += shift
            }
        } else {
            return nil
        }
        return UnderlineLook(parts: parts, id: newId(), style: style, height: height, spacing: spacing, width: sw, colour: colour, a: a, b: b, adopted: true)
    }

    /// the changes that make `old` look like `new` (the same items where they can be, so undo and sync follow)
    func underlineChanges(_ old: UnderlineLook, _ new: UnderlineLook) -> (changes: [(String, EdObject?)], ids: [String]) {
        let parts = old.parts.sorted { $0.z < $1.z }
        guard let first = parts.first else { return ([], []) }
        let dx = Double(new.b.x - new.a.x), dy = Double(new.b.y - new.a.y)
        let length = hypot(dx, dy)
        // made level from the start, then turned to the line's own slant (never upside down)
        let dir: Double = dx < 0 ? -1 : 1
        let turn: Double = atan2(dy * dir, dx * dir)
        let shapes = UnderlineGeometry.parts(style: new.style.rawValue, start: Double(new.a.x), end: Double(new.a.x) + dir * length, y: Double(new.a.y),
                                             width: new.width, height: new.height, spacing: new.spacing)
        let note: [String: Any] = ["id": new.id, "style": new.style.rawValue, "h": new.height, "s": new.spacing, "sw": new.width, "n": shapes.count]
        let group: String? = first.groupId ?? (shapes.count > 1 ? new.id : nil)
        var changes: [(String, EdObject?)] = []
        var ids: [String] = []
        for (i, s) in shapes.enumerated() {
            let source: EdObject = i < parts.count ? parts[i] : first
            var made = underlineData(s, colour: new.colour, turn: turn, pivot: new.a, a: new.a, b: new.b, note: note)
            if let layer = source.data["layer"] { made.data["layer"] = layer }
            // see-through as it was set (the marker band has its own)
            if old.style != .marker, new.style != .marker, let op = first.data["opacity"] { made.data["opacity"] = op }
            var d = source.raw
            let id: String = i < parts.count ? source.id : newId()
            d["id"] = id
            d["x"] = Double(made.rect.minX); d["y"] = Double(made.rect.minY)
            d["width"] = Double(max(2, made.rect.width)); d["height"] = Double(max(2, made.rect.height))
            d["rotation"] = 0
            d["z"] = i < parts.count ? source.z : parts[parts.count - 1].z + 0.001 * Double(i)
            d["data"] = made.data
            d["updatedAt"] = isoNow()
            if let g = group { d["groupId"] = g }
            if let o = EdObject(d) { changes.append((id, o)); ids.append(id) }
        }
        if parts.count > shapes.count { for extra in parts[shapes.count...] { changes.append((extra.id, nil)) } }
        return (changes, ids)
    }

    func editedLook(_ look: UnderlineLook, _ edit: UnderlineEdit) -> UnderlineLook {
        var n = look
        switch edit {
        case .style(let s):
            if s != look.style {
                let adjust = underlineAdjust(s)
                n.style = s
                n.height = adjust.height
                n.spacing = adjust.spacing
            }
        case .height(let v): n.height = v
        case .spacing(let v): n.spacing = v
        case .width(let v): n.width = v
        case .colour(let c): n.colour = c
        case .reset: n.height = 1; n.spacing = 1
        }
        return n
    }

    /// change the selected underlines. `live`: part of a slider drag (one undo step for the whole drag)
    func editSelectedUnderlines(_ edit: UnderlineEdit, live: Bool) {
        var changes: [(String, EdObject?)] = []
        var keep = Set(selection)
        var added: [String] = []
        for look in underlineLooks(selected()) {
            let made = underlineChanges(look, editedLook(look, edit))
            changes += made.changes
            look.parts.forEach { keep.remove($0.id) }
            added += made.ids
        }
        if changes.isEmpty { return }
        selection = selection.filter { keep.contains($0) } + added
        if live { model.live(changes) } else { model.commit(changes) }
        drawSelection()
    }

    // MARK: the panel (style, height, spacing)

    func openUnderlinePanel(from anchor: UIView?, forSelection: Bool) {
        let panel = UnderlinePanel()
        panel.host = self
        panel.forSelection = forSelection
        panel.build()
        presentOptionPanel(panel, from: anchor)
    }
}

/// Style tiles, a live picture, Height and Spacing (only where the style has them), Reset; for underlines
/// already on the page also colour and thickness.
final class UnderlinePanel: OptionPanel {
    weak var host: EditorViewController?
    var forSelection = false
    let heightSlider = UISlider()
    let spacingSlider = UISlider()
    let widthSlider = UISlider()
    private let picture = UIImageView()
    private var tiles: [UIButton] = []
    private var heightRow = UIStackView()
    private var spacingRow = UIStackView()
    private let heightValue = UILabel()
    private let spacingValue = UILabel()
    private let widthValue = UILabel()
    private let resetButton = UIButton(type: .system)
    private var dragging = false

    private func current() -> (style: UnderlineStyle, height: Double, spacing: Double, width: Double, colour: String)? {
        guard let h = host else { return nil }
        if forSelection {
            guard let l = h.underlineLooks(h.selected()).first else { return nil }
            return (l.style, l.height, l.spacing, l.width, l.colour)
        }
        let style = h.underlineStyle
        let adjust = h.underlineAdjust(style)
        return (style, adjust.height, adjust.spacing, h.underlineWidth, h.config.shape["stroke"] as? String ?? "#1d1d1f")
    }

    private func apply(_ edit: UnderlineEdit, live: Bool) {
        guard let h = host else { return }
        if forSelection {
            h.editSelectedUnderlines(edit, live: live)
        } else {
            let style = h.underlineStyle
            let adjust = h.underlineAdjust(style)
            switch edit {
            case .style(let s): h.underlineStyle = s
            case .height(let v): h.setUnderlineAdjust(style, height: v, spacing: adjust.spacing)
            case .spacing(let v): h.setUnderlineAdjust(style, height: adjust.height, spacing: v)
            case .reset: h.setUnderlineAdjust(style, height: 1, spacing: 1)
            case .width, .colour: break
            }
        }
        refresh()
    }

    private func row(_ title: String, _ slider: UISlider, _ value: UILabel, _ range: ClosedRange<Double>, _ edit: @escaping (Double) -> UnderlineEdit) -> UIStackView {
        let name = UILabel()
        name.text = title
        name.font = .systemFont(ofSize: 14)
        name.widthAnchor.constraint(equalToConstant: 70).isActive = true
        value.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        value.textAlignment = .right
        value.widthAnchor.constraint(equalToConstant: 46).isActive = true
        slider.minimumValue = Float(range.lowerBound)
        slider.maximumValue = Float(range.upperBound)
        slider.accessibilityLabel = "Underline " + title.lowercased()
        slider.addAction(UIAction { [weak self] _ in self?.dragBegan() }, for: .touchDown)
        slider.addAction(UIAction { [weak self, weak slider] _ in
            guard let self = self, let s = slider else { return }
            self.apply(edit((Double(s.value) * 20).rounded() / 20), live: self.dragging)
        }, for: .valueChanged)
        slider.addAction(UIAction { [weak self] _ in self?.dragEnded() }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        let r = UIStackView(arrangedSubviews: [name, slider, value])
        r.spacing = 8
        r.alignment = .center
        return r
    }

    private func dragBegan() {
        guard forSelection, !dragging, let h = host else { return }
        dragging = true
        h.model.beginGesture()
    }

    private func dragEnded() {
        guard dragging else { return }
        dragging = false
        host?.model.endGesture()
    }

    func build() {
        guard let h = host, let now = current() else { return }
        addSection("Style")
        let styles = UnderlineStyle.allCases
        let pictures: [(UIImage?, String?)] = styles.map { s in (s.preview(.label, width: 80).withRenderingMode(.alwaysTemplate), s.title) }
        tiles = addTiles(pictures, selected: [styles.firstIndex(of: now.style) ?? 0], perRow: 3, height: 54,
                         ids: styles.map { "underline-style-" + $0.rawValue }) { [weak self] i, _ in self?.apply(.style(styles[i]), live: false) }
        picture.backgroundColor = UIColor.secondarySystemFill
        picture.layer.cornerRadius = 12
        picture.contentMode = .center
        picture.heightAnchor.constraint(equalToConstant: 60).isActive = true
        add(picture)
        heightRow = row("Height", heightSlider, heightValue, UnderlineGeometry.heightRange) { .height($0) }
        spacingRow = row("Spacing", spacingSlider, spacingValue, UnderlineGeometry.spacingRange) { .spacing($0) }
        add(heightRow)
        add(spacingRow)
        resetButton.setTitle("Reset", for: .normal)
        resetButton.accessibilityIdentifier = "underline-reset"
        resetButton.addAction(UIAction { [weak self] _ in self?.apply(.reset, live: false) }, for: .touchUpInside)
        add(resetButton)
        if forSelection {
            addSection("Line colour")
            addColours(h.config.inkPalette, selected: now.colour, invert: h.config.invert) { [weak self] c in self?.apply(.colour(c), live: false) }
            add(row("Thickness", widthSlider, widthValue, 0.5...12) { .width($0) })
        }
        refresh()
    }

    private func refresh() {
        guard let h = host, let v = current() else { return }
        heightRow.isHidden = !v.style.hasHeight
        spacingRow.isHidden = !v.style.hasSpacing
        resetButton.isHidden = !v.style.hasHeight && !v.style.hasSpacing
        heightSlider.value = Float(v.height)
        spacingSlider.value = Float(v.spacing)
        widthSlider.value = Float(v.width)
        heightValue.text = "\(Int((v.height * 100).rounded()))%"
        spacingValue.text = "\(Int((v.spacing * 100).rounded()))%"
        widthValue.text = String(format: "%.1f", v.width)
        picture.image = v.style.preview(Invert.show(v.colour, h.config.invert), sw: CGFloat(v.width), width: 268, height: 56, amount: v.height, spacing: v.spacing)
        for (i, b) in tiles.enumerated() {
            let lit = UnderlineStyle.allCases[i] == v.style
            b.configuration?.background.backgroundColor = lit ? UIColor.tintColor.withAlphaComponent(0.18) : UIColor.secondarySystemFill
            b.configuration?.background.strokeColor = lit ? UIColor.tintColor : .clear
            b.configuration?.background.strokeWidth = lit ? 1.5 : 0
        }
        view.setNeedsLayout()
    }

    override func viewWillDisappear(_ animated: Bool) {
        dragEnded()
        super.viewWillDisappear(animated)
    }
}
