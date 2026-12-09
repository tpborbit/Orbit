import UIKit

/// The colours of the editor's bars, chosen in Settings › Toolbar:
///  - toolbarColor / toolbarInk: the pen toolbar's background (none: see-through) and its icons
///  - headerColor / headerInk: the top bar's tabs and buttons, background and icons
/// Icons left on "Auto" turn dark over light backgrounds and light over dark ones (for the see-through toolbar:
/// over whatever page is behind it), so they always show — newer iPadOS made the glass so clear that white
/// icons disappeared over white paper.
extension EditorViewController {
    private func opt(_ key: String) -> UIColor? {
        resolveBarColour(config.options[key] as? String, ink: key.hasSuffix("Ink"))
    }

    /// a stored bar colour: "" = Auto (nil), "theme", "theme:<name>" or #hex
    func resolveBarColour(_ v: String?, ink: Bool) -> UIColor? {
        guard let hex = v, !hex.isEmpty else { return nil }
        let key = ink ? "Ink" : ""

        // "theme": the app theme's colour — itself for icons, a soft shade of it for backgrounds
        if hex.hasPrefix("theme:") {
            let name = String(hex.dropFirst(6))
            if let v = config.themePalette[name] { return shellColor(v, accent) }
            return name == "accent" ? accent : nil
        }
        if hex == "theme" {
            if key.hasSuffix("Ink") { return accent }
            return config.darkUI ? accent.blend(UIColor(red: 0.08, green: 0.07, blue: 0.09, alpha: 1), 0.72) : accent.blend(.white, 0.82)
        }
        return parseColor(hex)
    }

    static func isLight(_ c: UIColor) -> Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard c.getRed(&r, green: &g, blue: &b, alpha: &a) else { return false }
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.6
    }
    static let darkInk = UIColor(white: 0.12, alpha: 0.94)
    static let lightInk = UIColor(white: 0.97, alpha: 0.94)
    private static func ink(over light: Bool) -> UIColor { light ? darkInk : lightInk }

    /// the top bar's own backing (each button group and tab sits on it)
    var headerFill: UIColor {
        if let c = opt("headerColor") { return c.withAlphaComponent(0.95) }
        return config.darkUI ? UIColor(red: 0.13, green: 0.12, blue: 0.14, alpha: 0.92) : UIColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 0.95)
    }

    /// each bar item's own colours (Settings › Bar colours): bar:nav|tabs|view|pages|more, tab:<id>, tool:<key>, row:tools|options
    var barItems: [String: [String: String]] { config.options["barItems"] as? [String: [String: String]] ?? [:] }
    func itemColours(_ key: String) -> (bg: UIColor?, ink: UIColor?) {
        guard let d = barItems[key] else { return (nil, nil) }
        let bg = resolveBarColour(d["bg"], ink: false)
        let ink = resolveBarColour(d["ink"], ink: true) ?? bg.map { EditorViewController.ink(over: EditorViewController.isLight($0)) }
        return (bg, ink)
    }

    /// the app's own folder-tab colours in order (Notebooks, Today, Planner, Tasks, Focus, Study)
    func paperTab(_ k: Int) -> UIColor {
        let p = config.themePalette
        let seq: [UIColor] = [
            config.darkUI ? UIColor(white: 0.24, alpha: 1) : UIColor(red: 0.94, green: 0.925, blue: 0.894, alpha: 1),
            shellColor(p["pMid"], UIColor(red: 0.73, green: 0.78, blue: 0.80, alpha: 1)),
            shellColor(p["pDark"], UIColor(red: 0.29, green: 0.23, blue: 0.19, alpha: 1)),
            shellColor(p["pSand"], UIColor(red: 0.79, green: 0.69, blue: 0.54, alpha: 1)),
            UIColor(red: 0.847, green: 0.812, blue: 0.769, alpha: 1),
            shellColor(p["pLight"], UIColor(red: 0.91, green: 0.79, blue: 0.80, alpha: 1)),
        ]
        return seq[((k % 6) + 6) % 6]
    }

    /// a tab's own colour, if it has one: Settings › Bar colours › Notebook tabs (by position: tab n and n+6 match)
    func tabBase(_ id: String) -> UIColor? {
        if let c = itemColours("tab:\(id)").bg { return c }
        if config.options["tabMode"] as? String == "paper", let i = config.openDocs.firstIndex(where: { $0.id == id }) {
            return itemColours("tabpos:\(i % 6)").bg ?? paperTab(i)
        }
        return itemColours("bar:tabs").bg
    }

    /// a notebook tab's backing (the chosen one a little stronger)
    func tabFill(on: Bool, id: String = "") -> UIColor {
        if let c = tabBase(id) ?? opt("headerColor") {
            let light = EditorViewController.isLight(c)
            return on ? c.blend(light ? .black : .white, 0.12).withAlphaComponent(0.96) : c.withAlphaComponent(0.94)
        }
        return config.darkUI ? UIColor(white: on ? 0.27 : 0.15, alpha: 0.94) : UIColor(white: on ? 1 : 0.93, alpha: 0.96)
    }

    var headerInk: UIColor { opt("headerInk") ?? EditorViewController.ink(over: EditorViewController.isLight(headerFill)) }

    var toolbarInk: UIColor {
        if let c = opt("toolbarInk") { return c }
        if let bg = opt("toolbarColor") { return EditorViewController.ink(over: EditorViewController.isLight(bg)) }
        return EditorViewController.ink(over: toolbarOverLight)
    }

    /// the bars' backgrounds (again after Settings changed them, also for a notebook kept ready), then their icons
    func applyChromeLook() {
        let bg = opt("toolbarColor")
        for bar in [toolBar, chrome.optionsBar] {
            if let bg = bg {
                bar.effect = UIBlurEffect(style: EditorViewController.isLight(bg) ? .systemThinMaterialLight : .systemThinMaterialDark)
                bar.contentView.backgroundColor = bg.withAlphaComponent(0.92)
                bar.layer.borderWidth = 0.5
            } else {
                // see-through: only the icons, over the page
                bar.effect = nil
                bar.backgroundColor = .clear
                bar.contentView.backgroundColor = .clear
                bar.layer.borderWidth = 0
            }
        }
        for g in glasses(in: topBar) { g.contentView.backgroundColor = headerFill }
        chrome.tabs?.rebuild()
        checkToolbarBackdrop(force: true)
        paintChrome()
    }

    private func glasses(in v: UIView) -> [UIVisualEffectView] {
        v.subviews.flatMap { s -> [UIVisualEffectView] in
            if let g = s as? UIVisualEffectView, g.layer.cornerRadius > 0 { return [g] + glasses(in: g.contentView) }
            return glasses(in: s)
        }
    }

    /// icons and labels of both bars in their colours (cheap; run after every layout, so new buttons match too)
    func paintChrome() {
        // the items with their own colours (backgrounds now; icons painted after the bars, which leave them be)
        var own: [(String, UIView, UIColor)] = []
        func find(_ v: UIView, _ test: (UIView) -> Bool) -> UIView? {
            if test(v) { return v }
            for s in v.subviews { if let f = find(s, test) { return f } }
            return nil
        }
        for (tag, key) in [(101, "bar:nav"), (202, "bar:view"), (203, "bar:pages"), (204, "bar:more")] {
            guard let g = find(topBar, { $0.tag == tag }) as? UIVisualEffectView else { continue }
            let c = itemColours(key)
            g.contentView.backgroundColor = c.bg?.withAlphaComponent(0.95) ?? headerFill
            if let i = c.ink { own.append((key, g, i)) }
        }
        if let tabs = chrome.tabs {
            if let i = itemColours("bar:tabs").ink { own.append(("bar:tabs", tabs, i)) }
            for id in config.openDocs.map({ $0.id }) {
                // a tab with its own colour: its own icons, or dark / light to suit it
                let base = tabBase(id)
                let ink = itemColours("tab:\(id)").ink ?? (base == nil ? nil : itemColours("bar:tabs").ink ?? EditorViewController.ink(over: EditorViewController.isLight(base!)))
                if let i = ink, let v = find(tabs, { $0.accessibilityIdentifier == id }) { own.append(("tab:\(id)", v, i)) }
            }
        }
        for (stack, key) in [(toolStack, "row:tools"), (optionStack, "row:options")] {
            let c = itemColours(key)
            stack.backgroundColor = c.bg?.withAlphaComponent(0.92) ?? .clear
            stack.layer.cornerRadius = c.bg == nil ? 0 : 18
            if let i = c.ink { own.append((key, stack, i)) }
        }
        for case let b as UIButton in toolStack.arrangedSubviews {
            guard let key = b.accessibilityIdentifier, key.hasPrefix("tool:") else { continue }
            let c = itemColours(key)
            if !b.accessibilityTraits.contains(.selected) { b.backgroundColor = c.bg ?? .clear }
            if let i = c.ink { own.append((key, b, i)) }
        }
        let skip = Set(own.map { ObjectIdentifier($0.1) })
        paint(topBar, area: "header", ink: headerInk, skip: skip)
        paint(toolBar, area: "tools", ink: toolbarInk, skip: skip)
        if chrome.optionsBar.superview != nil, chrome.optionsBar.superview !== toolBar.contentView { paint(chrome.optionsBar, area: "options", ink: toolbarInk, skip: skip) }
        for (key, v, ink) in own { paint(v, area: "item:\(key)", ink: ink, skip: skip, includeRoot: true) }
    }

    private func paint(_ root: UIView, area: String, ink: UIColor, skip: Set<ObjectIdentifier> = [], includeRoot: Bool = false) {
        // every colour painted before (by any bar or item), so an item taking or losing its own colour changes too
        let painted: [(CGFloat, CGFloat, CGFloat)] = chromeInkNow.values.map { c in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getRed(&r, green: &g, blue: &b, alpha: &a)
            return (r, g, b)
        }
        chromeInkNow[area] = ink
        var ir: CGFloat = 0, ig: CGFloat = 0, ib: CGFloat = 0, ia: CGFloat = 0
        ink.getRed(&ir, green: &ig, blue: &ib, alpha: &ia)
        func swap(_ c: UIColor?) -> UIColor? {
            guard let c = c else { return nil }
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard c.getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
            let standard = c.cgColor.colorSpace?.model == .monochrome && r > 0.85
            let last = painted.contains { abs(r - $0.0) < 0.01 && abs(g - $0.1) < 0.01 && abs(b - $0.2) < 0.01 }
            guard standard || last else { return nil }
            if abs(r - ir) < 0.01 && abs(g - ig) < 0.01 && abs(b - ib) < 0.01 { return nil }
            return UIColor(red: ir, green: ig, blue: ib, alpha: a)
        }
        func one(_ s: UIView) {
                if let b = s as? UIButton {
                    if let n = swap(b.tintColor) { b.tintColor = n }
                    if var c = b.configuration, let n = swap(c.baseForegroundColor) { c.baseForegroundColor = n; b.configuration = c }
                    if b.configuration == nil, let n = swap(b.titleColor(for: .normal)) { b.setTitleColor(n, for: .normal) }
                } else if let l = s as? UILabel, !(l.superview is UIButton) {
                    if let n = swap(l.textColor) { l.textColor = n }
                } else if let iv = s as? UIImageView, !(iv.superview is UIButton) {
                    if let n = swap(iv.tintColor) { iv.tintColor = n }
                }
                // faint chips and dividers (the chosen tool's backing…) follow the icons
                if let bg = s.backgroundColor, bg.cgColor.alpha < 0.35, let n = swap(bg) { s.backgroundColor = n }
        }
        func walk(_ v: UIView) {
            for s in v.subviews {
                // an item with its own icon colour is painted on its own
                if skip.contains(ObjectIdentifier(s)) { continue }
                one(s)
                walk(s)
            }
        }
        if includeRoot { one(root) }
        walk(root)
    }

    /// the see-through toolbar: is the page behind it light? (looked at while scrolling, at most 3× a second)
    func checkToolbarBackdrop(force: Bool = false) {
        guard opt("toolbarColor") == nil, opt("toolbarInk") == nil, view.window != nil else { return }
        let now = CACurrentMediaTime()
        guard force || now - chromeLookAt > 0.3 else { return }
        chromeLookAt = now
        let r = toolBar.frame
        guard r.width > 4, r.height > 4 else { return }
        // a tiny picture of what's behind the toolbar, averaged to one pixel
        var px = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let s: CGFloat = 0.06
        let size = CGSize(width: max(2, r.width * s), height: max(2, r.height * s))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { c in
            (view.backgroundColor ?? .black).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            c.cgContext.scaleBy(x: s, y: s)
            c.cgContext.translateBy(x: -r.minX, y: -r.minY)
            scroll.drawHierarchy(in: scroll.convert(scroll.bounds, to: view), afterScreenUpdates: false)
        }
        guard let cg = img.cgImage else { return }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let lum = (0.299 * Double(px[0]) + 0.587 * Double(px[1]) + 0.114 * Double(px[2])) / 255
        // a little give either side, so it doesn't flicker at the edge of a page
        let light = toolbarOverLight ? lum > 0.45 : lum > 0.6
        if light != toolbarOverLight {
            toolbarOverLight = light
            paintChrome()
        }
    }
}

extension UIColor {
    func blend(_ o: UIColor, _ k: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        o.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r + (r2 - r) * k, green: g + (g2 - g) * k, blue: b + (b2 - b) * k, alpha: a)
    }
}
