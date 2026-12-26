import UIKit

/// one letter's own style inside a text box (nil = as the box)
struct CharStyle: Equatable {
    var b: Bool?
    var i: Bool?
    var u: Bool?
    var c: String?
    var z: Double?
    var isEmpty: Bool { b == nil && i == nil && u == nil && c == nil && z == nil }
}

/// Text boxes whose parts are styled differently (bold words, a red word, a bigger word…).
/// Saved as `data.spans`: [{s, e, b?, i?, u?, c?, z?}] in UTF-16 offsets of `data.text` (the web reads the same).
enum RichText {
    /// the colour a part was given (hex), so it survives inverted pages
    static let colorKey = NSAttributedString.Key("orbit.color")
    /// what the part is meant to be (1 = bold, 2 = italic): fonts without a bold face still keep it
    static let traitsKey = NSAttributedString.Key("orbit.traits")

    struct Base: Equatable {
        var bold: Bool
        var italic: Bool
        var underline: Bool
        var size: Double
        var color: String
        var font: String?
    }

    static func base(_ d: [String: Any]) -> Base {
        let variant = d["variant"] as? String ?? "text"
        return Base(bold: (d["bold"] as? Bool ?? false) || variant == "heading", italic: d["italic"] as? Bool ?? false,
                    underline: d["underline"] as? Bool ?? false, size: max(4, num(d["fontSize"], 20)),
                    color: (d["color"] as? String ?? "#1d1d1f").lowercased(), font: d["font"] as? String)
    }

    static func hasStyles(_ d: [String: Any]) -> Bool {
        !((d["spans"] as? [Any]) ?? []).isEmpty || (d["underline"] as? Bool ?? false)
    }

    /// per-letter styles from saved spans
    static func styles(_ d: [String: Any], length: Int) -> [CharStyle] {
        var out = [CharStyle](repeating: CharStyle(), count: length)
        for case let sp as [String: Any] in (d["spans"] as? [Any]) ?? [] {
            let s = max(0, Int(num(sp["s"], 0))), e = min(length, Int(num(sp["e"], 0)))
            guard e > s else { continue }
            var st = CharStyle()
            st.b = sp["b"] as? Bool
            st.i = sp["i"] as? Bool
            st.u = sp["u"] as? Bool
            st.c = (sp["c"] as? String)?.lowercased()
            if sp["z"] != nil { st.z = num(sp["z"], 20) }
            for k in s..<e { out[k] = st }
        }
        return out
    }

    /// drops what equals the box
    static func normalize(_ s: CharStyle, _ base: Base) -> CharStyle {
        var n = s
        if n.b == base.bold { n.b = nil }
        if n.i == base.italic { n.i = nil }
        if n.u == base.underline { n.u = nil }
        if n.c == base.color { n.c = nil }
        if let z = n.z, abs(z - base.size) < 0.25 { n.z = nil }
        return n
    }

    static func spans(_ styles: [CharStyle], base: Base) -> [[String: Any]] {
        var out: [[String: Any]] = []
        var k = 0
        while k < styles.count {
            let st = normalize(styles[k], base)
            var e = k + 1
            while e < styles.count, normalize(styles[e], base) == st { e += 1 }
            if !st.isEmpty {
                var sp: [String: Any] = ["s": k, "e": e]
                if let v = st.b { sp["b"] = v }
                if let v = st.i { sp["i"] = v }
                if let v = st.u { sp["u"] = v }
                if let v = st.c { sp["c"] = v }
                if let v = st.z { sp["z"] = v }
                out.append(sp)
            }
            k = e
        }
        return out
    }

    /// the text with its parts styled, at `scale` (the zoom while typing, 1 when drawn on the page)
    static func attributed(_ text: String, styles: [CharStyle], d: [String: Any], scale: CGFloat, color: (String) -> UIColor) -> NSAttributedString {
        let b = base(d)
        let s0 = TextDraw.style(d)
        let st = TextDraw.Style(variant: s0.variant, font: EditorViewController.uiFont(b.font, size: CGFloat(b.size) * scale, bold: b.bold, italic: b.italic),
                                size: CGFloat(b.size) * scale, pad: s0.pad * scale, align: s0.align)
        var baseAttrs = TextDraw.attributes(st, color: color(b.color))
        baseAttrs[traitsKey] = NSNumber(value: (b.bold ? 1 : 0) | (b.italic ? 2 : 0))
        if b.underline { baseAttrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        // a bigger part makes its line taller (the line's height is no longer fixed)
        if styles.contains(where: { ($0.z ?? 0) > b.size + 0.25 }), let p = (baseAttrs[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle {
            p.maximumLineHeight = 0
            baseAttrs[.paragraphStyle] = p
        }
        let ns = text as NSString
        let out = NSMutableAttributedString(string: text, attributes: baseAttrs)
        var k = 0
        let n = min(ns.length, styles.count)
        while k < n {
            let sty = normalize(styles[k], b)
            var e = k + 1
            while e < n, normalize(styles[e], b) == sty { e += 1 }
            if !sty.isEmpty {
                var a = baseAttrs
                let bold = sty.b ?? b.bold, italic = sty.i ?? b.italic
                let size = CGFloat(sty.z ?? b.size) * scale
                let f = EditorViewController.uiFont(b.font, size: size, bold: bold, italic: italic)
                a[.font] = f
                a[traitsKey] = NSNumber(value: (bold ? 1 : 0) | (italic ? 2 : 0))
                a[.baselineOffset] = max(0, (CGFloat(b.size) * scale * TextDraw.lineHeight - f.lineHeight) / 2)
                if let c = sty.c { a[.foregroundColor] = color(c); a[colorKey] = c }
                if sty.u ?? b.underline { a[.underlineStyle] = NSUnderlineStyle.single.rawValue } else { a[.underlineStyle] = nil }
                out.setAttributes(a, range: NSRange(location: k, length: e - k))
            }
            k = e
        }
        return out
    }

    /// reads the styles back from what is being typed (including the iPad's own B / I / U menu)
    static func extract(_ a: NSAttributedString, base: Base, scale: CGFloat) -> [CharStyle] {
        var out = [CharStyle](repeating: CharStyle(), count: a.length)
        a.enumerateAttributes(in: NSRange(location: 0, length: a.length)) { attrs, r, _ in
            var st = CharStyle()
            let bits = (attrs[traitsKey] as? NSNumber)?.intValue ?? ((base.bold ? 1 : 0) | (base.italic ? 2 : 0))
            var bold = bits & 1 != 0, italic = bits & 2 != 0
            if let f = attrs[.font] as? UIFont {
                // the font was changed under us (B / I in the iPad's menu): follow it
                let expect = EditorViewController.uiFont(base.font, size: f.pointSize, bold: bold, italic: italic).fontDescriptor.symbolicTraits
                let has = f.fontDescriptor.symbolicTraits
                // (a symbol usually comes from another font, which has no bold: that isn't a choice)
                if !TextSymbols.only((a.string as NSString).substring(with: r)) {
                    if has.contains(.traitBold) != expect.contains(.traitBold) { bold.toggle() }
                    if has.contains(.traitItalic) != expect.contains(.traitItalic) { italic.toggle() }
                }
                let size = (Double(f.pointSize / max(0.01, scale)) * 2).rounded() / 2
                if abs(size - base.size) >= 0.25 { st.z = size }
            }
            if bold != base.bold { st.b = bold }
            if italic != base.italic { st.i = italic }
            let u = ((attrs[.underlineStyle] as? Int) ?? (attrs[.underlineStyle] as? NSNumber)?.intValue ?? 0) != 0
            if u != base.underline { st.u = u }
            if let c = (attrs[colorKey] as? String)?.lowercased(), c != base.color { st.c = c }
            for k in r.location..<(r.location + r.length) where k < out.count { out[k] = st }
        }
        return out
    }
}

// MARK: typing with styled parts

extension EditorViewController {
    var textColorMap: (String) -> UIColor {
        // typing in My handwriting: the ink shows the words
        if liveInk?.covers == true { return { (_: String) -> UIColor in .clear } }
        guard let id = editingText, let o = model.objects[id] else { return { parseColor($0) } }
        let d = o.data
        let variant = d["variant"] as? String ?? "text"
        let follow = config.invert && variant != "sticky" && variant != "callout" && (d["fill"] as? String ?? "").isEmpty
        return { follow ? parseColor(Invert.hex($0)) : parseColor($0) }
    }

    /// the letters' styles in the box being typed
    func currentTextStyles() -> [CharStyle] {
        guard let tv = textView, let id = editingText, let o = model.objects[id] else { return [] }
        if o.data["variant"] as? String == "checklist" { return [] }
        let len = ((tv.text ?? "") as NSString).length
        if let b = textBuilt, let a = tv.attributedText, a.length == len { return RichText.extract(a, base: b.base, scale: b.scale) }
        return RichText.styles(o.data, length: len)
    }

    /// lays the typed text out again (zoom, box style) keeping each part's style and the caret
    func rebuildTypedText(_ styles: [CharStyle]? = nil) {
        guard let tv = textView, let id = editingText, let o = model.objects[id], tv.markedTextRange == nil else { return }
        let st = styles ?? currentTextStyles()
        let d = o.data
        let z = CGFloat(zoom)
        let checklist = d["variant"] as? String == "checklist"
        let text = tv.text ?? ""
        let sel = tv.selectedRange
        tv.attributedText = RichText.attributed(text, styles: checklist ? [] : st, d: d, scale: z, color: textColorMap)
        textBuilt = (RichText.base(d), z)
        tv.selectedRange = sel
        // what's typed next looks like the letter before the caret (or the box when empty)
        let a = tv.attributedText ?? NSAttributedString()
        if a.length > 0 {
            let at = max(0, min(a.length - 1, sel.location - 1))
            tv.typingAttributes = a.attributes(at: at, effectiveRange: nil)
        } else {
            tv.typingAttributes = RichText.attributed(" ", styles: [], d: d, scale: z, color: textColorMap).attributes(at: 0, effectiveRange: nil)
        }
    }

    /// words are selected while typing: the text bar changes only them
    var textHasSelection: Bool { (textView?.selectedRange.length ?? 0) > 0 && editingText.flatMap { model.objects[$0] }?.data["variant"] as? String != "checklist" }

    /// the style the text bar shows: the selected words', else the box's
    func shownTextStyle() -> (bold: Bool, italic: Bool, underline: Bool, color: String, size: Double) {
        if let id = editingText, let o = model.objects[id] {
            let b = RichText.base(o.data)
            if textHasSelection, let tv = textView {
                let st = currentTextStyles()
                let r = tv.selectedRange
                let part = st[max(0, min(st.count - 1, r.location))..<min(st.count, r.location + r.length)]
                let first = part.first ?? CharStyle()
                return (part.allSatisfy { $0.b ?? b.bold }, part.allSatisfy { $0.i ?? b.italic }, part.allSatisfy { $0.u ?? b.underline }, first.c ?? b.color, first.z ?? b.size)
            }
            return (b.bold, b.italic, b.underline, b.color, b.size)
        }
        // typed handwriting selected: its own size and colour
        if let k = selectedInkStyle() { return (false, false, false, k.color, k.size) }
        let v = config.text["variant"] as? String ?? "text"
        return ((config.text["bold"] as? Bool ?? false) || v == "heading", config.text["italic"] as? Bool ?? false, config.text["underline"] as? Bool ?? false,
                (config.text["color"] as? String ?? "#1d1d1f").lowercased(), num(config.text["fontSize"], 20))
    }

    /// bold / italic / underline / colour / size on the selected words only
    @discardableResult
    func styleSelectedText(_ key: String, _ value: Any) -> Bool {
        guard textHasSelection, let tv = textView, ["bold", "italic", "underline", "color", "fontSize"].contains(key) else { return false }
        var st = currentTextStyles()
        let r = tv.selectedRange
        for k in r.location..<min(st.count, r.location + r.length) {
            switch key {
            case "bold": st[k].b = value as? Bool
            case "italic": st[k].i = value as? Bool
            case "underline": st[k].u = value as? Bool
            case "color": st[k].c = (value as? String)?.lowercased()
            default: st[k].z = num(value, 20)
            }
        }
        rebuildTypedText(st)
        positionTextView()
        textBarSig = nil
        rebuildTools()
        return true
    }

    /// the caret or selection moved: the bar follows (Selection / Whole box, and the selected words' style)
    func typedSelectionMoved() {
        let s = shownTextStyle()
        let sig = "\(textHasSelection)|\(s.bold)|\(s.italic)|\(s.underline)|\(s.color)|\(s.size)"
        if sig != textBarSig, tool == .text {
            textBarSig = sig
            rebuildTools()
        }
    }
}
