import UIKit
import PhotosUI
import UniformTypeIdentifiers
import OrbitInk

/// Orbit's native document editor for iPad: pages scroll and zoom at the display's full rate
/// (120 Hz on ProMotion), PDF pages are drawn from their vector content, and the Apple Pencil
/// writes with Orbit's own pens (same shapes as the web app, via OrbitInk).
final class EditorViewController: UIViewController, UIScrollViewDelegate, UIPencilInteractionDelegate, UIGestureRecognizerDelegate, PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
    enum Tool: Equatable { case ink(InkTool), eraser, lasso, text, shape, connector, laser, hand }

    private var config: EditorConfig
    let model: EditorModel
    /// "back" or "classic", with the page shown and the tool settings
    var onClose: ((_ reason: String, _ pageId: String?, _ tools: [String: Any]) -> Void)?
    /// ask the web app for a picker (photos, stickers, cards…); the editor steps aside meanwhile
    var onRequest: (([String: Any]) -> Void)?
    /// recording / playback commands for the web app
    var onCommand: (([String: Any]) -> Void)?

    private let scroll = UIScrollView()
    private let content = UIView()
    private var pageViews: [PageView] = []
    private var pdfDocs: [String: CGPDFDocument] = [:]
    private let topBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let toolBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let titleLabel = UILabel()
    private let pageLabel = UILabel()
    private let pageMenuButton = UIButton(type: .system)
    private let undoButton = UIButton(type: .system)
    private let redoButton = UIButton(type: .system)
    private let toolStack = UIStackView()
    private let optionStack = UIStackView()
    private var sidebar: UIScrollView?
    private var selectionBar: UIView?

    private var tool: Tool
    private var pencilInput: PencilInput?
    private var previousTool: Tool
    private var currentPage = 0
    private var fitScale: CGFloat = 1
    private var didLayoutOnce = false

    // writing
    private struct Live {
        let page: PageView
        var raw: [Double]
        var predicted: [Double]
        var estimation: [NSNumber: Int]
        let tool: InkTool
        let color: String
        let size: Double
        let t0: CFTimeInterval
        /// held still: the stroke became this shape
        var shape: RecognizedShape?
        var holdAt: CGPoint
    }
    private var live: Live?
    private var lastInk: (owner: String, x: Double, y: Double, t: CFTimeInterval)?
    // erasing
    private var erasePage: PageView?
    private var eraseLast: CGPoint?
    // lasso / selection
    private var lassoPage: PageView?
    private var lassoPts: [CGPoint] = []
    private var selection: [String] = []
    private var selectionOwner: String?

    init(config: EditorConfig, objects: [[String: Any]]) {
        self.config = config
        model = EditorModel(docId: config.docId, objects: objects)
        switch config.tool {
        case "eraser": tool = .eraser
        case "lasso", "select": tool = .lasso
        case "text": tool = .text
        case "shape": tool = .shape
        case "connector": tool = .connector
        case "laser": tool = .laser
        case "hand": tool = .hand
        default: tool = .ink(InkTool(rawValue: config.tool) ?? config.penType)
        }
        previousTool = .ink(config.penType)
        super.init(nibName: nil, bundle: nil)
        // over the web app, which keeps running underneath (recording, playback, pickers)
        modalPresentationStyle = .overFullScreen
        overrideUserInterfaceStyle = .dark
    }

    required init?(coder: NSCoder) { fatalError() }

    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    // MARK: setup

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1)

        scroll.delegate = self
        scroll.minimumZoomScale = 0.1
        scroll.maximumZoomScale = 20
        scroll.delaysContentTouches = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.decelerationRate = .normal
        // fingers scroll and zoom; the Pencil writes
        scroll.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        scroll.pinchGestureRecognizer?.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        view.addSubview(scroll)
        scroll.addSubview(content)

        layoutPages()

        let pencil = PencilInput(target: nil, action: nil)
        pencilInput = pencil
        if config.inputMode == "finger-draw" {
            // fingers write too; two fingers scroll
            pencil.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue), NSNumber(value: UITouch.TouchType.direct.rawValue)]
            scroll.panGestureRecognizer.minimumNumberOfTouches = 2
        }
        pencil.began = { [weak self] t, e in self?.pencilBegan(t, e) }
        pencil.moved = { [weak self] t, e in self?.pencilMoved(t, e) }
        pencil.ended = { [weak self] t, e in self?.pencilEnded(t, e) }
        pencil.cancelled = { [weak self] in self?.pencilCancelled() }
        pencil.refined = { [weak self] ts in self?.pencilRefined(ts) }
        content.addGestureRecognizer(pencil)

        // finger drags a lassoed selection; otherwise the pages scroll
        let selPan = UIPanGestureRecognizer(target: self, action: #selector(selectionPan(_:)))
        selPan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        selPan.maximumNumberOfTouches = 1
        selPan.delegate = self
        content.addGestureRecognizer(selPan)
        scroll.panGestureRecognizer.require(toFail: selPan)

        // two-finger tap: undo; three-finger tap: redo (like Goodnotes)
        let two = UITapGestureRecognizer(target: self, action: #selector(undoTap))
        two.numberOfTouchesRequired = 2
        two.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        scroll.addGestureRecognizer(two)
        let three = UITapGestureRecognizer(target: self, action: #selector(redoTap))
        three.numberOfTouchesRequired = 3
        three.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        scroll.addGestureRecognizer(three)

        // a finger tap: PDF links (planner tabs…) and links on items
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        tap.require(toFail: two)
        content.addGestureRecognizer(tap)

        let pi = UIPencilInteraction()
        pi.delegate = self
        view.addInteraction(pi)

        buildBars()
        DispatchQueue.main.async { [weak self] in self?.onCommand?(["cmd": "recordings"]) }
        model.onChange = { [weak self] owners in self?.refresh(owners) }
        model.onHistory = { [weak self] in self?.updateUndo() }
        updateUndo()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaInsets
        topBar.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: safe.top + 50)
        toolBar.frame = CGRect(x: 0, y: topBar.frame.maxY, width: view.bounds.width, height: 52)
        scroll.frame = view.bounds
        let top = toolBar.frame.maxY + 10
        let oldFit = fitScale
        fitScale = max(0.05, (view.bounds.width - 32) / max(1, content.bounds.width))
        scroll.minimumZoomScale = fitScale * 0.5
        scroll.maximumZoomScale = fitScale * 8
        if !didLayoutOnce {
            didLayoutOnce = true
            scroll.zoomScale = fitScale
            scroll.contentInset = UIEdgeInsets(top: top, left: 0, bottom: safe.bottom + 40, right: 0)
            centerContent()
            if let id = config.startPageId, let i = config.pages.firstIndex(where: { $0.id == id }) { go(to: i, animated: false) } else { scroll.contentOffset = CGPoint(x: scroll.contentOffset.x, y: -top) }
            loadVisible()
        } else if abs(oldFit - fitScale) > 0.001 {
            // rotated: keep the same zoom relative to the width
            scroll.zoomScale = scroll.zoomScale * fitScale / max(0.0001, oldFit)
            scroll.contentInset.top = top
            centerContent()
        }
        sidebar?.frame = CGRect(x: 10, y: toolBar.frame.maxY + 8, width: 150, height: view.bounds.height - toolBar.frame.maxY - 20)
        layoutSelectionBar()
    }

    /// (re)build the pages (after adding, removing or moving one)
    private func layoutPages() {
        pageViews.forEach { $0.removeFromSuperview() }
        pageViews = []
        let paper: UIColor = config.paper == "dark" ? UIColor(red: 0.11, green: 0.114, blue: 0.13, alpha: 1) : config.paper == "cream" ? UIColor(red: 0.984, green: 0.965, blue: 0.914, alpha: 1) : .white
        var y: Double = 0
        let maxW = config.pages.map { $0.width }.max() ?? 595
        for p in config.pages {
            let v = PageView(page: p, paper: paper, dark: config.paper == "dark", invert: config.invert) { [weak self] page in self?.pdfPage(page) }
            v.frame.origin = CGPoint(x: (maxW - p.width) / 2, y: y)
            content.addSubview(v)
            pageViews.append(v)
            y += p.height + 5 // same gap as the web app
        }
        let z = scroll.zoomScale
        content.transform = .identity
        content.frame = CGRect(x: 0, y: 0, width: maxW, height: max(1, y - 5))
        content.transform = CGAffineTransform(scaleX: z, y: z)
        content.frame.origin = .zero
        scroll.contentSize = content.frame.size
    }

    private func pdfPage(_ p: EdPage) -> CGPDFPage? {
        guard let id = p.fileId else { return nil }
        if pdfDocs[id] == nil, let d = CGPDFDocument(OrbitPdf.pdfURL(id) as CFURL) { pdfDocs[id] = d }
        return pdfDocs[id]?.page(at: p.pdfIndex + 1)
    }

    // MARK: bars

    private func barButton(_ symbol: String, _ label: String, _ action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)), for: .normal)
        b.tintColor = .white
        b.accessibilityLabel = label
        b.addTarget(self, action: action, for: .touchUpInside)
        b.widthAnchor.constraint(equalToConstant: 44).isActive = true
        b.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return b
    }

    private func buildBars() {
        for bar in [topBar, toolBar] { view.addSubview(bar) }
        let left = UIStackView(arrangedSubviews: [barButton("chevron.left", "Back", #selector(back)), barButton("sidebar.left", "Pages", #selector(togglePageList))])
        titleLabel.text = config.title
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        left.addArrangedSubview(titleLabel)
        left.spacing = 4
        left.alignment = .center
        pageLabel.textColor = UIColor(white: 1, alpha: 0.7)
        pageLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        undoButton.setImage(UIImage(systemName: "arrow.uturn.backward"), for: .normal)
        undoButton.addTarget(self, action: #selector(undoTap), for: .touchUpInside)
        undoButton.accessibilityLabel = "Undo"
        redoButton.setImage(UIImage(systemName: "arrow.uturn.forward"), for: .normal)
        redoButton.addTarget(self, action: #selector(redoTap), for: .touchUpInside)
        redoButton.accessibilityLabel = "Redo"
        for b in [undoButton, redoButton] {
            b.tintColor = .white
            b.widthAnchor.constraint(equalToConstant: 44).isActive = true
            b.heightAnchor.constraint(equalToConstant: 44).isActive = true
        }
        let classic = UIButton(type: .system)
        classic.setTitle("Classic editor", for: .normal)
        classic.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        classic.tintColor = UIColor(red: 1, green: 0.55, blue: 0.75, alpha: 1)
        classic.addTarget(self, action: #selector(openClassic), for: .touchUpInside)
        classic.accessibilityLabel = "Open in the classic editor (text, shapes, pictures…)"
        let search = barButton("magnifyingglass", "Search", #selector(openSearch))
        pageMenuButton.setImage(UIImage(systemName: "ellipsis.circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)), for: .normal)
        pageMenuButton.tintColor = .white
        pageMenuButton.accessibilityLabel = "Page options"
        pageMenuButton.showsMenuAsPrimaryAction = true
        pageMenuButton.widthAnchor.constraint(equalToConstant: 44).isActive = true
        pageMenuButton.heightAnchor.constraint(equalToConstant: 44).isActive = true
        updatePageMenu()
        let right = UIStackView(arrangedSubviews: [pageLabel, search, undoButton, redoButton, pageMenuButton, classic])
        right.spacing = 6
        right.alignment = .center
        let row = UIStackView(arrangedSubviews: [left, UIView(), right])
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        topBar.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: topBar.contentView.leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: topBar.contentView.trailingAnchor, constant: -12),
            row.bottomAnchor.constraint(equalTo: topBar.contentView.bottomAnchor, constant: -3),
            row.heightAnchor.constraint(equalToConstant: 44),
            titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
        ])

        toolStack.spacing = 4
        toolStack.alignment = .center
        optionStack.spacing = 6
        optionStack.alignment = .center
        let tools = UIStackView(arrangedSubviews: [toolStack, divider(), optionStack])
        tools.spacing = 10
        tools.alignment = .center
        tools.translatesAutoresizingMaskIntoConstraints = false
        // one row (like Notability); it scrolls sideways when the options don't fit
        let rowScroll = UIScrollView()
        rowScroll.showsHorizontalScrollIndicator = false
        rowScroll.translatesAutoresizingMaskIntoConstraints = false
        toolBar.contentView.addSubview(rowScroll)
        rowScroll.addSubview(tools)
        NSLayoutConstraint.activate([
            rowScroll.leadingAnchor.constraint(equalTo: toolBar.contentView.leadingAnchor),
            rowScroll.trailingAnchor.constraint(equalTo: toolBar.contentView.trailingAnchor),
            rowScroll.topAnchor.constraint(equalTo: toolBar.contentView.topAnchor),
            rowScroll.bottomAnchor.constraint(equalTo: toolBar.contentView.bottomAnchor),
            tools.leadingAnchor.constraint(equalTo: rowScroll.contentLayoutGuide.leadingAnchor, constant: 12),
            tools.trailingAnchor.constraint(equalTo: rowScroll.contentLayoutGuide.trailingAnchor, constant: -12),
            tools.centerYAnchor.constraint(equalTo: rowScroll.frameLayoutGuide.centerYAnchor),
            tools.topAnchor.constraint(equalTo: rowScroll.contentLayoutGuide.topAnchor),
            tools.bottomAnchor.constraint(equalTo: rowScroll.contentLayoutGuide.bottomAnchor),
        ])
        rebuildTools()
    }

    private func divider() -> UIView {
        let d = UIView()
        d.backgroundColor = UIColor(white: 1, alpha: 0.18)
        d.widthAnchor.constraint(equalToConstant: 1).isActive = true
        d.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return d
    }

    private func toolButton(_ symbol: String, _ label: String, active: Bool, tint: UIColor? = nil, _ handler: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .custom)
        b.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)), for: .normal)
        b.tintColor = tint ?? .white
        b.backgroundColor = active ? UIColor(red: 1, green: 0.45, blue: 0.7, alpha: 0.35) : .clear
        b.layer.cornerRadius = 20
        b.accessibilityLabel = label
        b.accessibilityTraits = active ? [.button, .selected] : .button
        b.addAction(UIAction { _ in handler() }, for: .touchUpInside)
        b.widthAnchor.constraint(equalToConstant: 40).isActive = true
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        return b
    }

    private func segment(_ items: [(String, String)], selected: String, _ handler: @escaping (String) -> Void) -> UISegmentedControl {
        let s = UISegmentedControl(items: items.map { $0.1 })
        s.selectedSegmentIndex = items.firstIndex { $0.0 == selected } ?? 0
        s.addAction(UIAction { [weak s] _ in if let s = s { handler(items[s.selectedSegmentIndex].0) } }, for: .valueChanged)
        return s
    }

    private func rebuildTools() {
        toolStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        optionStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let penActive: Bool = { if case .ink(let t) = tool { return t != .pencil && t != .highlighter }; return false }()
        let penColor = parseColor(config.ink[config.penType]?.color ?? "#ffffff")
        var buttons: [String: UIView] = [:]
        buttons["pen"] = toolButton("pencil.tip", "Pen", active: penActive, tint: penActive ? penColor.withAlphaComponent(1) : nil) { [weak self] in
            guard let self = self else { return }
            self.setTool(.ink(self.config.penType))
        }
        buttons["pencil"] = toolButton("pencil", "Pencil", active: tool == .ink(.pencil)) { [weak self] in self?.setTool(.ink(.pencil)) }
        buttons["highlighter"] = toolButton("highlighter", "Highlighter", active: tool == .ink(.highlighter)) { [weak self] in self?.setTool(.ink(.highlighter)) }
        buttons["eraser"] = toolButton("eraser", "Eraser", active: tool == .eraser) { [weak self] in self?.setTool(.eraser) }
        buttons["select"] = toolButton("lasso", "Lasso", active: tool == .lasso) { [weak self] in self?.setTool(.lasso) }
        buttons["text"] = toolButton("textformat", "Text", active: tool == .text) { [weak self] in self?.setTool(.text) }
        buttons["shape"] = toolButton("square.on.circle", "Shapes", active: tool == .shape) { [weak self] in self?.setTool(.shape) }
        buttons["connector"] = toolButton("arrow.triangle.branch", "Connector", active: tool == .connector) { [weak self] in self?.setTool(.connector) }
        buttons["hand"] = toolButton("hand.raised", "Hand", active: tool == .hand) { [weak self] in self?.setTool(.hand) }
        buttons["laser"] = toolButton("light.max", "Laser pointer", active: tool == .laser, tint: tool == .laser ? .systemRed : nil) { [weak self] in self?.setTool(.laser) }
        buttons["record"] = recordButton()
        let image = toolButton("photo", "Add image", active: false) {}
        image.menu = UIMenu(children: [
            UIAction(title: "Photos", image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in self?.pickPhoto() },
            UIAction(title: "Files", image: UIImage(systemName: "folder")) { [weak self] _ in self?.pickImageFile() },
        ])
        image.showsMenuAsPrimaryAction = true
        buttons["image"] = image
        buttons["sticker"] = toolButton("face.smiling", "Stickers & GIFs", active: false) { [weak self] in self?.requestPicker("sticker") }
        let insert = toolButton("plus.circle", "Insert", active: false) {}
        insert.menu = UIMenu(children: [("task", "Task card", "checkmark.square"), ("project", "Project card", "folder"), ("goal", "Goal card", "target"), ("note", "Note card", "note.text"),
                                        ("calendar", "Calendar", "calendar"), ("focus", "Focus timer", "timer"), ("habits", "Habit tracker", "repeat")].map { k, title, icon in
            UIAction(title: title, image: UIImage(systemName: icon)) { [weak self] _ in self?.requestPicker(k) }
        })
        insert.showsMenuAsPrimaryAction = true
        buttons["insert"] = insert
        // your toolbar (Settings → Toolbar): the tools you chose, in your order
        let all = ["select", "hand", "pen", "pencil", "highlighter", "eraser", "text", "shape", "connector", "laser", "record", "image", "sticker", "insert"]
        var order = config.toolbar.filter { buttons[$0] != nil }
        if order.isEmpty { order = all }
        for k in ["pen", "eraser", "select"] where !order.contains(k) { order.append(k) } // always reachable
        for k in order { if let b = buttons[k] { toolStack.addArrangedSubview(b) } }

        switch tool {
        case .ink(let t):
            if t != .pencil && t != .highlighter {
                optionStack.addArrangedSubview(segment([("fountain", "Fountain"), ("pen", "Pen"), ("ballpoint", "Ballpoint"), ("brush", "Brush")], selected: t.rawValue) { [weak self] v in
                    guard let self = self, let nt = InkTool(rawValue: v) else { return }
                    self.config.penType = nt
                    self.setTool(.ink(nt))
                })
                optionStack.addArrangedSubview(divider())
            }
            let opt = config.ink[t]!
            let palette = t == .highlighter ? config.highlighterPalette : config.inkPalette
            for c in palette {
                let b = UIButton(type: .custom)
                b.backgroundColor = parseColor(c)
                b.layer.cornerRadius = 14
                let on = c.lowercased() == opt.color.lowercased()
                b.layer.borderWidth = on ? 3 : 1
                b.layer.borderColor = (on ? UIColor(red: 1, green: 0.55, blue: 0.75, alpha: 1) : UIColor(white: 1, alpha: 0.3)).cgColor
                b.accessibilityLabel = "Colour \(c)"
                b.widthAnchor.constraint(equalToConstant: 28).isActive = true
                b.heightAnchor.constraint(equalToConstant: 28).isActive = true
                b.addAction(UIAction { [weak self] _ in
                    self?.config.ink[t]?.color = c
                    self?.rebuildTools()
                }, for: .touchUpInside)
                optionStack.addArrangedSubview(b)
            }
            optionStack.addArrangedSubview(divider())
            for (i, s) in opt.sizes.enumerated() {
                let b = UIButton(type: .custom)
                let dot = CGFloat(6 + i * 5)
                b.widthAnchor.constraint(equalToConstant: 32).isActive = true
                b.heightAnchor.constraint(equalToConstant: 32).isActive = true
                let d = UIView(frame: CGRect(x: (32 - dot) / 2, y: (32 - dot) / 2, width: dot, height: dot))
                d.backgroundColor = .white
                d.layer.cornerRadius = dot / 2
                d.isUserInteractionEnabled = false
                b.addSubview(d)
                b.layer.cornerRadius = 16
                b.backgroundColor = abs(s - opt.size) < 0.001 ? UIColor(white: 1, alpha: 0.22) : .clear
                b.accessibilityLabel = "Size \(i + 1)"
                b.addAction(UIAction { [weak self] _ in
                    self?.config.ink[t]?.size = s
                    self?.rebuildTools()
                }, for: .touchUpInside)
                optionStack.addArrangedSubview(b)
            }
        case .eraser:
            optionStack.addArrangedSubview(segment([("stroke", "Whole stroke"), ("partial", "Partial")], selected: config.eraserMode) { [weak self] v in self?.config.eraserMode = v })
            let slider = UISlider()
            slider.minimumValue = 6
            slider.maximumValue = 60
            slider.value = Float(config.eraserSize)
            slider.widthAnchor.constraint(equalToConstant: 160).isActive = true
            slider.addAction(UIAction { [weak self, weak slider] _ in if let v = slider?.value { self?.config.eraserSize = Double(v) } }, for: .valueChanged)
            optionStack.addArrangedSubview(slider)
        case .lasso:
            optionStack.addArrangedSubview(segment([("lasso", "Lasso"), ("select", "Box")], selected: boxMode ? "select" : "lasso") { [weak self] v in
                self?.boxMode = v == "select"
                self?.config.tool = v
            })
            if !EditorViewController.clipboard.isEmpty {
                var c = UIButton.Configuration.filled()
                c.title = "Paste"
                c.image = UIImage(systemName: "doc.on.clipboard")
                c.imagePadding = 4
                c.baseBackgroundColor = UIColor(red: 1, green: 0.45, blue: 0.7, alpha: 0.5)
                let b = UIButton(configuration: c)
                b.addAction(UIAction { [weak self] _ in self?.pasteClipboard() }, for: .touchUpInside)
                optionStack.addArrangedSubview(b)
            }
            let l = UILabel()
            l.text = "Drag inside to move · corner to resize · top dot to rotate"
            l.textColor = UIColor(white: 1, alpha: 0.6)
            l.font = .systemFont(ofSize: 13)
            optionStack.addArrangedSubview(l)
        case .text:
            buildTextOptions()
        case .shape:
            buildShapeOptions()
        case .laser:
            optionStack.addArrangedSubview(segment([("fade", "Fade"), ("stay", "Stay")], selected: laserStay ? "stay" : "fade") { [weak self] v in self?.laserStay = v == "stay" })
        case .hand:
            let l = UILabel()
            l.text = "Pencil and fingers scroll the pages"
            l.textColor = UIColor(white: 1, alpha: 0.7)
            l.font = .systemFont(ofSize: 14)
            optionStack.addArrangedSubview(l)
        case .connector:
            let l = UILabel()
            l.text = connectFrom == nil ? "Tap an item, then another to join them" : "Now tap the item to join it to"
            l.textColor = UIColor(white: 1, alpha: 0.7)
            l.font = .systemFont(ofSize: 14)
            optionStack.addArrangedSubview(l)
        }
    }

    private func setTool(_ t: Tool) {
        if t != tool { previousTool = tool }
        tool = t
        switch t {
        case .ink(let i): config.tool = i.rawValue; if i != .pencil && i != .highlighter { config.penType = i }
        case .eraser: config.tool = "eraser"
        case .lasso: config.tool = boxMode ? "select" : "lasso"
        case .text: config.tool = "text"
        case .shape: config.tool = "shape"
        case .connector: config.tool = "connector"
        case .laser: config.tool = "laser"
        case .hand: config.tool = "hand"
        }
        if t != .lasso { clearSelection() }
        if t != .text { endTextEditing() }
        if t != .connector { connectFrom = nil; clearConnectMark() }
        // hand: the Pencil scrolls too
        pencilInput?.isEnabled = t != .hand
        var types = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        if t == .hand { types.append(NSNumber(value: UITouch.TouchType.pencil.rawValue)) }
        scroll.panGestureRecognizer.allowedTouchTypes = types
        rebuildTools()
    }

    private func updateUndo() {
        undoButton.isEnabled = model.canUndo
        redoButton.isEnabled = model.canRedo
        undoButton.alpha = model.canUndo ? 1 : 0.35
        redoButton.alpha = model.canRedo ? 1 : 0.35
    }

    // MARK: actions

    @objc private func back() { close("back") }
    @objc private func openClassic() { close("classic") }

    private func close(_ reason: String) {
        endTextEditing()
        model.flush()
        let pid = config.pages.indices.contains(currentPage) ? config.pages[currentPage].id : nil
        onClose?(reason, pid, config.toolsJSON())
        dismiss(animated: false)
    }

    @objc private func undoTap() { clearSelection(); model.undo() }
    @objc private func redoTap() { clearSelection(); model.redo() }

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        switch UIPencilInteraction.preferredTapAction {
        case .switchEraser: setTool(tool == .eraser ? (previousTool == .eraser ? .ink(config.penType) : previousTool) : .eraser)
        case .switchPrevious: setTool(previousTool)
        default: break
        }
    }

    // MARK: scrolling & zoom

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
        loadVisible()
        positionTextView()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        loadVisible()
        positionTextView()
    }

    private func centerContent() {
        let w = content.frame.width
        let side = max(0, (scroll.bounds.width - w) / 2)
        if abs(scroll.contentInset.left - side) > 0.5 {
            scroll.contentInset.left = side
            scroll.contentInset.right = side
        }
    }

    /// show pages near the screen, free those far away, and update the page number
    private func loadVisible() {
        guard !pageViews.isEmpty else { return }
        let visible = scroll.convert(scroll.bounds, to: content)
        let near = visible.insetBy(dx: 0, dy: -visible.height)
        let far = visible.insetBy(dx: 0, dy: -visible.height * 3)
        let mid = visible.midY
        var best = 0
        var bestD = CGFloat.greatestFiniteMagnitude
        for (i, v) in pageViews.enumerated() {
            if v.frame.intersects(near) {
                if !v.loaded { v.focus = focusState; v.load(model.on(v.page.ownerId), snaps: model.snaps) }
            } else if !v.frame.intersects(far) {
                v.unload()
            }
            let d = v.frame.minY <= mid && v.frame.maxY >= mid ? 0 : min(abs(v.frame.minY - mid), abs(v.frame.maxY - mid))
            if d < bestD { bestD = d; best = i }
        }
        if best != currentPage || pageLabel.text == nil {
            currentPage = best
            pageLabel.text = "\(best + 1) / \(pageViews.count)"
            updatePageMenu()
        }
    }

    private func go(to i: Int, animated: Bool) {
        guard pageViews.indices.contains(i) else { return }
        let f = pageViews[i].frame
        let y = f.minY * scroll.zoomScale - scroll.contentInset.top
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: max(-scroll.contentInset.top, y)), animated: animated)
        loadVisible()
    }

    private func refresh(_ owners: Set<String>) {
        for v in pageViews where owners.contains(v.page.ownerId) && v.loaded {
            v.render(model.on(v.page.ownerId), snaps: model.snaps)
        }
        if playback != nil { dimForPlayback() }
        if !selection.isEmpty { drawSelection() }
    }

    // MARK: Apple Pencil

    private var zoom: Double { Double(scroll.zoomScale) }

    private func pageAt(_ t: UITouch) -> PageView? {
        let p = t.location(in: content)
        return pageViews.first { $0.frame.contains(p) }
    }

    private func pressure(_ t: UITouch) -> Double {
        let m = t.maximumPossibleForce
        return m > 0 ? Double(min(1, max(0, t.force / m))) : 0.5
    }

    private func pencilBegan(_ t: UITouch, _ e: UIEvent) {
        if textView != nil { endTextEditing(); return }
        switch tool {
        case .text:
            if let page = pageAt(t) { handleTextTap(page, t.location(in: page)) }
        case .connector:
            if let page = pageAt(t) { handleConnectorTap(page, t.location(in: page)) }
        case .laser:
            laserAdd(e.coalescedTouches(for: t) ?? [t], begin: true)
        case .hand: break
        case .shape:
            guard let page = pageAt(t) else { return }
            shapeDrag = (page, t.location(in: page), t.location(in: page))
        case .ink(let ink):
            guard let page = pageAt(t) else { return }
            let opt = config.ink[ink]!
            live = Live(page: page, raw: [], predicted: [], estimation: [:], tool: ink, color: opt.color, size: opt.size, t0: CACurrentMediaTime(), shape: nil, holdAt: t.location(in: view))
            restartHold()
            page.liveLayer.fillColor = parseColor(opt.color).cgColor
            page.liveLayer.strokeColor = nil // (a shape preview may have left one)
            page.liveLayer.lineWidth = 0
            page.liveLayer.opacity = Float(ink == .pencil ? 0.8 : Ink.preset(ink).opacity)
            add(e.coalescedTouches(for: t) ?? [t], predicted: [])
        case .eraser:
            guard let page = pageAt(t) else { return }
            erasePage = page
            eraseLast = nil
            model.beginGesture()
            eraseAt(t.location(in: page), page)
        case .lasso:
            guard let page = pageAt(t) else { return }
            let p = t.location(in: page)
            if selectionOwner == page.page.ownerId, let kind = selHit(p) {
                beginSelDrag(kind, at: p)
                return
            }
            clearSelection()
            lassoPage = page
            lassoPts = [p]
        }
    }

    private func pencilMoved(_ t: UITouch, _ e: UIEvent) {
        switch tool {
        case .text, .connector, .hand: break
        case .laser: laserAdd(e.coalescedTouches(for: t) ?? [t], begin: false)
        case .shape:
            guard let d = shapeDrag else { return }
            shapeDrag = (d.page, d.start, t.location(in: d.page))
            drawShapePreview()
        case .ink:
            add(e.coalescedTouches(for: t) ?? [t], predicted: e.predictedTouches(for: t) ?? [])
        case .eraser:
            guard let page = erasePage else { return }
            for c in e.coalescedTouches(for: t) ?? [t] { eraseAt(c.location(in: page), page) }
        case .lasso:
            if selDrag != nil, let page = selPage { updateSelDrag(t.location(in: page)); return }
            guard let page = lassoPage else { return }
            for c in e.coalescedTouches(for: t) ?? [t] { lassoPts.append(c.location(in: page)) }
            drawLasso(page)
        }
    }

    private func pencilEnded(_ t: UITouch, _ e: UIEvent) {
        switch tool {
        case .text, .connector, .hand: break
        case .laser: laserLift()
        case .shape: finishShapeDrag()
        case .ink:
            add(e.coalescedTouches(for: t) ?? [t], predicted: [])
            commitStroke()
        case .eraser:
            model.endGesture()
            erasePage?.overlay.path = nil
            erasePage = nil
        case .lasso:
            if selDrag != nil { endSelDrag(); return }
            finishLasso()
        }
    }

    private func pencilCancelled() {
        holdTimer?.invalidate()
        if let d = shapeDrag { d.page.liveLayer.path = nil; shapeDrag = nil }
        if let l = live { l.page.liveLayer.path = nil }
        live = nil
        if erasePage != nil { model.endGesture(); erasePage?.overlay.path = nil; erasePage = nil }
        if selDrag != nil { endSelDrag() }
        lassoPage?.overlay.path = nil
        lassoPts = []
    }

    private func pencilRefined(_ touches: Set<UITouch>) {
        guard var l = live else { return }
        for t in touches {
            guard let idx = t.estimationUpdateIndex, let i = l.estimation[idx] else { continue }
            if i * 3 + 2 < l.raw.count { l.raw[i * 3 + 2] = pressure(t) }
            if !t.estimatedPropertiesExpectingUpdates.contains(.force) { l.estimation.removeValue(forKey: idx) }
        }
        live = l
    }

    private func add(_ touches: [UITouch], predicted: [UITouch]) {
        guard var l = live else { return }
        if l.shape != nil { return } // already a shape: it stays as recognised
        if let last = touches.last {
            let v = last.location(in: view)
            if hypot(v.x - l.holdAt.x, v.y - l.holdAt.y) > 5 {
                l.holdAt = v
                restartHold()
            }
        }
        for c in touches {
            let p = c.location(in: l.page)
            if let idx = c.estimationUpdateIndex, c.estimatedPropertiesExpectingUpdates.contains(.force) { l.estimation[idx] = l.raw.count / 3 }
            l.raw += [Double(p.x), Double(p.y), pressure(c)]
        }
        l.predicted = predicted.flatMap { c -> [Double] in let p = c.location(in: l.page); return [Double(p.x), Double(p.y), pressure(c)] }
        live = l
        drawLive()
    }

    private func drawLive() {
        guard let l = live, !l.raw.isEmpty else { return }
        let raw = l.raw + l.predicted
        let pts = raw.count == 3 ? raw + [raw[0] + 0.1, raw[1], raw[2]] : Ink.smooth(raw, step: Ink.step(for: l.size), minDist: 0.6 / zoom)
        let path = Ink.path(Ink.outline(pts, tool: l.tool, size: l.size, pressure: true, complete: true))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.page.liveLayer.path = path
        CATransaction.commit()
    }

    private func commitStroke() {
        holdTimer?.invalidate()
        guard let l = live else { return }
        live = nil
        if let shp = l.shape {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            l.page.liveLayer.path = nil
            CATransaction.commit()
            commitRecognized(shp, l)
            return
        }
        defer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            l.page.liveLayer.path = nil
            CATransaction.commit()
        }
        let n = l.raw.count / 3
        guard n > 0 else { return }
        let owner = l.page.page.ownerId
        // Apple Pencil bounce: a tiny blip right after lifting, where the last stroke ended, is not ink
        var len = 0.0
        if n > 1 { for i in 1..<n { len += hypot(l.raw[i * 3] - l.raw[i * 3 - 3], l.raw[i * 3 + 1] - l.raw[i * 3 - 2]) } }
        let now = CACurrentMediaTime()
        if let prev = lastInk, prev.owner == owner, hypot(l.raw[0] - prev.x, l.raw[1] - prev.y) * zoom < 6, l.t0 - prev.t < 0.09, now - l.t0 < 0.09, len * zoom < 3.5 { return }
        lastInk = (owner, l.raw[(n - 1) * 3], l.raw[(n - 1) * 3 + 1], now)
        let straight = l.tool == .highlighter && config.highlighterStraight ? Ink.straighten(l.raw, scale: zoom) : nil
        let pts = straight ?? (n == 1 ? l.raw + [l.raw[0] + 0.1, l.raw[1], l.raw[2]] : Ink.smooth(Ink.steadyLiftOff(l.raw), step: Ink.step(for: l.size), minDist: 0.6 / zoom))
        let o = EdObject.newStroke(ownerId: owner, z: model.nextZ(owner), abs: pts, tool: l.tool, color: l.color, size: l.size, pressure: true)
        model.commit([(o.id, o)])
    }

    // MARK: eraser

    private func eraseAt(_ p: CGPoint, _ page: PageView) {
        let r = config.eraserSize / 2 / zoom
        page.overlay.strokeColor = UIColor(white: 0.5, alpha: 0.9).cgColor
        page.overlay.fillColor = UIColor(white: 1, alpha: 0.25).cgColor
        page.overlay.lineWidth = 1 / CGFloat(zoom)
        page.overlay.lineDashPattern = nil
        page.overlay.path = CGPath(ellipseIn: CGRect(x: Double(p.x) - r, y: Double(p.y) - r, width: r * 2, height: r * 2), transform: nil)
        var samples: [CGPoint] = [p]
        if let last = eraseLast {
            let d = hypot(Double(p.x - last.x), Double(p.y - last.y))
            let steps = max(1, Int(ceil(d / (r * 0.6))))
            samples = (1...steps).map { i in CGPoint(x: last.x + (p.x - last.x) * CGFloat(i) / CGFloat(steps), y: last.y + (p.y - last.y) * CGFloat(i) / CGFloat(steps)) }
        }
        eraseLast = p
        let owner = page.page.ownerId
        for s in samples {
            var changes: [(String, EdObject?)] = []
            for o in model.on(owner) where !o.locked {
                if o.type == "shape" {
                    if o.pageBounds.insetBy(dx: -r, dy: -r).contains(s), shapeNear(o, s, r) { changes.append((o.id, nil)) }
                    continue
                }
                guard o.isStroke else { continue }
                if config.eraserMode == "partial" {
                    guard let runs = o.split(s, r: r) else { continue }
                    changes.append((o.id, nil))
                    for run in runs {
                        let g = Ink.geometry(run, size: o.size)
                        var piece = o.copy(newId: newId())
                        // pieces are in the stroke's own frame: move their origin back onto the page
                        let origin = CGPoint(x: g.x, y: g.y).applying(o.transform)
                        piece.x = Double(origin.x)
                        piece.y = Double(origin.y)
                        piece.width = g.width
                        piece.height = g.height
                        piece.points = g.points
                        changes.append((piece.id, piece))
                    }
                } else if o.hit(s, r: r) {
                    changes.append((o.id, nil))
                }
            }
            if !changes.isEmpty { model.live(changes) }
        }
    }

    /// shapes (e.g. text highlights) are erased whole when the eraser touches their outline or fill
    private func shapeNear(_ o: EdObject, _ p: CGPoint, _ r: Double) -> Bool {
        let l = o.local(p)
        let inside = CGRect(x: 0, y: 0, width: o.width, height: o.height)
        let d = o.raw["data"] as? [String: Any] ?? [:]
        let filled = !((d["fill"] as? String ?? "").isEmpty)
        if filled { return inside.insetBy(dx: -CGFloat(r), dy: -CGFloat(r)).contains(l) }
        let tol = CGFloat(r + num(d["strokeWidth"], 2) / 2 + 2)
        return inside.insetBy(dx: -tol, dy: -tol).contains(l) && !inside.insetBy(dx: tol, dy: tol).contains(l)
    }

    // MARK: selection (lasso or box)

    private enum SelDrag { case move, resize, rotate }
    private var selDrag: SelDrag?
    private var selStart: CGPoint = .zero
    private var selOrig: [String: EdObject] = [:]
    private var selBox: CGRect = .null
    private lazy var boxMode: Bool = config.tool == "select"
    /// copied items (kept while the app runs, for any document)
    private static var clipboard: [EdObject] = []

    private var selPage: PageView? { pageViews.first { $0.page.ownerId == selectionOwner } }

    private func handles(_ b: CGRect) -> (resize: CGPoint, rotate: CGPoint) {
        (CGPoint(x: b.maxX, y: b.maxY), CGPoint(x: b.midX, y: b.minY - CGFloat(26 / zoom)))
    }

    /// what a touch at `p` on the selection's page grabs
    private func selHit(_ p: CGPoint) -> SelDrag? {
        guard !selection.isEmpty else { return nil }
        let b = selectionBounds().insetBy(dx: -6, dy: -6)
        let h = handles(b)
        let r = CGFloat(24 / zoom)
        if hypot(p.x - h.rotate.x, p.y - h.rotate.y) <= r { return .rotate }
        if hypot(p.x - h.resize.x, p.y - h.resize.y) <= r { return .resize }
        if b.insetBy(dx: -12, dy: -12).contains(p) { return .move }
        return nil
    }

    private func beginSelDrag(_ kind: SelDrag, at p: CGPoint) {
        selDrag = kind
        selStart = p
        selBox = selectionBounds()
        selOrig = [:]
        for id in selection { if let o = model.objects[id] { selOrig[id] = o } }
        model.beginGesture()
    }

    private func updateSelDrag(_ p: CGPoint) {
        guard let kind = selDrag else { return }
        var changes: [(String, EdObject?)] = []
        switch kind {
        case .move:
            let dx = Double(p.x - selStart.x), dy = Double(p.y - selStart.y)
            for (id, o) in selOrig { changes.append((id, o.moved(dx, dy))) }
        case .resize:
            let a = CGPoint(x: selBox.minX, y: selBox.minY)
            let d = CGPoint(x: selStart.x - a.x, y: selStart.y - a.y)
            let len2 = Double(d.x * d.x + d.y * d.y)
            guard len2 > 0 else { return }
            let s = max(0.1, Double((p.x - a.x) * d.x + (p.y - a.y) * d.y) / len2)
            for (id, o) in selOrig { changes.append((id, o.scaled(s, about: a))) }
        case .rotate:
            let c = CGPoint(x: selBox.midX, y: selBox.midY)
            let deg = Double(atan2(p.y - c.y, p.x - c.x) - atan2(selStart.y - c.y, selStart.x - c.x)) * 180 / .pi
            for (id, o) in selOrig { changes.append((id, o.rotated(deg, about: c))) }
        }
        model.live(changes)
        drawSelection()
    }

    private func endSelDrag() {
        guard selDrag != nil else { return }
        selDrag = nil
        selOrig = [:]
        model.endGesture()
        drawSelection()
    }

    private func drawLasso(_ page: PageView) {
        guard lassoPts.count > 1 else { return }
        let path = CGMutablePath()
        if boxMode, let a = lassoPts.first, let b = lassoPts.last {
            path.addRect(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)))
        } else {
            path.addLines(between: lassoPts)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        page.overlay.path = path
        page.overlay.fillColor = UIColor(red: 1, green: 0.45, blue: 0.7, alpha: 0.08).cgColor
        page.overlay.strokeColor = UIColor(red: 1, green: 0.35, blue: 0.65, alpha: 0.95).cgColor
        page.overlay.lineWidth = 1.5 / CGFloat(zoom)
        page.overlay.lineDashPattern = [NSNumber(value: 4 / zoom), NSNumber(value: 3 / zoom)]
        CATransaction.commit()
    }

    /// the area last circled (for Screenshot), page units
    private var captureArea: CGPath?

    private func finishLasso() {
        guard let page = lassoPage else { return }
        let pts = lassoPts
        lassoPts = []
        page.overlay.path = nil
        guard pts.count > 1 else { return }
        let path = CGMutablePath()
        if boxMode, let a = pts.first, let b = pts.last {
            let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
            guard r.width > 2 || r.height > 2 else { return }
            path.addRect(r)
        } else {
            guard pts.count > 2 else { return }
            path.addLines(between: pts)
            path.closeSubpath()
        }
        captureArea = path
        var ids = Set<String>()
        for o in model.on(page.page.ownerId) where !o.locked {
            if o.isStroke {
                var inside = 0, total = 0
                var i = 0
                while i < o.points.count {
                    total += 1
                    let p = CGPoint(x: o.points[i], y: o.points[i + 1]).applying(o.transform)
                    if path.contains(p, using: .evenOdd) { inside += 1 }
                    i += 9
                }
                if total > 0 && Double(inside) / Double(total) >= 0.5 { ids.insert(o.id) }
            } else if o.type != "connector" {
                let b = o.pageBounds
                if path.contains(CGPoint(x: b.midX, y: b.midY), using: .evenOdd) { ids.insert(o.id) }
            }
        }
        // whole groups (e.g. a multi-line highlight)
        let groups = Set(ids.compactMap { model.objects[$0]?.groupId })
        if !groups.isEmpty { for o in model.on(page.page.ownerId) where o.groupId.map(groups.contains) == true { ids.insert(o.id) } }
        selection = Array(ids)
        selectionOwner = page.page.ownerId
        lassoPage = page
        drawSelection()
    }

    private func selectionBounds() -> CGRect {
        var r = CGRect.null
        for id in selection { if let o = model.objects[id] { r = r.union(o.pageBounds) } }
        return r
    }

    private func drawSelection() {
        guard let page = selPage else { return }
        selection = selection.filter { model.objects[$0] != nil }
        if selection.isEmpty { clearSelection(keepArea: true); return }
        let b = selectionBounds().insetBy(dx: -6, dy: -6)
        let h = handles(b)
        let r = CGFloat(7 / zoom)
        let path = CGMutablePath()
        path.addRoundedRect(in: b, cornerWidth: 4, cornerHeight: 4)
        path.move(to: CGPoint(x: b.midX, y: b.minY))
        path.addLine(to: CGPoint(x: h.rotate.x, y: h.rotate.y + r))
        path.addEllipse(in: CGRect(x: h.rotate.x - r, y: h.rotate.y - r, width: r * 2, height: r * 2))
        path.addEllipse(in: CGRect(x: h.resize.x - r, y: h.resize.y - r, width: r * 2, height: r * 2))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        page.overlay.path = path
        page.overlay.fillColor = UIColor(red: 1, green: 0.45, blue: 0.7, alpha: 0.06).cgColor
        page.overlay.strokeColor = UIColor(red: 1, green: 0.35, blue: 0.65, alpha: 0.95).cgColor
        page.overlay.lineWidth = 1.5 / CGFloat(zoom)
        page.overlay.lineDashPattern = [NSNumber(value: 5 / zoom), NSNumber(value: 4 / zoom)]
        CATransaction.commit()
        showSelectionBar()
    }

    private func clearSelection(keepArea: Bool = false) {
        selPage?.overlay.path = nil
        selection = []
        selectionOwner = nil
        if !keepArea { captureArea = nil }
        selectionBar?.removeFromSuperview()
        selectionBar = nil
    }

    // the menu above the page while items are selected
    private func showSelectionBar() {
        selectionBar?.removeFromSuperview()
        let bar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
        bar.layer.cornerRadius = 14
        bar.clipsToBounds = true
        bar.accessibilityIdentifier = "selection-bar"
        let count = UILabel()
        count.text = "\(selection.count) selected"
        count.textColor = .white
        count.font = .systemFont(ofSize: 14, weight: .semibold)
        func item(_ title: String, _ symbol: String, danger: Bool = false, _ act: @escaping () -> Void) -> UIButton {
            var c = UIButton.Configuration.plain()
            c.title = title
            c.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
            c.imagePadding = 4
            c.baseForegroundColor = danger ? UIColor(red: 1, green: 0.4, blue: 0.4, alpha: 1) : .white
            c.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)
            let b = UIButton(configuration: c)
            b.addAction(UIAction { _ in act() }, for: .touchUpInside)
            return b
        }
        let colours = UIButton(configuration: { var c = UIButton.Configuration.plain(); c.title = "Colour"; c.image = UIImage(systemName: "paintpalette"); c.imagePadding = 4; c.baseForegroundColor = .white; return c }())
        colours.menu = UIMenu(children: config.inkPalette.map { hex in
            UIAction(title: hex, image: UIImage(systemName: "circle.fill")?.withTintColor(parseColor(hex), renderingMode: .alwaysOriginal)) { [weak self] _ in self?.recolourSelection(hex) }
        })
        colours.showsMenuAsPrimaryAction = true
        let shot = UIButton(configuration: { var c = UIButton.Configuration.plain(); c.title = "Screenshot"; c.image = UIImage(systemName: "camera.viewfinder"); c.imagePadding = 4; c.baseForegroundColor = .white; return c }())
        shot.menu = UIMenu(children: [
            UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in if let i = self?.screenshot() { UIPasteboard.general.image = i } },
            UIAction(title: "Save / Share…", image: UIImage(systemName: "square.and.arrow.up")) { [weak self, weak shot] _ in self?.shareScreenshot(from: shot) },
        ])
        shot.showsMenuAsPrimaryAction = true
        let grouped = Set(selection.compactMap { model.objects[$0]?.groupId }).count == 1 && selection.allSatisfy { model.objects[$0]?.groupId != nil }
        let row = UIStackView(arrangedSubviews: [
            count,
            item("Copy", "doc.on.doc") { [weak self] in self?.copySelection() },
            item("Cut", "scissors") { [weak self] in self?.copySelection(); self?.deleteSelection() },
            item("Duplicate", "plus.square.on.square") { [weak self] in self?.duplicateSelection() },
            colours,
            item(grouped ? "Ungroup" : "Group", grouped ? "rectangle.3.group" : "rectangle.3.group.fill") { [weak self] in self?.groupSelection(!grouped) },
            shot,
            item("Delete", "trash", danger: true) { [weak self] in self?.deleteSelection() },
            item("Done", "checkmark") { [weak self] in self?.clearSelection() },
        ])
        row.spacing = 2
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        bar.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor, constant: -8),
            row.topAnchor.constraint(equalTo: bar.contentView.topAnchor, constant: 2),
            row.bottomAnchor.constraint(equalTo: bar.contentView.bottomAnchor, constant: -2),
        ])
        view.addSubview(bar)
        selectionBar = bar
        layoutSelectionBar()
    }

    private func layoutSelectionBar() {
        guard let bar = selectionBar else { return }
        let size = bar.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let w = min(size.width, view.bounds.width - 20)
        bar.frame = CGRect(x: (view.bounds.width - w) / 2, y: toolBar.frame.maxY + 10, width: w, height: max(44, size.height))
    }

    private func deleteSelection() {
        model.commit(selection.map { ($0, nil) })
        clearSelection()
    }

    private func copySelection() {
        EditorViewController.clipboard = selection.compactMap { model.objects[$0] }.sorted { $0.z < $1.z }
        rebuildTools()
    }

    private func duplicateSelection() {
        guard let owner = selectionOwner else { return }
        let items = selection.compactMap { model.objects[$0] }.sorted { $0.z < $1.z }
        selection = paste(items, owner: owner, dx: 20, dy: 20)
        drawSelection()
    }

    /// paste items onto a page; returns the new ids (whole groups stay grouped)
    @discardableResult private func paste(_ items: [EdObject], owner: String, dx: Double, dy: Double) -> [String] {
        var z = model.nextZ(owner)
        var groups: [String: String] = [:]
        var changes: [(String, EdObject?)] = []
        for o in items {
            let g = o.groupId.map { old in groups[old] ?? { let n = newId(); groups[old] = n; return n }() }
            let n = o.pasted(owner: owner, dx: dx, dy: dy, z: z, group: g)
            z += 1
            changes.append((n.id, n))
        }
        model.commit(changes)
        return changes.map { $0.0 }
    }

    /// paste copied items onto the page in the middle of the screen
    private func pasteClipboard() {
        let items = EditorViewController.clipboard
        guard !items.isEmpty, pageViews.indices.contains(currentPage) else { return }
        let page = pageViews[currentPage]
        // centre them on the visible part of the page
        var b = CGRect.null
        for o in items { b = b.union(o.pageBounds) }
        let visible = scroll.convert(scroll.bounds, to: page).intersection(page.bounds)
        let dx = Double(visible.midX - b.midX), dy = Double(visible.midY - b.midY)
        clearSelection()
        setTool(.lasso)
        selection = paste(items, owner: page.page.ownerId, dx: dx, dy: dy)
        selectionOwner = page.page.ownerId
        drawSelection()
    }

    private func recolourSelection(_ hex: String) {
        model.commit(selection.compactMap { id in model.objects[id].map { (id, $0.recoloured(hex)) } })
        drawSelection()
    }

    private func groupSelection(_ on: Bool) {
        let gid: String? = on ? newId() : nil
        model.commit(selection.compactMap { id in model.objects[id].map { (id, $0.grouped(gid)) } })
        drawSelection()
    }

    /// the circled area (or the selection) as a picture: page, PDF and ink
    private func screenshot() -> UIImage? {
        guard let page = selPage else { return nil }
        let area = captureArea ?? CGPath(rect: selectionBounds().insetBy(dx: -8, dy: -8), transform: nil)
        let r = area.boundingBoxOfPath.intersection(page.bounds)
        guard r.width > 1, r.height > 1 else { return nil }
        let paper = page.backgroundColor ?? .white
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 3
        // the page's ink and lines, without its paper (the PDF goes underneath)
        page.backgroundColor = .clear
        selPage?.overlay.isHidden = true
        let top = UIGraphicsImageRenderer(bounds: r, format: fmt).image { ctx in page.layer.render(in: ctx.cgContext) }
        page.backgroundColor = paper
        selPage?.overlay.isHidden = false
        return UIGraphicsImageRenderer(bounds: r, format: fmt).image { ctx in
            let c = ctx.cgContext
            c.addPath(area)
            c.clip()
            paper.setFill()
            c.fill(r)
            if let pdf = pdfPage(page.page) {
                c.saveGState()
                c.translateBy(x: 0, y: page.bounds.height)
                c.scaleBy(x: 1, y: -1)
                let box = pdf.getBoxRect(.cropBox)
                let rot = abs(pdf.rotationAngle) % 180 == 90
                let w = rot ? box.height : box.width
                let h = rot ? box.width : box.height
                c.scaleBy(x: page.bounds.width / max(1, w), y: page.bounds.height / max(1, h))
                c.concatenate(pdf.getDrawingTransform(.cropBox, rect: CGRect(x: 0, y: 0, width: w, height: h), rotate: 0, preserveAspectRatio: true))
                c.drawPDFPage(pdf)
                c.restoreGState()
            }
            top.draw(in: r)
        }
    }

    private func shareScreenshot(from anchor: UIView?) {
        guard let img = screenshot() else { return }
        let vc = UIActivityViewController(activityItems: [img], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = anchor ?? view
        present(vc, animated: true)
    }

    @objc private func selectionPan(_ g: UIPanGestureRecognizer) {
        guard let page = selPage else { return }
        let p = g.location(in: page)
        switch g.state {
        case .began: beginSelDrag(selHit(p) ?? .move, at: p)
        case .changed: updateSelDrag(p)
        default: endSelDrag()
        }
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g is UIPanGestureRecognizer, g.view === content else { return true }
        guard let page = selPage else { return false }
        return selHit(g.location(in: page)) != nil
    }

    // MARK: text

    private var textView: UITextView?
    private var editingText: String?

    static let textVariants: [(String, String)] = [("text", "Text"), ("heading", "Heading"), ("sticky", "Sticky"), ("callout", "Callout"), ("checklist", "Checklist")]
    static let fontNames: [(String, String)] = [("sans", "System"), ("serif", "Serif"), ("rounded", "Rounded"), ("mono", "Mono"), ("hand", "Handwritten"), ("marker", "Marker"), ("elegant", "Elegant")]
    static let textPad: [String: Double] = ["text": 4, "heading": 4, "sticky": 16, "callout": 14, "checklist": 10]
    static let textWidth: [String: Double] = ["text": 320, "heading": 420, "sticky": 220, "callout": 340, "checklist": 300]

    /// the same fonts as the classic editor (canvas/text.ts), from what iPad has built in
    static func uiFont(_ key: String?, size: CGFloat, bold: Bool, italic: Bool) -> UIFont {
        var f: UIFont
        let sys = UIFont.systemFont(ofSize: size)
        switch key {
        case "serif": f = sys.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? sys
        case "rounded": f = sys.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? sys
        case "mono": f = sys.fontDescriptor.withDesign(.monospaced).map { UIFont(descriptor: $0, size: size) } ?? sys
        case "hand": f = UIFont(name: "Noteworthy-Light", size: size) ?? UIFont(name: "ChalkboardSE-Regular", size: size) ?? sys
        case "marker": f = UIFont(name: "MarkerFelt-Thin", size: size) ?? sys
        case "elegant": f = UIFont(name: "Didot", size: size) ?? UIFont(name: "Baskerville", size: size) ?? sys
        default: f = sys
        }
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        if !traits.isEmpty, let d = f.fontDescriptor.withSymbolicTraits(f.fontDescriptor.symbolicTraits.union(traits)) { f = UIFont(descriptor: d, size: size) }
        return f
    }

    /// new text's data (same defaults as the classic editor)
    private func textDefaults() -> [String: Any] {
        let variant = config.text["variant"] as? String ?? "text"
        let color = config.text["color"] as? String ?? "#1d1d1f"
        let size = num(config.text["fontSize"], 20)
        var d: [String: Any] = ["variant": variant, "text": "", "fontSize": size, "color": color, "fill": "", "align": "left", "bold": false]
        switch variant {
        case "heading": d["fontSize"] = max(size, 32); d["bold"] = true
        case "sticky": d["color"] = "#1d1d1f"; d["fill"] = "#ffe680"
        case "callout": d["color"] = "#1d1d1f"; d["fill"] = "#e6f0ff"
        case "checklist": d["items"] = [["id": newId(), "text": "", "done": false]]
        default: break
        }
        if let f = config.text["font"] as? String { d["font"] = f }
        return d
    }

    private func handleTextTap(_ page: PageView, _ p: CGPoint) {
        if let o = model.on(page.page.ownerId).reversed().first(where: { $0.type == "text" && !$0.locked && $0.pageBounds.contains(p) }) {
            beginTextEditing(o.id)
            return
        }
        let data = textDefaults()
        let variant = data["variant"] as? String ?? "text"
        let fs = num(data["fontSize"], 20)
        let w = EditorViewController.textWidth[variant] ?? 320
        let pad = EditorViewController.textPad[variant] ?? 4
        let now = isoNow()
        let d: [String: Any] = ["id": newId(), "ownerId": page.page.ownerId, "type": "text", "x": Double(p.x), "y": Double(p.y) - fs * 0.7,
                                "width": w, "height": variant == "sticky" ? w * 0.75 : fs * 1.3 + pad * 2, "rotation": 0, "z": model.nextZ(page.page.ownerId),
                                "locked": false, "data": data, "createdAt": now, "updatedAt": now]
        guard let o = EdObject(d) else { return }
        model.commit([(o.id, o)])
        beginTextEditing(o.id)
    }

    private func beginTextEditing(_ id: String) {
        endTextEditing()
        guard let o = model.objects[id], let page = pageViews.first(where: { $0.page.ownerId == o.ownerId }) else { return }
        editingText = id
        page.layer(for: id)?.isHidden = true
        let tv = UITextView()
        tv.accessibilityIdentifier = "text-editor"
        tv.isScrollEnabled = false
        tv.layer.cornerRadius = 6
        tv.layer.borderWidth = 1
        tv.layer.borderColor = UIColor(red: 1, green: 0.45, blue: 0.7, alpha: 0.9).cgColor
        let d = o.data
        if d["variant"] as? String == "checklist" {
            tv.text = ((d["items"] as? [[String: Any]]) ?? []).map { $0["text"] as? String ?? "" }.joined(separator: "\n")
        } else {
            tv.text = d["text"] as? String ?? ""
        }
        view.addSubview(tv)
        textView = tv
        styleTextView()
        positionTextView()
        tv.becomeFirstResponder()
    }

    private func styleTextView() {
        guard let tv = textView, let id = editingText, let o = model.objects[id] else { return }
        let d = o.data
        let fill = d["fill"] as? String ?? ""
        tv.backgroundColor = fill.isEmpty ? UIColor(white: 1, alpha: config.paper == "dark" ? 0.06 : 0.85) : parseColor(fill)
        tv.textColor = parseColor(d["color"] as? String ?? "#1d1d1f")
        switch d["align"] as? String {
        case "center": tv.textAlignment = .center
        case "right": tv.textAlignment = .right
        default: tv.textAlignment = .left
        }
        positionTextView()
    }

    private func positionTextView() {
        guard let tv = textView, let id = editingText, let o = model.objects[id], let page = pageViews.first(where: { $0.page.ownerId == o.ownerId }) else { return }
        let d = o.data
        let z = CGFloat(zoom)
        let variant = d["variant"] as? String ?? "text"
        let pad = CGFloat(EditorViewController.textPad[variant] ?? 4) * z
        tv.font = EditorViewController.uiFont(d["font"] as? String, size: CGFloat(num(d["fontSize"], 20)) * z, bold: (d["bold"] as? Bool ?? false) || variant == "heading", italic: d["italic"] as? Bool ?? false)
        tv.textContainerInset = UIEdgeInsets(top: pad, left: pad, bottom: pad, right: pad)
        tv.textContainer.lineFragmentPadding = 0
        let r = page.convert(CGRect(x: o.x, y: o.y, width: o.width, height: o.height), to: view)
        let fit = tv.sizeThatFits(CGSize(width: r.width, height: .greatestFiniteMagnitude))
        tv.frame = CGRect(x: r.minX, y: r.minY, width: r.width, height: max(r.height, fit.height))
    }

    /// store the typed text (an empty new box is removed)
    private func endTextEditing() {
        guard let tv = textView, let id = editingText else { return }
        textView = nil
        editingText = nil
        tv.resignFirstResponder()
        tv.removeFromSuperview()
        guard let o = model.objects[id] else { return }
        pageViews.first { $0.page.ownerId == o.ownerId }?.layer(for: id)?.isHidden = false
        let text = tv.text ?? ""
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.commit([(id, nil)])
            return
        }
        let variant = o.data["variant"] as? String ?? "text"
        var n = o.updatingData { d in
            if variant == "checklist" {
                let old = (d["items"] as? [[String: Any]]) ?? []
                d["items"] = text.components(separatedBy: "\n").enumerated().map { i, line -> [String: Any] in
                    ["id": i < old.count ? (old[i]["id"] as? String ?? newId()) : newId(), "text": line, "done": i < old.count ? (old[i]["done"] as? Bool ?? false) : false]
                }
            } else {
                d["text"] = text
            }
        }
        // a first guess at the height (the web app measures it exactly when it stores it)
        let fs = CGFloat(num(n.data["fontSize"], 20))
        let pad = EditorViewController.textPad[variant] ?? 4
        let font = EditorViewController.uiFont(n.data["font"] as? String, size: fs, bold: (n.data["bold"] as? Bool ?? false) || variant == "heading", italic: n.data["italic"] as? Bool ?? false)
        let h = (text as NSString).boundingRect(with: CGSize(width: max(10, n.width - pad * 2), height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil).height
        n.height = max(n.height, Double(h) * 1.15 + pad * 2)
        model.commit([(id, n)])
    }

    /// text tool options: kind, font, size, colour, bold / italic, alignment (also change the text being edited)
    private func setTextOpt(_ key: String, _ value: Any) {
        config.text[key] = value
        if let id = editingText, let o = model.objects[id] {
            model.live([(id, o.updatingData { $0[key] = value })])
            model.endGesture()
            styleTextView()
        }
        rebuildTools()
    }

    private func buildTextOptions() {
        optionStack.addArrangedSubview(segment(EditorViewController.textVariants, selected: config.text["variant"] as? String ?? "text") { [weak self] v in
            self?.config.text["variant"] = v
        })
        var fc = UIButton.Configuration.plain()
        fc.title = EditorViewController.fontNames.first { $0.0 == (config.text["font"] as? String ?? "sans") }?.1 ?? "System"
        fc.baseForegroundColor = .white
        let font = UIButton(configuration: fc)
        font.menu = UIMenu(children: EditorViewController.fontNames.map { k, label in
            UIAction(title: label) { [weak self] _ in self?.setTextOpt("font", k) }
        })
        font.showsMenuAsPrimaryAction = true
        optionStack.addArrangedSubview(font)
        let size = num(config.text["fontSize"], 20)
        let minus = toolButton("minus", "Smaller text", active: false) { [weak self] in self?.setTextOpt("fontSize", max(8, size - 2)) }
        let label = UILabel()
        label.text = "\(Int(size))"
        label.textColor = .white
        label.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        let plus = toolButton("plus", "Bigger text", active: false) { [weak self] in self?.setTextOpt("fontSize", min(200, size + 2)) }
        [minus, label, plus].forEach { optionStack.addArrangedSubview($0) }
        let bold = config.text["bold"] as? Bool ?? false
        let italic = config.text["italic"] as? Bool ?? false
        optionStack.addArrangedSubview(toolButton("bold", "Bold", active: bold) { [weak self] in self?.setTextOpt("bold", !bold) })
        optionStack.addArrangedSubview(toolButton("italic", "Italic", active: italic) { [weak self] in self?.setTextOpt("italic", !italic) })
        let align = config.text["align"] as? String ?? "left"
        optionStack.addArrangedSubview(toolButton(align == "center" ? "text.aligncenter" : align == "right" ? "text.alignright" : "text.alignleft", "Alignment", active: false) { [weak self] in
            self?.setTextOpt("align", align == "left" ? "center" : align == "center" ? "right" : "left")
        })
        let current = (config.text["color"] as? String ?? "#1d1d1f").lowercased()
        for c in config.inkPalette {
            let b = UIButton(type: .custom)
            b.backgroundColor = parseColor(c)
            b.layer.cornerRadius = 12
            b.layer.borderWidth = c.lowercased() == current ? 3 : 1
            b.layer.borderColor = (c.lowercased() == current ? UIColor(red: 1, green: 0.55, blue: 0.75, alpha: 1) : UIColor(white: 1, alpha: 0.3)).cgColor
            b.widthAnchor.constraint(equalToConstant: 24).isActive = true
            b.heightAnchor.constraint(equalToConstant: 24).isActive = true
            b.accessibilityLabel = "Text colour \(c)"
            b.addAction(UIAction { [weak self] _ in self?.setTextOpt("color", c) }, for: .touchUpInside)
            optionStack.addArrangedSubview(b)
        }
    }

    // MARK: shapes & connectors

    private var holdTimer: Timer?
    private var shapeDrag: (page: PageView, start: CGPoint, cur: CGPoint)?
    private var connectFrom: String?

    /// hold the Pencil still at the end of a stroke for about half a second → a clean shape
    private func restartHold() {
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: false) { [weak self] _ in self?.recognizeHeld() }
    }

    /// corners, edge middles and centres of shapes on a page (line ends snap to them)
    private func anchors(_ owner: String) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        for o in model.on(owner) where o.type == "shape" {
            let d = o.data
            let k = d["kind"] as? String ?? ""
            if ["line", "arrow", "polygon"].contains(k), let pts = (d["points"] as? [Any])?.map({ num($0) }), o.rotation == 0 {
                var i = 0
                while i + 1 < pts.count { out.append((o.x + pts[i], o.y + pts[i + 1])); i += 2 }
                continue
            }
            let b = o.pageBounds
            let xs = [Double(b.minX), Double(b.midX), Double(b.maxX)], ys = [Double(b.minY), Double(b.midY), Double(b.maxY)]
            if k == "ellipse" { out += [(xs[1], ys[0]), (xs[2], ys[1]), (xs[1], ys[2]), (xs[0], ys[1]), (xs[1], ys[1])] } else { for x in xs { for y in ys { out.append((x, y)) } } }
        }
        return out
    }

    private func recognizeHeld() {
        guard var l = live, l.shape == nil, var rec = Recognize.shape(l.raw) else { return }
        if case .line(let p) = rec {
            let a = anchors(l.page.page.ownerId), tol = 16 / zoom
            let s1 = Recognize.snap(p[0], p[1], anchors: a, tol: tol), s2 = Recognize.snap(p[2], p[3], anchors: a, tol: tol)
            rec = .line([s1.0, s1.1, s2.0, s2.1])
        }
        l.shape = rec
        live = l
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ll = l.page.liveLayer
        ll.path = EditorViewController.shapePath(rec, radius: num(config.shape["radius"], 6))
        ll.fillColor = nil
        ll.strokeColor = parseColor(l.color).cgColor
        ll.lineWidth = CGFloat(max(1, l.size))
        ll.lineCap = l.tool == .highlighter ? .butt : .round
        ll.lineJoin = .round
        CATransaction.commit()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func shapePath(_ r: RecognizedShape, radius: Double) -> CGPath {
        let p = CGMutablePath()
        switch r {
        case .line(let pts): p.move(to: CGPoint(x: pts[0], y: pts[1])); p.addLine(to: CGPoint(x: pts[2], y: pts[3]))
        case .rect(let x, let y, let w, let h): p.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerWidth: CGFloat(min(radius, w / 2, h / 2)), cornerHeight: CGFloat(min(radius, w / 2, h / 2)))
        case .ellipse(let x, let y, let w, let h): p.addEllipse(in: CGRect(x: x, y: y, width: w, height: h))
        case .polygon(let pts):
            var i = 0
            while i + 1 < pts.count { let q = CGPoint(x: pts[i], y: pts[i + 1]); if i == 0 { p.move(to: q) } else { p.addLine(to: q) }; i += 2 }
            p.closeSubpath()
        }
        return p
    }

    /// the held stroke becomes a shape item (same as the classic editor)
    private func commitRecognized(_ shp: RecognizedShape, _ l: Live) {
        let owner = l.page.page.ownerId
        var data: [String: Any] = ["stroke": l.color, "fill": "", "strokeWidth": max(1, l.size)]
        if l.tool == .highlighter { data["opacity"] = Ink.preset(.highlighter).opacity }
        var geom: (Double, Double, Double, Double)
        switch shp {
        case .line(let pts), .polygon(let pts):
            let xs = stride(from: 0, to: pts.count, by: 2).map { pts[$0] }, ys = stride(from: 1, to: pts.count, by: 2).map { pts[$0] }
            let x = xs.min() ?? 0, y = ys.min() ?? 0
            geom = (x, y, max(2, (xs.max() ?? x) - x), max(2, (ys.max() ?? y) - y))
            if case .line = shp { data["kind"] = "line" } else { data["kind"] = "polygon" }
            data["points"] = pts.enumerated().map { i, v in i % 2 == 0 ? v - x : v - y }
        case .rect(let x, let y, let w, let h):
            geom = (x, y, max(2, w), max(2, h)); data["kind"] = "rect"; data["radius"] = num(config.shape["radius"], 6)
        case .ellipse(let x, let y, let w, let h):
            geom = (x, y, max(2, w), max(2, h)); data["kind"] = "ellipse"
        }
        addShape(owner: owner, geom: geom, data: data)
    }

    private func addShape(owner: String, geom: (Double, Double, Double, Double), data: [String: Any]) {
        let now = isoNow()
        let d: [String: Any] = ["id": newId(), "ownerId": owner, "type": "shape", "x": geom.0, "y": geom.1, "width": geom.2, "height": geom.3,
                                "rotation": 0, "z": model.nextZ(owner), "locked": false, "data": data, "createdAt": now, "updatedAt": now]
        if let o = EdObject(d) { model.commit([(o.id, o)]) }
    }

    // the shape tool: drag to draw a rectangle, ellipse, line or arrow
    private func drawShapePreview() {
        guard let d = shapeDrag else { return }
        let kind = config.shape["kind"] as? String ?? "rect"
        let r = CGRect(x: min(d.start.x, d.cur.x), y: min(d.start.y, d.cur.y), width: abs(d.cur.x - d.start.x), height: abs(d.cur.y - d.start.y))
        let p = CGMutablePath()
        switch kind {
        case "ellipse": p.addEllipse(in: r)
        case "line", "arrow": p.move(to: d.start); p.addLine(to: d.cur)
        default: let rad = min(CGFloat(num(config.shape["radius"], 6)), r.width / 2, r.height / 2); p.addRoundedRect(in: r, cornerWidth: rad, cornerHeight: rad)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ll = d.page.liveLayer
        ll.path = p
        ll.opacity = 1
        let fill = config.shape["fill"] as? String ?? ""
        ll.fillColor = fill.isEmpty || kind == "line" || kind == "arrow" ? nil : parseColor(fill).cgColor
        ll.strokeColor = parseColor(config.shape["stroke"] as? String ?? "#1d1d1f").cgColor
        ll.lineWidth = CGFloat(num(config.shape["strokeWidth"], 2))
        CATransaction.commit()
    }

    private func finishShapeDrag() {
        guard let d = shapeDrag else { return }
        shapeDrag = nil
        d.page.liveLayer.path = nil
        let kind = config.shape["kind"] as? String ?? "rect"
        let isLine = kind == "line" || kind == "arrow"
        var a = d.start, b = d.cur
        if hypot(b.x - a.x, b.y - a.y) * CGFloat(zoom) < 8 { b = CGPoint(x: a.x + 160, y: a.y + (isLine ? 0 : 110)) }
        if isLine {
            let s1 = Recognize.snap(Double(a.x), Double(a.y), anchors: anchors(d.page.page.ownerId), tol: 16 / zoom)
            let s2 = Recognize.snap(Double(b.x), Double(b.y), anchors: anchors(d.page.page.ownerId), tol: 16 / zoom)
            a = CGPoint(x: s1.0, y: s1.1); b = CGPoint(x: s2.0, y: s2.1)
        }
        let x = Double(min(a.x, b.x)), y = Double(min(a.y, b.y))
        let w = max(2, Double(abs(b.x - a.x))), h = max(2, Double(abs(b.y - a.y)))
        var data: [String: Any] = ["kind": kind, "stroke": config.shape["stroke"] as? String ?? "#1d1d1f", "fill": isLine ? "" : (config.shape["fill"] as? String ?? ""), "strokeWidth": num(config.shape["strokeWidth"], 2)]
        if isLine { data["points"] = [Double(a.x) - x, Double(a.y) - y, Double(b.x) - x, Double(b.y) - y] }
        if kind == "rect" { data["radius"] = num(config.shape["radius"], 6) }
        addShape(owner: d.page.page.ownerId, geom: (x, y, w, h), data: data)
    }

    private func setShapeOpt(_ key: String, _ value: Any) {
        config.shape[key] = value
        rebuildTools()
    }

    private func buildShapeOptions() {
        optionStack.addArrangedSubview(segment([("rect", "Rectangle"), ("ellipse", "Ellipse"), ("line", "Line"), ("arrow", "Arrow")], selected: config.shape["kind"] as? String ?? "rect") { [weak self] v in
            self?.config.shape["kind"] = v
        })
        let stroke = (config.shape["stroke"] as? String ?? "#1d1d1f").lowercased()
        for c in config.inkPalette {
            let b = UIButton(type: .custom)
            b.backgroundColor = parseColor(c)
            b.layer.cornerRadius = 12
            let on = c.lowercased() == stroke
            b.layer.borderWidth = on ? 3 : 1
            b.layer.borderColor = (on ? UIColor(red: 1, green: 0.55, blue: 0.75, alpha: 1) : UIColor(white: 1, alpha: 0.3)).cgColor
            b.widthAnchor.constraint(equalToConstant: 24).isActive = true
            b.heightAnchor.constraint(equalToConstant: 24).isActive = true
            b.accessibilityLabel = "Line colour \(c)"
            b.addAction(UIAction { [weak self] _ in
                guard let self = self else { return }
                // a filled shape takes the colour as a light fill
                if !((self.config.shape["fill"] as? String ?? "").isEmpty) { self.config.shape["fill"] = c + "33" }
                self.setShapeOpt("stroke", c)
            }, for: .touchUpInside)
            optionStack.addArrangedSubview(b)
        }
        let filled = !((config.shape["fill"] as? String ?? "").isEmpty)
        optionStack.addArrangedSubview(toolButton(filled ? "square.fill" : "square", filled ? "Filled" : "No fill", active: filled) { [weak self] in
            guard let self = self else { return }
            self.setShapeOpt("fill", filled ? "" : (self.config.shape["stroke"] as? String ?? "#1d1d1f") + "33")
        })
        let sw = num(config.shape["strokeWidth"], 2)
        for (i, w) in [1.0, 2.0, 4.0, 8.0].enumerated() {
            let b = UIButton(type: .custom)
            b.widthAnchor.constraint(equalToConstant: 32).isActive = true
            b.heightAnchor.constraint(equalToConstant: 32).isActive = true
            let bar = UIView(frame: CGRect(x: 6, y: 16 - CGFloat(1 + i), width: 20, height: CGFloat(2 + i * 2)))
            bar.backgroundColor = .white
            bar.layer.cornerRadius = CGFloat(1 + i)
            bar.isUserInteractionEnabled = false
            b.addSubview(bar)
            b.layer.cornerRadius = 16
            b.backgroundColor = abs(sw - w) < 0.01 ? UIColor(white: 1, alpha: 0.22) : .clear
            b.accessibilityLabel = "Line width \(Int(w))"
            b.addAction(UIAction { [weak self] _ in self?.setShapeOpt("strokeWidth", w) }, for: .touchUpInside)
            optionStack.addArrangedSubview(b)
        }
    }

    // the connector tool: tap one item, then another
    private func handleConnectorTap(_ page: PageView, _ p: CGPoint) {
        guard let hit = model.on(page.page.ownerId).reversed().first(where: { $0.type != "connector" && $0.pageBounds.insetBy(dx: -6, dy: -6).contains(p) }) else {
            connectFrom = nil
            clearConnectMark()
            rebuildTools()
            return
        }
        guard let from = connectFrom, from != hit.id, let a = model.objects[from], a.ownerId == hit.ownerId else {
            connectFrom = hit.id
            markConnect(hit, page)
            rebuildTools()
            return
        }
        let now = isoNow()
        let d: [String: Any] = ["id": newId(), "ownerId": hit.ownerId, "type": "connector", "x": 0, "y": 0, "width": 0, "height": 0, "rotation": 0,
                                "z": model.nextZ(hit.ownerId), "locked": false,
                                "data": ["fromId": from, "toId": hit.id, "color": config.shape["stroke"] as? String ?? "#1d1d1f", "arrow": true],
                                "createdAt": now, "updatedAt": now]
        if let o = EdObject(d) { model.commit([(o.id, o)]) }
        connectFrom = nil
        clearConnectMark()
        rebuildTools()
    }

    private func markConnect(_ o: EdObject, _ page: PageView) {
        clearConnectMark()
        page.overlay.path = CGPath(roundedRect: o.pageBounds.insetBy(dx: -5, dy: -5), cornerWidth: 5, cornerHeight: 5, transform: nil)
        page.overlay.strokeColor = UIColor(red: 0.04, green: 0.52, blue: 1, alpha: 1).cgColor
        page.overlay.fillColor = UIColor(red: 0.04, green: 0.52, blue: 1, alpha: 0.08).cgColor
        page.overlay.lineWidth = 2 / CGFloat(zoom)
        page.overlay.lineDashPattern = nil
    }

    private func clearConnectMark() {
        if selection.isEmpty { pageViews.forEach { if $0.loaded { $0.overlay.path = nil } } }
    }

    // MARK: web pickers (photos, stickers, cards, widgets)

    private func requestPicker(_ kind: String) {
        endTextEditing()
        clearSelection()
        guard pageViews.indices.contains(currentPage) else { return }
        let page = pageViews[currentPage]
        let visible = scroll.convert(scroll.bounds, to: page).intersection(page.bounds)
        let c = visible.isNull ? CGPoint(x: page.bounds.midX, y: page.bounds.midY) : CGPoint(x: visible.midX, y: visible.midY)
        // widgets need no picker: made here, the document stays on screen
        let widget: [String: (Double, Double)] = ["calendar": (320, 300), "focus": (280, 140), "habits": (300, 220)]
        if let (w, h) = widget[kind] {
            let now = isoNow()
            let d: [String: Any] = ["id": newId(), "ownerId": page.page.ownerId, "type": kind, "x": Double(c.x) - w / 2, "y": Double(c.y) - h / 2, "width": w, "height": h,
                                    "rotation": 0, "z": model.nextZ(page.page.ownerId), "locked": false, "data": [String: Any](), "createdAt": now, "updatedAt": now]
            addObjects([d])
            return
        }
        model.flush()
        onRequest?(["kind": kind, "ownerId": page.page.ownerId, "x": Double(c.x), "y": Double(c.y), "pageWidth": page.page.width])
    }

    /// items the web app made (picked photo, sticker, card…): add them on top and select them, ready to move
    func addObjects(_ list: [[String: Any]]) {
        var changes: [(String, EdObject?)] = []
        var owner: String?
        for d in list {
            guard var o = EdObject(d) else { continue }
            o.z = model.nextZ(o.ownerId) + Double(changes.count)
            o.touch()
            owner = o.ownerId
            changes.append((o.id, o))
        }
        guard !changes.isEmpty else { return }
        model.commit(changes)
        setTool(.lasso)
        selection = changes.map { $0.0 }
        selectionOwner = owner
        drawSelection()
    }

    // MARK: laser pointer

    private var laserStay = false
    private let laserLayer = CAShapeLayer()
    private var laserPts: [(CGPoint, CFTimeInterval)] = []
    private var laserLink: CADisplayLink?
    private var laserDown = false
    private var laserLastUse: CFTimeInterval = 0

    private func laserAdd(_ touches: [UITouch], begin: Bool) {
        if laserLayer.superlayer == nil {
            laserLayer.fillColor = nil
            laserLayer.strokeColor = UIColor(red: 1, green: 0.2, blue: 0.25, alpha: 0.9).cgColor
            laserLayer.lineWidth = 5
            laserLayer.lineCap = .round
            laserLayer.lineJoin = .round
            laserLayer.shadowColor = UIColor.red.cgColor
            laserLayer.shadowRadius = 6
            laserLayer.shadowOpacity = 0.9
            laserLayer.shadowOffset = .zero
            view.layer.insertSublayer(laserLayer, below: topBar.layer)
        }
        laserDown = true
        let now = CACurrentMediaTime()
        laserLastUse = now
        if begin && !laserStay { laserPts.removeAll() }
        // screen points, so the trail stays put while pages scroll
        for t in touches { laserPts.append((t.location(in: view), now)) }
        if begin, let first = laserPts.last { laserPts.append((first.0, now)) }
        if laserLink == nil {
            let l = CADisplayLink(target: self, selector: #selector(laserTick))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            l.add(to: .main, forMode: .common)
            laserLink = l
        }
    }

    private func laserLift() { laserDown = false; laserLastUse = CACurrentMediaTime() }

    @objc private func laserTick() {
        let now = CACurrentMediaTime()
        if laserStay {
            // the whole trail stays while you keep pointing, then fades together
            let idle = now - laserLastUse
            if !laserDown && idle > 1.2 { laserLayer.opacity = Float(max(0, 1 - (idle - 1.2) / 0.5)) } else { laserLayer.opacity = 1 }
            if !laserDown && idle > 1.7 { laserPts.removeAll() }
        } else {
            laserLayer.opacity = 1
            laserPts.removeAll { now - $0.1 > 0.6 } // the tail fades as you go
        }
        let p = CGMutablePath()
        if let f = laserPts.first {
            p.move(to: f.0)
            for q in laserPts.dropFirst() { p.addLine(to: q.0) }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        laserLayer.path = p
        CATransaction.commit()
        if laserPts.isEmpty && !laserDown {
            laserLink?.invalidate()
            laserLink = nil
        }
    }

    // MARK: voice recording & playback (the web app records and plays; ink fades in time)

    private struct RecItem { let id: String; let title: String; let startedAt: Double; let durationMs: Double }
    private var recording = false
    private var recordingStarted: Double = 0
    private var recordings: [RecItem] = []
    private var playback: (id: String, title: String, startedAt: Double, durationMs: Double, at: Double, playing: Bool)?
    private var playBar: UIView?
    private var recTimer: Timer?

    private func recordButton() -> UIButton {
        let b = toolButton(recording ? "stop.circle.fill" : "mic", recording ? "Stop recording" : "Record", active: recording, tint: recording ? .systemRed : nil) {}
        var items: [UIMenuElement] = [UIAction(title: recording ? "Stop recording" : "Start recording", image: UIImage(systemName: recording ? "stop.fill" : "record.circle"), attributes: recording ? .destructive : []) { [weak self] _ in
            guard let self = self else { return }
            self.onCommand?(["cmd": self.recording ? "record-stop" : "record-start"])
        }]
        if !recordings.isEmpty && !recording {
            items.append(UIMenu(title: "Play a recording", options: .displayInline, children: recordings.prefix(12).map { r in
                UIAction(title: r.title, subtitle: EditorViewController.time(r.durationMs), image: UIImage(systemName: "play.fill")) { [weak self] _ in self?.onCommand?(["cmd": "play", "id": r.id]) }
            }))
        }
        b.menu = UIMenu(children: items)
        b.showsMenuAsPrimaryAction = true
        if recording {
            let label = UILabel()
            label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .bold)
            label.textColor = .systemRed
            label.text = EditorViewController.time(Date().timeIntervalSince1970 * 1000 - recordingStarted)
            label.frame = CGRect(x: -6, y: 30, width: 52, height: 12)
            label.textAlignment = .center
            b.addSubview(label)
        }
        return b
    }

    static func time(_ ms: Double) -> String {
        let s = max(0, Int(ms / 1000))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    private func applyRecording(_ d: [String: Any]) {
        if let r = d["recording"] as? [String: Any] {
            recording = r["status"] as? String == "recording"
            recordingStarted = num(r["startedAt"], Date().timeIntervalSince1970 * 1000)
            recTimer?.invalidate()
            if recording { recTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.rebuildTools() } }
            rebuildTools()
        }
        if let list = d["recordings"] as? [[String: Any]] {
            recordings = list.map { RecItem(id: $0["id"] as? String ?? "", title: $0["title"] as? String ?? "Recording", startedAt: num($0["startedAt"]), durationMs: num($0["durationMs"])) }
            rebuildTools()
        }
        if d.keys.contains("playback") {
            if let p = d["playback"] as? [String: Any] {
                playback = (p["id"] as? String ?? "", p["title"] as? String ?? "", num(p["startedAt"]), num(p["durationMs"]), num(p["at"]), p["playing"] as? Bool ?? false)
            } else {
                playback = nil
            }
            showPlayBar()
            dimForPlayback()
        }
    }

    /// ink written later in the recording than the playback position is faded (like the classic editor)
    private func dimForPlayback() {
        for v in pageViews where v.loaded {
            for o in model.on(v.page.ownerId) {
                guard let l = v.layer(for: o.id) else { continue }
                var later = false
                if let p = playback {
                    let t = o.createdMs
                    later = t >= p.startedAt && t <= p.startedAt + p.durationMs + 2000 && t > p.startedAt + p.at
                }
                let want: Float = later ? 0.15 : 1
                if l.opacity != want && (later || l.opacity == 0.15) { l.opacity = want }
            }
        }
    }

    private func showPlayBar() {
        guard let p = playback else { playBar?.removeFromSuperview(); playBar = nil; return }
        if playBar == nil {
            let bar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
            bar.layer.cornerRadius = 18
            bar.clipsToBounds = true
            bar.accessibilityIdentifier = "playback-bar"
            let play = UIButton(type: .system); play.tag = 1; play.tintColor = .white
            play.addAction(UIAction { [weak self] _ in
                guard let self = self, let p = self.playback else { return }
                self.onCommand?(p.playing ? ["cmd": "pause"] : ["cmd": "play", "id": p.id, "ms": p.at])
            }, for: .touchUpInside)
            let slider = UISlider(); slider.tag = 2
            slider.addAction(UIAction { [weak self, weak slider] _ in
                guard let self = self, let s = slider, let p = self.playback else { return }
                self.onCommand?(["cmd": "seek", "ms": Double(s.value) * p.durationMs])
            }, for: .valueChanged)
            let label = UILabel(); label.tag = 3; label.textColor = .white; label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            let close = UIButton(type: .system); close.setImage(UIImage(systemName: "xmark"), for: .normal); close.tintColor = .white
            close.addAction(UIAction { [weak self] _ in self?.onCommand?(["cmd": "stop-playback"]) }, for: .touchUpInside)
            let row = UIStackView(arrangedSubviews: [play, slider, label, close])
            row.spacing = 12
            row.alignment = .center
            row.translatesAutoresizingMaskIntoConstraints = false
            bar.contentView.addSubview(row)
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor, constant: 14),
                row.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor, constant: -14),
                row.centerYAnchor.constraint(equalTo: bar.contentView.centerYAnchor),
                slider.widthAnchor.constraint(equalToConstant: 280),
            ])
            view.addSubview(bar)
            playBar = bar
        }
        guard let bar = playBar as? UIVisualEffectView else { return }
        let w: CGFloat = 480
        bar.frame = CGRect(x: (view.bounds.width - w) / 2, y: view.bounds.height - view.safeAreaInsets.bottom - 70, width: w, height: 52)
        (bar.contentView.viewWithTag(1) as? UIButton)?.setImage(UIImage(systemName: p.playing ? "pause.fill" : "play.fill"), for: .normal)
        if let s = bar.contentView.viewWithTag(2) as? UISlider, !s.isTracking { s.value = Float(p.durationMs > 0 ? p.at / p.durationMs : 0) }
        (bar.contentView.viewWithTag(3) as? UILabel)?.text = "\(EditorViewController.time(p.at)) / \(EditorViewController.time(p.durationMs))"
    }

    // MARK: page options & search

    private func pageCommand(_ cmd: String, _ extra: [String: Any] = [:]) {
        guard config.pages.indices.contains(currentPage) else { return }
        model.flush()
        var c = extra
        c["cmd"] = cmd
        c["pageId"] = config.pages[currentPage].id
        onCommand?(c)
    }

    private func updatePageMenu() {
        let i = currentPage
        let flagged = config.pages.indices.contains(i) && config.pages[i].flagged
        pageMenuButton.menu = UIMenu(title: "Page \(i + 1)", children: [
            UIMenu(title: "Add page after", image: UIImage(systemName: "doc.badge.plus"), children: [("blank", "Blank"), ("lined", "Lined"), ("dotted", "Dotted"), ("grid", "Grid")].map { k, t in
                UIAction(title: t) { [weak self] _ in self?.pageCommand("page-add", ["template": k]) }
            }),
            UIAction(title: "Duplicate page", image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in self?.pageCommand("page-duplicate") },
            UIAction(title: flagged ? "Unflag page" : "Flag page", image: UIImage(systemName: flagged ? "flag.slash" : "flag")) { [weak self] _ in self?.pageCommand("page-flag") },
            UIAction(title: "Move page up", image: UIImage(systemName: "arrow.up"), attributes: i == 0 ? .disabled : []) { [weak self] _ in self?.pageCommand("page-move", ["to": i - 1]) },
            UIAction(title: "Move page down", image: UIImage(systemName: "arrow.down"), attributes: i >= config.pages.count - 1 ? .disabled : []) { [weak self] _ in self?.pageCommand("page-move", ["to": i + 1]) },
            UIAction(title: "Delete page", image: UIImage(systemName: "trash"), attributes: config.pages.count <= 1 ? [.disabled, .destructive] : .destructive) { [weak self] _ in self?.confirmDeletePage() },
        ])
    }

    private func confirmDeletePage() {
        let n = config.pages.indices.contains(currentPage) ? model.on(config.pages[currentPage].ownerId).count : 0
        let a = UIAlertController(title: "Remove page \(currentPage + 1)?", message: (n > 0 ? "Its \(n) item\(n == 1 ? "" : "s") will be deleted. " : "") + "The original PDF file is not changed.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Remove page", style: .destructive) { [weak self] _ in self?.pageCommand("page-delete") })
        present(a, animated: true)
    }

    private var searchHits: [(pageId: String, rects: [CGRect])] = []
    private var searchIndex = 0
    private var searchBar: UIView?

    @objc private func openSearch() {
        if let b = searchBar { b.removeFromSuperview(); searchBar = nil; clearSearch(); return }
        let bar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
        bar.layer.cornerRadius = 14
        bar.clipsToBounds = true
        let field = UISearchTextField()
        field.placeholder = "Search the PDF text"
        field.returnKeyType = .search
        field.accessibilityIdentifier = "native-search"
        field.addAction(UIAction { [weak self, weak field] _ in
            guard let q = field?.text else { return }
            field?.resignFirstResponder()
            self?.onCommand?(["cmd": "search", "q": q])
        }, for: .editingDidEndOnExit)
        let count = UILabel()
        count.tag = 9
        count.textColor = UIColor(white: 1, alpha: 0.8)
        count.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let prev = UIButton(type: .system); prev.setImage(UIImage(systemName: "chevron.up"), for: .normal); prev.tintColor = .white
        prev.addAction(UIAction { [weak self] _ in self?.stepSearch(-1) }, for: .touchUpInside)
        let next = UIButton(type: .system); next.setImage(UIImage(systemName: "chevron.down"), for: .normal); next.tintColor = .white
        next.addAction(UIAction { [weak self] _ in self?.stepSearch(1) }, for: .touchUpInside)
        let row = UIStackView(arrangedSubviews: [field, count, prev, next])
        row.spacing = 10
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        bar.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor, constant: -10),
            row.centerYAnchor.constraint(equalTo: bar.contentView.centerYAnchor),
            field.widthAnchor.constraint(equalToConstant: 260),
        ])
        bar.frame = CGRect(x: view.bounds.width - 470, y: toolBar.frame.maxY + 8, width: 460, height: 48)
        view.addSubview(bar)
        searchBar = bar
        field.becomeFirstResponder()
    }

    private func clearSearch() {
        searchHits = []
        pageViews.forEach { $0.searchLayer.path = nil }
    }

    private func showSearchResults(_ d: [String: Any]) {
        clearSearch()
        let hits = d["hits"] as? [[String: Any]] ?? []
        searchHits = hits.map { h in
            (h["pageId"] as? String ?? "", ((h["rects"] as? [[String: Any]]) ?? []).map { CGRect(x: num($0["x"]), y: num($0["y"]), width: num($0["width"]), height: num($0["height"])) })
        }
        for v in pageViews {
            guard let h = searchHits.first(where: { $0.pageId == v.page.id }) else { continue }
            let p = CGMutablePath()
            for r in h.rects { p.addRect(r) }
            v.searchLayer.path = p
        }
        searchIndex = 0
        ((searchBar as? UIVisualEffectView)?.contentView.viewWithTag(9) as? UILabel)?.text = searchHits.isEmpty ? "No results" : "1 of \(searchHits.count) pages"
        stepSearch(0)
    }

    private func stepSearch(_ by: Int) {
        guard !searchHits.isEmpty else { return }
        searchIndex = (searchIndex + by + searchHits.count) % searchHits.count
        ((searchBar as? UIVisualEffectView)?.contentView.viewWithTag(9) as? UILabel)?.text = "\(searchIndex + 1) of \(searchHits.count) pages"
        if let i = config.pages.firstIndex(where: { $0.id == searchHits[searchIndex].pageId }) { go(to: i, animated: true) }
    }

    // MARK: native pickers (photos, files) and the focus timer

    private var focusState: FocusState?
    private var focusTimer: Timer?

    private func pickPhoto() {
        var c = PHPickerConfiguration(photoLibrary: .shared())
        c.filter = .images
        c.selectionLimit = 1
        let p = PHPickerViewController(configuration: c)
        p.delegate = self
        present(p, animated: true)
    }

    private func pickImageFile() {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.image], asCopy: true)
        p.delegate = self
        present(p, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let item = results.first?.itemProvider, item.canLoadObject(ofClass: UIImage.self) else { return }
        item.loadObject(ofClass: UIImage.self) { [weak self] obj, _ in
            guard let img = obj as? UIImage else { return }
            DispatchQueue.main.async { self?.sendImage(img, name: (item.suggestedName ?? "Photo") + ".jpg") }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first, let data = try? Data(contentsOf: url), let img = UIImage(data: data) else { return }
        sendImage(img, name: url.lastPathComponent)
    }

    /// hand the picture to the web app to store (like the classic editor); it comes back as an item, selected
    private func sendImage(_ img: UIImage, name: String) {
        guard pageViews.indices.contains(currentPage) else { return }
        let page = pageViews[currentPage]
        let visible = scroll.convert(scroll.bounds, to: page).intersection(page.bounds)
        let c = visible.isNull ? CGPoint(x: page.bounds.midX, y: page.bounds.midY) : CGPoint(x: visible.midX, y: visible.midY)
        // big camera photos are scaled down (still sharp on the page)
        let maxSide: CGFloat = 2400
        let k = min(1, maxSide / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * k, height: img.size.height * k)
        let scaled = k < 1 ? UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) } : img
        guard let data = scaled.jpegData(compressionQuality: 0.88) else { return }
        onCommand?(["cmd": "store-image", "data": data.base64EncodedString(), "name": name, "type": "image/jpeg",
                    "ownerId": page.page.ownerId, "x": Double(c.x), "y": Double(c.y), "pageWidth": page.page.width])
    }

    private func applyFocus(_ d: [String: Any]) {
        focusState = FocusState(label: d["label"] as? String ?? "Focus", mode: d["mode"] as? String ?? "focus", status: d["status"] as? String ?? "idle",
                                remainingMs: num(d["remainingMs"]), at: num(d["at"], Date().timeIntervalSince1970 * 1000), subtitle: d["subtitle"] as? String ?? "")
        redrawFocus()
        focusTimer?.invalidate()
        if focusState?.status == "running" {
            focusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.redrawFocus() }
        }
    }

    private func redrawFocus() {
        for v in pageViews where v.loaded {
            v.focus = focusState
            if model.on(v.page.ownerId).contains(where: { $0.type == "focus" }) { v.render(model.on(v.page.ownerId), snaps: model.snaps) }
        }
    }

    // MARK: links & item images from the web app

    /// { snaps: { id: { png, x, y, w, h } }, links: { pageId: [{ x, y, w, h, url?, pageId? }] } }
    func applyExtras(_ d: [String: Any]) {
        applyRecording(d)
        if let r = d["remote"] as? [String: Any] {
            model.applyRemote(put: r["put"] as? [[String: Any]] ?? [], del: r["del"] as? [String] ?? [])
        }
        if let list = d["pages"] as? [[String: Any]] {
            model.flush()
            config.pages = list.compactMap { EdPage($0, docId: config.docId) }
            model.applyRemote(put: d["objects"] as? [[String: Any]] ?? [], del: [])
            layoutPages()
            if let f = d["focus"] as? String, let i = config.pages.firstIndex(where: { $0.id == f }) { go(to: i, animated: false) }
            pageLabel.text = nil
            loadVisible()
            if sidebar != nil { togglePageList(); togglePageList() }
        }
        if let sr = d["search"] as? [String: Any] { showSearchResults(sr) }
        if let f = d["focus"] as? [String: Any] { applyFocus(f) }
        if let added = d["added"] as? [[String: Any]], !added.isEmpty {
            model.applyRemote(put: added, del: [])
            addObjects(added)
        }
        if let links = d["links"] as? [String: [[String: Any]]] {
            for (pid, list) in links {
                model.links[pid] = list.map { l in
                    PageLink(rect: CGRect(x: num(l["x"]), y: num(l["y"]), width: num(l["w"]), height: num(l["h"])), url: l["url"] as? String, pageId: l["pageId"] as? String)
                }
            }
        }
        if let snaps = d["snaps"] as? [String: [String: Any]] {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var out: [String: (CGImage, CGRect)] = [:]
                for (id, s) in snaps {
                    guard let b64 = s["png"] as? String, let data = Data(base64Encoded: b64), let img = UIImage(data: data)?.cgImage else { continue }
                    out[id] = (img, CGRect(x: num(s["x"]), y: num(s["y"]), width: num(s["w"]), height: num(s["h"])))
                }
                DispatchQueue.main.async { self?.model.setSnaps(out) }
            }
        }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        if textView != nil { endTextEditing(); return }
        let cp = g.location(in: content)
        guard let page = pageViews.first(where: { $0.frame.contains(cp) }) else { return }
        let p = g.location(in: page)
        if let f = model.on(page.page.ownerId).reversed().first(where: { $0.type == "focus" && $0.pageBounds.contains(p) }) {
            _ = f
            onCommand?(["cmd": "focus-toggle"])
            return
        }
        if tool == .text { handleTextTap(page, p); return }
        if tool == .connector { handleConnectorTap(page, p); return }
        // links on items (topmost first), then the PDF's own links
        var target: (url: String?, pageId: String?)? = nil
        for o in model.on(page.page.ownerId).reversed() {
            guard let link = o.raw["link"] as? [String: Any], o.pageBounds.contains(p) else { continue }
            let url = link["url"] as? String, pid = link["pageId"] as? String
            if url != nil || pid != nil { target = (url, pid); break }
        }
        if target == nil, let hit = model.links[page.page.id]?.first(where: { $0.rect.contains(p) }) { target = (hit.url, hit.pageId) }
        guard let t = target else { return }
        if let pid = t.pageId {
            if let i = config.pages.firstIndex(where: { $0.id == pid }) { go(to: i, animated: true) }
        } else if let s = t.url, let url = URL(string: s) {
            let a = UIAlertController(title: "Open link?", message: s, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            a.addAction(UIAlertAction(title: "Open", style: .default) { _ in UIApplication.shared.open(url) })
            present(a, animated: true)
        }
    }

    // MARK: page sidebar

    @objc private func togglePageList() {
        if let s = sidebar { s.removeFromSuperview(); sidebar = nil; return }
        let s = UIScrollView()
        s.backgroundColor = UIColor(white: 0.12, alpha: 0.96)
        s.layer.cornerRadius = 18
        s.accessibilityIdentifier = "page-sidebar"
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        s.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: s.contentLayoutGuide.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: s.contentLayoutGuide.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: s.contentLayoutGuide.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: s.contentLayoutGuide.bottomAnchor, constant: -14),
            stack.widthAnchor.constraint(equalTo: s.frameLayoutGuide.widthAnchor, constant: -28),
        ])
        for (i, p) in config.pages.enumerated() {
            let b = UIButton(type: .custom)
            b.accessibilityLabel = "Go to page \(i + 1)"
            let img = UIImageView()
            img.contentMode = .scaleAspectFit
            img.backgroundColor = config.paper == "dark" ? UIColor(white: 0.12, alpha: 1) : .white
            img.layer.cornerRadius = 4
            img.clipsToBounds = true
            img.layer.borderWidth = i == currentPage ? 2 : 0
            img.layer.borderColor = UIColor(red: 1, green: 0.45, blue: 0.7, alpha: 1).cgColor
            img.translatesAutoresizingMaskIntoConstraints = false
            img.isUserInteractionEnabled = false
            let label = UILabel()
            label.text = "\(i + 1)"
            label.font = .systemFont(ofSize: 11)
            label.textColor = UIColor(white: 1, alpha: 0.7)
            label.textAlignment = .center
            label.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(img)
            b.addSubview(label)
            NSLayoutConstraint.activate([
                img.topAnchor.constraint(equalTo: b.topAnchor),
                img.leadingAnchor.constraint(equalTo: b.leadingAnchor),
                img.trailingAnchor.constraint(equalTo: b.trailingAnchor),
                img.heightAnchor.constraint(equalTo: img.widthAnchor, multiplier: CGFloat(p.height / max(1, p.width))),
                label.topAnchor.constraint(equalTo: img.bottomAnchor, constant: 3),
                label.centerXAnchor.constraint(equalTo: b.centerXAnchor),
                label.bottomAnchor.constraint(equalTo: b.bottomAnchor),
            ])
            b.addAction(UIAction { [weak self] _ in self?.go(to: i, animated: false) }, for: .touchUpInside)
            stack.addArrangedSubview(b)
            if p.kind == "pdf", let page = pdfPage(p) {
                DispatchQueue.global(qos: .userInitiated).async {
                    let w: CGFloat = 240
                    let h = w * CGFloat(p.height / max(1, p.width))
                    let image = UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { r in
                        let ctx = r.cgContext
                        UIColor.white.setFill()
                        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                        ctx.translateBy(x: 0, y: h)
                        ctx.scaleBy(x: 1, y: -1)
                        let box = page.getBoxRect(.cropBox)
                        let rot = abs(page.rotationAngle) % 180 == 90
                        let pw = rot ? box.height : box.width
                        let ph = rot ? box.width : box.height
                        ctx.scaleBy(x: w / max(1, pw), y: h / max(1, ph))
                        ctx.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(x: 0, y: 0, width: pw, height: ph), rotate: 0, preserveAspectRatio: true))
                        ctx.drawPDFPage(page)
                    }
                    DispatchQueue.main.async { img.image = image }
                }
            }
        }
        view.addSubview(s)
        sidebar = s
        view.setNeedsLayout()
    }
}
