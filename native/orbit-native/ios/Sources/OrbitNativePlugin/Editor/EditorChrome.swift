import UIKit
import OrbitInk

/// Views of the Orbit-style chrome (kept here: extensions can't add stored properties).
final class ChromeViews {
    let headerLeft = UIVisualEffectView()
    let headerRight = UIStackView()
    let savedLabel = UILabel()
    let zoomLabel = UILabel()
    let toolsScroll = ChromeScroll()
    let optionsScroll = ChromeScroll()
    /// undo · redo · settings (scrolls too when the toolbar is narrow)
    let actionsScroll = ChromeScroll()
    let actionStack = UIStackView()
    let row = UIStackView()
    /// split view: the thin second row of the toolbar, and whether the compact layout is in use
    var thinRow: UIView?
    var compact = false
    /// drag to move the toolbar to any side · tap to choose (like the web's grip)
    let grip = UIButton(type: .system)
    /// left / right toolbar: the active tool's options float in their own bar beside it
    let optionsBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
    var axisConstraints: [NSLayoutConstraint] = []
    /// trims the tools strip to whole buttons
    var toolsFit: NSLayoutConstraint?
    var toolsFitFor: CGFloat = -1
    /// shown at the top of the ⋯ menu
    var isSaved = true
    /// open notebooks as tabs in the header
    var tabs: NotebookTabs?
    var paletteStack: UIStackView?
    var gripReady = false
    var paletteDrag: (from: Int, over: Int)?
    /// the toolbar minimised to one round button (like Notes on iPad)
    var mini: UIVisualEffectView?
    var miniButton: UIButton?
}

/// Orbit's editor chrome, rebuilt natively to look and behave like the web app's (Toolbar.tsx):
///  - header: ‹ back · page panel · title · Saved — zoom − % + fit · search · ‹ page › · •••
///  - one glass toolbar: tools (scrolls) | the active tool's colours & sizes (fixed width) | undo · redo · settings
///  - Pen: tap again for fountain / ballpoint / brush · Select: tap again for Box / Lasso
///  - 3 size slots per tool (tap the selected one again to adjust it)
///  - palette: tap the selected colour again to edit or remove it, rainbow + for sets / presets / custom colours /
///    picker, hold a colour ~0.4 s and drag to move it
///  - settings: show / hide / reorder tools, Pencil & touch
extension EditorViewController {
    var accent: UIColor { parseColor(config.accent) }
    var accentSoft: UIColor { accent.withAlphaComponent(0.32) }
    var chromeInk: UIColor { UIColor(white: 0.97, alpha: 0.94) }

    /// Lucide icon (same as the web app) or, failing that, an SF Symbol
    func icon(_ name: String, size: CGFloat = 20) -> UIImage? {
        if LucideData.icons[name] != nil { return Lucide.image(name, size: size) }
        if name == "laser" { return laserIcon(size) }
        if let tape = TapeIcon(rawValue: name) { return tape.image(size: size) }
        return UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size * 0.85, weight: .medium))
    }

    /// the web's laser icon (a red dot with a beam)
    func laserIcon(_ size: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
            let c = ctx.cgContext
            c.scaleBy(x: size / 24, y: size / 24)
            c.setLineCap(.round)
            let line: UIColor = toolbarInk
            c.setStrokeColor(line.cgColor)
            c.setLineWidth(2); c.move(to: CGPoint(x: 14, y: 10)); c.addLine(to: CGPoint(x: 20, y: 4)); c.strokePath()
            c.setStrokeColor(line.withAlphaComponent(0.24).cgColor)
            c.setLineWidth(4.5); c.move(to: CGPoint(x: 12.5, y: 11.5)); c.addLine(to: CGPoint(x: 19, y: 5)); c.strokePath()
            c.setFillColor(UIColor(red: 1, green: 0.18, blue: 0.33, alpha: 0.25).cgColor); c.fillEllipse(in: CGRect(x: 4, y: 10, width: 10, height: 10))
            c.setFillColor(UIColor(red: 1, green: 0.18, blue: 0.33, alpha: 1).cgColor); c.fillEllipse(in: CGRect(x: 6.4, y: 12.4, width: 5.2, height: 5.2))
        }.withRenderingMode(.alwaysOriginal)
    }

    /// frosted glass with the web's rim
    func glass(_ radius: CGFloat) -> UIVisualEffectView {
        let v = UIVisualEffectView(effect: UIBlurEffect(style: config.darkUI ? .systemThinMaterialDark : .systemThinMaterialLight))
        v.layer.cornerRadius = radius
        v.layer.cornerCurve = .continuous
        v.clipsToBounds = true
        // light theme over a white page: a firmer tint and a visible rim, so the bars stand out from the paper
        v.layer.borderWidth = config.darkUI ? 0.5 : 1
        v.layer.borderColor = (config.darkUI ? UIColor(white: 1, alpha: 0.16) : UIColor(white: 0, alpha: 0.14)).cgColor
        // near-solid, so each control reads clearly over any page (the header itself is see-through)
        v.contentView.backgroundColor = headerFill
        return v
    }

    func barButton(_ symbol: String, _ label: String, _ action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(icon(symbol, size: 16), for: .normal)
        b.tintColor = chromeInk
        b.accessibilityLabel = label
        b.addTarget(self, action: action, for: .touchUpInside)
        b.widthAnchor.constraint(equalToConstant: 32).isActive = true
        b.heightAnchor.constraint(equalToConstant: 32).isActive = true
        return b
    }

    func divider() -> UIView {
        let d = UIView()
        d.tag = 9001
        d.backgroundColor = config.darkUI ? UIColor(white: 1, alpha: 0.16) : UIColor(white: 0, alpha: 0.14)
        d.widthAnchor.constraint(equalToConstant: 1).isActive = true
        d.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return d
    }

    /// a round tool button (44 pt) like the web's GlassButton; active = accent-soft circle
    func toolButton(_ symbol: String, _ label: String, active: Bool, tint: UIColor? = nil, _ handler: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .custom)
        b.setImage(icon(symbol, size: 20), for: .normal)
        b.tintColor = tint ?? chromeInk
        b.backgroundColor = active ? accentSoft : .clear
        b.layer.cornerRadius = 20
        b.accessibilityLabel = label
        b.accessibilityTraits = active ? [.button, .selected] : .button
        b.addAction(UIAction { [weak self] _ in
            // split view: tapping the tool you're on again folds its second row (colours, sizes…) away / back
            if active, let self = self, self.chrome.compact, !self.verticalToolbar { self.toggleThinRow(); return }
            handler()
        }, for: .touchUpInside)
        b.widthAnchor.constraint(equalToConstant: 40).isActive = true
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        OrbitMotion.press(b)
        return b
    }

    /// choices in a row (text styles, shape kinds, eraser mode…): plain buttons, so a sideways drag scrolls
    /// the bar instead of sliding the selection like a segmented control did
    func segment(_ items: [(String, String)], selected: String, _ handler: @escaping (String) -> Void) -> UIView {
        let row = UIStackView()
        row.spacing = 4
        row.alignment = .center
        for (key, title) in items {
            let on = key == selected
            var c = UIButton.Configuration.plain()
            c.title = title
            c.baseForegroundColor = chromeInk
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
                var a = a; a.font = UIFont.systemFont(ofSize: 13, weight: .semibold); return a
            }
            c.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
            c.background.backgroundColor = on ? accentSoft : .clear
            c.background.cornerRadius = 10
            let b = UIButton(configuration: c)
            b.accessibilityTraits = on ? [.button, .selected] : .button
            b.heightAnchor.constraint(equalToConstant: 34).isActive = true
            b.addAction(UIAction { [weak self] _ in
                handler(key)
                // show the new choice at once
                for case let o as UIButton in row.arrangedSubviews {
                    let sel = o === b
                    o.configuration?.background.backgroundColor = sel ? self?.accentSoft : .clear
                    o.accessibilityTraits = sel ? [.button, .selected] : .button
                }
            }, for: .touchUpInside)
            row.addArrangedSubview(b)
        }
        return row
    }

    // MARK: building

    func buildBars() {
        applyDesk() // Samut's theme may have changed
        topBar.effect = nil
        // see-through: the page shows behind the header, and each control sits on its own near-solid glass
        topBar.backgroundColor = .clear
        topBar.isUserInteractionEnabled = true
        view.addSubview(topBar)
        view.addSubview(toolBar)
        toolBar.effect = UIBlurEffect(style: config.darkUI ? .systemThinMaterialDark : .systemThinMaterialLight)
        toolBar.layer.cornerRadius = 24
        toolBar.layer.cornerCurve = .continuous
        toolBar.clipsToBounds = true
        toolBar.layer.borderWidth = 0.5
        toolBar.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        // the toolbar's colours (Settings › Toolbar) are put on in applyChromeLook

        // header, left: ‹  ▯  title  ✓ Saved
        let left = glass(19)
        let back = barButton("chevron-left", "Back", #selector(back))
        let side = barButton("panel-left", "Pages", #selector(togglePageList))
        titleLabel.text = config.title
        titleLabel.textColor = chromeInk
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        // tap the name to rename the notebook
        titleLabel.isUserInteractionEnabled = true
        titleLabel.accessibilityTraits = .button
        titleLabel.accessibilityHint = "Rename notebook"
        titleLabel.gestureRecognizers?.forEach { titleLabel.removeGestureRecognizer($0) }
        titleLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(renameNotebook)))
        let saved = chrome.savedLabel
        saved.font = .systemFont(ofSize: 12, weight: .medium)
        saved.textColor = UIColor(white: 1, alpha: 0.7)
        setSaved(true)
        // (the saving status lives in the ⋯ menu now, not beside the title: less to look at while writing)
        saved.isHidden = true
        let lrow = UIStackView(arrangedSubviews: [back, side, titleLabel, saved])
        lrow.spacing = 6
        lrow.alignment = .center
        lrow.setCustomSpacing(18, after: titleLabel)
        lrow.translatesAutoresizingMaskIntoConstraints = false
        left.contentView.addSubview(lrow)
        NSLayoutConstraint.activate([
            lrow.leadingAnchor.constraint(equalTo: left.contentView.leadingAnchor, constant: 4),
            lrow.trailingAnchor.constraint(equalTo: left.contentView.trailingAnchor, constant: -12),
            lrow.centerYAnchor.constraint(equalTo: left.contentView.centerYAnchor),
            titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 300),
        ])
        topBar.contentView.addSubview(left)
        chrome.headerLeft.removeFromSuperview()

        // header, right: zoom pill · search · page pill · •••
        func pill(_ views: [UIView]) -> UIVisualEffectView {
            let p = glass(19)
            let r = UIStackView(arrangedSubviews: views)
            r.spacing = 2
            r.alignment = .center
            r.translatesAutoresizingMaskIntoConstraints = false
            p.contentView.addSubview(r)
            NSLayoutConstraint.activate([
                r.leadingAnchor.constraint(equalTo: p.contentView.leadingAnchor, constant: 4),
                r.trailingAnchor.constraint(equalTo: p.contentView.trailingAnchor, constant: -4),
                r.centerYAnchor.constraint(equalTo: p.contentView.centerYAnchor),
                p.heightAnchor.constraint(equalToConstant: 38),
            ])
            return p
        }
        // (no zoom − / % / + any more: pinch zooms; Fit stays, next to Search)
        let searchPill = pill([barButton("search", "Search", #selector(openSearch)), barButton("maximize", "Fit page", #selector(zoomFit))])
        pageLabel.textColor = chromeInk
        pageLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        pageLabel.textAlignment = .center
        pageLabel.isUserInteractionEnabled = true
        pageLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(askPage)))
        let pagePill = pill([barButton("chevron-left", "Previous page", #selector(prevPage)), pageLabel, barButton("chevron-right", "Next page", #selector(nextPage))])
        pageMenuButton.setImage(icon("ellipsis", size: 17), for: .normal)
        pageMenuButton.tintColor = chromeInk
        pageMenuButton.accessibilityLabel = "More"
        pageMenuButton.showsMenuAsPrimaryAction = true
        pageMenuButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
        pageMenuButton.heightAnchor.constraint(equalToConstant: 32).isActive = true
        updatePageMenu()
        let morePill = pill([pageMenuButton])
        morePill.tag = 204
        let right = chrome.headerRight
        right.arrangedSubviews.forEach { $0.removeFromSuperview() }
        searchPill.tag = 202
        pagePill.tag = 203
        [searchPill, pagePill, morePill].forEach { right.addArrangedSubview($0) }
        // a whiteboard: one canvas (no page list, page numbers or notebook tabs)
        side.isHidden = config.board
        pagePill.isHidden = config.board
        // open notebooks as tabs between the title and the right-hand pills
        chrome.tabs?.removeFromSuperview()
        let tabs = NotebookTabs(host: self)
        tabs.isHidden = config.board
        topBar.contentView.addSubview(tabs)
        chrome.tabs = tabs
        right.spacing = 8
        right.alignment = .center
        topBar.contentView.addSubview(right)
        focusPill = nil
        updateFocusPill() // the running timer goes back left of zoom
        left.tag = 101
        updateZoomLabel()

        // the toolbar: tools | colours & sizes | undo · redo · settings
        let row = chrome.row
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        row.spacing = 8
        row.alignment = .center
        toolStack.spacing = 2
        toolStack.alignment = .center
        optionStack.spacing = 2
        optionStack.alignment = .center
        let ts = chrome.toolsScroll
        ts.showsHorizontalScrollIndicator = false
        ts.showsVerticalScrollIndicator = false
        ts.subviews.forEach { $0.removeFromSuperview() }
        toolStack.translatesAutoresizingMaskIntoConstraints = false
        ts.addSubview(toolStack)
        let os = chrome.optionsScroll
        os.showsHorizontalScrollIndicator = false
        os.subviews.forEach { $0.removeFromSuperview() }
        optionStack.translatesAutoresizingMaskIntoConstraints = false
        os.addSubview(optionStack)
        undoButton.setImage(icon("undo-2", size: 20), for: .normal)
        undoButton.addTarget(self, action: #selector(undoTap), for: .touchUpInside)
        undoButton.accessibilityLabel = "Undo"
        redoButton.setImage(icon("redo-2", size: 20), for: .normal)
        redoButton.addTarget(self, action: #selector(redoTap), for: .touchUpInside)
        redoButton.accessibilityLabel = "Redo"
        for b in [undoButton, redoButton] {
            b.tintColor = chromeInk
            b.widthAnchor.constraint(equalToConstant: 40).isActive = true
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        }
        let settings = barButton("sliders-horizontal", "Toolbar settings", #selector(openToolbarSettings))
        let acs = chrome.actionsScroll
        let acts = chrome.actionStack
        acs.showsHorizontalScrollIndicator = false
        acs.showsVerticalScrollIndicator = false
        acs.subviews.forEach { $0.removeFromSuperview() }
        acts.arrangedSubviews.forEach { $0.removeFromSuperview() }
        acts.spacing = 2
        acts.alignment = .center
        [undoButton, redoButton, settings].forEach { acts.addArrangedSubview($0) }
        acts.translatesAutoresizingMaskIntoConstraints = false
        acs.addSubview(acts)
        // the grip: drag the toolbar to any side, or tap to choose
        let grip = chrome.grip
        grip.tintColor = chromeInk.withAlphaComponent(0.55)
        grip.accessibilityLabel = "Move toolbar"
        if !chrome.gripReady { // (a system button already has gesture recognizers of its own)
            chrome.gripReady = true
            let pan = UIPanGestureRecognizer(target: self, action: #selector(dragToolbar(_:)))
            grip.addGestureRecognizer(pan)
            grip.addAction(UIAction { [weak self] _ in self?.chooseToolbarSide() }, for: .touchUpInside)
            // or hold the toolbar anywhere (tools too; not the colours, they reorder), then drag
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(dragToolbar(_:)))
            hold.minimumPressDuration = 0.45
            hold.delegate = self
            hold.name = "toolbar-hold"
            toolBar.addGestureRecognizer(hold)
        }
        row.translatesAutoresizingMaskIntoConstraints = false
        toolBar.contentView.addSubview(row)
        chrome.optionsBar.layer.cornerRadius = 24
        chrome.optionsBar.layer.cornerCurve = .continuous
        chrome.optionsBar.clipsToBounds = true
        chrome.optionsBar.layer.borderWidth = 0.5
        chrome.optionsBar.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        chrome.optionsBar.effect = toolBar.effect
        applyToolbarSide()
        rebuildTools()
        applyChromeLook()
        // saving status like the web header
        let save = model.onSave
        model.onSave = { [weak self] puts, dels in
            save?(puts, dels)
            self?.setSaved(true)
        }
    }

    func setSaved(_ saved: Bool) {
        chrome.isSaved = saved
        let s = NSMutableAttributedString()
        if saved, let img = icon("circle-check", size: 18)?.withTintColor(UIColor(red: 0.2, green: 0.78, blue: 0.35, alpha: 1), renderingMode: .alwaysOriginal) {
            let a = NSTextAttachment(image: img)
            a.bounds = CGRect(x: 0, y: -3, width: 18, height: 18)
            s.append(NSAttributedString(attachment: a))
            s.append(NSAttributedString(string: "  Saved"))
        } else {
            s.append(NSAttributedString(string: "Saving…"))
        }
        chrome.savedLabel.attributedText = s
    }

    // MARK: toolbar side (top · bottom · left · right), like the web's toolbarPosition.ts

    var toolbarSide: String {
        get { config.toolbarSide }
        set {
            config.toolbarSide = newValue
            onCommand?(["cmd": "toolbar-side", "side": newValue]) // remembered by the web app on this device
        }
    }
    var verticalToolbar: Bool { toolbarSide == "left" || toolbarSide == "right" }

    /// split view / Slide Over: a narrow window gets the compact layout — the toolbar in two rows
    /// (tools on top, a thin row of colours · sizes · undo / redo / settings under it) and a short header
    var compactWidth: Bool { EditorViewController.forceCompact ?? (view.bounds.width < 760) }
    /// the self-test can try the split-view layout without resizing the window
    static var forceCompact: Bool?
    /// the thin second row is the normal row drawn at this scale
    static let thinScale: CGFloat = 0.74

    /// lay the toolbar out along its side: one row (top / bottom) or one column (left / right)
    func applyToolbarSide() {
        let vertical = verticalToolbar
        let row = chrome.row
        let ts = chrome.toolsScroll, os = chrome.optionsScroll, acs = chrome.actionsScroll
        NSLayoutConstraint.deactivate(chrome.axisConstraints)
        chrome.axisConstraints = []
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        chrome.thinRow?.removeFromSuperview()
        chrome.thinRow = nil
        chrome.compact = compactWidth
        os.removeFromSuperview()
        chrome.optionsBar.removeFromSuperview()
        row.axis = vertical ? .vertical : .horizontal
        toolStack.axis = vertical ? .vertical : .horizontal
        chrome.actionStack.axis = vertical ? .vertical : .horizontal
        optionStack.axis = vertical ? .vertical : .horizontal
        os.showsVerticalScrollIndicator = false
        row.spacing = 6
        row.alignment = .center
        toolStack.spacing = 2
        toolStack.alignment = .center
        optionStack.spacing = 2
        optionStack.alignment = .center
        chrome.grip.setImage(icon(vertical ? "grip-horizontal" : "grip-vertical", size: 16), for: .normal)
        let grip = chrome.grip
        let ts1 = divider(), ts2 = divider()
        for d in [ts1, ts2] where vertical {
            d.constraints.forEach { $0.isActive = false }
            d.widthAnchor.constraint(equalToConstant: 26).isActive = true
            d.heightAnchor.constraint(equalToConstant: 1).isActive = true
        }
        var c: [NSLayoutConstraint] = []
        func pin(_ stack: UIStackView, in sc: UIScrollView) {
            c += [stack.leadingAnchor.constraint(equalTo: sc.contentLayoutGuide.leadingAnchor),
                  stack.trailingAnchor.constraint(equalTo: sc.contentLayoutGuide.trailingAnchor),
                  stack.topAnchor.constraint(equalTo: sc.contentLayoutGuide.topAnchor),
                  stack.bottomAnchor.constraint(equalTo: sc.contentLayoutGuide.bottomAnchor)]
        }
        pin(toolStack, in: ts)
        pin(chrome.actionStack, in: acs)
        if vertical {
            // one column like the web: grip · tools (scroll, give up space first) · colours & sizes · undo / redo / settings
            os.translatesAutoresizingMaskIntoConstraints = false
            [grip, ts, ts1, os, ts2, acs].forEach { row.addArrangedSubview($0) }
            pin(optionStack, in: os)
            c += [grip.widthAnchor.constraint(equalToConstant: 40), grip.heightAnchor.constraint(equalToConstant: 24),
                  toolStack.widthAnchor.constraint(equalTo: ts.frameLayoutGuide.widthAnchor), ts.widthAnchor.constraint(equalToConstant: 44),
                  optionStack.widthAnchor.constraint(equalTo: os.frameLayoutGuide.widthAnchor), os.widthAnchor.constraint(equalToConstant: 44),
                  chrome.actionStack.widthAnchor.constraint(equalTo: acs.frameLayoutGuide.widthAnchor), acs.widthAnchor.constraint(equalToConstant: 44),
                  ts.heightAnchor.constraint(greaterThanOrEqualToConstant: 100), acs.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)]
            let th = ts.heightAnchor.constraint(equalTo: toolStack.heightAnchor); th.priority = UILayoutPriority(740); c.append(th)
            // when the window is short, tools keep room for 5 (colours & sizes scroll instead)
            let tmin = ts.heightAnchor.constraint(greaterThanOrEqualToConstant: CGFloat(min(5, visibleToolCount)) * 42); tmin.priority = UILayoutPriority(765); c.append(tmin)
            // the colours & sizes area keeps one size for every tool (pen, eraser… don't change the toolbar)
            let oh = os.heightAnchor.constraint(equalToConstant: EditorViewController.optionsLength(vertical: true)); oh.priority = UILayoutPriority(755); c.append(oh)
            let ah = acs.heightAnchor.constraint(equalTo: chrome.actionStack.heightAnchor); ah.priority = UILayoutPriority(760); c.append(ah)
            c += [row.topAnchor.constraint(equalTo: toolBar.contentView.topAnchor, constant: 6),
                  row.bottomAnchor.constraint(equalTo: toolBar.contentView.bottomAnchor, constant: -6),
                  row.centerXAnchor.constraint(equalTo: toolBar.contentView.centerXAnchor)]
        } else if chrome.compact {
            // two rows: tools · then a thin row (the colours / sizes and undo / redo / settings, drawn smaller)
            os.translatesAutoresizingMaskIntoConstraints = false
            row.axis = .vertical
            row.spacing = 4
            row.alignment = .fill
            let top = UIStackView(arrangedSubviews: [grip, ts])
            top.spacing = 6
            top.alignment = .center
            let k = EditorViewController.thinScale
            let thin = UIView()
            thin.translatesAutoresizingMaskIntoConstraints = false
            let inner = UIStackView(arrangedSubviews: [os, acs])
            inner.spacing = 6
            inner.alignment = .center
            inner.translatesAutoresizingMaskIntoConstraints = false
            thin.addSubview(inner)
            inner.transform = CGAffineTransform(scaleX: k, y: k)
            chrome.thinRow = thin
            thin.isHidden = EditorViewController.thinFolded
            [top, thin].forEach { row.addArrangedSubview($0) }
            pin(optionStack, in: os)
            c += [grip.widthAnchor.constraint(equalToConstant: 24), grip.heightAnchor.constraint(equalToConstant: 40),
                  toolStack.heightAnchor.constraint(equalTo: ts.frameLayoutGuide.heightAnchor),
                  optionStack.heightAnchor.constraint(equalTo: os.frameLayoutGuide.heightAnchor),
                  chrome.actionStack.heightAnchor.constraint(equalTo: acs.frameLayoutGuide.heightAnchor),
                  ts.heightAnchor.constraint(equalToConstant: 44), os.heightAnchor.constraint(equalToConstant: 44), acs.heightAnchor.constraint(equalToConstant: 44),
                  acs.widthAnchor.constraint(greaterThanOrEqualToConstant: 40),
                  // the inner row is laid out full size and scaled down to fill the thin row exactly
                  thin.heightAnchor.constraint(equalToConstant: (44 * k).rounded()),
                  inner.centerXAnchor.constraint(equalTo: thin.centerXAnchor), inner.centerYAnchor.constraint(equalTo: thin.centerYAnchor),
                  inner.widthAnchor.constraint(equalTo: thin.widthAnchor, multiplier: 1 / k), inner.heightAnchor.constraint(equalToConstant: 44),
                  row.leadingAnchor.constraint(equalTo: toolBar.contentView.leadingAnchor, constant: 6),
                  row.trailingAnchor.constraint(equalTo: toolBar.contentView.trailingAnchor, constant: -6),
                  row.topAnchor.constraint(equalTo: toolBar.contentView.topAnchor, constant: 5)]
            // tools take the whole first row; colours & sizes fill the thin row, undo / redo / settings at its end
            let tw = ts.widthAnchor.constraint(equalTo: toolStack.widthAnchor); tw.priority = UILayoutPriority(740); c.append(tw)
            ts.setContentHuggingPriority(.defaultLow, for: .horizontal)
            os.setContentHuggingPriority(.defaultLow, for: .horizontal)
            let aw = acs.widthAnchor.constraint(equalTo: chrome.actionStack.widthAnchor); aw.priority = UILayoutPriority(760); c.append(aw)
        } else {
            os.translatesAutoresizingMaskIntoConstraints = false
            [grip, ts, ts1, os, ts2, acs].forEach { row.addArrangedSubview($0) }
            pin(optionStack, in: os)
            c += [grip.widthAnchor.constraint(equalToConstant: 24), grip.heightAnchor.constraint(equalToConstant: 40),
                  toolStack.heightAnchor.constraint(equalTo: ts.frameLayoutGuide.heightAnchor),
                  optionStack.heightAnchor.constraint(equalTo: os.frameLayoutGuide.heightAnchor),
                  chrome.actionStack.heightAnchor.constraint(equalTo: acs.frameLayoutGuide.heightAnchor),
                  // the options area keeps one width so nothing jumps when you switch tools (web: 376 px);
                  // when the toolbar is narrow all three parts shrink and scroll
                  os.widthAnchor.constraint(lessThanOrEqualToConstant: 376),
                  ts.heightAnchor.constraint(equalToConstant: 44), os.heightAnchor.constraint(equalToConstant: 44), acs.heightAnchor.constraint(equalToConstant: 44),
                  acs.widthAnchor.constraint(greaterThanOrEqualToConstant: 40),
                  row.leadingAnchor.constraint(equalTo: toolBar.contentView.leadingAnchor, constant: 6),
                  row.trailingAnchor.constraint(equalTo: toolBar.contentView.trailingAnchor, constant: -6),
                  row.centerYAnchor.constraint(equalTo: toolBar.contentView.centerYAnchor)]
            let tw = ts.widthAnchor.constraint(equalTo: toolStack.widthAnchor); tw.priority = .defaultHigh; c.append(tw)
            // split view / narrow window: tools keep room for 5; colours, sizes and undo/redo/settings give way and scroll
            let tmin = ts.widthAnchor.constraint(greaterThanOrEqualToConstant: CGFloat(min(5, visibleToolCount)) * 42); tmin.priority = UILayoutPriority(765); c.append(tmin)
            let omin = os.widthAnchor.constraint(greaterThanOrEqualToConstant: 2 * 32 + 12); omin.priority = UILayoutPriority(764); c.append(omin)
            // just as wide as the colours + 3 sizes need (no empty space after them)
            // one width for every tool: colours (up to ~6 shown, they scroll) + 3 sizes
            let ow = os.widthAnchor.constraint(equalToConstant: EditorViewController.optionsLength(vertical: false)); ow.priority = UILayoutPriority(755); c.append(ow)
            let aw = acs.widthAnchor.constraint(equalTo: chrome.actionStack.widthAnchor); aw.priority = UILayoutPriority(760); c.append(aw)
        }
        NSLayoutConstraint.activate(c)
        chrome.axisConstraints = c
        chrome.toolsFit?.isActive = false
        chrome.toolsFit = nil
        chrome.toolsFitFor = -1
        // one colour all over (no boxes inside); small thin lines separate tools · colours & sizes · undo / redo / settings
        for sc in [ts, os, acs] {
            sc.backgroundColor = .clear
            sc.layer.borderWidth = 0
            sc.layer.cornerRadius = 12
            sc.clipsToBounds = true
        }
        for d in [ts1, ts2] {
            d.alpha = 1
            d.backgroundColor = UIColor(white: 1, alpha: 0.22)
            if !vertical { d.constraints.forEach { if $0.firstAttribute == .height { $0.constant = 22 } } }
        }
        view.setNeedsLayout()
    }

    /// tap the grip: Top · Bottom · Left · Right (drag it for the same)
    func chooseToolbarSide() {
        let a = UIAlertController(title: "Toolbar position", message: "Tip: drag the grip to any side. Remembered on this device.", preferredStyle: .actionSheet)
        for (k, t) in [("top", "Top"), ("bottom", "Bottom"), ("left", "Left"), ("right", "Right")] {
            a.addAction(UIAlertAction(title: toolbarSide == k ? "✓ \(t)" : t, style: .default) { [weak self] _ in self?.setToolbarSide(k) })
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.popoverPresentationController?.sourceView = chrome.grip
        a.popoverPresentationController?.sourceRect = chrome.grip.bounds
        present(a, animated: true)
    }

    func setToolbarSide(_ side: String) {
        toolbarSide = side
        applyToolbarSide()
        rebuildTools()
        UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() }
    }

    /// drag the grip (or hold the toolbar and drag): the toolbar follows your finger, then snaps to the nearest side
    @objc func dragToolbar(_ g: UIGestureRecognizer) {
        let p = g.location(in: view)
        switch g.state {
        case .began:
            toolDragStart = p
            toolBar.alpha = 0.85
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .changed:
            toolBar.transform = CGAffineTransform(translationX: p.x - toolDragStart.x, y: p.y - toolDragStart.y)
            toolBar.alpha = 0.85
        case .ended, .cancelled, .failed:
            let b = view.bounds
            let moved = hypot(p.x - toolDragStart.x, p.y - toolDragStart.y) > 30
            let d = [("top", p.y / b.height), ("bottom", (b.height - p.y) / b.height), ("left", p.x / b.width), ("right", (b.width - p.x) / b.width)]
            let side = d.min { $0.1 < $1.1 }!.0
            toolBar.transform = .identity
            toolBar.alpha = 1
            if g.state == .ended && moved && side != toolbarSide { setToolbarSide(side) } else { view.setNeedsLayout() }
        default: break
        }
    }

    /// where the page area starts below the header / toolbar (selection bar, panels use it)
    var chromeTop: CGFloat {
        if readingOnly { return topBar.frame.maxY + 40 } // the "Reading only" bar
        return toolbarSide == "top" && !toolbarMinimized ? toolBar.frame.maxY : topBar.frame.maxY
    }

    /// the toolbar is one fixed length on every side (tools scroll inside it): long enough for the number of
    /// tools you chose to see at once (Toolbar settings → Toolbar size), the colours & sizes, and undo / redo / settings
    var visibleToolCount: Int {
        let all = max(2, (config.toolbar.isEmpty ? EditorViewController.allToolbarItems.map { $0.0 } : config.toolbar).count)
        let n = Int(num(config.options["toolbarVisibleTools"], 0))
        return n > 0 ? min(n, all) : all
    }
    var toolbarLength: CGFloat {
        let vertical = toolbarSide == "left" || toolbarSide == "right"
        let tool: CGFloat = vertical ? 42 : 42
        return 12 + 24 + 6 + CGFloat(visibleToolCount) * tool + 6 + 1 + 6 + EditorViewController.optionsLength(vertical: vertical) + 6 + 1 + 6 + 3 * 42 + 12
    }
    /// one row (52) or, in split view, tools + the thin row (folded away: tools only)
    var toolbarHeight: CGFloat {
        guard chrome.compact && !verticalToolbar else { return 52 }
        return EditorViewController.thinFolded ? 5 + 44 + 5 : 5 + 44 + 4 + (44 * EditorViewController.thinScale).rounded() + 5
    }
    /// split view: the second row folded away (tap the current tool again)
    static var thinFolded: Bool {
        get { UserDefaults.standard.bool(forKey: "orbit-thin-folded") }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-thin-folded") }
    }
    @objc func penHeld(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let b = g.view as? UIButton else { return }
        // not on the Pen yet: just picks it (the toolbar is redrawn, so the panel waits for the next hold)
        if case .ink(let t) = tool, t != .pencil, t != .highlighter { openPenTypePanel(from: b) } else { setTool(.ink(config.penType)) }
    }

    func toggleThinRow() {
        EditorViewController.thinFolded.toggle()
        chrome.thinRow?.isHidden = EditorViewController.thinFolded
        view.setNeedsLayout()
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }
    static func optionsLength(vertical: Bool) -> CGFloat { vertical ? 310 : 340 } // down the side: 4 colours + 3 sizes

    /// (while it is being dragged the toolbar keeps its place under the finger)
    private func setToolBarFrame(_ r: CGRect) {
        guard toolBar.transform == .identity else { return }
        toolBar.frame = r
    }

    func layoutChrome(_ safe: UIEdgeInsets) {
        let w = view.bounds.width
        topBar.frame = CGRect(x: 0, y: 0, width: w, height: safe.top + 50)
        let right = chrome.headerRight
        // split view: search, full screen and the page counter fold into ⋯ (more room for the tabs)
        // (only when it changes, and never inside the turning animation: a stack kept the page counter on screen)
        UIView.performWithoutAnimation {
            for (tag, off) in [(201, compactWidth), (202, compactWidth), (203, compactWidth || config.board)] {
                if let v = right.viewWithTag(tag), v.isHidden != off { v.isHidden = off }
            }
        }
        let rs = right.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        right.frame = CGRect(x: w - safe.right - 12 - rs.width, y: safe.top + 6, width: rs.width, height: 38)
        if let left = topBar.contentView.viewWithTag(101) {
            // with tabs showing, the title box only needs ‹ and the pages button (the tab names the notebook)
            // narrow windows (Split View) keep the tabs too: they matter more than the title (they scroll sideways)
            let tabsOn = chrome.tabs != nil && config.openDocs.count > 0
            titleLabel.isHidden = tabsOn
            let ls = left.systemLayoutSizeFitting(CGSize(width: max(200, right.frame.minX - 24), height: 38), withHorizontalFittingPriority: .fittingSizeLevel, verticalFittingPriority: .required)
            // beside the window's own buttons (iPadOS 26 windows), not under them
            let lx = 12 + safe.left + view.windowControlsInset
            left.frame = CGRect(x: lx, y: safe.top + 6, width: min(ls.width, right.frame.minX - lx - 12), height: 38)
            if let t = chrome.tabs {
                t.isHidden = !tabsOn
                t.frame = CGRect(x: left.frame.maxX + 8, y: safe.top + 4, width: max(0, right.frame.minX - 8 - left.frame.maxX - 8), height: NotebookTabs.height)
            }
        }
        let h = view.bounds.height
        switch toolbarSide {
        case "left", "right":
            let top = safe.top + 76, bottom = h - safe.bottom - 12
            // the same length on every side, whatever tool is chosen
            let th = min(bottom - top, toolbarLength)
            let x = toolbarSide == "left" ? 10 + safe.left : w - 10 - safe.right - 56
            setToolBarFrame(CGRect(x: x, y: top + (bottom - top - th) / 2, width: 56, height: th))
        case "bottom":
            let tw = chrome.compact ? w - 16 - safe.left - safe.right : min(w - 24 - safe.left - safe.right, toolbarLength)
            let th = toolbarHeight
            setToolBarFrame(CGRect(x: safe.left + (w - safe.left - safe.right - tw) / 2, y: h - safe.bottom - 10 - th, width: tw, height: th))
        default:
            let tw = chrome.compact ? w - 16 - safe.left - safe.right : min(w - 24 - safe.left - safe.right, toolbarLength)
            setToolBarFrame(CGRect(x: safe.left + (w - safe.left - safe.right - tw) / 2, y: safe.top + 50, width: tw, height: toolbarHeight))
        }
        layoutMini()
        hideToolsForReading()
    }

    // MARK: zoom & page buttons

    func updateZoomLabel() {}
    @objc func zoomIn() { scroll.setZoomScale(min(scroll.maximumZoomScale, scroll.zoomScale * 1.25), animated: true) }
    @objc func zoomOut() { scroll.setZoomScale(max(scroll.minimumZoomScale, scroll.zoomScale / 1.25), animated: true) }
    @objc func zoomFit() { scroll.setZoomScale(fitScale, animated: true) }
    @objc func prevPage() { go(to: max(0, currentPage - 1), animated: true) }
    @objc func nextPage() { go(to: min(pageViews.count - 1, currentPage + 1), animated: true) }
    @objc func askPage() {
        let a = UIAlertController(title: "Go to page", message: "1–\(pageViews.count)", preferredStyle: .alert)
        a.addTextField { $0.keyboardType = .numberPad; $0.text = "\(self.currentPage + 1)" }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Go", style: .default) { [weak self, weak a] _ in
            if let n = Int(a?.textFields?.first?.text ?? "") { self?.go(to: n - 1, animated: false) }
        })
        present(a, animated: true)
    }

    // MARK: tools

    static let penTypes: [(InkTool, String, String)] = [(.fountain, "Fountain pen", "pen-tool"), (.ballpoint, "Ballpoint pen", "pen-line"), (.brush, "Brush pen", "brush")]

    func rebuildTools() {
        rebuildToolsBase()
        // the layer new writing goes on, when there's more than one (tap to change it)
        if config.layers.count > 1, !verticalToolbar {
            let name = config.layers.first { ($0["id"] as? String ?? "") == model.currentLayer }?["name"] as? String ?? "Layer 1"
            let pill = optionPill(UIImage(systemName: "square.3.layers.3d"), name, label: "Layer: \(name)") { _ in }
            pill.menu = UIMenu(title: "Write on layer", children: config.layers.map { l in
                let id = l["id"] as? String ?? ""
                return UIAction(title: l["name"] as? String ?? "Layer", state: id == model.currentLayer ? .on : .off) { [weak self] _ in
                    self?.model.currentLayer = id; self?.rebuildTools()
                }
            } + [UIAction(title: "Layers…", image: UIImage(systemName: "square.3.layers.3d")) { [weak self] _ in self?.openLayers() }])
            pill.showsMenuAsPrimaryAction = true
            optionStack.addArrangedSubview(pill)
        }
        chrome.toolsFitFor = -1 // the tools strip is fitted to whole buttons again
        view.setNeedsLayout()
        if verticalToolbar { adaptOptionsVertical() }
        updateMini()
    }

    // MARK: minimised toolbar (Settings → Minimise toolbar): one round button showing the tool in use;
    // tap it to bring the toolbar back, hold it to switch tools

    var toolbarMinimized: Bool {
        get { config.options["toolbarMinimized"] as? Bool ?? false }
        set { config.options["toolbarMinimized"] = newValue }
    }

    func setToolbarMinimized(_ on: Bool) {
        toolbarMinimized = on
        updateMini()
        UIView.animate(withDuration: 0.22) {
            self.toolBar.alpha = on ? 0 : 1
            self.chrome.mini?.alpha = on ? 1 : 0
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
        } completion: { _ in
            // (as it is now: brought back before this finished, the toolbar stayed hidden)
            self.toolBar.isHidden = self.toolbarMinimized
        }
        if !on { toolBar.isHidden = false }
    }

    private func currentToolIcon() -> String {
        switch tool {
        case .ink(let t):
            switch t {
            case .pencil: return "pencil"
            case .highlighter: return "highlighter"
            default: return EditorViewController.penTypes.first { $0.0 == t }?.2 ?? "pen-tool"
            }
        case .eraser: return "eraser"
        case .lasso: return boxMode ? "square-dashed-mouse-pointer" : "lasso"
        case .text: return "type"
        case .shape: return "shapes"
        case .connector: return "spline"
        case .laser: return "laser"
        case .hand: return "hand"
        }
    }

    func updateMini() {
        if chrome.mini == nil {
            let g = glass(26)
            g.alpha = toolbarMinimized ? 1 : 0
            let b = UIButton(type: .system)
            b.frame = CGRect(x: 0, y: 0, width: 52, height: 52)
            b.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            b.accessibilityLabel = "Show the toolbar"
            b.addAction(UIAction { [weak self] _ in self?.setToolbarMinimized(false) }, for: .touchUpInside)
            g.contentView.addSubview(b)
            // the pen's colour as a ring around the button (the icon itself stays readable on the glass)
            let ring = CAShapeLayer()
            ring.name = "mini-ring"
            ring.fillColor = nil
            ring.lineWidth = 3
            ring.path = UIBezierPath(ovalIn: CGRect(x: 2.5, y: 2.5, width: 47, height: 47)).cgPath
            g.contentView.layer.addSublayer(ring)
            // drag it anywhere; it stays there
            g.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(miniDrag(_:))))
            g.layer.shadowColor = UIColor.black.cgColor
            g.layer.shadowOpacity = 0.25
            g.layer.shadowRadius = 8
            g.layer.shadowOffset = CGSize(width: 0, height: 3)
            view.addSubview(g)
            chrome.mini = g
            chrome.miniButton = b
        }
        guard let b = chrome.miniButton else { return }
        b.setImage(icon(currentToolIcon(), size: 22), for: .normal)
        b.tintColor = headerInk
        let ring = chrome.mini?.contentView.layer.sublayers?.first { $0.name == "mini-ring" } as? CAShapeLayer
        if case .ink(let t) = tool { ring?.strokeColor = Invert.show(config.ink[t]?.color ?? "#ffffff", config.invert && t != .highlighter).cgColor } else { ring?.strokeColor = nil }
        // hold: switch tools without opening the toolbar
        let pick: [(String, Tool, String)] = [("Pen", .ink(config.penType), "pen-tool"), ("Pencil", .ink(.pencil), "pencil"), ("Highlighter", .ink(.highlighter), "highlighter"),
                                             ("Eraser", .eraser, "eraser"), ("Lasso", .lasso, "lasso"), ("Text", .text, "type"), ("Pan", .hand, "hand")]
        b.menu = UIMenu(title: "Tool", children: pick.map { name, t, ic in
            UIAction(title: name, image: icon(ic, size: 18), state: t == tool ? .on : .off) { [weak self] _ in self?.setTool(t) }
        } + [UIAction(title: "Show the toolbar", image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")) { [weak self] _ in self?.setToolbarMinimized(false) }])
        b.showsMenuAsPrimaryAction = false
        chrome.mini?.isHidden = !toolbarMinimized && (chrome.mini?.alpha ?? 0) == 0
        if toolbarMinimized { toolBar.isHidden = true; toolBar.alpha = 0; chrome.mini?.alpha = 1; chrome.mini?.isHidden = false }
        view.bringSubviewToFront(chrome.mini!)
        hideToolsForReading()
    }

    /// the round button follows the finger; let go and it stays there (kept with the tool settings)
    @objc func miniDrag(_ g: UIPanGestureRecognizer) {
        guard let m = chrome.mini else { return }
        let t = g.translation(in: view)
        g.setTranslation(.zero, in: view)
        let safe = view.bounds.inset(by: view.safeAreaInsets).insetBy(dx: 4, dy: 4)
        var c = CGPoint(x: m.center.x + t.x, y: m.center.y + t.y)
        c.x = min(max(c.x, safe.minX + 26), safe.maxX - 26)
        c.y = min(max(c.y, safe.minY + 26), safe.maxY - 26)
        m.center = c
        if g.state == .ended || g.state == .cancelled {
            config.options["miniPos"] = [Double(c.x / max(1, view.bounds.width)), Double(c.y / max(1, view.bounds.height))]
        }
    }

    /// the round button sits where it was dragged to, else where the toolbar starts (its grip end)
    func layoutMini() {
        guard let m = chrome.mini else { return }
        if let pos = config.options["miniPos"] as? [Any], pos.count == 2 {
            let safe = view.bounds.inset(by: view.safeAreaInsets)
            let c = CGPoint(x: min(max(CGFloat(num(pos[0])) * view.bounds.width, safe.minX + 26), safe.maxX - 26),
                            y: min(max(CGFloat(num(pos[1])) * view.bounds.height, safe.minY + 26), safe.maxY - 26))
            m.frame = CGRect(x: c.x - 26, y: c.y - 26, width: 52, height: 52)
            return
        }
        let r = toolBar.frame
        let s: CGFloat = 52
        switch toolbarSide {
        case "left", "right": m.frame = CGRect(x: r.midX - s / 2, y: r.minY, width: s, height: s)
        default: m.frame = CGRect(x: r.minX, y: r.midY - s / 2, width: s, height: s)
        }
    }

    /// left / right toolbar, like the web: pens show their colours and sizes inline in the column;
    /// other tools get one "options" button with their options in a popover
    func adaptOptionsVertical() {
        optionStack.axis = .vertical
        if case .ink = tool {
            chrome.paletteStack?.axis = .vertical
            (chrome.paletteStack?.superview as? PaletteScroll)?.refit()
            for v in optionStack.arrangedSubviews where v.tag == 9001 {
                v.constraints.forEach { $0.isActive = false }
                v.widthAnchor.constraint(equalToConstant: 26).isActive = true
                v.heightAnchor.constraint(equalToConstant: 1).isActive = true
            }
            return
        }
        let items = optionStack.arrangedSubviews
        guard !items.isEmpty else { return }
        items.forEach { $0.removeFromSuperview() }
        let b = toolButton("sliders-horizontal", "Tool options", active: false) {}
        b.addAction(UIAction { [weak self, weak b] _ in
            guard let self = self else { return }
            let vc = UIViewController()
            let st = UIStackView(arrangedSubviews: items)
            st.spacing = 4
            st.alignment = .center
            st.translatesAutoresizingMaskIntoConstraints = false
            vc.view.addSubview(st)
            NSLayoutConstraint.activate([st.centerXAnchor.constraint(equalTo: vc.view.centerXAnchor), st.centerYAnchor.constraint(equalTo: vc.view.centerYAnchor)])
            let size = st.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
            vc.preferredContentSize = CGSize(width: min(380, size.width + 24), height: size.height + 20)
            self.popover(vc, from: b)
            vc.popoverPresentationController?.permittedArrowDirections = [.left, .right]
        }, for: .touchUpInside)
        optionStack.addArrangedSubview(b)
    }

    func rebuildToolsBase() {
        toolStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        optionStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        chrome.paletteStack = nil
        let inkActive: InkTool? = { if case .ink(let t) = tool { return t }; return nil }()
        let penActive = inkActive.map { $0 != .pencil && $0 != .highlighter } ?? false
        func tinted(_ t: InkTool) -> UIColor? { inkActive == t ? Invert.show(config.ink[t]?.color ?? "#ffffff", config.invert && t != .highlighter) : nil }
        var buttons: [String: UIView] = [:]
        let penIcon = writeToText ? "character.cursor.ibeam" : EditorViewController.penTypes.first { $0.0 == config.penType }?.2 ?? "pen-tool"
        var penRef: UIButton?
        let pen = toolButton(penIcon, "Pen: \(writeToText ? "Write to text" : EditorViewController.penTypes.first { $0.0 == config.penType }?.1 ?? "Pen") (tap again to change type)", active: penActive, tint: penActive ? tinted(config.penType) : nil) { [weak self] in
            guard let self = self else { return }
            // tap the Pen again: pen type, with Stabilization under it
            if penActive { self.openPenTypePanel(from: penRef); return }
            self.setTool(.ink(self.config.penType))
        }
        penRef = pen
        // hold the Pen: pen type (in split view a second tap folds the row, so this is the way there)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(penHeld(_:)))
        hold.minimumPressDuration = 0.4
        pen.addGestureRecognizer(hold)
        buttons["pen"] = pen
        buttons["pencil"] = toolButton("pencil", "Pencil", active: inkActive == .pencil, tint: tinted(.pencil)) { [weak self] in self?.setTool(.ink(.pencil)) }
        buttons["highlighter"] = toolButton("highlighter", "Highlighter", active: inkActive == .highlighter, tint: tinted(.highlighter)) { [weak self] in self?.setTool(.ink(.highlighter)) }
        // Eraser, Laser and Shapes tapped again (like the Pen and Text): their panel
        var eraserRef: UIButton?, laserRef: UIButton?, shapeRef: UIButton?
        let eraserBtn = toolButton("eraser", "Eraser (tap again for options)", active: tool == .eraser) { [weak self] in
            guard let self = self else { return }
            if self.tool == .eraser { self.openEraserPanel(from: eraserRef) } else { self.setTool(.eraser) }
        }
        eraserRef = eraserBtn
        buttons["eraser"] = eraserBtn
        let sel = toolButton(boxMode ? "square-dashed-mouse-pointer" : "lasso", "Select: \(boxMode ? "Box" : "Lasso") (tap again to switch)", active: tool == .lasso) { [weak self] in
            guard let self = self, self.tool != .lasso else { return }
            self.setTool(.lasso)
        }
        if tool == .lasso {
            // tap Select again: Box or Lasso
            sel.menu = UIMenu(title: "Select by", children: [
                UIAction(title: "Box", subtitle: "Drag a rectangle", image: icon("square-dashed-mouse-pointer"), state: boxMode ? .on : .off) { [weak self] _ in self?.boxMode = true; self?.config.tool = "select"; self?.rebuildTools() },
                UIAction(title: "Lasso", subtitle: "Circle items freehand", image: icon("lasso"), state: boxMode ? .off : .on) { [weak self] _ in self?.boxMode = false; self?.config.tool = "lasso"; self?.rebuildTools() },
                UIMenu(options: .displayInline, children: [
                    UIAction(title: "Select all on this page", image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in self?.selectAllOnPage() },
                ]),
            ])
            sel.showsMenuAsPrimaryAction = true
        }
        buttons["select"] = sel
        var textRef: UIButton?
        let textActive = tool == .text
        let textBtn = toolButton("type", "Text (tap again for options)", active: textActive) { [weak self] in
            guard let self = self else { return }
            // tapped again (like the pen): text favourites and fonts
            if textActive { self.openTextToolPanel(from: textRef) } else { self.setTool(.text) }
        }
        textRef = textBtn
        buttons["text"] = textBtn
        buttons["tape"] = toolButton(TapeIcon.roll.rawValue, "Washi", active: isTapeTool) { [weak self] in self?.setTapeTool() }
        let shapesActive = tool == .shape && !isUnderlineTool && !isTapeTool
        let shapeBtn = toolButton("shapes", "Shapes (tap again for options)", active: shapesActive) { [weak self] in
            guard let self = self else { return }
            if shapesActive { self.openShapeToolPanel(from: shapeRef); return }
            self.leaveUnderlineKind(); self.setTool(.shape); self.rebuildTools()
        }
        shapeRef = shapeBtn
        buttons["shape"] = shapeBtn
        buttons["underline"] = toolButton("underline", "Underline", active: isUnderlineTool) { [weak self] in self?.setUnderlineTool() }
        buttons["hand"] = toolButton("hand", "Pan", active: tool == .hand) { [weak self] in self?.setTool(.hand) }
        let laserBtn = toolButton("laser", "Laser pointer (tap again for options)", active: tool == .laser) { [weak self] in
            guard let self = self else { return }
            if self.tool == .laser { self.openLaserPanel(from: laserRef) } else { self.setTool(.laser) }
        }
        laserRef = laserBtn
        buttons["laser"] = laserBtn
        buttons["record"] = recordButton()
        buttons["ruler"] = toolButton("ruler", "Ruler", active: ruler != nil) { [weak self] in self?.toggleRuler() }
        // pictures: recent photos, Camera, Photos, Files (like the web's photo strip)
        let image = toolButton("image-plus", "Add image", active: false) {}
        image.addAction(UIAction { [weak self, weak image] _ in if let b = image { self?.openPhotoStrip(from: b) } }, for: .touchUpInside)
        buttons["image"] = image
        buttons["sticker"] = toolButton("sticker", "Stickers & GIFs", active: false) { [weak self] in self?.openStickers() }
        let insert = toolButton("plus", "Insert", active: false) {}
        insert.menu = UIMenu(children: [("task", "Task card", "square-check-big"), ("project", "Project card", "folder-kanban"), ("goal", "Goal card", "target"), ("note", "Note card", "notebook-text"),
                                        ("calendar", "Calendar", "calendar-days"), ("focus", "Focus timer", "timer"), ("habits", "Habit tracker", "repeat")].map { k, title, ic in
            UIAction(title: title, image: icon(ic, size: 20)) { [weak self] _ in self?.requestPicker(k) }
        } + [UIMenu(options: .displayInline, children: [
            UIAction(title: "Scan document", subtitle: "Add pages from the camera", image: UIImage(systemName: "doc.viewfinder")) { [weak self] _ in self?.scanDocument() },
            signatureMenu(),
        ])])
        insert.showsMenuAsPrimaryAction = true
        buttons["insert"] = insert
        // your toolbar (toolbar settings or Settings → Toolbar): the tools you keep, in your order
        // the Underline tool is new: put it after Shapes once in a toolbar someone arranged (they can remove it)
        if !config.toolbar.isEmpty, !config.toolbar.contains("tape"), !UserDefaults.standard.bool(forKey: "orbit-toolbar-tape-added") {
            UserDefaults.standard.set(true, forKey: "orbit-toolbar-tape-added")
            let at = (config.toolbar.firstIndex(of: "underline") ?? config.toolbar.firstIndex(of: "shape")).map { $0 + 1 } ?? config.toolbar.count
            config.toolbar.insert("tape", at: at)
        }
        if !config.toolbar.isEmpty, !config.toolbar.contains("underline"), !UserDefaults.standard.bool(forKey: "orbit-toolbar-underline-added") {
            UserDefaults.standard.set(true, forKey: "orbit-toolbar-underline-added")
            let at = (config.toolbar.firstIndex(of: "shape").map { $0 + 1 }) ?? config.toolbar.count
            config.toolbar.insert("underline", at: at)
        }
        var order = config.toolbar.filter { buttons[$0] != nil }
        if order.isEmpty { order = EditorViewController.allToolbarItems.map { $0.0 } }
        // iPhone: Pan first, to change between reading and writing
        if OrbitDevice.phone { order.removeAll { $0 == "hand" }; order.insert("hand", at: 0) }
        for k in order {
            guard let b = buttons[k] else { continue }
            // your own icon for this tool (Settings → icons: a built-in icon, emoji or your picture)
            if let img = config.customIcons["tool:\(k)"] {
                let r = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { _ in img.draw(in: CGRect(x: 0, y: 0, width: 24, height: 24)) }
                (b as? UIButton)?.setImage(r.withRenderingMode(.alwaysOriginal), for: .normal)
            }
            b.accessibilityIdentifier = "tool:\(k)" // (its own colours: Settings › Bar colours)
            toolStack.addArrangedSubview(b)
        }

        switch tool {
        case .ink(let t): buildInkOptions(t)
        case .eraser: buildEraserOptions()
        case .lasso:
            if EditorViewController.hasOrbitClipboard {
                var c = UIButton.Configuration.plain()
                c.title = "Paste"
                c.image = icon("clipboard-paste", size: 18)
                c.imagePadding = 6
                c.baseForegroundColor = chromeInk
                let b = UIButton(configuration: c)
                b.addAction(UIAction { [weak self] _ in self?.pasteClipboard() }, for: .touchUpInside)
                optionStack.addArrangedSubview(b)
            }
            optionStack.addArrangedSubview(hint(boxMode ? "Drag a box around items · drag inside to move" : "Circle items · drag inside to move"))
        case .text: buildTextOptions()
        case .shape: buildShapeOptions()
        case .laser: buildLaserOptions()
        case .hand: optionStack.addArrangedSubview(hint("Drag to move around"))
        case .connector: optionStack.addArrangedSubview(hint(connectFrom == nil ? "Tap one object, then another" : "Now tap the object to join it to"))
        }
        view.setNeedsLayout()
    }

    func hint(_ s: String) -> UILabel {
        let l = UILabel()
        l.setContentCompressionResistancePriority(.required, for: .horizontal) // the bar scrolls; the words aren't cut
        l.text = s
        // painted in the toolbar's own ink (dark on a light toolbar in the dark theme too)
        l.textColor = UIColor(white: 1, alpha: 0.65)
        l.font = .systemFont(ofSize: 13)
        return l
    }

    // MARK: colours & sizes (ink tools)

    func paletteKey(_ t: InkTool) -> String { t == .highlighter ? "highlighter" : "ink" }

    /// the active palette set's colours for this tool
    func palette(_ t: InkTool) -> [String] {
        let key = paletteKey(t)
        let sets = (config.options["paletteSets"] as? [String: Any])?[key] as? [[String: Any]] ?? []
        let active = (config.options["activeSet"] as? [String: Any])?[key] as? String
        if let s = sets.first(where: { $0["id"] as? String == active }) ?? sets.first, let c = s["colors"] as? [String], !c.isEmpty { return c }
        if let c = (config.options["palettes"] as? [String: Any])?[key] as? [String], !c.isEmpty { return c }
        return t == .highlighter ? config.highlighterPalette : config.inkPalette
    }

    func setPalette(_ colors: [String], _ t: InkTool) {
        let key = paletteKey(t)
        var palettes = config.options["palettes"] as? [String: Any] ?? [:]
        palettes[key] = colors
        config.options["palettes"] = palettes
        var all = config.options["paletteSets"] as? [String: Any] ?? [:]
        var sets = all[key] as? [[String: Any]] ?? [["id": "default", "name": "My palette", "colors": colors]]
        let active = (config.options["activeSet"] as? [String: Any])?[key] as? String ?? (sets.first?["id"] as? String ?? "default")
        if let i = sets.firstIndex(where: { $0["id"] as? String == active }) { sets[i]["colors"] = colors } else { sets.append(["id": active, "name": "My palette", "colors": colors]) }
        all[key] = sets
        config.options["paletteSets"] = all
    }

    static func slotScale(_ t: InkTool) -> CGFloat { t == .highlighter ? 0.75 : t == .brush ? 1.4 : 2.2 }

    func buildInkOptions(_ t: InkTool) {
        guard let o = config.ink[t] else { return }
        let colors = palette(t)
        let pal = UIStackView()
        pal.spacing = 0
        pal.alignment = .center
        for (i, c) in colors.enumerated() {
            let b = UIButton(type: .custom)
            b.widthAnchor.constraint(equalToConstant: 32).isActive = true
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
            let dot = UIView(frame: CGRect(x: 5, y: 9, width: 22, height: 22))
            // inverted pages: the colours show as they'll look on the page
            dot.backgroundColor = Invert.show(c, config.invert && t != .highlighter)
            dot.layer.cornerRadius = 11
            dot.layer.borderWidth = 0.5
            dot.layer.borderColor = UIColor(white: 0, alpha: 0.12).cgColor
            dot.isUserInteractionEnabled = false
            dot.tag = 7700
            let on = c.lowercased() == o.color.lowercased()
            if on {
                let ring = UIView(frame: CGRect(x: 1, y: 5, width: 30, height: 30))
                ring.layer.cornerRadius = 15
                ring.layer.borderWidth = 2
                ring.layer.borderColor = accent.cgColor
                ring.isUserInteractionEnabled = false
                b.addSubview(ring)
                dot.transform = CGAffineTransform(scaleX: 1.1, y: 1.1)
            }
            b.addSubview(dot)
            b.accessibilityLabel = "Colour \(c)"
            b.accessibilityIdentifier = on ? "pen-colour-on" : "pen-colour-\(i)"
            b.accessibilityTraits = on ? [.button, .selected] : .button
            b.tag = i
            b.addAction(UIAction { [weak self, weak b] _ in
                guard let self = self else { return }
                if on { self.openPalettePanel(t, editIndex: i, from: b) } else {
                    self.config.ink[t]?.color = c
                    self.rebuildTools()
                }
            }, for: .touchUpInside)
            pal.addArrangedSubview(b)
        }
        // rainbow +: palette sets, presets, custom colours, picker
        let add = UIButton(type: .custom)
        add.widthAnchor.constraint(equalToConstant: 32).isActive = true
        add.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let rainbow = CAGradientLayer()
        rainbow.type = .conic
        rainbow.colors = [UIColor.red, .yellow, .green, .cyan, .blue, .magenta, .red].map { $0.cgColor }
        rainbow.startPoint = CGPoint(x: 0.5, y: 0.5)
        rainbow.endPoint = CGPoint(x: 0.5, y: 0)
        rainbow.frame = CGRect(x: 5, y: 9, width: 22, height: 22)
        rainbow.cornerRadius = 11
        add.layer.addSublayer(rainbow)
        let plus = UIImageView(image: Lucide.image("plus", size: 13, weight: 3))
        plus.tintColor = .white
        plus.frame = CGRect(x: 9.5, y: 13.5, width: 13, height: 13)
        add.addSubview(plus)
        add.accessibilityLabel = "Add colour"
        add.accessibilityIdentifier = "pen-colour-add"
        add.addAction(UIAction { [weak self, weak add] _ in self?.openPalettePanel(t, editIndex: nil, from: add) }, for: .touchUpInside)
        pal.addArrangedSubview(add)
        // hold a colour ~0.4 s, then drag it to a new place
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(paletteHold(_:)))
        hold.minimumPressDuration = 0.4
        pal.addGestureRecognizer(hold)
        chrome.paletteStack = pal
        // the colours scroll on their own, apart from the sizes (like the web)
        let palScroll = PaletteScroll(pal)
        optionStack.addArrangedSubview(palScroll)
        optionStack.addArrangedSubview(divider())
        // three size slots (tap the selected one again to adjust it)
        let k = EditorViewController.slotScale(t)
        for (i, sz) in o.sizes.enumerated() {
            let active = abs(o.size - sz) < 0.0001
            let b = UIButton(type: .custom)
            b.widthAnchor.constraint(equalToConstant: 36).isActive = true
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
            b.layer.cornerRadius = 12
            b.backgroundColor = active ? accentSoft : .clear
            let d = min(22, max(3, CGFloat(sz) * k))
            let dot = UIView(frame: CGRect(x: (36 - d) / 2, y: (40 - d) / 2, width: d, height: d))
            dot.backgroundColor = Invert.show(o.color, config.invert && t != .highlighter)
            dot.alpha = t == .highlighter ? 0.55 : 1
            dot.tag = 7701
            dot.layer.cornerRadius = d / 2
            dot.isUserInteractionEnabled = false
            b.addSubview(dot)
            b.accessibilityLabel = String(format: "Size %d (%.1f)", i + 1, sz)
            b.accessibilityIdentifier = active ? "pen-size-on" : "pen-size-\(i)"
            b.addAction(UIAction { [weak self, weak b] _ in
                guard let self = self else { return }
                if active { self.openSizeEditor(t, slot: i, from: b) } else {
                    self.config.ink[t]?.size = sz
                    self.rebuildTools()
                }
            }, for: .touchUpInside)
            optionStack.addArrangedSubview(b)
        }
        if t == .highlighter {
            let straight = (config.options["highlighterStraight"] as? Bool) ?? config.highlighterStraight
            let line = toolButton("minus", straight ? "Straight lines: on" : "Straight lines: off", active: straight) { [weak self] in
                self?.config.options["highlighterStraight"] = !straight
                self?.rebuildTools()
            }
            line.accessibilityIdentifier = "highlighter-straight"
            optionStack.addArrangedSubview(line)
        }
    }

    /// a toolbar colour being edited in the colour panel: recolour its dot (and the size dots) right away,
    /// without rebuilding the toolbar under the open panel
    func livePaletteColor(_ t: InkTool, index: Int, _ hex: String) {
        guard case .ink(let cur) = tool, cur == t else { return }
        let show = Invert.show(hex, config.invert && t != .highlighter)
        if let pal = chrome.paletteStack, let b = pal.arrangedSubviews.first(where: { $0.tag == index && $0 is UIButton }) {
            b.viewWithTag(7700)?.backgroundColor = show
            b.accessibilityLabel = "Colour \(hex)"
        }
        for v in optionStack.arrangedSubviews { if let d = v.viewWithTag(7701) { d.backgroundColor = show } }
    }

    @objc func paletteHold(_ g: UILongPressGestureRecognizer) {
        guard let pal = chrome.paletteStack, case .ink(let t) = tool else { return }
        let colors = palette(t)
        let along = pal.axis == .vertical ? g.location(in: pal).y / 40 : g.location(in: pal).x / 32
        let idx = max(0, min(colors.count - 1, Int(along)))
        switch g.state {
        case .began:
            chrome.paletteDrag = (idx, idx)
            chrome.optionsScroll.isScrollEnabled = false
            (pal.superview as? UIScrollView)?.isScrollEnabled = false
            chrome.toolsScroll.isScrollEnabled = false
            scroll.isScrollEnabled = false
            pal.arrangedSubviews[idx].transform = CGAffineTransform(scaleX: 1.35, y: 1.35)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .changed:
            guard var d = chrome.paletteDrag, idx != d.over else { return }
            let v = pal.arrangedSubviews[d.over]
            pal.removeArrangedSubview(v)
            pal.insertArrangedSubview(v, at: idx)
            d.over = idx
            chrome.paletteDrag = d
        default:
            chrome.optionsScroll.isScrollEnabled = true
            (pal.superview as? UIScrollView)?.isScrollEnabled = true
            chrome.toolsScroll.isScrollEnabled = true
            scroll.isScrollEnabled = true
            if let d = chrome.paletteDrag, d.from != d.over {
                var c = colors
                let m = c.remove(at: d.from)
                c.insert(m, at: d.over)
                setPalette(c, t)
            }
            chrome.paletteDrag = nil
            rebuildTools()
        }
    }

    // MARK: size editor (tap the selected size again)

    func openSizeEditor(_ t: InkTool, slot: Int, from anchor: UIView?) {
        let vc = UIViewController()
        vc.preferredContentSize = CGSize(width: 290, height: 150)
        let title = UILabel()
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        let value = UILabel()
        value.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        value.textColor = .secondaryLabel
        let preview = UIView()
        preview.backgroundColor = UIColor.secondarySystemFill
        preview.layer.cornerRadius = 12
        let dot = UIView()
        dot.backgroundColor = parseColor(config.ink[t]?.color ?? "#000")
        dot.alpha = t == .highlighter ? 0.55 : 1
        preview.addSubview(dot)
        let slider = UISlider()
        slider.minimumValue = t == .highlighter ? 4 : 0.6
        slider.maximumValue = t == .highlighter ? 40 : t == .brush ? 24 : 14
        slider.accessibilityIdentifier = "pen-size-slider"
        slider.minimumTrackTintColor = accent
        let k = EditorViewController.slotScale(t)
        func show() {
            let v = config.ink[t]?.sizes[slot] ?? 2
            title.text = "Size \(slot + 1)"
            value.text = String(format: "%.1f", v)
            slider.value = Float(v)
            let d = max(2, CGFloat(v) * k * 1.4)
            dot.frame = CGRect(x: 0, y: 0, width: d, height: d)
            dot.layer.cornerRadius = d / 2
            dot.center = CGPoint(x: 129, y: 24)
        }
        slider.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            let v = Double((slider.value * 10).rounded() / 10)
            self.config.ink[t]?.sizes[slot] = v
            self.config.ink[t]?.size = v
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
            stack.topAnchor.constraint(equalTo: vc.view.topAnchor, constant: 14),
            preview.heightAnchor.constraint(equalToConstant: 48),
        ])
        show()
        popover(vc, from: anchor) { [weak self] in self?.rebuildTools() }
    }

    /// show a small panel next to a toolbar button (like the web's popovers)
    func popover(_ vc: UIViewController, from anchor: UIView?, onClose: (() -> Void)? = nil) {
        vc.modalPresentationStyle = .popover
        vc.overrideUserInterfaceStyle = config.darkUI ? .dark : .light
        // pinned to where the button is on screen, not to the button: the toolbar is rebuilt while panels are open
        // (a colour changed, a tool set), and a panel tied to a button that's gone jumps to a corner
        let a = anchor ?? toolBar
        if a.window != nil {
            vc.popoverPresentationController?.sourceView = view
            vc.popoverPresentationController?.sourceRect = a.convert(a.bounds, to: view)
        } else {
            vc.popoverPresentationController?.sourceView = a
            vc.popoverPresentationController?.sourceRect = a.bounds
        }
        vc.popoverPresentationController?.permittedArrowDirections = [.up, .down]
        let d = PopoverCloser(onClose)
        vc.popoverPresentationController?.delegate = d
        objc_setAssociatedObject(vc, &PopoverCloser.key, d, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        present(vc, animated: true)
    }

    // MARK: palette panel (sets, presets, custom colours, picker)

    func openPalettePanel(_ t: InkTool, editIndex: Int?, from anchor: UIView?, draft: String? = nil) {
        let panel = PalettePanelController(host: self, tool: t, editIndex: editIndex)
        panel.startDraft = draft
        panel.preferredContentSize = CGSize(width: 360, height: 700)
        popover(panel, from: anchor) { [weak self] in self?.rebuildTools() }
    }

    func addColor(_ hex: String, _ t: InkTool, custom: Bool) {
        var c = palette(t)
        if !c.contains(where: { $0.lowercased() == hex.lowercased() }) { c.append(hex); setPalette(c, t) }
        if custom && !presetColors.contains(where: { $0.lowercased() == hex.lowercased() }) { rememberCustom(hex) }
        config.ink[t]?.color = hex
    }

    /// your presets (the panel's preset colours): you can add and remove them; Reset brings back Orbit's own
    var presetColors: [String] {
        get { (config.options["presetColors"] as? [String]).flatMap { $0.isEmpty ? nil : $0 } ?? PalettePanelController.presets }
        set { config.options["presetColors"] = newValue }
    }

    func rememberCustom(_ hex: String) {
        var recent = config.options["recentColors"] as? [String] ?? []
        recent.removeAll { $0.lowercased() == hex.lowercased() }
        recent.insert(hex, at: 0)
        config.options["recentColors"] = recent // no limit: every colour you made stays (the toolbar scrolls)
    }

    // MARK: toolbar settings (show / hide / reorder tools, Pencil & touch)

    static let allToolbarItems: [(String, String, String)] = [
        ("select", "Select", "square-dashed-mouse-pointer"), ("hand", "Pan", "hand"), ("pen", "Pen", "pen-tool"), ("pencil", "Pencil", "pencil"),
        ("highlighter", "Highlighter", "highlighter"), ("eraser", "Eraser", "eraser"), ("text", "Text", "type"), ("shape", "Shapes", "shapes"), ("underline", "Underline", "underline"), ("tape", "Washi tape", "tape-roll"),
        ("laser", "Laser pointer", "laser"), ("record", "Record audio", "mic"), ("image", "Image", "image-plus"),
        ("sticker", "Stickers & GIFs", "sticker"), ("ruler", "Ruler", "ruler"), ("insert", "Insert", "plus"),
    ]

    @objc func openToolbarSettings(_ sender: UIButton) {
        let vc = ToolbarSettingsController(host: self)
        vc.preferredContentSize = CGSize(width: 340, height: 600)
        popover(vc, from: sender) { [weak self] in self?.rebuildTools() }
    }
}

/// calls back when a popover is dismissed
final class PopoverCloser: NSObject, UIPopoverPresentationControllerDelegate {
    static var key = 0
    /// keeps a popover a popover (no full sheet), nothing to do when it closes
    static let keeper = PopoverCloser(nil)
    let done: (() -> Void)?
    init(_ done: (() -> Void)?) { self.done = done }
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { done?() }
    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }
}

/// the colours in their own little scroller: shows up to ~6 colours, scrolls for the rest
/// the colours scroll on their own; only whole colours show (no half-cut swatch at either end)
/// toolbar scroll areas: a drag that starts on a button still scrolls (the button's tap is cancelled)
class ChromeScroll: UIScrollView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        delaysContentTouches = false
        canCancelContentTouches = true
    }
    required init?(coder: NSCoder) { super.init(coder: coder) }
    override func touchesShouldCancel(in view: UIView) -> Bool { view is UIControl ? true : super.touchesShouldCancel(in: view) }
}

final class PaletteScroll: ChromeScroll, UIScrollViewDelegate {
    let pal: UIStackView
    /// where the colours were scrolled to: tapping a colour rebuilds the toolbar, and the row stays put
    /// (it used to jump so the chosen colour sat at the end)
    static var kept: CGFloat = 0
    private var restoring = false
    private var sizeC: [NSLayoutConstraint] = []
    /// one colour's width (across) or height (down)
    private var step: CGFloat { pal.axis == .vertical ? 40 : 32 }
    init(_ pal: UIStackView) {
        self.pal = pal
        super.init(frame: .zero)
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        decelerationRate = .fast
        delegate = self
        pal.translatesAutoresizingMaskIntoConstraints = true
        addSubview(pal)
        translatesAutoresizingMaskIntoConstraints = false
        refit()
    }
    required init?(coder: NSCoder) { fatalError() }

    func refit() {
        let full = pal.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        pal.frame = CGRect(origin: .zero, size: full)
        contentSize = full
        NSLayoutConstraint.deactivate(sizeC)
        let vertical = pal.axis == .vertical
        // a whole number of colours fits the window (6 across, 4 down the side)
        sizeC = vertical
            ? [widthAnchor.constraint(equalToConstant: full.width), heightAnchor.constraint(equalToConstant: min(full.height, 4 * step))]
            : [heightAnchor.constraint(equalToConstant: full.height), widthAnchor.constraint(equalToConstant: min(full.width, 6 * step))]
        NSLayoutConstraint.activate(sizeC)
        // stay where you left the row: put back once the row has its real size (in layoutSubviews)
        restoring = true
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard restoring, bounds.width > 0, bounds.height > 0, contentSize.width > 0 else { return }
        // never scrolls by itself: back exactly where you left it (the old way set it before the row had its
        // size, so it fell back to the start)
        setOffset(snapped(PaletteScroll.kept))
        restoring = false
    }

    private var maxOffset: CGFloat {
        pal.axis == .vertical ? max(0, contentSize.height - bounds.height) : max(0, contentSize.width - bounds.width)
    }

    private func snapped(_ v: CGFloat) -> CGFloat {
        let m = maxOffset
        if v >= m - 1 { return m }
        return min(m, max(0, (v / step).rounded() * step))
    }

    private func setOffset(_ v: CGFloat) {
        contentOffset = pal.axis == .vertical ? CGPoint(x: 0, y: v) : CGPoint(x: v, y: 0)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !restoring, bounds.width > 0, window != nil else { return } // (a row being thrown away doesn't count)
        PaletteScroll.kept = pal.axis == .vertical ? contentOffset.y : contentOffset.x
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        if pal.axis == .vertical { targetContentOffset.pointee.y = snapped(targetContentOffset.pointee.y) } else { targetContentOffset.pointee.x = snapped(targetContentOffset.pointee.x) }
    }
}

extension EditorViewController {
    /// "Rename notebook": a small box with the current name selected, like Files and GoodNotes
    @objc func renameNotebook() {
        if readingOnly { showToast("Reading only"); return }
        let a = UIAlertController(title: "Rename notebook", message: nil, preferredStyle: .alert)
        a.addTextField { [weak self] f in
            f.text = self?.config.title
            f.clearButtonMode = .whileEditing
            f.autocapitalizationType = .sentences
            f.returnKeyType = .done
            f.accessibilityIdentifier = "rename-field"
            DispatchQueue.main.async { f.selectAll(nil) }
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Rename", style: .default) { [weak self, weak a] _ in
            guard let self = self else { return }
            let t = (a?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, t != self.config.title else { return }
            self.applyRename(t)
        })
        present(a, animated: true)
    }

    func applyRename(_ t: String) {
        config.title = t
        titleLabel.text = t
        if let i = config.openDocs.firstIndex(where: { $0.id == config.docId }) { config.openDocs[i].title = t }
        chrome.tabs?.rebuild()
        onCommand?(["cmd": "rename", "title": t])
    }
}

extension EditorViewController {
    /// "Clear page" (eraser): only the writing, or everything (writing, pictures, text, cards…). Locked items stay.
    func askClearPage(from anchor: UIView?) {
        guard pageViews.indices.contains(currentPage) else { return }
        let page = pageViews[currentPage]
        let items = model.on(page.page.ownerId).filter { !$0.locked }
        guard !items.isEmpty else { showToast("Nothing to clear on this page"); return }
        let ink = items.filter { $0.isStroke }
        let a = UIAlertController(title: "Clear page \(currentPage + 1)?", message: "You can bring it back with Undo.", preferredStyle: .actionSheet)
        if !ink.isEmpty && ink.count < items.count {
            a.addAction(UIAlertAction(title: "Clear writing only (\(ink.count))", style: .destructive) { [weak self] _ in self?.clearPage(page, inkOnly: true) })
        }
        a.addAction(UIAlertAction(title: ink.count == items.count ? "Clear writing (\(ink.count))" : "Clear everything (\(items.count))", style: .destructive) { [weak self] _ in self?.clearPage(page, inkOnly: false) })
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.popoverPresentationController?.sourceView = anchor ?? toolBar
        a.popoverPresentationController?.sourceRect = (anchor ?? toolBar).bounds
        present(a, animated: true)
    }

    func clearPage(_ page: PageView, inkOnly: Bool) {
        let gone = model.on(page.page.ownerId).filter { !$0.locked && (!inkOnly || $0.isStroke) }
        guard !gone.isEmpty else { return }
        if !selection.isEmpty { clearSelection() }
        model.commit(gone.map { ($0.id, nil) })
        showToast(gone.count == 1 ? "1 item cleared" : "\(gone.count) items cleared", action: ("Undo", { [weak self] in self?.model.undo() }))
    }
}

extension EditorViewController {
    /// the Pen tapped again: Fountain / Ballpoint / Brush, then Stabilization under them (like GoodNotes 6)
    static var penFavourites: [[String: Any]] {
        get { UserDefaults.standard.array(forKey: "orbit-pen-favs") as? [[String: Any]] ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(5)), forKey: "orbit-pen-favs") }
    }

    func openPenTypePanel(from anchor: UIView?) {
        let vc = UIViewController()
        vc.preferredContentSize = CGSize(width: 290, height: 250)
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        // favourite pens: type, colour and size in one tap (up to 5); ＋ saves the pen you have now; hold one to remove it
        let favHead = UILabel()
        favHead.text = "FAVOURITES"
        favHead.font = .systemFont(ofSize: 12, weight: .semibold)
        favHead.textColor = .secondaryLabel
        stack.addArrangedSubview(favHead)
        stack.setCustomSpacing(10, after: favHead)
        let favRow = UIStackView()
        favRow.spacing = 10
        favRow.alignment = .center
        for (i, f) in EditorViewController.penFavourites.enumerated() {
            let ft = InkTool(rawValue: f["type"] as? String ?? "") ?? .ballpoint
            let col = f["color"] as? String ?? "#1d1d1f"
            let sz = f["size"] as? Double ?? 2
            var c = UIButton.Configuration.plain()
            c.image = UIImage(systemName: "circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: CGFloat(min(26, 10 + sz * 2))))?.withTintColor(parseColor(col), renderingMode: .alwaysOriginal)
            c.background.backgroundColor = UIColor.secondarySystemFill
            c.background.cornerRadius = 19
            let b = UIButton(configuration: c)
            b.widthAnchor.constraint(equalToConstant: 38).isActive = true
            b.heightAnchor.constraint(equalToConstant: 38).isActive = true
            b.accessibilityLabel = "\(EditorViewController.penTypes.first { $0.0 == ft }?.1 ?? "Pen"), size \(Int(sz))"
            b.addAction(UIAction { [weak self, weak vc] _ in
                guard let self = self else { return }
                self.writeToText = false
                self.config.penType = ft
                self.config.ink[ft]?.color = col
                self.config.ink[ft]?.size = sz
                self.setTool(.ink(ft))
                self.rebuildTools()
                vc?.dismiss(animated: true)
            }, for: .touchUpInside)
            b.menu = UIMenu(children: [UIAction(title: "Remove favourite", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak vc] _ in
                var all = EditorViewController.penFavourites
                if all.indices.contains(i) { all.remove(at: i) }
                EditorViewController.penFavourites = all
                vc?.dismiss(animated: true)
            }])
            favRow.addArrangedSubview(b)
        }
        if EditorViewController.penFavourites.count < 5 {
            var c = UIButton.Configuration.gray()
            c.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
            c.cornerStyle = .capsule
            // with no favourites yet the button says what it does
            if EditorViewController.penFavourites.isEmpty {
                c.title = "Save this pen"
                c.imagePadding = 6
                c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 16)
            }
            let add = UIButton(configuration: c)
            add.accessibilityLabel = "Save this pen as a favourite"
            add.heightAnchor.constraint(equalToConstant: 38).isActive = true
            if !EditorViewController.penFavourites.isEmpty { add.widthAnchor.constraint(equalToConstant: 38).isActive = true }
            add.addAction(UIAction { [weak self, weak vc] _ in
                guard let self = self else { return }
                let t = self.config.penType
                EditorViewController.penFavourites.append(["type": t.rawValue, "color": self.config.ink[t]?.color ?? "#1d1d1f", "size": self.config.ink[t]?.size ?? 2])
                self.showToast("Saved as a favourite")
                vc?.dismiss(animated: true)
            }, for: .touchUpInside)
            favRow.addArrangedSubview(add)
        }
        favRow.addArrangedSubview(UIView())
        favRow.accessibilityIdentifier = "pen-favourites"
        stack.addArrangedSubview(favRow)
        let favNote = UILabel()
        favNote.text = EditorViewController.penFavourites.isEmpty ? "Keeps the pen type, colour and size — one tap to get it back" : "Tap one to use it · hold to remove"
        favNote.font = .systemFont(ofSize: 12)
        favNote.textColor = .secondaryLabel
        favNote.numberOfLines = 0
        stack.setCustomSpacing(8, after: favRow)
        stack.addArrangedSubview(favNote)
        stack.setCustomSpacing(22, after: favNote)
        let head = UILabel()
        head.text = "PEN TYPE"
        head.font = .systemFont(ofSize: 12, weight: .semibold)
        head.textColor = .secondaryLabel
        stack.addArrangedSubview(head)
        for (t, label, ic) in EditorViewController.penTypes {
            var c = UIButton.Configuration.plain()
            c.title = label
            c.image = icon(ic, size: 20)
            c.imagePadding = 10
            c.baseForegroundColor = .label
            c.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 6, bottom: 9, trailing: 6)
            let on = t == config.penType && !writeToText
            let b = UIButton(configuration: c)
            b.contentHorizontalAlignment = .leading
            b.backgroundColor = on ? accent.withAlphaComponent(0.16) : .clear
            b.layer.cornerRadius = 10
            if on {
                let tick = UIImageView(image: UIImage(systemName: "checkmark"))
                tick.tintColor = accent
                tick.translatesAutoresizingMaskIntoConstraints = false
                b.addSubview(tick)
                NSLayoutConstraint.activate([tick.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -10), tick.centerYAnchor.constraint(equalTo: b.centerYAnchor)])
            }
            b.accessibilityIdentifier = "pen-type-\(t.rawValue)"
            b.addAction(UIAction { [weak self, weak vc] _ in
                guard let self = self else { return }
                self.config.penType = t
                self.writeToText = false
                vc?.dismiss(animated: true)
                self.setTool(.ink(t))
            }, for: .touchUpInside)
            stack.addArrangedSubview(b)
        }
        // Write to text: what you write with it becomes typed text, in place
        do {
            var c = UIButton.Configuration.plain()
            c.title = "Write to text"
            c.subtitle = "Turns into typed text as you write"
            c.image = UIImage(systemName: "character.cursor.ibeam", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))
            c.imagePadding = 10
            c.baseForegroundColor = .label
            c.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 6, bottom: 9, trailing: 6)
            let b = UIButton(configuration: c)
            b.contentHorizontalAlignment = .leading
            b.backgroundColor = writeToText ? accent.withAlphaComponent(0.16) : .clear
            b.layer.cornerRadius = 10
            b.accessibilityIdentifier = "pen-type-write"
            b.addAction(UIAction { [weak self, weak vc] _ in
                guard let self = self else { return }
                self.writeToText = true; EditorViewController.warmUpRecognizer()
                self.config.penType = .ballpoint
                vc?.dismiss(animated: true)
                self.setTool(.ink(.ballpoint))
            }, for: .touchUpInside)
            stack.addArrangedSubview(b)
            // the font the writing turns into, chosen before you write (the size follows your handwriting)
            func pill(_ title: String, _ menu: UIMenu) -> UIButton {
                var pc = UIButton.Configuration.gray()
                pc.title = title
                pc.image = UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
                pc.imagePlacement = .trailing
                pc.imagePadding = 4
                pc.titleLineBreakMode = .byTruncatingTail
                pc.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = UIFont.systemFont(ofSize: 13, weight: .medium); return a }
                pc.cornerStyle = .capsule
                pc.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
                let x = UIButton(configuration: pc)
                x.menu = menu
                x.showsMenuAsPrimaryAction = true
                return x
            }
            var fontPill: UIButton!
            let pickFont: (String?) -> Void = { [weak self] k in
                EditorViewController.writeFont = k
                fontPill?.configuration?.title = EditorViewController.writeFontLabel()
                if self?.writeToText == false { self?.writeToText = true; self?.config.penType = .ballpoint; self?.setTool(.ink(.ballpoint)) }
            }
            let fontMenu = UIMenu(title: "Font for Write to text", children: [UIAction(title: "As the Text tool", state: EditorViewController.writeFont == nil ? .on : .off) { _ in pickFont(nil) }]
                + EditorViewController.fontNames.map { k, label in
                    UIAction(title: label, state: EditorViewController.writeFont == k ? .on : .off) { _ in pickFont(k) }
                } + [UIMenu(options: .displayInline, children: [UIAction(title: "More fonts…", image: UIImage(systemName: "textformat")) { [weak self, weak vc] _ in
                    vc?.dismiss(animated: true) { self?.openFontPicker(current: EditorViewController.writeFont) { k in pickFont(k) } }
                }])])
            fontPill = pill(EditorViewController.writeFontLabel(), fontMenu)
            let row = UIStackView(arrangedSubviews: [fontPill, UIView()])
            row.spacing = 6
            row.distribution = .fillProportionally
            let pad = UIStackView(arrangedSubviews: [row])
            pad.isLayoutMarginsRelativeArrangement = true
            pad.layoutMargins = UIEdgeInsets(top: 0, left: 34, bottom: 0, right: 0)
            stack.addArrangedSubview(pad)
            // any pen: writing that starts on a text box types into it
            let into = UISwitch()
            into.isOn = EditorViewController.writeIntoBoxes
            into.addAction(UIAction { [weak into] _ in EditorViewController.writeIntoBoxes = into?.isOn ?? true }, for: .valueChanged)
            let intoTitle = UILabel()
            intoTitle.text = "Write into text boxes"
            intoTitle.font = .systemFont(ofSize: 15)
            intoTitle.textColor = .label
            let intoSub = UILabel()
            intoSub.text = "Select a text box, then write on it"
            intoSub.font = .systemFont(ofSize: 12)
            intoSub.textColor = .secondaryLabel
            let intoText = UIStackView(arrangedSubviews: [intoTitle, intoSub])
            intoText.axis = .vertical
            let intoRow = UIStackView(arrangedSubviews: [intoText, UIView(), into])
            intoRow.alignment = .center
            intoRow.isLayoutMarginsRelativeArrangement = true
            intoRow.layoutMargins = UIEdgeInsets(top: 6, left: 6, bottom: 0, right: 4)
            stack.addArrangedSubview(intoRow)
        }
        // scratch to erase (on unless turned off here or in Settings)
        let scratch = UISwitch()
        scratch.isOn = EditorViewController.scratchErase
        scratch.accessibilityLabel = "Scratch to erase"
        scratch.addAction(UIAction { [weak scratch] _ in EditorViewController.scratchErase = scratch?.isOn ?? true }, for: .valueChanged)
        let scratchTitle = UILabel()
        scratchTitle.text = "Scratch to erase"
        scratchTitle.font = .systemFont(ofSize: 15)
        scratchTitle.textColor = .label
        let scratchSub = UILabel()
        scratchSub.text = "Scribble over ink to erase it"
        scratchSub.font = .systemFont(ofSize: 12)
        scratchSub.textColor = .secondaryLabel
        let scratchText = UIStackView(arrangedSubviews: [scratchTitle, scratchSub])
        scratchText.axis = .vertical
        let scratchRow = UIStackView(arrangedSubviews: [scratchText, UIView(), scratch])
        scratchRow.alignment = .center
        scratchRow.isLayoutMarginsRelativeArrangement = true
        scratchRow.layoutMargins = UIEdgeInsets(top: 6, left: 6, bottom: 0, right: 4)
        scratchRow.accessibilityIdentifier = "pen-scratch"
        stack.addArrangedSubview(scratchRow)
        stack.setCustomSpacing(14, after: stack.arrangedSubviews.last!)
        // Stabilization: steadies the line while you write — 0 follows the Pencil exactly
        let stabTitle = UILabel()
        stabTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        stabTitle.text = "Stabilization"
        let stabValue = UILabel()
        stabValue.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        stabValue.textColor = .secondaryLabel
        stabValue.text = "\(Int((stabilization * 100).rounded()))%"
        let stab = UISlider()
        stab.minimumValue = 0
        stab.maximumValue = 1
        stab.minimumTrackTintColor = accent
        stab.value = Float(stabilization)
        stab.accessibilityLabel = "Stabilization"
        stab.accessibilityIdentifier = "pen-stab"
        stab.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            let v = Double((stab.value * 20).rounded() / 20)
            self.config.options["stabilization"] = v
            stabValue.text = "\(Int((v * 100).rounded()))%"
        }, for: .valueChanged)
        stack.addArrangedSubview(UIStackView(arrangedSubviews: [stabTitle, UIView(), stabValue]))
        stack.addArrangedSubview(stab)
        vc.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor, constant: 18),
        ])
        // as tall as what's in it (favourites, pen types, Write to text, Stabilization), so nothing is cut off
        let fit = stack.systemLayoutSizeFitting(CGSize(width: 274, height: UIView.layoutFittingCompressedSize.height),
                                                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        vc.preferredContentSize = CGSize(width: 310, height: max(250, ceil(fit.height) + 40))
        popover(vc, from: anchor) { [weak self] in self?.rebuildTools() }
        SamutWalk.arrived("pens")
    }
}
