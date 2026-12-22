import UIKit

/// Text boxes drawn natively (like the classic editor's TextNode): plain text, heading, sticky note, callout and
/// checklist — instant while you type, resize or turn them (they used to be pictures made by the web app).
enum TextDraw {
    static let lineHeight: CGFloat = 1.3
    static let checkRow: CGFloat = 1.7
    /// the app's main colour (callout bar), set by the editor
    static var accentHex = "#0a84ff"

    struct Style {
        let variant: String
        let font: UIFont
        let size: CGFloat
        let pad: CGFloat
        let align: NSTextAlignment
    }

    static func style(_ d: [String: Any]) -> Style {
        let variant = d["variant"] as? String ?? "text"
        let size = CGFloat(max(4, num(d["fontSize"], 20)))
        let font = EditorViewController.uiFont(d["font"] as? String, size: size, bold: (d["bold"] as? Bool ?? false) || variant == "heading", italic: d["italic"] as? Bool ?? false)
        let align: NSTextAlignment = { switch d["align"] as? String { case "center": return .center; case "right": return .right; default: return .left } }()
        return Style(variant: variant, font: font, size: size, pad: CGFloat(EditorViewController.textPad[variant] ?? 4), align: align)
    }

    static func attributes(_ s: Style, color: UIColor) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        let lh = s.size * lineHeight
        p.minimumLineHeight = lh
        p.maximumLineHeight = lh
        p.alignment = s.align
        p.lineBreakMode = .byWordWrapping
        // the extra line space split above and below the letters (like the web's line height)
        return [.font: s.font, .foregroundColor: color, .paragraphStyle: p, .baselineOffset: max(0, (lh - s.font.lineHeight) / 2)]
    }

    /// the height the text needs at the item's width
    static func fitHeight(_ o: EdObject) -> Double {
        let d = o.data
        let s = style(d)
        if s.variant == "checklist" {
            let n = max(1, (d["items"] as? [[String: Any]])?.count ?? 0)
            return Double(s.pad * 2 + CGFloat(n) * s.size * checkRow)
        }
        let text = (d["text"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Text"
        let w = max(10, CGFloat(o.width) - s.pad * 2)
        if RichText.hasStyles(d) {
            let a = RichText.attributed(text, styles: RichText.styles(d, length: (text as NSString).length), d: d, scale: 1, color: { parseColor($0) })
            let h = a.boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], context: nil).height
            return Double(ceil(max(h, s.size * lineHeight) + s.pad * 2))
        }
        let h = (text as NSString).boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], attributes: attributes(s, color: .black), context: nil).height
        return Double(ceil(max(h, s.size * lineHeight) + s.pad * 2))
    }

    /// where a text box's words sit, for handwriting that takes its place: its padding, first baseline, line
    /// spacing, alignment and the lines as they're broken on screen
    static func place(_ o: EdObject) -> [String: Any] {
        let d = o.data
        let s = style(d)
        let text = d["text"] as? String ?? ""
        let lh = s.size * lineHeight
        let store = NSTextStorage(string: text, attributes: attributes(s, color: .black))
        let lm = NSLayoutManager()
        let box = NSTextContainer(size: CGSize(width: max(10, CGFloat(o.width) - s.pad * 2), height: .greatestFiniteMagnitude))
        box.lineFragmentPadding = 0
        lm.addTextContainer(box)
        store.addLayoutManager(lm)
        lm.ensureLayout(for: box)
        var lines: [String] = []
        lm.enumerateLineFragments(forGlyphRange: lm.glyphRange(for: box)) { _, _, _, glyphs, _ in
            let r = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            lines.append((text as NSString).substring(with: r).trimmingCharacters(in: .newlines))
        }
        let align = s.align == .center ? "center" : s.align == .right ? "right" : "left"
        return ["pad": Double(s.pad), "firstBaseline": Double(s.pad + (lh - s.font.lineHeight) / 2 + s.font.ascender), "lineHeight": Double(lh),
                "align": align, "lines": lines]
    }

    static func layer(_ o: EdObject, invert: Bool) -> CALayer {
        let l = TextItemLayer()
        l.item = o
        l.invert = invert
        let h = max(o.height, fitHeight(o))
        // room for the sticky's shadow around the box; the turning point (and the position) is the box's own
        // corner, 12 in from the layer's edge — with the layer's edge there, drawn text sat 12 right and 12 down
        // from where it is typed, so it jumped when typing ended
        l.bounds = CGRect(x: -12, y: -12, width: o.width + 24, height: h + 24)
        l.anchorPoint = CGPoint(x: 12 / (o.width + 24), y: 12 / (h + 24))
        l.position = CGPoint(x: o.x, y: o.y)
        l.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(o.rotation * .pi / 180)))
        l.contentsScale = 4 // sharp when zoomed in
        l.needsDisplayOnBoundsChange = true
        l.setNeedsDisplay()
        return l
    }

    static func draw(_ o: EdObject, invert: Bool, in ctx: CGContext) {
        let d = o.data
        let s = style(d)
        let w = CGFloat(o.width), h = CGFloat(max(o.height, fitHeight(o)))
        let box = CGRect(x: 0, y: 0, width: w, height: h)
        let fill = d["fill"] as? String ?? ""
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        switch s.variant {
        case "sticky":
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 10, color: UIColor(white: 0, alpha: 0.12).cgColor)
            parseColor(fill.isEmpty ? "#ffe680" : fill).setFill()
            UIBezierPath(roundedRect: box, cornerRadius: 6).fill()
            ctx.restoreGState()
        case "callout":
            parseColor(fill.isEmpty ? "#e6f0ff" : fill).setFill()
            UIBezierPath(roundedRect: box, cornerRadius: 12).fill()
            parseColor(accentHex).setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 8, width: 4, height: max(0, h - 16)), cornerRadius: 2).fill()
        default:
            if !fill.isEmpty {
                parseColor(fill).setFill()
                UIBezierPath(roundedRect: box, cornerRadius: 8).fill()
            }
        }
        // plain text follows an inverted page; text on its own background keeps its colours
        let hex = d["color"] as? String ?? "#1d1d1f"
        let ink = parseColor(invert && s.variant != "sticky" && s.variant != "callout" && fill.isEmpty ? Invert.hex(hex) : hex)
        if s.variant == "checklist" {
            let items = (d["items"] as? [[String: Any]]) ?? []
            if items.isEmpty {
                ("Checklist" as NSString).draw(at: CGPoint(x: s.pad, y: s.pad), withAttributes: [.font: s.font, .foregroundColor: ink.withAlphaComponent(0.35)])
                return
            }
            let rowH = s.size * checkRow
            let side = s.size * 0.95
            for (i, it) in items.enumerated() {
                let y = s.pad + CGFloat(i) * rowH
                let done = it["done"] as? Bool ?? false
                let r = CGRect(x: s.pad, y: y + (rowH - side) / 2, width: side, height: side)
                let p = UIBezierPath(roundedRect: r, cornerRadius: side * 0.28)
                p.lineWidth = 1.6
                if done {
                    UIColor(red: 0.2, green: 0.78, blue: 0.35, alpha: 1).setFill()
                    p.fill()
                    let t = UIBezierPath()
                    t.move(to: CGPoint(x: r.minX + side * 0.22, y: y + rowH / 2))
                    t.addLine(to: CGPoint(x: r.minX + side * 0.42, y: y + rowH / 2 + side * 0.2))
                    t.addLine(to: CGPoint(x: r.minX + side * 0.78, y: y + rowH / 2 - side * 0.22))
                    t.lineWidth = 2
                    t.lineCapStyle = .round
                    t.lineJoinStyle = .round
                    UIColor.white.setStroke()
                    t.stroke()
                } else {
                    ink.withAlphaComponent(0.6).setStroke()
                    p.stroke()
                }
                var a = attributes(s, color: done ? ink.withAlphaComponent(0.5) : ink)
                if done { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                let para = (a[.paragraphStyle] as! NSParagraphStyle).mutableCopy() as! NSMutableParagraphStyle
                para.lineBreakMode = .byTruncatingTail
                a[.paragraphStyle] = para
                let tx = s.pad + side + 10
                ((it["text"] as? String ?? "") as NSString).draw(with: CGRect(x: tx, y: y + (rowH - s.size * lineHeight) / 2 + 2, width: max(10, w - tx - s.pad), height: s.size * lineHeight), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: a, context: nil)
            }
            return
        }
        let raw = d["text"] as? String ?? ""
        let text = raw.isEmpty ? "Text" : raw
        if !raw.isEmpty, RichText.hasStyles(d) {
            let follow = invert && s.variant != "sticky" && s.variant != "callout" && fill.isEmpty
            let a = RichText.attributed(raw, styles: RichText.styles(d, length: (raw as NSString).length), d: d, scale: 1, color: { parseColor(follow ? Invert.hex($0) : $0) })
            a.draw(with: CGRect(x: s.pad, y: s.pad, width: max(10, w - s.pad * 2), height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], context: nil)
            return
        }
        let a = attributes(s, color: raw.isEmpty ? ink.withAlphaComponent(0.35) : ink)
        (text as NSString).draw(with: CGRect(x: s.pad, y: s.pad, width: max(10, w - s.pad * 2), height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], attributes: a, context: nil)
    }
}

final class TextItemLayer: CALayer {
    var item: EdObject?
    var invert = false
    override init() { super.init() }
    override init(layer: Any) {
        super.init(layer: layer)
        if let l = layer as? TextItemLayer { item = l.item; invert = l.invert }
    }
    required init?(coder: NSCoder) { super.init(coder: coder) }
    override func draw(in ctx: CGContext) {
        guard let o = item else { return }
        // bounds start at (-12, -12): the item's own box begins at 0, 0
        TextDraw.draw(o, invert: invert, in: ctx)
    }
}
