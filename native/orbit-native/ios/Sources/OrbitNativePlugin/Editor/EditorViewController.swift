import UIKit
import CoreText
import PhotosUI
import UniformTypeIdentifiers
import OrbitInk

/// Orbit's native document editor for iPad: pages scroll and zoom at the display's full rate
/// (120 Hz on ProMotion), PDF pages are drawn from their vector content, and the Apple Pencil
/// writes with Orbit's own pens (same shapes as the web app, via OrbitInk).
final class EditorViewController: UIViewController, UIScrollViewDelegate, UIPencilInteractionDelegate, UIGestureRecognizerDelegate, PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
    enum Tool: Equatable { case ink(InkTool), eraser, lasso, text, shape, connector, laser, hand }

    var config: EditorConfig { didSet { toolsMayHaveChanged() } }
    private var toolsWork: DispatchWorkItem?
    /// the tools as the web app last had them from here (as they were when this notebook came on screen, until one changes)
    private(set) var toolsSent: [String: Any] = [:]
    let model: EditorModel
    /// "back" or "classic", with the page shown and the tool settings
    var onClose: ((_ reason: String, _ pageId: String?, _ tools: [String: Any]) -> Void)?
    /// ask the web app for a picker (photos, stickers, cards…); the editor steps aside meanwhile
    var onRequest: (([String: Any]) -> Void)?
    /// recording / playback commands for the web app
    var onCommand: (([String: Any]) -> Void)?

    /// Hide a colour (EditorColorQuiz.swift): the hidden colours, and what you've looked at
    var quizColours = Set<String>()
    var quizPeeked = Set<String>()
    weak var quizPill: UIView?
    /// closed: on its way off the screen
    private(set) var leaving = false
    let scroll = UIScrollView()
    let content = UIView()
    var pageViews: [PageView] = []
    var pdfDocs: [String: CGPDFDocument] = [:]
    let topBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    let toolBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    let titleLabel = UILabel()
    let pageLabel = UILabel()
    let pageMenuButton = UIButton(type: .system)
    /// the web-style chrome: header pills, saved status, zoom, palette (see EditorChrome.swift)
    let chrome = ChromeViews()
    weak var refPicker: RefPickerController?
    let undoButton = UIButton(type: .system)
    let redoButton = UIButton(type: .system)
    let toolStack = UIStackView()
    let optionStack = UIStackView()
    var sidebar: PagePanel?
    var selectionBar: UIView?

    var tool: Tool
    /// a plan ended and this notebook isn't one of the chosen ones (EditorReading.swift)
    var readingOnly = false
    /// My stickers › From this page was tapped: the next thing circled is asked about (EditorSticker.swift)
    var stickerWanted = false
    var readingBar: UIView?
    var toolBeforeReading: Tool?
    var pencilInput: PencilInput?
    var previousTool: Tool
    var currentPage = 0
    weak var exportSheet: ExportController?
    /// the web app's focus timer state (Focus page, Café, pill)
    var focusInfo: [String: Any] = [:]
    weak var focusPanel: FocusPanelController?
    var didAppearOnce = false
    var toolDragStart = CGPoint.zero
    var selfTestFirstTool: Tool?
    var sampleDone: ((CGPoint?) -> Void)?
    var focusPill: UIButton?
    var textSelection: TextSelectionController?
    var fileWaiters: [String: [(Data, String) -> Void]] = [:]
    var fileAskedAt: [String: Date] = [:]
    /// the bars' colours (EditorChromeLook): the icon colour painted last per bar, when the page behind the
    /// see-through toolbar was last looked at, and whether it's light
    var chromeInkNow: [String: UIColor] = [:]
    var chromeLookAt: CFTimeInterval = 0
    var toolbarOverLight = false
    /// how fast the pages are going by (points a second), to skip loading pages that only fly past
    var scrollSpeed: CGFloat = 0
    var lastScroll: (y: CGFloat, t: CFTimeInterval) = (0, 0)
    /// a flick gliding at a capped speed (see scrollViewWillEndDragging)
    var glideLink: CADisplayLink?
    var glideSpeed: CGFloat = 0
    var glideLast: CFTimeInterval = 0
    /// the last 6 pages you've seen (kept ready)
    var recentPages: [Int] = []
    /// the ruler on screen (tools row › Ruler), its angle, and its finger gestures
    var ruler: RulerView?
    /// the Write to text pen (a pen type): writing becomes typed text a moment after you stop
    var writeToText = UserDefaults.standard.bool(forKey: "orbit-write-to-text") { didSet { UserDefaults.standard.set(writeToText, forKey: "orbit-write-to-text") } }
    var writeBatch: [String] = []
    weak var writePage: PageView?
    var writeTimer: Timer?
    var scanDelegate: ScanDelegate?
    var formEditing: (String, String)?
    /// Write into text boxes: the box the queued writing goes into (nil: a new text box)
    var writeTarget: String?
    /// the selected text box this Pencil stroke started in (Write into text boxes)
    var writeSelectedBox: String?
    var deskPickerDelegate: DeskColourDelegate?
    var tapeColourDelegate: TapeColourDelegate?
    var tapePhotoDelegate: TapePhotoDelegate?
    /// washi waiting to be redrawn sharp (EditorTape.swift)
    var tapeSettle: DispatchWorkItem?
    var rulerAngle: CGFloat = 0
    var rulerGestures: RulerGestures?
    var storeWaiters: [String: (String, Double, Double) -> Void] = [:]
    weak var stickerPanel: StickerPanelController?
    /// the picture being replaced (the photo picker's result goes to it)
    var replaceTarget: String?
    weak var presenter: PresentController?
    var fitScale: CGFloat = 1
    var didLayoutOnce = false

    // writing
    struct Live {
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
        /// after the snap: the shape as recognised, where the Pencil was then (page), and the turn now (radians)
        var shapeBase: RecognizedShape? = nil
        /// started along the ruler's edge: every point stays on this line (page coordinates)
        var ruled: (a: CGPoint, d: CGPoint)? = nil
        var grab: CGPoint = .zero
        var turn: Double = 0
    }
    var live: Live?
    /// Stabilization 0…1 (pen settings), saved with the tool options
    var stabilization: Double { min(1, max(0, num(config.options["stabilization"], 0))) }
    /// how much of each step toward the Pencil is held back (0 = none; the most keeps a little life in the line)
    static func stabilizationPull(_ v: Double) -> Double { v <= 0 ? 0 : 0.82 * pow(v, 0.8) }
    var lastInk: (owner: String, x: Double, y: Double, t: CFTimeInterval)?
    // erasing
    var erasePage: PageView?
    var eraseLast: CGPoint?
    // lasso / selection
    var lassoPage: PageView?
    var lassoPts: [CGPoint] = []
    var selection: [String] = []
    var selectionOwner: String?
    /// paper + invert the page views were made with (a change makes new ones)
    var pagesLook = ""

    init(config: EditorConfig, objects: [EdObject]) {
        self.config = config
        TextDraw.accentHex = config.accent
        model = EditorModel(docId: config.docId, objects: objects)
        model.applyLayers(config.layers)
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
        // iPhone: a notebook with something in it opens to read, one finger moves the page; tap the pen to write
        if OrbitDevice.phone, !objects.isEmpty || config.pages.count > 1 || config.importing != nil { tool = .hand }
        super.init(nibName: nil, bundle: nil)
        // over the web app, which keeps running underneath (recording, playback, pickers)
        modalPresentationStyle = .overFullScreen
        overrideUserInterfaceStyle = .dark
    }

    required init?(coder: NSCoder) { fatalError() }

    override var prefersHomeIndicatorAutoHidden: Bool { true }
    // only the bottom (writing near it doesn't go Home): the top stays free for the Split View handle (swap sides,
    // drag the window), and the sides for Slide Over
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .bottom }

    // MARK: setup

    /// memory is short: keep only the pages on screen, drop saved thumbnails and page pictures from memory
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        let visible = scroll.convert(scroll.bounds, to: content)
        for v in pageViews where !v.frame.intersects(visible) { v.unload() }
        PageThumbCell.store.removeAllObjects()
        PagePreviews.clearMemory()
        WashiSharp.clear()
    }

    override func viewDidLoad() {
        OrbitTrail.note("editor: setting up")
        super.viewDidLoad()
        pictureToken = NotificationCenter.default.addObserver(forName: Gif.ready, object: nil, queue: .main) { [weak self] n in
            guard let self = self, let fid = n.userInfo?["fid"] as? String else { return }
            let ids = self.model.objects.values.filter { $0.type == "image" && ($0.data["fileId"] as? String) == fid }.map { $0.id }
            if !ids.isEmpty { self.model.redraw(ids) }
        }
        applyDesk()
        NotificationCenter.default.addObserver(forName: Notification.Name("orbit-desk"), object: nil, queue: .main) { [weak self] _ in
            self?.applyDesk()
            self?.updatePageMenu() // the tick moves to the colour just picked
        }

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
        setUpDrops() // pictures dragged in from Safari, Photos, Files…

        let pencil = PencilInput(target: nil, action: nil)
        pencilInput = pencil
        applyInputMode()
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
        fingerSelPan = selPan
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

        // swipe in from the left edge: the page panel
        let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeSwipe(_:)))
        edge.edges = .left
        view.addGestureRecognizer(edge)

        // press and hold with a finger: the item menu, or Paste / Add comment on empty paper
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        hold.minimumPressDuration = 0.5
        content.addGestureRecognizer(hold)
        fingerHold = hold

        // a finger tap: PDF links (planner tabs…) and links on items
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        tap.require(toFail: two)
        content.addGestureRecognizer(tap)
        fingerTap = tap

        let pi = UIPencilInteraction()
        pi.delegate = self
        view.addInteraction(pi)

        buildBars()
        DispatchQueue.main.async { [weak self] in self?.onCommand?(["cmd": "recordings"]) }
        model.onChange = { [weak self] owners in self?.refresh(owners) }
        model.holdHistory = { [weak self] again in self?.holdHistory(again) ?? false }
        model.onHistory = { [weak self] in
            self?.updateUndo()
            self?.setSaved(false)
        }
        updateUndo()
        showImporting(config.importing)
        model.onRefused = { [weak self] in self?.showToast("Reading only. Choose notebooks to write in this one.") }
        // bought again, or another choice: at once
        NotificationCenter.default.addObserver(forName: SamutStore.changed, object: nil, queue: .main) { [weak self] _ in self?.lookAtReading() }
        lookAtReading()
    }

    /// iPhone: a panel that is a popover on the iPad comes up from the bottom, half the screen, with a handle to pull
    override func present(_ vc: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
        if OrbitDevice.phone {
            if vc.modalPresentationStyle == .popover, let p = vc.popoverPresentationController, p.delegate == nil {
                let sheet = p.adaptiveSheetPresentationController
                sheet.detents = [.medium(), .large()]
                sheet.prefersGrabberVisible = true
                sheet.prefersScrollingExpandsWhenScrolledToEdge = false
                if !(vc is UINavigationController) { vc.additionalSafeAreaInsets.top = 14 }
            } else if vc.modalPresentationStyle == .formSheet || vc.modalPresentationStyle == .pageSheet {
                vc.sheetPresentationController?.prefersGrabberVisible = true
            }
        }
        super.present(vc, animated: animated, completion: completion)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        defer { paintChrome() } // new or moved buttons in the bars' colours
        let safe = view.safeAreaInsets
        // entering / leaving split view: rebuild the toolbar (two rows ↔ one) and the header's ⋯ menu
        if chrome.compact != compactWidth {
            applyToolbarSide()
            updatePageMenu()
            updateFocusPill()
        }
        layoutChrome(safe)
        fitToolsScroll()
        scroll.frame = view.bounds
        let top = chromeTop + 12
        let bottomInset = safe.bottom + 40 + (toolbarSide == "bottom" ? toolbarHeight + 10 : 0)
        let oldFit = fitScale
        fitScale = max(0.05, (view.bounds.width - (OrbitDevice.phone ? 12 : 32)) / max(1, content.bounds.width))
        scroll.minimumZoomScale = fitScale * 0.5
        scroll.maximumZoomScale = fitScale * 8
        if !didLayoutOnce {
            didLayoutOnce = true
            scroll.zoomScale = fitScale
            scroll.contentInset = UIEdgeInsets(top: top, left: 0, bottom: bottomInset, right: 0)
            centerContent()
            if let id = config.startPageId, let i = config.pages.firstIndex(where: { $0.id == id }) { go(to: i, animated: false) } else { scroll.contentOffset = CGPoint(x: scroll.contentOffset.x, y: -top) }
            loadVisible()
        } else if abs(oldFit - fitScale) > 0.001 {
            // rotated: keep the same zoom relative to the width
            let atTop = abs(scroll.contentOffset.y + scroll.contentInset.top) < 1
            scroll.zoomScale = scroll.zoomScale * fitScale / max(0.0001, oldFit)
            scroll.contentInset.top = top
            scroll.contentInset.bottom = bottomInset
            centerContent()
            // at its very top it stays there (turned upright, the first lines were under the toolbar)
            if atTop { scroll.contentOffset.y = -top }
            // the words being typed stay on their place on the page
            positionTextView()
        } else if abs(scroll.contentInset.top - top) > 0.5 || abs(scroll.contentInset.bottom - bottomInset) > 0.5 {
            // the toolbar moved to another side, or the room at the top became known after the first layout:
            // a notebook at its very top stays there (its first page sat partly under the toolbar)
            let atTop = abs(scroll.contentOffset.y + scroll.contentInset.top) < 1
            scroll.contentInset.top = top
            scroll.contentInset.bottom = bottomInset
            if atTop, !scroll.isDragging { scroll.contentOffset.y = -top }
        }
        let sx: CGFloat = toolbarSide == "left" && !readingOnly ? toolBar.frame.maxX + 10 : 12
        let sBottom = toolbarSide == "bottom" ? toolBar.frame.minY - 10 : view.bounds.height - 12 - view.safeAreaInsets.bottom
        sidebar?.frame = CGRect(x: sx, y: chromeTop + 10, width: min(sidebar?.wantedWidth ?? 150, view.bounds.width * 0.6), height: sBottom - chromeTop - 10)
        layoutSelectionBar()
    }

    /// Invert colours (like the web's document menu): saved with the notebook, pages redrawn now
    func toggleInvert() {
        config.invert.toggle()
        onCommand?(["cmd": "invert", "on": config.invert])
        let page = currentPage
        layoutPages()
        go(to: page, animated: false)
        loadVisible()
        sidebar?.reload()
        updatePageMenu()
        rebuildTools() // the palette shows its colours as they look on the (inverted) page
    }

    /// (re)build the pages (after adding, removing or moving one)
    func layoutPages() {
        // pages that are still there, the same size and look, are kept as they are (already drawn): adding,
        // removing, moving or flagging a page used to throw every page away and draw them all again
        let look = "\(config.paper)|\(config.invert)"
        var keep: [String: PageView] = [:]
        if look == pagesLook { for v in pageViews { keep[v.page.id] = v } }
        pagesLook = look
        let wanted = Set(config.pages.map { $0.id })
        for v in pageViews where keep[v.page.id] == nil || !wanted.contains(v.page.id) { v.removeFromSuperview() }
        pageViews = []
        let paper: UIColor = config.paper == "dark" ? UIColor(red: 0.11, green: 0.114, blue: 0.13, alpha: 1) : config.paper == "cream" ? UIColor(red: 0.984, green: 0.965, blue: 0.914, alpha: 1) : .white
        var y: Double = 0
        let maxW = config.pages.map { $0.width }.max() ?? 595
        let z0 = scroll.zoomScale
        content.transform = .identity
        for p in config.pages {
            let v: PageView
            if let old = keep[p.id], old.page.width == p.width, old.page.height == p.height, old.page.kind == p.kind, old.page.template == p.template, old.page.fileId == p.fileId, old.page.pdfIndex == p.pdfIndex {
                old.page = p
                v = old
                keep[p.id] = nil
            } else {
                keep[p.id]?.removeFromSuperview()
                keep[p.id] = nil
                v = PageView(page: p, paper: paper, dark: config.paper == "dark", invert: config.invert) { [weak self] page in self?.pdfPage(page) }
                content.addSubview(v)
                if !quizColours.isEmpty { v.covers = { [weak self] list in self?.quizCovers(list) ?? [] } }
            }
            v.frame.origin = CGPoint(x: (maxW - p.width) / 2, y: y)
            pageViews.append(v)
            if deskLook != "dark" { v.layer.shadowColor = UIColor.black.cgColor; v.layer.shadowOpacity = 0.18; v.layer.shadowRadius = 6; v.layer.shadowOffset = CGSize(width: 0, height: 1) }
            y += p.height + 5 // same gap as the web app
        }
        keep.values.forEach { $0.removeFromSuperview() }
        let z = z0
        content.frame = CGRect(x: 0, y: 0, width: maxW, height: max(1, y - 5))
        content.transform = CGAffineTransform(scaleX: z, y: z)
        content.frame.origin = .zero
        scroll.contentSize = content.frame.size
    }

    func pdfPage(_ p: EdPage) -> CGPDFPage? {
        guard let id = p.fileId else { return nil }
        if pdfDocs[id] == nil, let d = CGPDFDocument(OrbitPdf.pdfURL(id) as CFURL) { pdfDocs[id] = d }
        return pdfDocs[id]?.page(at: p.pdfIndex + 1)
    }

    /// Pencil & touch, like the web:
    ///  - Pencil writes, finger navigates: one finger scrolls, taps and holds items
    ///  - Pencil only: single fingers do nothing on the page; two fingers scroll, pinch zooms
    ///  - Finger draws too: fingers write; two fingers scroll, pinch zooms
    func applyInputMode() {
        let fingers = config.inputMode == "finger-draw"
        let pencilOnly = config.inputMode == "pencil-only"
        pencilInput?.allowedTouchTypes = fingers ? [NSNumber(value: UITouch.TouchType.pencil.rawValue), NSNumber(value: UITouch.TouchType.direct.rawValue)] : [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        // (Pan: one finger moves the page, whatever the mode)
        scroll.panGestureRecognizer.minimumNumberOfTouches = (fingers || pencilOnly) && tool != .hand ? 2 : 1
        pencilInput?.isEnabled = tool != .hand
        fingerTap?.isEnabled = !pencilOnly
        fingerHold?.isEnabled = !pencilOnly
        fingerSelPan?.isEnabled = !pencilOnly
        // remembered by the web app too (Settings → Pencil & touch)
        if !OrbitDevice.phone { onCommand?(["cmd": "input-mode", "mode": config.inputMode]) }
    }

    func setTool(_ t: Tool) {
        // (reading only: it stays as Pan)
        if readingOnly { return }
        let changed = t != tool
        if changed { previousTool = tool }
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
        if changed, previousTool == .hand || t == .hand { scroll.panGestureRecognizer.minimumNumberOfTouches = t != .hand && config.inputMode != "pencil-write-finger-nav" ? 2 : 1 }
        var types = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        if t == .hand { types.append(NSNumber(value: UITouch.TouchType.pencil.rawValue)) }
        scroll.panGestureRecognizer.allowedTouchTypes = types
        rebuildTools()
        if changed { showToolChange() }
    }

    /// the tool just chosen gives a small pop, and its options slide in
    private func showToolChange() {
        guard view.window != nil else { return }
        if let b = toolStack.arrangedSubviews.first(where: { $0.accessibilityTraits.contains(.selected) }) { OrbitMotion.pop(b) }
        OrbitMotion.arrive(optionStack, dx: verticalToolbar ? 0 : 10, dy: verticalToolbar ? 10 : 0)
    }

    func updateUndo() {
        undoButton.isEnabled = model.canUndo
        redoButton.isEnabled = model.canRedo
        undoButton.alpha = model.canUndo ? 1 : 0.35
        redoButton.alpha = model.canRedo ? 1 : 0.35
    }

    // MARK: actions

    @objc func back() { close("back") }
    @objc func openClassic() { close("classic") }

    /// off the screen with whatever is over it (with a panel still going away, only the panel closed and the notebook stayed)
    private func leave(tries: Int = 4) {
        (presentingViewController ?? self).dismiss(animated: false)
        guard tries > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, self.leaving, self.presentingViewController != nil, self.view.window != nil else { return }
            self.leave(tries: tries - 1)
        }
    }

    func close(_ reason: String) {
        if live != nil { commitStroke() } // (a tab tapped with the Pencil still down: that line too)
        restyleInkNow()
        endTextEditing()
        letGoOfInk()
        model.flush()
        let pid = config.pages.indices.contains(currentPage) ? config.pages[currentPage].id : nil
        // switching to another notebook (a tab, the Open list): this notebook's picture stays on screen until the
        // next one is open, so the web app's "Opening…" page never flashes in between
        // switching notebooks: at once the new tab is the chosen one and its pages show dark while it opens
        if reason.hasPrefix("open:") { showSwitching(to: String(reason.dropFirst(5).split(separator: "#").first ?? "")) }
        if reason.hasPrefix("open:") || reason.hasPrefix("tab:"), let win = view.window, let snap = view.snapshotView(afterScreenUpdates: reason.hasPrefix("open:")) {
            snap.frame = win.bounds
            snap.tag = EditorViewController.switchCoverTag
            win.viewWithTag(EditorViewController.switchCoverTag)?.removeFromSuperview()
            win.addSubview(snap)
            // never left behind (the next notebook didn't open)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak snap] in EditorViewController.dropCover(snap) }
        }
        if reason == "back" {
            (OrbitShell.instance(for: presentingViewController)?.root ?? OrbitShell.root)?.cameBack()
            OrbitZoom.closing(self, id: config.docId)
        }
        // (only what was changed here: another window may have newer ones)
        onClose?(reason, pid, EditorViewController.changed(config.toolsJSON(), since: toolsSent))
        leaving = true
        // kept ready off screen: its clocks stop (opened again, it asks for the timer's state)
        focusTimer?.invalidate()
        recTimer?.invalidate()
        leave()
    }

    /// a pen, colour, size or palette was changed: remembered a moment later, not only when the notebook closes (the
    /// iPad may end the app with the notebook still open)
    private func toolsMayHaveChanged() {
        guard toolsWork == nil, viewIfLoaded?.window != nil else { return }
        let w = DispatchWorkItem { [weak self] in
            self?.toolsWork = nil
            self?.rememberTools()
        }
        toolsWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
    }

    func rememberTools() {
        guard !leaving, !toolsSent.isEmpty, viewIfLoaded?.window != nil else { return }
        let tools: [String: Any] = config.toolsJSON()
        let news: [String: Any] = EditorViewController.changed(tools, since: toolsSent)
        guard !news.isEmpty, JSONSerialization.isValidJSONObject(news) else { return }
        toolsSent = tools
        onCommand?(["cmd": "remember-tools", "tools": news])
    }

    /// the settings that aren't as they were (of the pens and the options: only those that changed)
    static func changed(_ now: [String: Any], since old: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (k, v) in now {
            if let was = old[k], (was as AnyObject).isEqual(v as AnyObject) { continue }
            if k == "ink" || k == "options", let v2 = v as? [String: Any], let was2 = old[k] as? [String: Any] {
                var part: [String: Any] = [:]
                for (k2, x) in v2 {
                    if let y = was2[k2], (y as AnyObject).isEqual(x as AnyObject) { continue }
                    part[k2] = x
                }
                out[k] = part
            } else {
                out[k] = v
            }
        }
        return out
    }

    /// kept ready in the background: free every page but the one you were on
    func keepOnlyCurrentPage() {
        for (i, v) in pageViews.enumerated() where i != currentPage { v.unload() }
        sidebar?.reload()
    }

    /// the notebook being switched to (its tab shows as chosen at once)
    var switchingTo: String?

    /// the next notebook's tab chosen, its name up top, and dark pages in place of this one's while it opens
    func showSwitching(to id: String) {
        guard !id.isEmpty, id != config.docId else { return }
        switchingTo = id
        if let t = config.openDocs.first(where: { $0.id == id })?.title { titleLabel.text = t }
        chrome.tabs?.rebuild()
        clearSelection()
        let cover = UIView(frame: scroll.frame)
        cover.backgroundColor = UIColor(white: 0.1, alpha: 1)
        let pw = min(scroll.bounds.width - 48, scroll.bounds.width * 0.9)
        let ratio: CGFloat = config.pages.indices.contains(currentPage) ? CGFloat(config.pages[currentPage].height / max(1, config.pages[currentPage].width)) : 1.414
        var y: CGFloat = 24
        while y < cover.bounds.height {
            let p = UIView(frame: CGRect(x: (cover.bounds.width - pw) / 2, y: y, width: pw, height: pw * ratio))
            p.backgroundColor = UIColor(white: 0.17, alpha: 1)
            p.layer.cornerRadius = 4
            cover.addSubview(p)
            y += pw * ratio + 18
        }
        cover.tag = EditorViewController.switchingTag
        view.insertSubview(cover, aboveSubview: scroll)
    }
    static let switchingTag = 0x5717C0

    /// opened again after being kept ready: bring it up to date (tabs, title, what changed while it waited)
    func reuse(_ c: EditorConfig, objects: [[String: Any]], allIds: [String]?) {
        // it was left while switching away: its own tab and pages again
        leaving = false
        if !quizColours.isEmpty { quizEnd() }
        // (a recording ended when it closed)
        if recording { recording = false; rebuildTools() }
        switchingTo = nil
        view.viewWithTag(EditorViewController.switchingTag)?.removeFromSuperview()
        config.title = c.title
        titleLabel.text = c.title
        config.importing = c.importing
        showImporting(c.importing)
        config.openDocs = c.openDocs
        config.openDocColors = c.openDocColors
        config.pageClip = c.pageClip
        // bar colours changed in Settings meanwhile
        for k in ["toolbarColor", "toolbarInk", "headerColor", "headerInk", "barItems", "tabMode"] { config.options[k] = c.options[k] }
        // pens, colours and palettes changed in another notebook since: the same here
        if !EditorViewController.changed(c.toolsJSON(), since: config.toolsJSON()).isEmpty {
            config.ink = c.ink
            config.inkPalette = c.inkPalette
            config.highlighterPalette = c.highlighterPalette
            config.text = c.text
            config.shape = c.shape
            for (k, v) in c.options { config.options[k] = v }
            rebuildTools()
        }
        config.usePressure = c.usePressure
        config.snapToGrid = c.snapToGrid
        config.accent = c.accent // ("Theme" bar colours follow a theme change)
        config.themePalette = c.themePalette
        applyChromeLook()
        if !(config.layers as NSArray).isEqual(to: c.layers) {
            // layers changed on another device
            config.layers = c.layers
            model.applyLayers(c.layers)
            for v in pageViews where v.loaded { v.render(model.on(v.page.ownerId), snaps: model.snaps) }
        }
        let gone = allIds.map { Set($0) }.map { keep in model.objects.keys.filter { !keep.contains($0) } } ?? []
        model.applyRemote(put: objects, del: gone)
        if c.pages.map({ $0.id }) != config.pages.map({ $0.id }) {
            config.pages = c.pages
            layoutPages()
            pageLabel.text = nil
            loadVisible()
            sidebar?.reload()
        }
        if let id = c.startPageId, config.pages.indices.contains(currentPage), config.pages[currentPage].id != id,
           let i = config.pages.firstIndex(where: { $0.id == id }) { go(to: i, animated: false) }
        chrome.tabs?.rebuild()
        // the pages around where you were draw again
        loadVisible()
        lookAtReading()
        onCommand?(["cmd": "focus-state"])
    }

    /// Orbit is being left: the stroke under the Pencil (iPadOS takes the touch away, and the line went with it) and the
    /// words in an open text box are saved like everything else
    func keepBeforeLeaving() {
        if live != nil { commitStroke() }
        model.flush()
        guard let tv = textView, let id = editingText, typedEdit == nil, let o = model.objects[id] else { return }
        let text = tv.text ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.saveAside(typed(o, text: text, styles: currentTextStyles()))
    }

    static let switchCoverTag = 0x0B17C0
    static func dropCover(_ v: UIView?) {
        guard let v = v, v.superview != nil else { return }
        UIView.animate(withDuration: 0.15, animations: { v.alpha = 0 }) { _ in v.removeFromSuperview() }
    }

    @objc func undoTap() { clearSelection(); model.undo() }

    // a hardware keyboard: the web editor's shortcuts (EditorKeys.swift)
    override var canBecomeFirstResponder: Bool { textView == nil }
    // (none while typing in a text box or field: single-letter tool keys, Delete and the arrows belong to the text)
    override var keyCommands: [UIKeyCommand]? { textView != nil || isTypingInField ? nil : editorKeyCommands }
    private var isTypingInField: Bool {
        var found = false
        func walk(_ v: UIView) { if found { return }; if (v is UITextField || v is UITextView), v.isFirstResponder { found = true; return }; v.subviews.forEach(walk) }
        walk(view)
        return found
    }

    /// when this notebook came up (a tap meant for the previous one's tabs doesn't rename this one)
    var shownAt = Date.distantFuture

    /// pictures are fetched for the notebook on screen (a notebook kept ready or loaded ahead had taken this over,
    /// so pasted and new pictures never arrived)
    func installPictureLoader() {
        // GIFs play: fetch the file once, decode its frames, redraw the items that show it
        Gif.asked = Set(Gif.cache.keys).union(Gif.stills.keys)
        Gif.request = { [weak self] fid in
            let done: (String, (frames: [CGImage], durations: [Double])?, CGImage?) -> Void = { fid, g, still in
                guard let self = self else { return }
                _ = self
                if let g = g { Gif.cache[fid] = g } else if let s = still { Gif.stills[fid] = s } else { return }
                // every notebook showing it (the other window's too) draws it now
                NotificationCenter.default.post(name: Gif.ready, object: nil, userInfo: ["fid": fid])
            }
            // kept on the iPad from before: no trip through the web app
            DispatchQueue.global(qos: .userInitiated).async {
                if let data = try? Data(contentsOf: Gif.diskURL(fid)) {
                    let r = Gif.decode(fid, data)
                    if r.gif != nil || r.still != nil { DispatchQueue.main.async { done(fid, r.gif, r.still) }; return }
                }
                DispatchQueue.main.async {
                    self?.requestImageFile(fid) { data, _ in
                        DispatchQueue.global(qos: .userInitiated).async {
                            if !FileManager.default.fileExists(atPath: Gif.diskURL(fid).path) { try? data.write(to: Gif.diskURL(fid), options: .atomic) }
                            let r = Gif.decode(fid, data)
                            DispatchQueue.main.async { done(fid, r.gif, r.still) }
                        }
                    }
                }
            }
        }
    }

    private var pictureToken: NSObjectProtocol?
    private var pageToken: NSObjectProtocol?

    /// notebooks on screen (the minimized video player hides inside their timer button)
    static var onScreen = 0 { didSet { OrbitStudy.window?.dock.place() } }
    private var studyToken: NSObjectProtocol?

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if countedOnScreen { countedOnScreen = false; EditorViewController.onScreen -= 1 }
    }
    private var countedOnScreen = false

    override func viewDidAppear(_ animated: Bool) {
        // load Apple's handwriting reader now, so the first Write to text / write-into-a-box isn't slow
        if writeToText || EditorViewController.writeIntoBoxes { EditorViewController.warmUpRecognizer() }
        OrbitTrail.note("editor: on screen")
        super.viewDidAppear(animated)
        SamutWalk.arrived("editor")
        if toolsSent.isEmpty || !countedOnScreen { toolsSent = config.toolsJSON() }
        if !countedOnScreen { countedOnScreen = true; EditorViewController.onScreen += 1 }
        // picture loading belongs to the notebook on screen (one loaded ahead in the background had taken it over
        // when it was made, so pasted pictures never arrived)
        installPictureLoader()
        // the pictures around the page you're on start loading now (the rest when their page comes near)
        let startAt = config.pages.indices.contains(currentPage) ? currentPage : 0
        let near = Set(config.pages.indices.filter { abs($0 - startAt) <= 2 }.map { config.pages[$0].ownerId })
        for fid in Set(model.objects.values.compactMap { $0.type == "image" && near.contains($0.ownerId) ? $0.data["fileId"] as? String : nil }) where !Gif.asked.contains(fid) {
            Gif.asked.insert(fid)
            Gif.request?(fid)
        }
        // leaving Orbit: the page you're on is remembered (Orbit reopens there)
        if pageToken == nil {
            pageToken = NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                // leaving Orbit: the last strokes are saved now, not 0.4 s later (a timer doesn't run while Orbit is
                // in the background, and iPadOS may close it there) — with a few seconds for the web app to store them
                if let self = self {
                    var task: UIBackgroundTaskIdentifier = .invalid
                    task = UIApplication.shared.beginBackgroundTask(withName: "Samut save") { UIApplication.shared.endBackgroundTask(task) }
                    self.keepBeforeLeaving()
                    self.rememberTools()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if task != .invalid { UIApplication.shared.endBackgroundTask(task) } }
                }
                guard let self = self, self.view.window != nil, self.config.pages.indices.contains(self.currentPage) else { return }
                self.onCommand?(["cmd": "remember-page", "pageId": self.config.pages[self.currentPage].id])
            }
        }
        if studyToken == nil {
            studyToken = NotificationCenter.default.addObserver(forName: OrbitStudy.changed, object: nil, queue: .main) { [weak self] _ in
                self?.updateFocusPill()
                self?.view.setNeedsLayout()
            }
        }
        if shownAt == .distantFuture { shownAt = Date() }
        // (shown again after being kept ready: its tabs answer taps again, its own tab is the chosen one)
        chrome.tabs?.switching = false
        if switchingTo != nil {
            switchingTo = nil
            view.viewWithTag(EditorViewController.switchingTag)?.removeFromSuperview()
            titleLabel.text = config.title
            chrome.tabs?.rebuild()
        }
        becomeFirstResponder()
        applyChromeLook()
        lookAtReading()
        // the previous notebook's picture (a switch) goes once this one is up
        EditorViewController.dropCover(view.window?.viewWithTag(EditorViewController.switchCoverTag))
        if !didAppearOnce {
            didAppearOnce = true
            if EditorViewController.pageListOpen && sidebar == nil { togglePageList() }
            onCommand?(["cmd": "focus-state"]) // timer, Study With Me: ask now that the editor is on screen
            runSelfTest()
        }
    }
    @objc func redoTap() { clearSelection(); model.redo() }

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        switch UIPencilInteraction.preferredTapAction {
        case .switchEraser: setTool(tool == .eraser ? (previousTool == .eraser ? .ink(config.penType) : previousTool) : .eraser)
        case .switchPrevious: setTool(previousTool)
        default: break
        }
    }

    /// Apple Pencil Pro squeeze, as the iPad's Settings › Apple Pencil says. (Double tap stays with
    /// pencilInteractionDidTap above: it's only replaced by didReceiveTap, which isn't implemented.)
    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended else { return }
        switch UIPencilInteraction.preferredSqueezeAction {
        case .switchEraser: setTool(tool == .eraser ? (previousTool == .eraser ? .ink(config.penType) : previousTool) : .eraser)
        case .switchPrevious: setTool(previousTool)
        case .showContextualPalette, .showColorPalette, .showInkAttributes: showSqueezePicker(at: squeeze.hoverPose?.location)
        default: break
        }
    }

    // MARK: scrolling & zoom

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateZoomLabel()
        updateRulerScale()
        centerContent()
        loadVisible()
        positionTextView()
        textSelection?.placeHandles()
        textSelection?.layoutMenu()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let now = CACurrentMediaTime(), y = scroll.contentOffset.y
        if now - lastScroll.t > 0.001 { scrollSpeed = scrollSpeed * 0.5 + abs(y - lastScroll.y) / CGFloat(now - lastScroll.t) * 0.5 }
        lastScroll = (y, now)
        checkToolbarBackdrop()
        loadVisible()
        positionTextView()
        textSelection?.layoutMenu()
    }

    func centerContent() {
        let w = content.frame.width
        let side = max(0, (scroll.bounds.width - w) / 2)
        if abs(scroll.contentInset.left - side) > 0.5 {
            scroll.contentInset.left = side
            scroll.contentInset.right = side
        }
    }

    /// show pages near the screen, free those far away, and update the page number
    func loadVisible() {
        guard !pageViews.isEmpty else { return }
        scheduleTapeSharpen()
        let visible = scroll.convert(scroll.bounds, to: content)
        let near = visible.insetBy(dx: 0, dy: -visible.height)
        let far = visible.insetBy(dx: 0, dy: -visible.height * 3)
        let mid = visible.midY
        var best = 0
        var bestD = CGFloat.greatestFiniteMagnitude
        // racing past (faster than about two screens a second): pages flying by aren't drawn; they are once it slows
        let racing = scrollSpeed > scroll.bounds.height * 2 && (scroll.isDecelerating || scroll.isDragging)
        for (i, v) in pageViews.enumerated() {
            if v.frame.intersects(near) {
                if !v.loaded && (!racing || v.frame.intersects(visible.insetBy(dx: 0, dy: visible.height * 0.25))) { v.focus = focusState; v.load(model.on(v.page.ownerId), snaps: model.snaps); showFormTint(v) }
            } else if !v.frame.intersects(far) && !recentPages.contains(i) {
                // (the last 6 pages you've seen stay ready, so going back over them is free)
                v.unload()
            }
            let d = v.frame.minY <= mid && v.frame.maxY >= mid ? 0 : min(abs(v.frame.minY - mid), abs(v.frame.maxY - mid))
            if d < bestD { bestD = d; best = i }
        }
        if best != currentPage || pageLabel.text == nil {
            currentPage = best
            sidebar?.contents.moved()
            recentPages.removeAll { $0 == best }
            recentPages.append(best)
            if recentPages.count > 6 { recentPages.removeFirst(recentPages.count - 6) }
            pageLabel.text = "\(best + 1) / \(pageViews.count)"
            updatePageMenu()
            sidebar?.pageTurned()
        }
    }

    func go(to i: Int, animated: Bool) {
        guard pageViews.indices.contains(i) else { return }
        let f = pageViews[i].frame
        let y = f.minY * scroll.zoomScale - scroll.contentInset.top
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: max(-scroll.contentInset.top, y)), animated: animated)
        loadVisible()
    }

    func refresh(_ owners: Set<String>) {
        for v in pageViews where owners.contains(v.page.ownerId) && v.loaded {
            v.render(model.on(v.page.ownerId), snaps: model.snaps)
        }
        if playback != nil { dimForPlayback() }
        if !selection.isEmpty { drawSelection() }
    }

    // MARK: Apple Pencil

    var zoom: Double { Double(scroll.zoomScale) }

    func pageAt(_ t: UITouch) -> PageView? {
        let p = t.location(in: content)
        return pageViews.first { $0.frame.contains(p) }
    }

    /// how hard the Pencil presses, 0…1. The Pencil's scale goes to ~4.2 but writing uses ~0.3–1.5 of it, so the raw
    /// share (force ÷ max) sat near 0.1–0.35 and every line looked the same. Normal writing now lands mid-way,
    /// a light touch thin and a firm press full width (Settings → Pencil pressure: soft / normal / firm).
    func pressure(_ t: UITouch) -> Double {
        // Pressure sensitivity off: every point the same, so the line is even
        guard config.usePressure else { return 0.5 }
        let m = t.maximumPossibleForce
        guard m > 0, t.type == .pencil || t.force > 0 else { return 0.5 }
        let f = Double(min(1, max(0, t.force / m)))
        let k = EditorViewController.pressureGain
        return min(1, max(0.04, pow(f * k, 0.85)))
    }

    /// Pencil pressure feel: soft (a light hand gets bold lines) · normal · firm (you press harder for bold)
    static var pressureGain: Double {
        switch UserDefaults.standard.string(forKey: "orbit-pencil-pressure") ?? "normal" {
        case "soft": return 3.2
        case "firm": return 1.6
        default: return 2.3
        }
    }

    func pencilBegan(_ t: UITouch, _ e: UIEvent) {
        if textView != nil { endTextEditing(); return }
        if readingOnly { return }
        // a selection (from a finger tap or the lasso) can be moved / resized / rotated with the Pencil in any tool
        // a selected text box: a pen writes inside it (into the box); its handles still size and turn it
        writeSelectedBox = nil
        if EditorViewController.writeIntoBoxes, case .ink(let it) = tool, it != .highlighter, selection.count == 1,
           let box = model.objects[selection[0]], box.type == "text", let page = pageAt(t), selectionOwner == page.page.ownerId,
           selHit(t.location(in: page)) == .move, textBoxUnder(t.location(in: page), on: page)?.id == box.id {
            writeSelectedBox = box.id
        }
        if writeSelectedBox == nil, !selection.isEmpty, let page = pageAt(t), selectionOwner == page.page.ownerId, let kind = selHit(t.location(in: page)) {
            beginSelDrag(kind, at: t.location(in: page))
            return
        }
        // the Pencil on empty paper goes straight back to writing
        let hadSelection = !selection.isEmpty
        if hadSelection && tool != .lasso && tool != .text && writeSelectedBox == nil { clearSelection() }
        switch tool {
        case .text:
            if let page = pageAt(t) { handleTextTap(page, t.location(in: page), hadSelection: hadSelection) }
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
            live?.ruled = rulerLine(at: t.location(in: view), on: page)
            if live?.ruled == nil { restartHold() } // (along the ruler it's already straight)
            page.liveLayer.fillColor = Invert.show(opt.color, config.invert && ink != .highlighter).cgColor
            page.liveLayer.strokeColor = nil // (a shape preview may have left one)
            page.liveLayer.lineWidth = 0
            page.liveLayer.opacity = Float(ink == .pencil ? 0.8 : Ink.preset(ink).opacity)
            // the pencil shows its graphite grain while drawing, like the finished stroke
            if ink == .pencil { page.startLivePencil(Invert.show(opt.color, config.invert), opacity: 0.86) } else { page.endLivePencil() }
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

    func pencilMoved(_ t: UITouch, _ e: UIEvent) {
        if selDrag != nil, let page = selPage { updateSelDrag(t.location(in: page)); return }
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

    func pencilEnded(_ t: UITouch, _ e: UIEvent) {
        if selDrag != nil { endSelDrag(); return }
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
            // Eraser › After erasing: back to the pen
            if eraserAfter == "pen" { setTool(.ink(config.penType)) }
        case .lasso:
            if selDrag != nil { endSelDrag(); return }
            finishLasso()
        }
    }

    func pencilCancelled() {
        holdTimer?.invalidate()
        if let d = shapeDrag { d.page.liveLayer.path = nil; d.page.liveLayer.sublayers = nil; shapeDrag = nil }
        if let l = live { l.page.liveLayer.path = nil; l.page.endLivePencil() }
        live = nil
        if erasePage != nil { model.endGesture(); erasePage?.overlay.path = nil; erasePage = nil }
        if selDrag != nil { endSelDrag() }
        lassoPage?.overlay.path = nil
        lassoPts = []
    }

    func pencilRefined(_ touches: Set<UITouch>) {
        guard var l = live else { return }
        for t in touches {
            guard let idx = t.estimationUpdateIndex, let i = l.estimation[idx] else { continue }
            if i * 3 + 2 < l.raw.count { l.raw[i * 3 + 2] = pressure(t) }
            if !t.estimatedPropertiesExpectingUpdates.contains(.force) { l.estimation.removeValue(forKey: idx) }
        }
        live = l
    }

    func add(_ touches: [UITouch], predicted: [UITouch]) {
        guard var l = live else { return }
        if l.shape != nil {
            // already a shape: while the Pencil stays down it keeps adjusting (like GoodNotes) — a line's end
            // follows the Pencil; other shapes grow, shrink and turn about their middle
            if let last = touches.last { adjustHeldShape(last.location(in: l.page)) }
            return
        }
        if l.ruled == nil, let last = touches.last {
            let v = last.location(in: view)
            if hypot(v.x - l.holdAt.x, v.y - l.holdAt.y) > 5 {
                l.holdAt = v
                restartHold()
            }
        }
        let k = EditorViewController.stabilizationPull(stabilization)
        for c in touches {
            let p = c.location(in: l.page)
            if let idx = c.estimationUpdateIndex, c.estimatedPropertiesExpectingUpdates.contains(.force) { l.estimation[idx] = l.raw.count / 3 }
            var x = Double(p.x), y = Double(p.y)
            // stabilization: each point is pulled only part of the way toward the Pencil (a steadier line)
            if k > 0, l.raw.count >= 3 {
                let px = l.raw[l.raw.count - 3], py = l.raw[l.raw.count - 2]
                x = px + (x - px) * (1 - k)
                y = py + (y - py) * (1 - k)
            }
            // along the ruler: kept exactly on its edge
            if let r = l.ruled {
                let k = (CGFloat(x) - r.a.x) * r.d.x + (CGFloat(y) - r.a.y) * r.d.y
                x = Double(r.a.x + r.d.x * k); y = Double(r.a.y + r.d.y * k)
            }
            l.raw += [x, y, pressure(c)]
        }
        // (predicted points would run ahead of the steadied line)
        l.predicted = k > 0 || l.ruled != nil ? [] : predicted.flatMap { c -> [Double] in let p = c.location(in: l.page); return [Double(p.x), Double(p.y), pressure(c)] }
        // the pencil's shading while drawing = what it'll be once finished (darker where pressed harder)
        if l.tool == .pencil { l.page.updateLivePencilShade(l.raw + l.predicted, steady: l.raw.count / 3, size: l.size) }
        live = l
        drawLive()
    }

    func drawLive() {
        guard let l = live, !l.raw.isEmpty else { return }
        let raw = l.raw + l.predicted
        let pts = raw.count == 3 ? raw + [raw[0] + 0.1, raw[1], raw[2]] : Ink.smooth(raw, step: Ink.step(for: l.size), minDist: 0.6 / zoom)
        let path = Ink.path(Ink.outline(pts, tool: l.tool, size: l.size, pressure: true, complete: true))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if l.tool == .pencil && l.shape == nil {
            l.page.livePencilShape.path = path
            l.page.liveLayer.path = nil
        } else {
            l.page.liveLayer.path = path
        }
        CATransaction.commit()
    }

    func commitStroke() {
        holdTimer?.invalidate()
        guard let l = live else { return }
        live = nil
        if let shp = l.shape {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            l.page.liveLayer.path = nil
            l.page.endLivePencil()
            CATransaction.commit()
            commitRecognized(shp, l, turn: l.turn)
            return
        }
        defer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            l.page.liveLayer.path = nil
            l.page.endLivePencil()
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
        // a quick Pencil tap on study tape opens / covers it (no dot left behind)
        if len * zoom < 3, now - l.t0 < 0.3, toggleTape(l.page, CGPoint(x: l.raw[0], y: l.raw[1])) { return }
        lastInk = (owner, l.raw[(n - 1) * 3], l.raw[(n - 1) * 3 + 1], now)
        let straight = l.tool == .highlighter && config.highlighterStraight ? Ink.straighten(l.raw, scale: zoom) : nil
        let pts = straight ?? (n == 1 ? l.raw + [l.raw[0] + 0.1, l.raw[1], l.raw[2]] : Ink.smooth(Ink.steadyLiftOff(l.raw), step: Ink.step(for: l.size), minDist: 0.6 / zoom))
        // scratch to erase: a scribble over ink takes the ink away (not while writing into text: that has its own scratch-out)
        if !writeToText, writeSelectedBox == nil, straight == nil, l.ruled == nil, scratchErased(l.raw, owner: owner, width: l.size) { return }
        var o = EdObject.newStroke(ownerId: owner, z: model.nextZ(owner), abs: pts, tool: l.tool, color: l.color, size: l.size, pressure: true)
        // drawn along the ruler, or a straightened highlight: a finger tap can pick it up later (freehand ink can't)
        if l.ruled != nil || straight != nil { o.setData("lined", true) }
        model.commit([(o.id, o)])
        // the Write to text pen: a moment after you stop writing, the writing becomes text
        if writeToText, l.tool != .pencil, l.tool != .highlighter { writeTarget = nil; queueWriteToText(o.id, l.page) }
        // any pen started on a text box: the words go into the box
        // a pen writing on the selected text box: the words go into the box
        else if let boxId = writeSelectedBox, l.tool != .highlighter, model.objects[boxId] != nil {
            queueWriteInto(o.id, l.page, box: boxId)
        }
    }

    // MARK: eraser

    func eraseAt(_ p: CGPoint, _ page: PageView) {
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
        // the page under the eraser, plus the pages next to it: a line drawn across onto this page still
        // belongs to the page it started on, and it erases from here too (in that page's coordinates)
        var targets: [(owner: String, dx: CGFloat, dy: CGFloat, own: Bool)] = [(page.page.ownerId, 0, 0, true)]
        if let i = pageViews.firstIndex(where: { $0 === page }) {
            for j in [i - 1, i + 1] where pageViews.indices.contains(j) {
                let q = pageViews[j]
                targets.append((q.page.ownerId, page.frame.minX - q.frame.minX, page.frame.minY - q.frame.minY, false))
            }
        }
        for s0 in samples {
            var changes: [(String, EdObject?)] = []
            for t in targets {
            let s = CGPoint(x: s0.x + t.dx, y: s0.y + t.dy)
            for o in model.on(t.owner) where !o.locked {
                // on a neighbouring page: only what sticks out past its own page
                if !t.own, let q = pageViews.first(where: { $0.page.ownerId == t.owner }), q.bounds.contains(o.pageBounds) { continue }
                // the selective eraser: only one kind
                let only = config.eraserOnly
                // text boxes or pictures: only when picked, erased whole where the eraser touches them
                if only == "text" || only == "pictures" {
                    if o.type == (only == "text" ? "text" : "image"), o.pageBounds.insetBy(dx: -r, dy: -r).contains(s) { changes.append((o.id, nil)) }
                    continue
                }
                if o.type == "shape" {
                    guard only == "all" || only == "shapes" else { continue }
                    if o.pageBounds.insetBy(dx: -r, dy: -r).contains(s), shapeNear(o, s, r) { changes.append((o.id, nil)) }
                    continue
                }
                guard o.isStroke, only != "shapes" else { continue }
                // only when a kind is picked (reading the stroke's data on every move made the eraser lag)
                if only != "all" {
                    let marker = o.tool == .highlighter, pencil = o.tool == .pencil
                    if only == "pen" && (marker || pencil) || only == "highlighter" && !marker || only == "pencil" && !pencil { continue }
                }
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
                        piece.setData("layer", o.layer) // pieces stay on the stroke's layer
                        changes.append((piece.id, piece))
                    }
                } else if o.hit(s, r: r) {
                    changes.append((o.id, nil))
                }
            }
            }
            if !changes.isEmpty { model.live(changes) }
        }
    }

    /// shapes (e.g. text highlights) are erased whole when the eraser touches their outline or fill
    func shapeNear(_ o: EdObject, _ p: CGPoint, _ r: Double) -> Bool {
        let l = o.local(p)
        let inside = CGRect(x: 0, y: 0, width: o.width, height: o.height)
        let d = o.raw["data"] as? [String: Any] ?? [:]
        let filled = !((d["fill"] as? String ?? "").isEmpty)
        if filled { return inside.insetBy(dx: -CGFloat(r), dy: -CGFloat(r)).contains(l) }
        let tol = CGFloat(r + num(d["strokeWidth"], 2) / 2 + 2)
        return inside.insetBy(dx: -tol, dy: -tol).contains(l) && !inside.insetBy(dx: tol, dy: tol).contains(l)
    }

    // MARK: selection (lasso or box)

    /// the frame around a selection: a dot on every side and corner (drag one: only that side / corner moves,
    /// the opposite one stays put) and a round turn handle on a stem above the top
    enum SelDrag { case move, resize, rotate, stretchW, stretchH, corner, remove, edgeL, edgeB, cornerTL, cornerTR, cornerBL, turn }
    var selDrag: SelDrag?
    var selStart: CGPoint = .zero
    /// where the drag of a selection is now (a Pencil tap on a selected text box, without moving, types in it)
    var selLast: CGPoint = .zero
    var selOrig: [String: EdObject] = [:]
    var selBox: CGRect = .null
    /// a lasso group being turned: (scale, degrees) so its frame turns along
    var groupTurn: (s: Double, deg: Double)?
    lazy var boxMode: Bool = config.tool == "select"
    /// copied items (kept while the app runs, for any document)
    static var clipboard: [EdObject] = []
    /// the system clipboard's count when Orbit's items were copied: once something else is copied
    /// (another app, a Mac screenshot over Universal Clipboard), that newer thing is what gets pasted
    static var clipboardChangeCount = -1
    /// Orbit's own copied items, only while nothing newer has been copied anywhere
    static var hasOrbitClipboard: Bool {
        !clipboard.isEmpty && UIPasteboard.general.changeCount == clipboardChangeCount
    }

    var selPage: PageView? { pageViews.first { $0.page.ownerId == selectionOwner } }

    func handles(_ b: CGRect) -> (resize: CGPoint, rotate: CGPoint) {
        (CGPoint(x: b.maxX, y: b.maxY), CGPoint(x: b.midX, y: b.minY - CGFloat(26 / zoom)))
    }

    /// which edges a handle moves: left, top, right, bottom
    static func edgesOf(_ k: SelDrag) -> (l: Bool, t: Bool, r: Bool, b: Bool)? {
        switch k {
        case .stretchW: return (false, false, true, false)
        case .stretchH: return (false, true, false, false)
        case .edgeL: return (true, false, false, false)
        case .edgeB: return (false, false, false, true)
        case .corner: return (false, false, true, true)
        case .cornerTL: return (true, true, false, false)
        case .cornerTR: return (false, true, true, false)
        case .cornerBL: return (true, false, false, true)
        default: return nil
        }
    }

    /// what a touch at `p` on the selection's page grabs
    func selHit(_ p: CGPoint) -> SelDrag? {
        guard !selection.isEmpty else { return nil }
        guard let h = selectionFrame() else { return nil }
        // a finger's reach around a handle; inside something small only a third of it, so its middle still moves it
        // (on an iPhone a text box was all handles)
        let area = CGMutablePath()
        area.addLines(between: h.outline)
        area.closeSubpath()
        let short = min(hypot(h.tr.x - h.tl.x, h.tr.y - h.tl.y), hypot(h.bl.x - h.tl.x, h.bl.y - h.tl.y))
        let r = area.contains(p) ? min(CGFloat(22 / zoom), short / 3) : CGFloat(22 / zoom)
        func far(_ q: CGPoint) -> CGFloat { hypot(p.x - q.x, p.y - q.y) }
        if far(h.turn) <= r { return .turn }
        // the nearest one: on something small several are within reach
        let all: [(SelDrag, CGPoint)] = [(.corner, h.corner), (.cornerTL, h.tl), (.cornerTR, h.tr), (.cornerBL, h.bl), (.stretchW, h.right), (.stretchH, h.top), (.edgeL, h.left), (.edgeB, h.bottom)]
        if let c = all.filter({ far($0.1) <= r }).min(by: { far($0.1) < far($1.1) }) { return c.0 }
        if let o = singlePicture {
            let l = o.local(p)
            let pad = CGFloat(12 / zoom)
            return CGRect(x: 0, y: 0, width: o.width, height: o.height).insetBy(dx: -pad, dy: -pad).contains(l) ? .move : nil
        }
        let outline = CGMutablePath()
        outline.addLines(between: h.outline)
        outline.closeSubpath()
        // a finger's width around it on the screen, however far you're zoomed in
        let pad = min(12, CGFloat(16 / zoom))
        return outline.boundingBox.insetBy(dx: -pad, dy: -pad).contains(p) ? .move : nil
    }

    struct SelFrame {
        var tl, top, tr, right, corner, bottom, bl, left, turn: CGPoint
        var outline: [CGPoint]
        var rotation: Double
        /// (the old × spot, top-left)
        var remove: CGPoint { tl }
    }

    /// the frame of a box (w × h) placed by `at`, its turn handle `lift` above the top middle
    func selFrame(w: CGFloat, h: CGFloat, ox: CGFloat = 0, oy: CGFloat = 0, rotation: Double, _ at: (CGFloat, CGFloat) -> CGPoint) -> SelFrame {
        let lift = CGFloat(34 / zoom)
        let x0 = ox, y0 = oy, x1 = ox + w, y1 = oy + h, mx = ox + w / 2, my = oy + h / 2
        return SelFrame(tl: at(x0, y0), top: at(mx, y0), tr: at(x1, y0), right: at(x1, my), corner: at(x1, y1), bottom: at(mx, y1), bl: at(x0, y1), left: at(x0, my),
                        turn: at(mx, y0 - lift), outline: [at(x0, y0), at(x1, y0), at(x1, y1), at(x0, y1)], rotation: rotation)
    }

    /// the frame around what's selected: one item turns with it; a group is its box (turned live while turning)
    func selectionFrame() -> SelFrame? {
        if let o = singlePicture { return pictureHandles(o) }
        guard !selection.isEmpty else { return nil }
        let live = groupTurn != nil && !selBox.isNull
        let b = (live ? selBox : selectionBounds()).insetBy(dx: -min(6, CGFloat(8 / zoom)), dy: -min(6, CGFloat(8 / zoom)))
        let c = CGPoint(x: b.midX, y: b.midY)
        let t = groupTurn.map { g in CGAffineTransform(translationX: c.x, y: c.y).rotated(by: CGFloat(g.deg * .pi / 180)).scaledBy(x: CGFloat(g.s), y: CGFloat(g.s)).translatedBy(x: -c.x, y: -c.y) } ?? .identity
        return selFrame(w: b.width, h: b.height, ox: b.minX, oy: b.minY, rotation: groupTurn?.deg ?? 0) { CGPoint(x: $0, y: $1).applying(t) }
    }

    /// one picture or one shape (a drawn box, circle, line…), a text box or a card: its own frame, turned with it
    var singlePicture: EdObject? {
        guard selection.count == 1, let o = model.objects[selection[0]], !o.isStroke, !["connector", "focus", "comment", "stroke"].contains(o.type) else { return nil }
        return o
    }

    func pictureHandles(_ o: EdObject) -> SelFrame {
        let t = o.transform
        return selFrame(w: CGFloat(o.width), h: CGFloat(o.height), rotation: o.rotation) { CGPoint(x: $0, y: $1).applying(t) }
    }

    func beginSelDrag(_ kind: SelDrag, at p: CGPoint) {
        if kind == .remove { deleteSelection(); return }
        selDrag = kind
        selStart = p
        selLast = p
        selBox = selectionBounds()
        selOrig = [:]
        for id in selection { if let o = model.objects[id] { selOrig[id] = o } }
        // the page being dragged from sits above the others, so items stay visible over the next page
        if let page = selPage { content.bringSubviewToFront(page) }
        model.beginGesture()
    }

    /// Snap to grid (24 points, like the web): on, and dragged far enough to count
    private func snaps(_ dx: CGFloat, _ dy: CGFloat) -> Bool { config.snapToGrid && hypot(dx, dy) * CGFloat(zoom) >= 4 }
    private func gridSnap(_ v: CGFloat) -> CGFloat { (v / 24).rounded() * 24 }

    func updateSelDrag(_ p: CGPoint) {
        guard let kind = selDrag else { return }
        selLast = p
        var changes: [(String, EdObject?)] = []
        let group = selOrig.count > 1 || (selOrig.first?.value.isStroke ?? false)
        if group, kind == .turn || EditorViewController.edgesOf(kind) != nil {
            // a lasso selection (several items, or ink): the whole group
            let b = selBox
            guard b.width > 0 || b.height > 0 else { return }
            if kind == .turn {
                let c = CGPoint(x: b.midX, y: b.midY)
                var deg = Double(atan2(p.y - c.y, p.x - c.x) - atan2(selStart.y - c.y, selStart.x - c.x)) * 180 / .pi
                deg = (deg + 540).truncatingRemainder(dividingBy: 360) - 180
                for k in [-180.0, -90, 0, 90, 180] where abs(deg - k) < 3 { deg = k }
                groupTurn = (1, deg)
                for (id, o) in selOrig { changes.append((id, o.rotated(deg, about: c))) }
            } else if let e = EditorViewController.edgesOf(kind) {
                var dx = p.x - selStart.x, dy = p.y - selStart.y
                if snaps(dx, dy) {
                    // the sides being dragged land on the grid
                    if e.l { dx = gridSnap(b.minX + dx) - b.minX } else if e.r { dx = gridSnap(b.maxX + dx) - b.maxX }
                    if e.t { dy = gridSnap(b.minY + dy) - b.minY } else if e.b { dy = gridSnap(b.maxY + dy) - b.maxY }
                }
                var x0 = b.minX, y0 = b.minY, x1 = b.maxX, y1 = b.maxY
                // the smallest is a few points on the screen (a fixed page size stopped small writing from shrinking when
                // zoomed in), and never bigger than it is already
                let least = min(10, max(0.5, CGFloat(8 / zoom)))
                let lw = min(least, b.width), lh = min(least, b.height)
                if e.l { x0 = min(b.minX + dx, x1 - lw) }
                if e.r { x1 = max(b.maxX + dx, x0 + lw) }
                if e.t { y0 = min(b.minY + dy, y1 - lh) }
                if e.b { y1 = max(b.maxY + dy, y0 + lh) }
                // a corner keeps handwriting's proportions (the sides still stretch it); it follows whichever way you pull more
                if (e.l || e.r) && (e.t || e.b), b.width > 0, b.height > 0, selOrig.values.contains(where: { $0.isStroke }) {
                    let kx = (x1 - x0) / b.width, ky = (y1 - y0) / b.height
                    let k = max(abs(kx - 1) > abs(ky - 1) ? kx : ky, lw / b.width, lh / b.height)
                    if e.l { x0 = x1 - b.width * k } else { x1 = x0 + b.width * k }
                    if e.t { y0 = y1 - b.height * k } else { y1 = y0 + b.height * k }
                }
                let sx = b.width > 0 ? Double((x1 - x0) / b.width) : 1, sy = b.height > 0 ? Double((y1 - y0) / b.height) : 1
                let a = CGPoint(x: b.minX, y: b.minY)
                // a corner: the lines get thinner or thicker with the writing; a side only stretches it
                let ink = (e.l || e.r) && (e.t || e.b) ? (sx * sy).squareRoot() : 1
                for (id, o) in selOrig { changes.append((id, o.stretched(sx, sy, about: a, ink: ink).moved(Double(x0 - b.minX), Double(y0 - b.minY)))) }
            }
            model.live(changes)
            drawSelection()
            return
        }
        switch kind {
        case .move:
            var dx = Double(p.x - selStart.x), dy = Double(p.y - selStart.y)
            if config.snapToGrid {
                // (a tap that hardly moves leaves them where they are)
                if snaps(CGFloat(dx), CGFloat(dy)) {
                    dx = Double(gridSnap(selBox.minX + CGFloat(dx)) - selBox.minX)
                    dy = Double(gridSnap(selBox.minY + CGFloat(dy)) - selBox.minY)
                } else { dx = 0; dy = 0 }
            }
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
        case .turn:
            // one item turns about its middle (snaps straight within 3°)
            guard let (id, o) = selOrig.first else { return }
            var n = o
            let c = CGPoint(x: o.width / 2, y: o.height / 2).applying(o.transform)
            let deg = Double(atan2(p.y - c.y, p.x - c.x) - atan2(selStart.y - c.y, selStart.x - c.x)) * 180 / .pi
            var rot = (o.rotation + deg).truncatingRemainder(dividingBy: 360)
            for k in [-360.0, -270, -180, -90, 0, 90, 180, 270, 360] where abs(rot - k) < 3 { rot = k == 360 || k == -360 ? 0 : k }
            n.rotation = rot
            let r = rot * .pi / 180
            let hw = n.width / 2, hh = n.height / 2
            n.x = Double(c.x) - (hw * cos(r) - hh * sin(r))
            n.y = Double(c.y) - (hw * sin(r) + hh * cos(r))
            n.touch()
            changes.append((id, n))
        case .stretchW, .stretchH, .corner, .edgeL, .edgeB, .cornerTL, .cornerTR, .cornerBL:
            // one item: the sides / corner dragged move, the opposite ones stay put (in the item's own turned frame)
            guard let (id, o) = selOrig.first, let e = EditorViewController.edgesOf(kind) else { return }
            var n = o
            let a = o.local(selStart), q = o.local(p)
            var dx = Double(q.x - a.x), dy = Double(q.y - a.y)
            // (a turned item's sides don't run along the grid)
            if o.rotation == 0, snaps(CGFloat(dx), CGFloat(dy)) {
                if e.l { dx = Double(gridSnap(CGFloat(o.x + dx))) - o.x } else if e.r { dx = Double(gridSnap(CGFloat(o.x + o.width + dx))) - o.x - o.width }
                if e.t { dy = Double(gridSnap(CGFloat(o.y + dy))) - o.y } else if e.b { dy = Double(gridSnap(CGFloat(o.y + o.height + dy))) - o.y - o.height }
            }
            let isText = o.type == "text"
            // on the screen, not the page: small things can get smaller when zoomed in
            let minSide = isText ? 16.0 : min(16, max(2, 16 / Double(zoom)), max(2, min(o.width, o.height)))
            var x0 = 0.0, y0 = 0.0, x1 = o.width, y1 = o.height
            if e.l { x0 = min(dx, x1 - minSide) }
            if e.r { x1 = max(o.width + dx, minSide) }
            if e.t { y0 = min(dy, y1 - minSide) }
            if e.b { y1 = max(o.height + dy, minSide) }
            // a picture's corner keeps its proportions (its sides still stretch it)
            if o.type == "image", (e.l || e.r) && (e.t || e.b), o.width > 0, o.height > 0 {
                let k = max((x1 - x0) / o.width, (y1 - y0) / o.height, minSide / min(o.width, o.height))
                if e.l { x0 = x1 - o.width * k } else { x1 = x0 + o.width * k }
                if e.t { y0 = y1 - o.height * k } else { y1 = y0 + o.height * k }
            }
            n.width = x1 - x0
            n.height = y1 - y0
            // a shape made of points (line, arrow, polygon) stretches its points with the box
            if o.type == "shape", let pts = o.data["points"] as? [Any] {
                let sx = n.width / max(1, o.width), sy = n.height / max(1, o.height)
                n.setData("points", pts.enumerated().map { i, v in num(v) * (i % 2 == 0 ? sx : sy) })
            }
            // a text box rewraps when its width changes: as tall as its lines need
            if isText && (e.l || e.r) {
                n.height = TextDraw.fitHeight(n)
                if e.t { y0 = y1 - n.height }
            }
            let origin = CGPoint(x: x0, y: y0).applying(o.transform)
            n.x = Double(origin.x)
            n.y = Double(origin.y)
            n.touch()
            changes.append((id, n))
        case .remove: return
        }
        model.live(changes)
        drawSelection()
    }

    func endSelDrag() {
        guard let kind = selDrag else { return }
        selDrag = nil
        selOrig = [:]
        groupTurn = nil
        if kind == .move { moveSelectionToPageUnderIt() }
        model.endGesture()
        drawSelection()
        // the text tool: a tap on the selected box (no move) starts typing in it
        if kind == .move, tool == .text, selection.count == 1, let id = selection.first, model.objects[id]?.type == "text",
           hypot(selLast.x - selStart.x, selLast.y - selStart.y) * CGFloat(zoom) < 6 {
            clearSelection()
            beginTextEditing(id)
        } else if kind == .move, tool == .text, hypot(selLast.x - selStart.x, selLast.y - selStart.y) * CGFloat(zoom) < 6, inkOpens(selection) {
            let ids = selection
            clearSelection()
            openInkWords(ids)
        }
    }

    /// dropped on another page: the items move onto that page (same place on screen), one undo step
    func moveSelectionToPageUnderIt() {
        guard let from = selPage, !selection.isEmpty else { return }
        let b = selectionBounds()
        let center = CGPoint(x: from.frame.minX + b.midX, y: from.frame.minY + b.midY)
        guard let to = pageViews.first(where: { $0.frame.contains(center) }), to !== from else { return }
        let dx = Double(from.frame.minX - to.frame.minX), dy = Double(from.frame.minY - to.frame.minY)
        var changes: [(String, EdObject?)] = []
        // the lowest first: they kept no order, so ink could end up behind the picture it was written on
        let ordered: [EdObject] = selection.compactMap { model.objects[$0] }.sorted { $0.z < $1.z }
        for o in ordered {
            let id = o.id
            var d = o.json()
            d["ownerId"] = to.page.ownerId
            d["x"] = o.x + dx
            d["y"] = o.y + dy
            d["z"] = model.nextZ(to.page.ownerId) + Double(changes.count)
            guard var n = EdObject(d) else { continue }
            n.version = o.version + 1
            n.touch()
            changes.append((id, n))
        }
        guard !changes.isEmpty else { return }
        // the selection belongs to the new page *before* the pages redraw: the redraw draws the frame on the
        // selection's page, and with the old owner it drew it on the page the picture left (the frame stayed behind)
        selectionOwner = to.page.ownerId
        model.live(changes)
        removePictureKnobs(from)
        from.overlay.path = nil
    }

    func drawLasso(_ page: PageView) {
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
    var captureArea: CGPath?

    func finishLasso() {
        guard let page = lassoPage else { return }
        view.viewWithTag(7311)?.removeFromSuperview()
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
        // whatever the loop's area touches is picked, even by a corner (one rule for ink, shapes, text and pictures)
        var ids = Set<String>()
        var under: EdObject?
        let lasso = LassoArea(path)
        for o in model.on(page.page.ownerId) where !o.locked {
            guard o.type != "connector" else { continue }
            switch lasso.meets(o) {
            case .touches: ids.insert(o.id)
            case .around: under = o
            case .no: break
            }
        }
        // the loop is wholly inside a picture, text box or filled shape: what's written on it is what was meant;
        // with nothing there, the thing itself
        if ids.isEmpty, let u = under { ids.insert(u.id) }
        // (nothing else of its group: typed handwriting is one group, and circling a letter picks that letter only.
        // A tap on a group still picks all of it)
        selection = Array(ids)
        selectionOwner = page.page.ownerId
        lassoPage = page
        drawSelection()
        // nothing of yours circled (e.g. a picture or a scan inside the PDF): the area itself can be read or copied
        if ids.isEmpty, path.boundingBoxOfPath.width > 12, path.boundingBoxOfPath.height > 12 { showAreaBar(path, on: page) }
    }

    /// the circled part of the page (PDF pictures and scans included): Read text, Copy, Share
    func showAreaBar(_ path: CGPath, on page: PageView) {
        view.viewWithTag(7311)?.removeFromSuperview()
        selectionOwner = page.page.ownerId
        page.overlay.path = path
        page.overlay.fillColor = UIColor(red: 0.16, green: 0.47, blue: 1, alpha: 0.08).cgColor
        page.overlay.strokeColor = UIColor(red: 0.16, green: 0.47, blue: 1, alpha: 1).cgColor
        page.overlay.lineWidth = 1.5 / CGFloat(zoom)
        page.overlay.lineDashPattern = [NSNumber(value: 6 / zoom), NSNumber(value: 4 / zoom)]
        let bar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        bar.tag = 7311
        bar.layer.cornerRadius = 14
        bar.clipsToBounds = true
        let close = { [weak self, weak bar, weak page] in
            bar?.removeFromSuperview()
            page?.overlay.path = nil
            page?.overlay.fillColor = nil
            self?.captureArea = nil
        }
        func b(_ title: String, _ sym: String, _ act: @escaping () -> Void) -> UIButton {
            var c = UIButton.Configuration.plain()
            c.title = title
            c.image = UIImage(systemName: sym)
            c.imagePadding = 6
            c.baseForegroundColor = .label
            let x = UIButton(configuration: c)
            x.addAction(UIAction { _ in act() }, for: .touchUpInside)
            return x
        }
        let selPageRef = page
        let row = UIStackView(arrangedSubviews: [
            b("Read text", "text.viewfinder") { [weak self] in
                guard let self = self else { return }
                self.lassoPage = selPageRef
                self.selectionOwner = selPageRef.page.ownerId
                guard let img = self.screenshot() else { return }
                let r = path.boundingBoxOfPath
                self.showToast("Reading the text…")
                EditorViewController.recognize(img) { [weak self] lines in
                    guard let self = self else { return }
                    let text = lines.map { $0.0 }.joined(separator: "\n")
                    guard !text.isEmpty else { self.showToast("No text found here"); return }
                    self.showTextResult(title: "Text in this area", text: text, page: selPageRef, place: CGPoint(x: r.maxX + 12, y: r.minY))
                }
            },
            b("Copy", "doc.on.doc") { [weak self] in
                self?.lassoPage = selPageRef
                self?.selectionOwner = selPageRef.page.ownerId
                if let i = self?.screenshot() { UIPasteboard.general.image = i; self?.showToast("Copied") }
            },
            b("Share", "square.and.arrow.up") { [weak self, weak bar] in
                self?.lassoPage = selPageRef
                self?.selectionOwner = selPageRef.page.ownerId
                self?.shareScreenshot(from: bar)
            },
            b("Flash card", "rectangle.on.rectangle.angled") { [weak self] in self?.makeFlashcard(from: path, on: selPageRef) },
            b("", "xmark") { close() },
        ])
        row.spacing = 2
        row.translatesAutoresizingMaskIntoConstraints = false
        bar.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor, constant: 6),
            row.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor, constant: -6),
            row.topAnchor.constraint(equalTo: bar.contentView.topAnchor, constant: 2),
            row.bottomAnchor.constraint(equalTo: bar.contentView.bottomAnchor, constant: -2),
        ])
        view.addSubview(bar)
        let size = bar.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let w = min(size.width, view.bounds.width - 20)
        bar.frame = CGRect(x: (view.bounds.width - w) / 2, y: chromeTop + (verticalToolbar ? 66 : 10), width: w, height: max(44, size.height))
    }

    func selectionBounds() -> CGRect {
        var r = CGRect.null
        for id in selection { if let o = model.objects[id] { r = r.union(o.pageBounds) } }
        return r
    }

    func drawSelection() {
        guard let page = selPage else { return }
        selection = selection.filter { model.objects[$0] != nil }
        if selection.isEmpty { clearSelection(keepArea: true); return }
        guard let f = selectionFrame() else { return }
        drawFrame(f, page)
    }

    /// the frame: blue dashed outline turned with the item, a dot on every side and corner, a turn handle above
    func drawPictureSelection(_ o: EdObject, _ page: PageView) {
        drawFrame(pictureHandles(o), page)
    }

    func drawFrame(_ h: SelFrame, _ page: PageView) {
        let path = CGMutablePath()
        path.addLines(between: h.outline + [h.outline[0]])
        let blue = UIColor(red: 0.16, green: 0.47, blue: 1, alpha: 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        page.overlay.path = path
        page.overlay.fillColor = nil
        page.overlay.strokeColor = blue.cgColor
        page.overlay.lineWidth = 1.5 / CGFloat(zoom)
        page.overlay.lineDashPattern = [NSNumber(value: 6 / zoom), NSNumber(value: 4 / zoom)]
        page.overlay.sublayers?.filter { $0.name == "picture-x" }.forEach { $0.removeFromSuperlayer() }
        // the handles: a layer of their own, a constant size on screen
        let knobs: CAShapeLayer
        if let k = page.overlay.sublayers?.first(where: { $0.name == "picture-knobs" }) as? CAShapeLayer { knobs = k } else {
            knobs = CAShapeLayer()
            knobs.name = "picture-knobs"
            page.overlay.addSublayer(knobs)
        }
        let z = CGFloat(zoom)
        // the turn handle's stem, from the top middle
        let stem = CGMutablePath()
        stem.move(to: h.top)
        stem.addLine(to: h.turn)
        knobs.path = stem
        knobs.fillColor = nil
        knobs.strokeColor = blue.cgColor
        knobs.lineWidth = 1.5 / z
        knobs.lineDashPattern = nil
        // eight dots: blue with a white ring
        let dots = CAShapeLayer()
        let dp = CGMutablePath()
        let rr: CGFloat = 7 / z
        for c in [h.tl, h.top, h.tr, h.right, h.corner, h.bottom, h.bl, h.left] { dp.addEllipse(in: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)) }
        dots.path = dp
        dots.fillColor = blue.cgColor
        dots.strokeColor = UIColor.white.cgColor
        dots.lineWidth = 2.5 / z
        // the turn handle: a white circle with a turning arrow
        let turn = CAShapeLayer()
        let tp = CGMutablePath()
        let tr: CGFloat = 11 / z
        tp.addEllipse(in: CGRect(x: h.turn.x - tr, y: h.turn.y - tr, width: tr * 2, height: tr * 2))
        turn.path = tp
        turn.fillColor = UIColor.white.cgColor
        turn.strokeColor = blue.cgColor
        turn.lineWidth = 1.8 / z
        let arrow = CAShapeLayer()
        let ap = CGMutablePath()
        let ar: CGFloat = 5.5 / z
        ap.addArc(center: h.turn, radius: ar, startAngle: -.pi * 0.9, endAngle: .pi * 0.55, clockwise: false)
        let end = CGPoint(x: h.turn.x + ar * cos(.pi * 0.55), y: h.turn.y + ar * sin(.pi * 0.55))
        ap.move(to: end); ap.addLine(to: CGPoint(x: end.x + 3 / z, y: end.y - 0.5 / z))
        ap.move(to: end); ap.addLine(to: CGPoint(x: end.x + 0.5 / z, y: end.y - 3 / z))
        arrow.path = ap
        arrow.fillColor = nil
        arrow.strokeColor = blue.cgColor
        arrow.lineWidth = 1.6 / z
        arrow.lineCap = .round
        turn.sublayers = [arrow]
        knobs.sublayers = [dots, turn]
        CATransaction.commit()
        showSelectionBar()
    }

    func removePictureKnobs(_ page: PageView?) {
        page?.overlay.sublayers?.filter { $0.name == "picture-knobs" || $0.name == "picture-x" }.forEach { $0.removeFromSuperlayer() }
    }

    func clearSelection(keepArea: Bool = false) {
        removePictureKnobs(selPage)
        selPage?.overlay.path = nil
        selection = []
        selectionOwner = nil
        if !keepArea { captureArea = nil; view.viewWithTag(7311)?.removeFromSuperview() }
        if let b = selectionBar { OrbitMotion.leave(b) }
        selectionBar = nil
        view.viewWithTag(7310)?.removeFromSuperview()
    }

    // the menu above the page while items are selected
    func layoutSelectionBar() {
        guard let bar = selectionBar else { return }
        let size = bar.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let w = min(size.width, view.bounds.width - 20)
        bar.frame = CGRect(x: (view.bounds.width - w) / 2, y: chromeTop + (verticalToolbar ? 66 : 10), width: w, height: max(44, size.height))
    }

    func deleteSelection() {
        model.commit(selection.map { ($0, nil) })
        clearSelection()
    }

    func copySelection() {
        EditorViewController.clipboard = selection.compactMap { model.objects[$0] }.sorted { $0.z < $1.z }
        // copying in Orbit is the newest copy everywhere: a marker on the system clipboard (so an older picture there
        // isn't pasted instead), and its count kept, so a later copy elsewhere wins
        UIPasteboard.general.setItems([["app.orbit.items": Data("\(EditorViewController.clipboard.count)".utf8)]], options: [.localOnly: true])
        EditorViewController.clipboardChangeCount = UIPasteboard.general.changeCount
        rebuildTools()
    }

    func duplicateSelection() {
        guard let owner = selectionOwner else { return }
        let items = selection.compactMap { model.objects[$0] }.sorted { $0.z < $1.z }
        selection = paste(items, owner: owner, dx: 20, dy: 20)
        drawSelection()
    }

    /// paste items onto a page; returns the new ids (whole groups stay grouped)
    @discardableResult func paste(_ items: [EdObject], owner: String, dx: Double, dy: Double) -> [String] {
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
    func pasteClipboard() {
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

    func recolourSelection(_ hex: String) {
        model.commit(selection.compactMap { id in model.objects[id].map { (id, $0.recoloured(hex)) } })
        drawSelection()
    }

    func groupSelection(_ on: Bool) {
        let gid: String? = on ? newId() : nil
        model.commit(selection.compactMap { id in model.objects[id].map { (id, $0.grouped(gid)) } })
        drawSelection()
    }

    /// the circled area (or the selection) as a picture: page, PDF and ink
    func screenshot() -> UIImage? {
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
                c.drawPDFPageSafely(pdf)
                c.restoreGState()
            }
            top.draw(in: r)
        }
    }

    func shareScreenshot(from anchor: UIView?) {
        guard let img = screenshot() else { return }
        let vc = UIActivityViewController(activityItems: [img], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = anchor ?? view
        present(vc, animated: true)
    }

    @objc func selectionPan(_ g: UIPanGestureRecognizer) {
        guard let page = selPage else { return }
        let p = g.location(in: page)
        switch g.state {
        case .began: beginSelDrag(selHit(p) ?? .move, at: p)
        case .changed: updateSelDrag(p)
        default: endSelDrag()
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // holding the toolbar to move it: only on its background, buttons keep their own long press
        if g.name == "toolbar-hold" { if let pal = chrome.paletteStack, let v = touch.view, v.isDescendant(of: pal) { return false }; return true }
        return true
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g is UIPanGestureRecognizer, g.view === content else { return true }
        guard let page = selPage else { return false }
        return selHit(g.location(in: page)) != nil
    }

    // MARK: text

    var textView: UITextView?
    var editingText: String?
    /// typed handwriting whose words are open: the text box standing in for it, and its ink
    var typedEdit: TypedInk.Edit?
    /// typing in My handwriting: the ink of the words so far (EditorLiveInk.swift)
    var liveInk: LiveInk?
    /// the ink of boxes just closed, shown until the page has it: box id → takes it down
    var heldInk: [String: () -> Void] = [:]
    /// ink being written by the web app, and what each takes the place of; what waits for it (Undo…)
    var inkWaiting: [String: [String]] = [:]
    var afterInk: [() -> Void] = []
    /// a new size, alignment or colour for selected typed handwriting, about to be written
    var restyle: TypedInk.Restyle?
    var restyleTimer: Timer?
    /// what the text bar shows for it meanwhile
    var restyleShown: [String: Any] = [:]
    /// how the typed text was last laid out (the box's style and zoom), to read the parts' styles back
    var textBuilt: (base: RichText.Base, scale: CGFloat)?
    /// what the text bar last showed while typing (rebuilt only when it changes)
    var textBarSig: String?
    /// the strip of symbols, and whether what's typed next is raised (1) or lowered (-1) (EditorSymbols.swift)
    var symbolStrip: SymbolStrip?
    var symbolShift = 0
    /// grows the box as lines are added (Return makes a new line) and keeps the caret in view
    lazy var textDelegate = TextBoxDelegate(host: self)

    static let textVariants: [(String, String)] = [("text", "Text"), ("heading", "Heading"), ("sticky", "Sticky"), ("callout", "Callout"), ("checklist", "Checklist")]
    static let fontNames: [(String, String)] = [("sans", "System"), ("serif", "Serif"), ("rounded", "Rounded"), ("mono", "Mono"), ("hand", "Handwritten"), ("marker", "Marker"), ("elegant", "Elegant"), ("sarabun", "TH Sarabun New"), ("times", "Times New Roman")]
    static let textPad: [String: Double] = ["text": 4, "heading": 4, "sticky": 16, "callout": 14, "checklist": 10]
    static let textWidth: [String: Double] = ["text": 320, "heading": 420, "sticky": 220, "callout": 340, "checklist": 300]

    private static var fontsRegistered = false
    /// Orbit's own fonts (Sarabun), registered once for this app
    static func registerBundledFonts() {
        guard !fontsRegistered else { return }
        fontsRegistered = true
        for n in ["OrbitSarabun-Regular", "OrbitSarabun-Bold"] {
            guard let url = Bundle.module.url(forResource: n, withExtension: "ttf", subdirectory: "Fonts") ?? Bundle.module.url(forResource: n, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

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
        case "times": f = UIFont(name: "TimesNewRomanPSMT", size: size) ?? UIFont(name: "Times New Roman", size: size) ?? sys
        case let k? where k.hasPrefix("ps:"):
            // a font from this iPad or one you imported
            OrbitFonts.registerImported()
            f = UIFont(name: String(k.dropFirst(3)), size: size) ?? sys
        case "sarabun":
            // TH Sarabun New if it's installed (e.g. from a configuration profile), else the Sarabun that comes with Orbit
            EditorViewController.registerBundledFonts()
            f = UIFont(name: "THSarabunNew", size: size) ?? UIFont(name: bold ? "OrbitSarabun-Bold" : "OrbitSarabun-Regular", size: size) ?? UIFont(name: "Thonburi", size: size) ?? sys
        default: f = sys
        }
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        if !traits.isEmpty, let d = f.fontDescriptor.withSymbolicTraits(f.fontDescriptor.symbolicTraits.union(traits)) { f = UIFont(descriptor: d, size: size) }
        return f
    }

    /// new text's data (same defaults as the classic editor)
    func textDefaults() -> [String: Any] {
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
        if config.text["underline"] as? Bool == true { d["underline"] = true }
        return d
    }

    func handleTextTap(_ page: PageView, _ p: CGPoint, hadSelection: Bool = false) {
        // words still being written there: a moment
        if inkBusy(at: p, on: page) { return }
        // words typed in My handwriting: like a text box — a tap selects them, a tap on them again types
        if let ids = typedInk(at: p, on: page) {
            if Set(selection) == Set(ids) { clearSelection(); openInkWords(ids) } else {
                selection = ids
                selectionOwner = page.page.ownerId
                drawSelection()
                rebuildTools() // the bar shows its size and colour
            }
            return
        }
        if let o = model.on(page.page.ownerId).reversed().first(where: { $0.type == "text" && !$0.locked && $0.pageBounds.contains(p) }) {
            // first tap: the box is selected with the lasso's handles (move, size, turn); a tap on it again types
            if selection == [o.id] {
                clearSelection()
                beginTextEditing(o.id)
            } else {
                selection = [o.id]
                selectionOwner = page.page.ownerId
                drawSelection()
            }
            return
        }
        // tapping away from a selected box only lets it go (no new empty box)
        if hadSelection || !selection.isEmpty {
            let ink = selectedInkStyle() != nil
            clearSelection()
            if ink { rebuildTools() }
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

    func beginTextEditing(_ id: String) {
        if readingOnly { return }
        endTextEditing()
        guard let o = model.objects[id], let page = pageViews.first(where: { $0.page.ownerId == o.ownerId }) else { return }
        editingText = id
        textBuilt = nil
        textBarSig = nil
        page.hideId = id
        page.layer(for: id)?.isHidden = true
        // the same text layout as the drawn text (TextKit 1, like NSString drawing): with the newer layout the
        // lines sat a little differently, so the text moved when typing ended
        let tv: InkTextView
        if #available(iOS 16.0, *) { tv = InkTextView(usingTextLayoutManager: false) } else { tv = InkTextView() }
        tv.accessibilityIdentifier = "text-editor"
        tv.isScrollEnabled = false
        // typed in place: the page shows through, only a thin dashed outline marks the box (no web-style text field)
        tv.layer.cornerRadius = 4
        let dash = CAShapeLayer()
        dash.name = "edit-outline"
        dash.fillColor = nil
        dash.strokeColor = accent.withAlphaComponent(0.8).cgColor
        dash.lineWidth = 1
        dash.lineDashPattern = [4, 3]
        tv.layer.addSublayer(dash)
        tv.delegate = textDelegate
        tv.autocorrectionType = .default
        tv.smartQuotesType = .no
        // the iPad's own B / I / U (in the menu over selected words) style just those words
        tv.allowsEditingTextAttributes = true
        let d = o.data
        if d["variant"] as? String == "checklist" {
            tv.text = ((d["items"] as? [[String: Any]]) ?? []).map { $0["text"] as? String ?? "" }.joined(separator: "\n")
        } else {
            tv.text = d["text"] as? String ?? ""
        }
        view.addSubview(tv)
        textView = tv
        let ink = LiveInk(host: self, textView: tv, box: o)
        liveInk = ink
        tv.ink = ink
        if let e = typedEdit, e.boxId == id { ink.showOld(e.old.filter { $0.ownerId == o.ownerId }) }
        styleTextView()
        positionTextView()
        tv.becomeFirstResponder()
        if EditorViewController.symbolsOpen { showSymbols() }
        typedSelectionMoved() // the bar shows "Whole box" / "Selection"
    }

    func styleTextView() {
        guard let tv = textView, let id = editingText, let o = model.objects[id] else { return }
        let d = o.data
        let fill = d["fill"] as? String ?? ""
        let variant = d["variant"] as? String ?? "text"
        let bg = variant == "sticky" ? (fill.isEmpty ? "#ffe680" : fill) : variant == "callout" ? (fill.isEmpty ? "#e6f0ff" : fill) : fill
        tv.backgroundColor = bg.isEmpty ? .clear : parseColor(bg)
        let hex = d["color"] as? String ?? "#1d1d1f"
        tv.textColor = textColorMap(hex)
        tv.tintColor = accent
        switch d["align"] as? String {
        case "center": tv.textAlignment = .center
        case "right": tv.textAlignment = .right
        default: tv.textAlignment = .left
        }
        positionTextView()
    }

    func positionTextView() {
        guard let tv = textView, let id = editingText, let o = model.objects[id], pageViews.contains(where: { $0.page.ownerId == o.ownerId }) else { return }
        let d = o.data
        let z = CGFloat(zoom)
        let variant = d["variant"] as? String ?? "text"
        let pad = CGFloat(EditorViewController.textPad[variant] ?? 4) * z
        tv.textContainerInset = UIEdgeInsets(top: pad, left: pad, bottom: pad, right: pad)
        tv.textContainer.lineFragmentPadding = 0
        // the same line spacing as the drawn text, so nothing jumps when typing starts or ends; parts keep
        // their own bold / colour / size
        rebuildTypedText()
        frameTextView()
        liveInk?.sync()
    }

    /// the text view over its box, as tall as its words (or their ink) need
    func frameTextView() {
        guard let tv = textView, let id = editingText, let o = model.objects[id], let page = pageViews.first(where: { $0.page.ownerId == o.ownerId }) else { return }
        let r = page.convert(CGRect(x: o.x, y: o.y, width: o.width, height: o.height), to: view)
        let fit = tv.sizeThatFits(CGSize(width: r.width, height: .greatestFiniteMagnitude))
        tv.frame = CGRect(x: r.minX, y: r.minY, width: r.width, height: max(r.height, fit.height, CGFloat((liveInk?.height ?? 0) * zoom)))
        if let dash = tv.layer.sublayers?.first(where: { $0.name == "edit-outline" }) as? CAShapeLayer {
            dash.frame = tv.bounds
            dash.path = UIBezierPath(roundedRect: tv.bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 4).cgPath
        }
    }

    /// store the typed text (an empty new box is removed)
    func endTextEditing() {
        guard let tv = textView, let id = editingText else { return }
        let styles = currentTextStyles()
        hideSymbols()
        let ink = liveInk
        ink?.finish()
        liveInk = nil
        textView = nil
        editingText = nil
        textBuilt = nil
        textBarSig = nil
        if tool == .text { DispatchQueue.main.async { [weak self] in self?.rebuildTools() } }
        tv.resignFirstResponder()
        tv.removeFromSuperview()
        becomeFirstResponder() // keyboard shortcuts again
        pageViews.forEach { if $0.hideId == id { $0.hideId = nil } }
        guard let o = model.objects[id] else {
            // (the box went away under the words: the ink they came from is back)
            if let e = typedEdit, e.boxId == id { model.closeWords(); typedEdit = nil; giveBackTool(e) }
            return
        }
        pageViews.first { $0.page.ownerId == o.ownerId }?.layer(for: id)?.isHidden = false
        let text = tv.text ?? ""
        if typedEdit?.boxId == id { endTypedInk(o, text: text, styles: styles, ink: ink); return }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.commit([(id, nil)])
            return
        }
        let n = typed(o, text: text, styles: styles)
        model.commit([(id, n)])
        // My handwriting on: the box becomes ink in the person's own hand
        if handwritingId != nil { handwriteTextBox(n, ink: ink) }
    }

    /// the box with these words in it
    private func typed(_ o: EdObject, text: String, styles: [CharStyle]) -> EdObject {
        let variant = o.data["variant"] as? String ?? "text"
        var n = o.updatingData { d in
            if variant == "checklist" {
                let old = (d["items"] as? [[String: Any]]) ?? []
                d["items"] = EditorViewController.checklist(text.components(separatedBy: "\n"), from: old)
            } else {
                d["text"] = text
                let sp = RichText.spans(styles, base: RichText.base(d))
                d["spans"] = sp.isEmpty ? nil : sp
            }
        }
        // exactly as tall as the text drawn here needs
        n.height = TextDraw.fitHeight(n)
        return n
    }

    /// a checklist's lines after typing: each keeps its own tick (they went by place, so taking out the first line
    /// moved every tick below it to the wrong one)
    static func checklist(_ lines: [String], from old: [[String: Any]]) -> [[String: Any]] {
        let was: [String] = old.map { $0["text"] as? String ?? "" }
        // lines that read the same are the same line (the longest run of them, in order)
        let n = lines.count, m = was.count
        var len = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                len[i][j] = lines[i] == was[j] ? len[i + 1][j + 1] + 1 : max(len[i + 1][j], len[i][j + 1])
            }
        }
        var from = [Int?](repeating: nil, count: n)
        var i = 0, j = 0, gapI = 0, gapJ = 0
        // between two of them: as many lines as before were only reworded, so each keeps its tick
        func reworded(_ toI: Int, _ toJ: Int) {
            if toI - gapI == toJ - gapJ { for k in 0..<(toI - gapI) { from[gapI + k] = gapJ + k } }
        }
        while i < n, j < m {
            if lines[i] == was[j] {
                reworded(i, j)
                from[i] = j
                i += 1
                j += 1
                gapI = i
                gapJ = j
            } else if len[i + 1][j] >= len[i][j + 1] { i += 1 } else { j += 1 }
        }
        reworded(n, m)
        var out: [[String: Any]] = []
        for (k, line) in lines.enumerated() {
            let item: [String: Any] = from[k].map { old[$0] } ?? [:]
            out.append(["id": item["id"] as? String ?? newId(), "text": line, "done": item["done"] as? Bool ?? false])
        }
        return out
    }

    /// text tool options: kind, font, size, colour, bold / italic, alignment (also change the text being edited)
    func setTextOpt(_ key: String, _ value: Any) {
        // words selected while typing: only they change
        if styleSelectedText(key, value) { return }
        config.text[key] = value
        // text boxes selected (not being typed in), also ones made from handwriting: they change too
        if editingText == nil {
            let boxes = selection.compactMap { model.objects[$0] }.filter { $0.type == "text" && !$0.locked }
            if !boxes.isEmpty {
                model.commit(boxes.map { o -> (String, EdObject?) in
                    var n = o.updatingData { $0[key] = value }
                    n.height = TextDraw.fitHeight(n)
                    return (n.id, n)
                })
                drawSelection()
            }
            restyleSelectedInk(key, value)
        }
        if let id = editingText, let o = model.objects[id] {
            if typedEdit?.boxId == id { model.swapQuietly(put: [o.updatingData { $0[key] = value }], del: []) } else {
                model.live([(id, o.updatingData { $0[key] = value })])
                model.endGesture()
            }
            styleTextView()
        }
        rebuildTools()
    }

    // MARK: shapes & connectors

    var holdTimer: Timer?
    var shapeDrag: (page: PageView, start: CGPoint, cur: CGPoint)?
    var connectFrom: String?

    /// hold the Pencil still at the end of a stroke for about half a second → a clean shape
    func restartHold() {
        holdTimer?.invalidate()
        // (in the common run-loop modes: while a touch is being tracked the default mode doesn't run, and the
        // timer only fired after the Pencil lifted — holding still never made the shape)
        let t = Timer(timeInterval: 0.55, repeats: false) { [weak self] _ in self?.recognizeHeld() }
        RunLoop.main.add(t, forMode: .common)
        holdTimer = t
    }

    /// corners, edge middles and centres of shapes on a page (line ends snap to them)
    func anchors(_ owner: String) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        for o in model.on(owner) where o.type == "shape" {
            let d = o.data
            let k = d["kind"] as? String ?? ""
            if ["line", "arrow", "polygon"].contains(k), let pts = (d["points"] as? [Any])?.map({ num($0) }), o.rotation == 0 {
                var i = 0
                // (a wave offers its two ends, not every point along it)
                let step: Int = d["curve"] as? Bool == true ? max(2, pts.count - 2) : 2
                while i + 1 < pts.count { out.append((o.x + pts[i], o.y + pts[i + 1])); i += step }
                continue
            }
            let b = o.pageBounds
            let xs = [Double(b.minX), Double(b.midX), Double(b.maxX)], ys = [Double(b.minY), Double(b.midY), Double(b.maxY)]
            if k == "ellipse" { out += [(xs[1], ys[0]), (xs[2], ys[1]), (xs[1], ys[2]), (xs[0], ys[1]), (xs[1], ys[1])] } else { for x in xs { for y in ys { out.append((x, y)) } } }
        }
        return out
    }

    func recognizeHeld() {
        guard var l = live, l.shape == nil, var rec = Recognize.shape(l.raw) else { return }
        if case .line(let p) = rec {
            let a = anchors(l.page.page.ownerId), tol = 16 / zoom
            let s1 = Recognize.snap(p[0], p[1], anchors: a, tol: tol), s2 = Recognize.snap(p[2], p[3], anchors: a, tol: tol)
            rec = .line([s1.0, s1.1, s2.0, s2.1])
        }
        l.shape = rec
        l.shapeBase = rec
        if l.raw.count >= 3 { l.grab = CGPoint(x: l.raw[l.raw.count - 3], y: l.raw[l.raw.count - 2]) }
        live = l
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ll = l.page.liveLayer
        if l.tool == .pencil {
            // the Pencil keeps its grain: the shape is shown as a pencil line along it
            CATransaction.commit()
            showPencilShape(l, rec, turn: 0)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            return
        }
        l.page.endLivePencil() // the recognised shape replaces the live preview
        ll.path = EditorViewController.shapePath(rec, radius: num(config.shape["radius"], 6))
        ll.fillColor = nil
        ll.strokeColor = parseColor(l.color).cgColor
        ll.lineWidth = CGFloat(max(1, l.size))
        ll.lineCap = l.tool == .highlighter ? .butt : .round
        ll.lineJoin = .round
        CATransaction.commit()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// the middle of a recognised shape (what it grows and turns about)
    static func shapeCenter(_ r: RecognizedShape) -> CGPoint {
        switch r {
        case .line(let p), .polygon(let p):
            let xs = stride(from: 0, to: p.count, by: 2).map { p[$0] }, ys = stride(from: 1, to: p.count, by: 2).map { p[$0] }
            return CGPoint(x: ((xs.min() ?? 0) + (xs.max() ?? 0)) / 2, y: ((ys.min() ?? 0) + (ys.max() ?? 0)) / 2)
        case .rect(let x, let y, let w, let h), .ellipse(let x, let y, let w, let h): return CGPoint(x: x + w / 2, y: y + h / 2)
        }
    }

    /// the Pencil moved after the shape snapped (still touching): adjust it
    func adjustHeldShape(_ q: CGPoint) {
        guard var l = live, let base = l.shapeBase else { return }
        var rec = base
        var turn = 0.0
        if case .line(let p) = base {
            // the start stays; the end follows the Pencil (snapping to shapes' corners and middles)
            let a = anchors(l.page.page.ownerId), tol = 16 / zoom
            let e = Recognize.snap(Double(q.x), Double(q.y), anchors: a, tol: tol)
            rec = .line([p[0], p[1], e.0, e.1])
        } else {
            let c = EditorViewController.shapeCenter(base)
            let v0 = CGPoint(x: l.grab.x - c.x, y: l.grab.y - c.y), v1 = CGPoint(x: q.x - c.x, y: q.y - c.y)
            let d0 = hypot(v0.x, v0.y), d1 = hypot(v1.x, v1.y)
            guard d0 * CGFloat(zoom) > 8 else { return } // the Pencil sat on the middle: nothing to measure from
            let k = Double(max(0.1, d1 / d0))
            turn = Double(atan2(v1.y, v1.x) - atan2(v0.y, v0.x))
            let cx = Double(c.x), cy = Double(c.y)
            switch base {
            case .rect(let x, let y, let w, let h): rec = .rect(cx + (x - cx) * k, cy + (y - cy) * k, w * k, h * k)
            case .ellipse(let x, let y, let w, let h): rec = .ellipse(cx + (x - cx) * k, cy + (y - cy) * k, w * k, h * k)
            case .polygon(let p):
                // corners turned here (a polygon keeps its points, no separate turn)
                let co = cos(turn), si = sin(turn)
                var out: [Double] = []
                var i = 0
                while i + 1 < p.count {
                    let dx = (p[i] - cx) * k, dy = (p[i + 1] - cy) * k
                    out += [cx + dx * co - dy * si, cy + dx * si + dy * co]
                    i += 2
                }
                rec = .polygon(out)
                turn = 0
            case .line: break
            }
        }
        l.shape = rec
        l.turn = turn
        live = l
        if l.tool == .pencil { showPencilShape(l, rec, turn: turn); return }
        var path = EditorViewController.shapePath(rec, radius: num(config.shape["radius"], 6))
        if turn != 0 {
            let c = EditorViewController.shapeCenter(rec)
            var t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: CGFloat(turn)).translatedBy(x: -c.x, y: -c.y)
            path = path.copy(using: &t) ?? path
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.page.liveLayer.path = path
        CATransaction.commit()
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
    /// points (x, y, pressure) along a recognised shape, turned about its middle: how a Pencil-tool shape is drawn
    func pencilShapePoints(_ r: RecognizedShape, turn: Double, pressure: Double) -> [Double] {
        var pts: [CGPoint] = []
        let step = max(1.5, 3 / zoom)
        func seg(_ a: CGPoint, _ b: CGPoint) {
            let n = max(1, Int(hypot(b.x - a.x, b.y - a.y) / step))
            for i in 0..<n { let t = CGFloat(i) / CGFloat(n); pts.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)) }
        }
        switch r {
        case .line(let p):
            seg(CGPoint(x: p[0], y: p[1]), CGPoint(x: p[2], y: p[3])); pts.append(CGPoint(x: p[2], y: p[3]))
        case .polygon(let p):
            let c = stride(from: 0, to: p.count - 1, by: 2).map { CGPoint(x: p[$0], y: p[$0 + 1]) }
            for i in c.indices { seg(c[i], c[(i + 1) % c.count]) }
            if let f = c.first { pts.append(f) }
        case .rect(let x, let y, let w, let h):
            let c = [CGPoint(x: x, y: y), CGPoint(x: x + w, y: y), CGPoint(x: x + w, y: y + h), CGPoint(x: x, y: y + h)]
            for i in 0..<4 { seg(c[i], c[(i + 1) % 4]) }
            pts.append(c[0])
        case .ellipse(let x, let y, let w, let h):
            let n = max(24, Int(Double.pi * (w + h) / 2 / Double(step)))
            for i in 0...n { let a = 2 * Double.pi * Double(i) / Double(n); pts.append(CGPoint(x: x + w / 2 + cos(a) * w / 2, y: y + h / 2 + sin(a) * h / 2)) }
        }
        if turn != 0 {
            let c = EditorViewController.shapeCenter(r)
            let t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: CGFloat(turn)).translatedBy(x: -c.x, y: -c.y)
            pts = pts.map { $0.applying(t) }
        }
        return pts.flatMap { [Double($0.x), Double($0.y), pressure] }
    }

    /// the pressure the stroke was drawn with (so the snapped shape is as dark as the line was)
    private func heldPressure(_ l: Live) -> Double {
        var s = 0.0, n = 0, i = 2
        while i < l.raw.count { s += l.raw[i]; n += 1; i += 3 }
        return n > 0 ? s / Double(n) : 0.5
    }

    /// the held shape drawn live as a pencil line
    func showPencilShape(_ l: Live, _ r: RecognizedShape, turn: Double) {
        let pts = pencilShapePoints(r, turn: turn, pressure: heldPressure(l))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.page.liveLayer.path = nil
        l.page.startLivePencil(Invert.show(l.color, config.invert), opacity: PageView.pencilOpacity(pts, pressure: true))
        l.page.updateLivePencilShade(pts, steady: 0, size: l.size)
        l.page.livePencilShape.path = Ink.path(Ink.outline(pts, tool: .pencil, size: l.size, pressure: true, complete: true))
        CATransaction.commit()
    }

    func commitRecognized(_ shp: RecognizedShape, _ l: Live, turn: Double = 0) {
        let owner = l.page.page.ownerId
        if l.tool == .pencil {
            // a Pencil-tool shape stays pencil: a pencil stroke along the shape, grain and all
            let pts = pencilShapePoints(shp, turn: turn, pressure: heldPressure(l))
            let o = EdObject.newStroke(ownerId: owner, z: model.nextZ(owner), abs: pts, tool: .pencil, color: l.color, size: l.size, pressure: true)
            model.commit([(o.id, o)])
            return
        }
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
        var rotation = 0.0
        if turn != 0 {
            // shapes turn about their own top-left corner: put that corner where turning about the middle took it
            let cx = geom.0 + geom.2 / 2, cy = geom.1 + geom.3 / 2
            let dx = geom.0 - cx, dy = geom.1 - cy
            geom.0 = cx + dx * cos(turn) - dy * sin(turn)
            geom.1 = cy + dx * sin(turn) + dy * cos(turn)
            rotation = turn * 180 / .pi
        }
        addShape(owner: owner, geom: geom, data: data, rotation: rotation)
    }

    func addShape(owner: String, geom: (Double, Double, Double, Double), data: [String: Any], rotation: Double = 0) {
        let now = isoNow()
        let d: [String: Any] = ["id": newId(), "ownerId": owner, "type": "shape", "x": geom.0, "y": geom.1, "width": geom.2, "height": geom.3,
                                "rotation": rotation, "z": model.nextZ(owner), "locked": false, "data": data, "createdAt": now, "updatedAt": now]
        if let o = EdObject(d) { model.commit([(o.id, o)]) }
    }

    // the shape tool: drag to draw a rectangle, ellipse, line or arrow
    func drawShapePreview() {
        guard let d = shapeDrag else { return }
        let kind = config.shape["kind"] as? String ?? "rect"
        if kind == "underline" { drawUnderlinePreview(d.page, from: d.start, to: d.cur); return }
        let r = CGRect(x: min(d.start.x, d.cur.x), y: min(d.start.y, d.cur.y), width: abs(d.cur.x - d.start.x), height: abs(d.cur.y - d.start.y))
        let p = CGMutablePath()
        switch kind {
        case "ellipse": p.addEllipse(in: r)
        case "line", "arrow": p.move(to: d.start); p.addLine(to: d.cur)
        case "washi": p.addPath(washiPreviewPath(from: d.start, to: d.cur))
        case "tape": p.addRoundedRect(in: r, cornerWidth: min(4, r.width / 2), cornerHeight: min(4, r.height / 2))
        case "rounded": let rad = min(r.width, r.height) * 0.25; p.addRoundedRect(in: r, cornerWidth: rad, cornerHeight: rad)
        case "triangle": p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath()
        case "star", "bubble":
            let pts = EditorViewController.shapePoints(kind, w: r.width, h: r.height)
            if pts.count >= 2 { p.move(to: CGPoint(x: r.minX + pts[0], y: r.minY + pts[1])); var i = 2; while i + 1 < pts.count { p.addLine(to: CGPoint(x: r.minX + pts[i], y: r.minY + pts[i + 1])); i += 2 }; p.closeSubpath() }
        default: let rad = min(CGFloat(num(config.shape["radius"], 6)), r.width / 2, r.height / 2); p.addRoundedRect(in: r, cornerWidth: rad, cornerHeight: rad)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ll = d.page.liveLayer
        ll.path = p
        ll.opacity = 1
        let fill = config.shape["fill"] as? String ?? ""
        ll.fillColor = fill.isEmpty || kind == "line" || kind == "arrow" ? nil : parseColor(fill).cgColor
        if kind == "tape" { ll.fillColor = parseColor(config.shape["stroke"] as? String ?? "#ff9f0a").cgColor }
        if kind == "washi" { ll.fillColor = parseColor(washiStyle.top.base).withAlphaComponent(0.8).cgColor }
        ll.strokeColor = parseColor(config.shape["stroke"] as? String ?? "#1d1d1f").cgColor
        ll.lineWidth = CGFloat(num(config.shape["strokeWidth"], 2))
        let lw = Double(ll.lineWidth)
        switch config.shape["lineStyle"] as? String {
        case "dashed": ll.lineDashPattern = [NSNumber(value: lw * 3), NSNumber(value: lw * 2.2)]; ll.lineCap = .butt
        case "dotted": ll.lineDashPattern = [0, NSNumber(value: lw * 2)]; ll.lineCap = .round
        default: ll.lineDashPattern = nil
        }
        CATransaction.commit()
    }

    func finishShapeDrag() {
        guard let d = shapeDrag else { return }
        shapeDrag = nil
        d.page.liveLayer.path = nil
        d.page.liveLayer.sublayers = nil
        d.page.liveLayer.lineDashPattern = nil
        d.page.liveLayer.lineCap = .butt
        let kind = config.shape["kind"] as? String ?? "rect"
        if kind == "underline" { addUnderline(page: d.page, from: d.start, to: d.cur); return }
        if kind == "washi" { addWashi(page: d.page, from: d.start, to: d.cur); return }
        let isLine = kind == "line" || kind == "arrow"
        var a = d.start, b = d.cur
        if hypot(b.x - a.x, b.y - a.y) * CGFloat(zoom) < 8 { b = CGPoint(x: a.x + 160, y: a.y + (isLine ? 0 : 110)) }
        if isLine && (config.shape["snap"] as? Bool ?? true) {
            let s1 = Recognize.snap(Double(a.x), Double(a.y), anchors: anchors(d.page.page.ownerId), tol: 16 / zoom)
            let s2 = Recognize.snap(Double(b.x), Double(b.y), anchors: anchors(d.page.page.ownerId), tol: 16 / zoom)
            a = CGPoint(x: s1.0, y: s1.1); b = CGPoint(x: s2.0, y: s2.1)
        }
        let x = Double(min(a.x, b.x)), y = Double(min(a.y, b.y))
        let w = max(2, Double(abs(b.x - a.x))), h = max(2, Double(abs(b.y - a.y)))
        var data: [String: Any] = ["kind": kind, "stroke": config.shape["stroke"] as? String ?? "#1d1d1f", "fill": isLine ? "" : (config.shape["fill"] as? String ?? ""), "strokeWidth": num(config.shape["strokeWidth"], 2)]
        if isLine { data["points"] = [Double(a.x) - x, Double(a.y) - y, Double(b.x) - x, Double(b.y) - y] }
        if kind == "arrow", let h = config.shape["heads"] as? String, h != "end" { data["heads"] = h }
        if kind == "rect" { data["radius"] = num(config.shape["radius"], 6) }
        // rounded: a rectangle with big corners · triangle: a closed three-point shape
        if kind == "rounded" { data["kind"] = "rect"; data["radius"] = (min(w, h) * 0.25).rounded() }
        if kind == "triangle" { data["kind"] = "polygon"; data["points"] = [w / 2, 0, w, h, 0, h] }
        if kind == "star" || kind == "bubble" { data["kind"] = "polygon"; data["points"] = EditorViewController.shapePoints(kind, w: CGFloat(w), h: CGFloat(h)).map { Double($0) } }
        applyLineStyle(&data)
        // study tape: covers in the chosen colour; tap it to peek, tap again to cover
        if kind == "tape" { data = ["kind": "tape", "stroke": "", "fill": config.shape["stroke"] as? String ?? "#ff9f0a", "strokeWidth": 0, "radius": 4, "revealed": false] }
        addShape(owner: d.page.page.ownerId, geom: (x, y, w, h), data: data)
        // Shapes › After drawing: back to the pen
        if kind != "tape", config.shape["after"] as? String == "pen" { setTool(.ink(config.penType)) }
    }

    /// study or washi tape under `p`: tap to peek (it turns to a dashed outline), tap again to cover — with any tool
    @discardableResult
    func toggleTape(_ page: PageView, _ p: CGPoint) -> Bool {
        guard let o = model.on(page.page.ownerId).reversed().first(where: { $0.type == "shape" && ["tape", "washi"].contains($0.data["kind"] as? String ?? "") && !$0.locked && CGRect(x: 0, y: 0, width: $0.width, height: $0.height).contains($0.local(p)) }) else { return false }
        var n = o
        n.setData("revealed", !(o.data["revealed"] as? Bool ?? false))
        n.touch()
        // (reading only: peeked at, not saved)
        if readingOnly { model.swapQuietly(put: [n], del: []) } else { model.commit([(o.id, n)]) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        return true
    }

    /// Settings › Writing & canvas › Around the pages: a colour for the light theme (#F6F6F6 unless changed)
    /// and one for the dark theme (dark as before unless changed), chosen separately
    static let deskPresetsLight: [(String, String)] = [("#F6F6F6", "Light grey"), ("#FFFFFF", "White"), ("#F3EFE6", "Warm paper"), ("#DBDBDB", "Grey"), ("#121217", "Dark")]
    static let deskPresetsDark: [(String, String)] = [("#121217", "Dark"), ("#000000", "Black"), ("#2A2A2E", "Charcoal"), ("#3A3A40", "Slate"), ("#F6F6F6", "Light grey")]
    static func desk(dark: Bool) -> String {
        UserDefaults.standard.string(forKey: dark ? "orbit-desk-dark" : "orbit-desk-light") ?? (dark ? "#121217" : "#F6F6F6")
    }
    static func setDesk(_ hex: String, dark: Bool) {
        UserDefaults.standard.set(hex, forKey: dark ? "orbit-desk-dark" : "orbit-desk-light")
        NotificationCenter.default.post(name: Notification.Name("orbit-desk"), object: nil)
    }
    /// the colour around the pages now (follows the theme)
    /// follows Orbit's own theme, not the iPad's (an iPad in dark mode can run Orbit light)
    var deskHex: String { EditorViewController.desk(dark: config.darkUI) }
    /// dark around the pages → the old look (no page shadow); light → a soft edge so white pages still show
    var deskLook: String { EditorViewController.isLight(parseColor(deskHex)) ? "light" : "dark" }

    // light ↔ dark theme while a notebook is open: the other colour
    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle { applyDesk() }
    }

    func pickDeskColour(dark: Bool) {
        let p = UIColorPickerViewController()
        p.selectedColor = parseColor(EditorViewController.desk(dark: dark))
        p.supportsAlpha = false
        p.title = dark ? "Around the pages · dark theme" : "Around the pages · light theme"
        let d = DeskColourDelegate(dark: dark)
        deskPickerDelegate = d
        p.delegate = d
        present(p, animated: true)
    }

    func applyDesk() {
        view.backgroundColor = parseColor(deskHex)
        // white pages on a white desk: a soft edge so each page still shows
        for p in pageViews {
            p.layer.shadowColor = UIColor.black.cgColor
            p.layer.shadowOpacity = self.deskLook == "dark" ? p.layer.shadowOpacity : 0.18
            p.layer.shadowRadius = self.deskLook == "dark" ? p.layer.shadowRadius : 6
            p.layer.shadowOffset = self.deskLook == "dark" ? p.layer.shadowOffset : CGSize(width: 0, height: 1)
        }
        view.setNeedsLayout()
    }

    /// a 5-point star, or a speech bubble with its tail at the bottom left, as polygon points in a w×h box
    static func shapePoints(_ kind: String, w: CGFloat, h: CGFloat) -> [CGFloat] {
        if kind == "star" {
            var out: [CGFloat] = []
            for i in 0..<10 {
                let a = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
                let rr: CGFloat = i % 2 == 0 ? 0.5 : 0.2
                out += [w / 2 + cos(a) * w * rr, h * 0.52 + sin(a) * h * rr * 1.04]
            }
            return out
        }
        // bubble: rounded box over the top 78%, a tail down at a quarter of the width
        let bh = h * 0.78, rr = min(w, bh) * 0.18
        var out: [CGFloat] = []
        func arc(_ cx: CGFloat, _ cy: CGFloat, _ from: CGFloat) {
            for k in 0...4 { let a = from + CGFloat(k) * (.pi / 2) / 4; out += [cx + cos(a) * rr, cy + sin(a) * rr] }
        }
        arc(rr, rr, .pi)                 // top left
        arc(w - rr, rr, -.pi / 2)        // top right
        arc(w - rr, bh - rr, 0)          // bottom right
        out += [w * 0.34, bh, w * 0.16, h, w * 0.2, bh]  // the tail
        arc(rr, bh - rr, .pi / 2)        // bottom left
        return out
    }

    func setAllTape(revealed: Bool) {
        guard pageViews.indices.contains(currentPage) else { return }
        let owner = pageViews[currentPage].page.ownerId
        let tapes = model.on(owner).filter { $0.type == "shape" && ["tape", "washi"].contains($0.data["kind"] as? String ?? "") && !$0.locked && ($0.data["revealed"] as? Bool ?? false) != revealed }
        guard !tapes.isEmpty else { showToast(revealed ? "Nothing covered on this page" : "Nothing to cover on this page"); return }
        model.commit(tapes.map { o in var n = o; n.setData("revealed", revealed); n.touch(); return (n.id, n) })
        showToast(revealed ? "Revealed \(tapes.count)" : "Covered \(tapes.count)")
    }

    func setShapeOpt(_ key: String, _ value: Any) {
        config.shape[key] = value
        rebuildTools()
    }

    // the connector tool: tap one item, then another
    func handleConnectorTap(_ page: PageView, _ p: CGPoint) {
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

    func markConnect(_ o: EdObject, _ page: PageView) {
        clearConnectMark()
        page.overlay.path = CGPath(roundedRect: o.pageBounds.insetBy(dx: -5, dy: -5), cornerWidth: 5, cornerHeight: 5, transform: nil)
        page.overlay.strokeColor = UIColor(red: 0.04, green: 0.52, blue: 1, alpha: 1).cgColor
        page.overlay.fillColor = UIColor(red: 0.04, green: 0.52, blue: 1, alpha: 0.08).cgColor
        page.overlay.lineWidth = 2 / CGFloat(zoom)
        page.overlay.lineDashPattern = nil
    }

    func clearConnectMark() {
        if selection.isEmpty { pageViews.forEach { if $0.loaded { $0.overlay.path = nil } } }
    }

    // MARK: web pickers (photos, stickers, cards, widgets)

    func requestPicker(_ kind: String) {
        endTextEditing()
        clearSelection()
        guard pageViews.indices.contains(currentPage) else { return }
        let page = pageViews[currentPage]
        let visible = scroll.convert(scroll.bounds, to: page).intersection(page.bounds)
        let c = visible.isNull ? CGPoint(x: page.bounds.midX, y: page.bounds.midY) : CGPoint(x: visible.midX, y: visible.midY)
        if EditorViewController.cardSizes[kind] != nil { openRefPicker(kind); return }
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

    var laserStay: Bool {
        get { config.laserMode == "stay" }
        set { config.laserMode = newValue ? "stay" : "fade" }
    }
    /// the trail: a few bands of segments, older = thinner and fainter (like the web's laser)
    let laserLayer = CALayer()
    var laserPts: [(CGPoint, CFTimeInterval, Int)] = []
    var laserStroke = 0
    var laserLink: CADisplayLink?
    var laserDown = false
    var laserLastUse: CFTimeInterval = 0
    static let laserMs: CFTimeInterval = 0.7
    static let laserStayMs: CFTimeInterval = 2.0
    static let laserRed = UIColor(red: 1, green: 45 / 255, blue: 85 / 255, alpha: 1)

    func laserAdd(_ touches: [UITouch], begin: Bool) {
        // Pointer: a soft arrow at the pen, no trail
        if laserPointer, let t = touches.last { movePointer(to: t.location(in: view)); return }
        if laserLook == "spotlight", let t = touches.last { moveSpotlight(to: t.location(in: view)); return }
        if laserLayer.superlayer == nil {
            laserLayer.frame = view.bounds
            view.layer.insertSublayer(laserLayer, below: topBar.layer)
        }
        laserLayer.frame = view.bounds
        let now = CACurrentMediaTime()
        if begin { laserStroke += 1 }
        laserDown = true
        laserLastUse = now
        // screen points, so the trail stays put while pages scroll
        for t in touches { laserPts.append((t.location(in: view), now, laserStroke)) }
        if laserLink == nil {
            let l = CADisplayLink(target: self, selector: #selector(laserTick))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            l.add(to: .main, forMode: .common)
            laserLink = l
        }
    }

    func laserLift() {
        laserDown = false
        laserLastUse = CACurrentMediaTime()
        if laserPointer { fadePointer() }
        if laserLook == "spotlight" { fadeSpotlight() }
    }

    @objc func laserTick() {
        let now = CACurrentMediaTime()
        var fadeAll = 1.0
        let trail = laserTrail
        var ageOf: (CFTimeInterval) -> Double = { (now - $0) / trail }
        if laserStay {
            // "Stay": everything remains while you keep using the Pencil, then fades out together
            let idle = laserDown ? 0 : now - laserLastUse
            fadeAll = idle <= EditorViewController.laserStayMs ? 1 : max(0, 1 - (idle - EditorViewController.laserStayMs) / 0.45)
            if fadeAll <= 0 { laserPts.removeAll() }
            ageOf = { _ in 0 }
        } else {
            laserPts.removeAll { now - $0.1 >= trail }
        }
        let colour = parseColor(laserColour), grow = CGFloat(laserSize)
        // 8 bands by strength: each band one path with its width / opacity / glow
        let bands = 8
        var paths = (0..<bands).map { _ in CGMutablePath() }
        if laserPts.count > 1 {
            for i in 1..<laserPts.count {
                let a = laserPts[i - 1], b = laserPts[i]
                if a.2 != b.2 { continue } // separate Pencil strokes aren't joined
                let strength = max(0, 1 - ageOf(b.1)) * fadeAll
                guard strength > 0 else { continue }
                let k = min(bands - 1, Int(strength * Double(bands)))
                paths[k].move(to: a.0)
                paths[k].addLine(to: b.0)
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let subs = laserLayer.sublayers ?? []
        for k in 0..<bands {
            let l: CAShapeLayer
            if k < subs.count, let x = subs[k] as? CAShapeLayer { l = x } else {
                l = CAShapeLayer()
                l.fillColor = nil
                l.strokeColor = EditorViewController.laserRed.cgColor
                l.lineCap = .round
                l.lineJoin = .round
                l.shadowColor = EditorViewController.laserRed.cgColor
                l.shadowOffset = .zero
                l.shadowOpacity = 0.9
                laserLayer.addSublayer(l)
            }
            let a = (Double(k) + 0.5) / Double(bands)
            l.frame = laserLayer.bounds
            l.path = paths[k]
            l.strokeColor = colour.cgColor
            l.shadowColor = colour.cgColor
            l.lineWidth = CGFloat(2 + 4 * a) * grow
            l.opacity = Float(a)
            l.shadowRadius = CGFloat(6 * a)
        }
        // the pointer's head while the Pencil is down
        let headIndex = bands
        let head: CAShapeLayer
        if headIndex < subs.count, let x = subs[headIndex] as? CAShapeLayer { head = x } else {
            head = CAShapeLayer()
            head.shadowColor = EditorViewController.laserRed.cgColor
            head.shadowOffset = .zero
            head.shadowRadius = 7
            head.shadowOpacity = 1
            laserLayer.addSublayer(head)
        }
        head.frame = laserLayer.bounds
        if laserDown, let h = laserPts.last {
            let p = CGMutablePath()
            p.addEllipse(in: CGRect(x: h.0.x - 4 * grow, y: h.0.y - 4 * grow, width: 8 * grow, height: 8 * grow))
            let halo = CGMutablePath()
            halo.addEllipse(in: CGRect(x: h.0.x - 9 * grow, y: h.0.y - 9 * grow, width: 18 * grow, height: 18 * grow))
            head.path = p
            head.fillColor = colour.cgColor
            head.shadowColor = colour.cgColor
            if head.sublayers?.first == nil { head.addSublayer(CAShapeLayer()) }
            (head.sublayers?.first as? CAShapeLayer)?.fillColor = colour.withAlphaComponent(0.35).cgColor
            (head.sublayers?.first as? CAShapeLayer)?.path = halo
        } else {
            head.path = nil
            (head.sublayers?.first as? CAShapeLayer)?.path = nil
        }
        CATransaction.commit()
        if laserPts.isEmpty && !laserDown {
            laserLink?.invalidate()
            laserLink = nil
            laserLayer.sublayers?.forEach { ($0 as? CAShapeLayer)?.path = nil }
        }
    }

    // MARK: voice recording & playback (the web app records and plays; ink fades in time)

    struct RecItem { let id: String; let title: String; let startedAt: Double; let durationMs: Double; var transcript = "" }
    var recording = false
    weak var fingerTap: UITapGestureRecognizer?
    weak var fingerHold: UILongPressGestureRecognizer?
    weak var fingerSelPan: UIPanGestureRecognizer?
    weak var recLabel: UILabel?
    var recordingStarted: Double = 0
    var recordings: [RecItem] = []
    var playback: (id: String, title: String, startedAt: Double, durationMs: Double, at: Double, playing: Bool)?
    var playbackRate = 1.0
    var playBar: UIView?
    var recTimer: Timer?

    func recordButton() -> UIButton {
        let b = toolButton(recording ? "stop.circle.fill" : "mic", recording ? "Stop recording" : "Record", active: recording, tint: recording ? .systemRed : nil) {}
        var items: [UIMenuElement] = [UIAction(title: recording ? "Stop recording" : "Start recording", image: UIImage(systemName: recording ? "stop.fill" : "record.circle"), attributes: recording ? .destructive : []) { [weak self] _ in
            guard let self = self else { return }
            self.onCommand?(["cmd": self.recording ? "record-stop" : "record-start"])
        }]
        if !recordings.isEmpty && !recording {
            // each recording: play it, or move it to the Recycle Bin (restore there within 30 days)
            items.append(UIMenu(title: "Recordings", options: .displayInline, children: recordings.prefix(12).map { r in
                UIMenu(title: r.title, subtitle: EditorViewController.time(r.durationMs) + (r.transcript == "working" ? " · writing out…" : ""), image: UIImage(systemName: "waveform"), children: [
                    UIAction(title: "Play", image: UIImage(systemName: "play.fill")) { [weak self] _ in self?.onCommand?(["cmd": "play", "id": r.id]) },
                    UIAction(title: r.transcript == "working" ? "Transcript (writing out…)" : "Transcript", image: UIImage(systemName: "text.quote")) { [weak self] _ in self?.onCommand?(["cmd": "transcript", "id": r.id]) },
                    UIAction(title: "Move to Recycle Bin", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.onCommand?(["cmd": "recording-delete", "id": r.id]) },
                ])
            }))
        }
        if recording {
            // recording: one tap stops (no menu — the old menu was rebuilt every second and vanished
            // before you could press Stop)
            b.addAction(UIAction { [weak self] _ in self?.onCommand?(["cmd": "record-stop"]) }, for: .touchUpInside)
        } else {
            b.menu = UIMenu(children: items)
            b.showsMenuAsPrimaryAction = true
        }
        if recording {
            let label = UILabel()
            recLabel = label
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

    func applyRecording(_ d: [String: Any]) {
        if let r = d["recording"] as? [String: Any] {
            recording = r["status"] as? String == "recording"
            recordingStarted = num(r["startedAt"], Date().timeIntervalSince1970 * 1000)
            recTimer?.invalidate()
            // only the clock under the button ticks; the toolbar isn't rebuilt every second
            if recording {
                recTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                    guard let self = self else { return }
                    let so = Date().timeIntervalSince1970 * 1000 - self.recordingStarted
                    self.recLabel?.text = EditorViewController.time(so)
                    if !SamutPlan.full {
                        let left = SamutPlan.minutes * 60 - Int(so / 1000)
                        if left == 120 { self.showToast("2 minutes of recording left") }
                        // (saved, then why it stopped)
                        if left <= 0 { self.recTimer?.invalidate(); self.onCommand?(["cmd": "record-stop"]); SamutPlan.show(.recording) }
                    }
                }
            }
            rebuildTools()
        }
        if let list = d["recordings"] as? [[String: Any]] {
            recordings = list.map { RecItem(id: $0["id"] as? String ?? "", title: $0["title"] as? String ?? "Recording", startedAt: num($0["startedAt"]), durationMs: num($0["durationMs"]), transcript: $0["transcript"] as? String ?? "") }
            rebuildTools()
        }
        if let t = d["transcript"] as? [String: Any] { showTranscript(t) }
        if d.keys.contains("playback") {
            if let p = d["playback"] as? [String: Any] {
                playback = (p["id"] as? String ?? "", p["title"] as? String ?? "", num(p["startedAt"]), num(p["durationMs"]), num(p["at"]), p["playing"] as? Bool ?? false)
                playbackRate = num(p["rate"], 1)
            } else {
                playback = nil
            }
            showPlayBar()
            dimForPlayback()
        }
    }

    /// ink written later in the recording than the playback position is faded (like the classic editor)
    func dimForPlayback() {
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

    /// during playback, a tap on ink written in that recording jumps the audio there (a moment before)
    func playbackTap(_ g: UITapGestureRecognizer) -> Bool {
        guard let pb = playback else { return false }
        let cp = g.location(in: content)
        guard let page = pageViews.first(where: { $0.frame.contains(cp) }) else { return false }
        let p = g.location(in: page)
        let r = 10 / zoom
        let hit = model.on(page.page.ownerId)
            .filter { $0.createdMs >= pb.startedAt && $0.createdMs <= pb.startedAt + pb.durationMs }
            .sorted { $0.z > $1.z }
            .first { $0.isStroke ? $0.hit(p, r: r) : $0.pageBounds.insetBy(dx: -CGFloat(r), dy: -CGFloat(r)).contains(p) }
        guard let o = hit else { return false }
        onCommand?(["cmd": "seek", "ms": max(0, o.createdMs - pb.startedAt - 1500), "play": true])
        return true
    }

    func showPlayBar() {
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
            let slider = UISlider(); slider.tag = 2; slider.accessibilityLabel = "Where the recording is"
            slider.addAction(UIAction { [weak self, weak slider] _ in
                guard let self = self, let s = slider, let p = self.playback else { return }
                self.onCommand?(["cmd": "seek", "ms": Double(s.value) * p.durationMs])
            }, for: .valueChanged)
            let label = UILabel(); label.tag = 3; label.textColor = .white; label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            let close = UIButton(type: .system); close.setImage(UIImage(systemName: "xmark"), for: .normal); close.tintColor = .white
            close.accessibilityLabel = "Close the player"
            close.addAction(UIAction { [weak self] _ in self?.onCommand?(["cmd": "stop-playback"]) }, for: .touchUpInside)
            // playback speed: 1× → 1.5× → 2× → 0.75×
            let speed = UIButton(type: .system); speed.tag = 4; speed.tintColor = .white
            speed.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
            speed.accessibilityLabel = "Playback speed"
            speed.addAction(UIAction { [weak self] _ in
                guard let self = self else { return }
                let r = self.playbackRate
                self.onCommand?(["cmd": "rate", "rate": r == 1 ? 1.5 : r == 1.5 ? 2 : r == 2 ? 0.75 : 1])
            }, for: .touchUpInside)
            let row = UIStackView(arrangedSubviews: [play, slider, label, speed, close])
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
        let w: CGFloat = 540
        bar.frame = CGRect(x: (view.bounds.width - w) / 2, y: view.bounds.height - view.safeAreaInsets.bottom - 70, width: w, height: 52)
        let rateText = playbackRate == floor(playbackRate) ? "\(Int(playbackRate))×" : "\(playbackRate)×"
        (bar.contentView.viewWithTag(4) as? UIButton)?.setTitle(rateText, for: .normal)
        (bar.contentView.viewWithTag(1) as? UIButton)?.setImage(UIImage(systemName: p.playing ? "pause.fill" : "play.fill"), for: .normal)
        bar.contentView.viewWithTag(1)?.accessibilityLabel = p.playing ? "Pause" : "Play"
        if let s = bar.contentView.viewWithTag(2) as? UISlider, !s.isTracking { s.value = Float(p.durationMs > 0 ? p.at / p.durationMs : 0) }
        (bar.contentView.viewWithTag(3) as? UILabel)?.text = "\(EditorViewController.time(p.at)) / \(EditorViewController.time(p.durationMs))"
    }

    // MARK: page options & search

    func pageCommand(_ cmd: String, _ extra: [String: Any] = [:]) {
        guard config.pages.indices.contains(currentPage) else { return }
        model.flush()
        var c = extra
        c["cmd"] = cmd
        c["pageId"] = config.pages[currentPage].id
        onCommand?(c)
    }

    /// a command about the current page (without the page-command extras)
    func pageCommandRaw(_ cmd: String) {
        guard config.pages.indices.contains(currentPage) else { return }
        model.flush()
        onCommand?(["cmd": cmd, "pageId": config.pages[currentPage].id])
    }

    func updatePageMenu() {
        let i = currentPage
        let flagged = config.pages.indices.contains(i) && config.pages[i].flagged
        // split view: zoom and search live in here (their header pills are folded away)
        let compactItems: [UIMenuElement] = compactWidth ? [UIMenu(title: "Page \(i + 1) of \(pageViews.count)", options: .displayInline, children: [
            UIAction(title: "Previous page", image: UIImage(systemName: "chevron.left"), attributes: i > 0 ? [] : .disabled) { [weak self] _ in self?.prevPage() },
            UIAction(title: "Next page", image: UIImage(systemName: "chevron.right"), attributes: i < pageViews.count - 1 ? [] : .disabled) { [weak self] _ in self?.nextPage() },
            UIAction(title: "Go to page…", image: UIImage(systemName: "number")) { [weak self] _ in self?.askPage() },
        ]), UIMenu(options: .displayInline, children: [
            UIAction(title: "Search", image: UIImage(systemName: "magnifyingglass")) { [weak self] _ in self?.openSearch() },
            UIAction(title: "Zoom in", image: UIImage(systemName: "plus.magnifyingglass")) { [weak self] _ in self?.zoomIn() },
            UIAction(title: "Zoom out", image: UIImage(systemName: "minus.magnifyingglass")) { [weak self] _ in self?.zoomOut() },
            UIAction(title: "Fit page", image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")) { [weak self] _ in self?.zoomFit() },
        ])] : []
        // status first: saved or saving (read when the menu opens)
        let status = UIDeferredMenuElement.uncached { [weak self] done in
            let ok = self?.chrome.isSaved ?? true
            done([UIAction(title: ok ? "All changes saved" : "Saving…", image: UIImage(systemName: ok ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath"), attributes: .disabled) { _ in }])
        }
        // reading only: what changes nothing
        if readingOnly {
            var acts: [UIMenuElement] = []
            if !config.board {
                acts.append(UIAction(title: "Export / Share…", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.openExport() })
                acts.append(UIAction(title: "Copy page", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
                    guard let self = self, self.config.pages.indices.contains(i) else { return }
                    self.onCommand?(["cmd": "pages-copy", "pageIds": [self.config.pages[i].id]])
                })
                acts.append(UIAction(title: "Present", image: UIImage(systemName: "play.rectangle")) { [weak self] _ in
                    guard let self = self else { return }
                    self.startPresenting(self.config.pages.map { $0.id }, annotations: true, background: true, start: i)
                })
                acts.append(quizMenu())
                acts.append(UIAction(title: "Invert colours", image: UIImage(systemName: "circle.lefthalf.filled"), state: config.invert ? .on : .off) { [weak self] _ in self?.toggleInvert() })
            }
            acts.append(UIAction(title: "Open in New Window", image: UIImage(systemName: "macwindow.badge.plus"), attributes: UIApplication.shared.supportsMultipleScenes ? [] : .disabled) { [weak self] _ in self?.onCommand?(["cmd": "new-window"]) })
            acts.append(UIAction(title: "Focus", image: UIImage(systemName: "timer")) { [weak self] _ in self?.openFocusPanel() })
            acts.append(UIAction(title: "Calculator", image: UIImage(systemName: "plus.forwardslash.minus")) { [weak self] _ in self?.toggleCalculator() })
            pageMenuButton.menu = UIMenu(title: config.board ? config.title : "Page \(i + 1)", children: compactItems + acts)
            return
        }
        // a whiteboard: no page commands
        if config.board {
            pageMenuButton.menu = UIMenu(title: config.title, children: [UIMenu(options: .displayInline, children: [status])] + compactItems + [
                UIAction(title: "Focus", image: UIImage(systemName: "timer")) { [weak self] _ in self?.openFocusPanel() },
                UIAction(title: "Calculator", image: UIImage(systemName: "plus.forwardslash.minus")) { [weak self] _ in self?.toggleCalculator() },
                SamutWalk.menu(from: self),
            ])
            return
        }
        pageMenuButton.menu = UIMenu(title: "Page \(i + 1)", children: [UIMenu(options: .displayInline, children: [status])] + compactItems + [
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Export / Share…", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.openExport() },
                UIAction(title: "Layers…", image: UIImage(systemName: "square.3.layers.3d")) { [weak self] _ in self?.openLayers() },
                UIMenu(title: "Around the pages", image: UIImage(systemName: "rectangle.inset.filled"), children: [false, true].map { dk in
                    UIMenu(title: dk ? "Dark theme" : "Light theme", children: (dk ? EditorViewController.deskPresetsDark : EditorViewController.deskPresetsLight).map { hex, t in
                        UIAction(title: t, image: UIImage(systemName: "square.fill")?.withTintColor(parseColor(hex), renderingMode: .alwaysOriginal), state: EditorViewController.desk(dark: dk).uppercased() == hex ? .on : .off) { _ in EditorViewController.setDesk(hex, dark: dk) }
                    } + [UIAction(title: "Custom colour…", image: UIImage(systemName: "paintpalette")) { [weak self] _ in self?.pickDeskColour(dark: dk) }])
                }),
                UIAction(title: "Open in New Window", image: UIImage(systemName: "macwindow.badge.plus"), attributes: UIApplication.shared.supportsMultipleScenes ? [] : .disabled) { [weak self] _ in self?.onCommand?(["cmd": "new-window"]) },
                UIAction(title: "Focus", image: UIImage(systemName: "timer")) { [weak self] _ in self?.openFocusPanel() },
                UIAction(title: "Calculator", image: UIImage(systemName: "plus.forwardslash.minus")) { [weak self] _ in self?.toggleCalculator() },
                SamutWalk.menu(from: self),
                UIAction(title: "Present", image: UIImage(systemName: "play.rectangle")) { [weak self] _ in
                    guard let self = self else { return }
                    self.model.flush()
                    self.startPresenting(self.config.pages.map { $0.id }, annotations: true, background: true, start: i)
                },
            ]),
            quizMenu(),
            UIAction(title: "Invert colours", image: UIImage(systemName: "circle.lefthalf.filled"), state: config.invert ? .on : .off) { [weak self] _ in self?.toggleInvert() },
            UIAction(title: "Add pages…", image: UIImage(systemName: "doc.badge.plus")) { [weak self] _ in self?.openAddPages() },
            // closes the notebook first, so nothing open can write over a restored version
            UIAction(title: "Version history…", image: UIImage(systemName: "clock.arrow.circlepath")) { [weak self] _ in self?.close("versions") },
            UIMenu(title: "Make a handout", image: UIImage(systemName: "text.below.photo"), children: [(1, "1 slide, lines below"), (2, "2 slides, lines beside"), (3, "3 slides, lines beside")].map { n, t in
                UIAction(title: t) { [weak self] _ in self?.makeHandout(n) }
            }),
            UIAction(title: "Copy page", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
                guard let self = self, self.config.pages.indices.contains(i) else { return }
                self.model.flush()
                self.onCommand?(["cmd": "pages-copy", "pageIds": [self.config.pages[i].id]])
            },
            UIAction(title: config.pageClip > 1 ? "Paste \(config.pageClip) pages after this one" : "Paste page after this one", image: UIImage(systemName: "doc.on.clipboard"), attributes: config.pageClip == 0 ? .disabled : []) { [weak self] _ in self?.pageCommandRaw("pages-paste") },
            UIAction(title: "Duplicate page", image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in self?.pageCommand("page-duplicate") },
            UIAction(title: "Rotate page", image: UIImage(systemName: "rotate.right")) { [weak self] _ in self?.pageCommand("page-rotate") },
            UIAction(title: flagged ? "Unflag page" : "Flag page", image: UIImage(systemName: flagged ? "flag.slash" : "flag")) { [weak self] _ in self?.pageCommand("page-flag") },
            UIAction(title: "Review this page later", image: UIImage(systemName: "brain.head.profile")) { [weak self] _ in self?.pageCommandRaw("review-page") },
            UIAction(title: "Flashcards from highlights", image: UIImage(systemName: "rectangle.on.rectangle.angled")) { [weak self] _ in self?.pageCommandRaw("cards-from-highlights") },
            UIAction(title: "Move page up", image: UIImage(systemName: "arrow.up"), attributes: i == 0 ? .disabled : []) { [weak self] _ in self?.pageCommand("page-move", ["to": i - 1]) },
            UIAction(title: "Move page down", image: UIImage(systemName: "arrow.down"), attributes: i >= config.pages.count - 1 ? .disabled : []) { [weak self] _ in self?.pageCommand("page-move", ["to": i + 1]) },
            UIAction(title: "Delete page", image: UIImage(systemName: "trash"), attributes: config.pages.count <= 1 ? [.disabled, .destructive] : .destructive) { [weak self] _ in self?.confirmDeletePage() },
        ])
    }

    /// the slides made smaller, with ruled lines for notes: a new notebook, opened when it's ready
    func makeHandout(_ per: Int) {
        model.flush()
        onCommand?(["cmd": "handout", "per": per])
    }

    /// ⋯ on a page thumbnail: what can be done to that page
    func pageMenu(for pageId: String) -> UIMenu {
        let cmd: (String, [String: Any]) -> Void = { [weak self] c, extra in
            guard let self = self else { return }
            self.model.flush()
            var d = extra
            d["cmd"] = c
            d["pageId"] = pageId
            self.onCommand?(d)
        }
        guard let i = config.pages.firstIndex(where: { $0.id == pageId }) else { return UIMenu(children: []) }
        let p = config.pages[i]
        if readingOnly {
            return UIMenu(title: "Page \(i + 1)", children: [
                UIAction(title: "Copy page", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in self?.onCommand?(["cmd": "pages-copy", "pageIds": [pageId]]) },
                UIAction(title: "Export page…", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.openExport(selected: [pageId]) },
            ])
        }
        let templates: [(String, String, String)] = [("blank", "Blank", "doc"), ("lined", "Lined", "line.3.horizontal"), ("dotted", "Dotted", "circle.grid.3x3"), ("grid", "Grid", "squareshape.split.3x3"), ("cornell", "Cornell", "rectangle.split.2x1")]
        let background = UIMenu(title: "Change template", image: UIImage(systemName: "doc.richtext"), children: templates.map { t in
            UIAction(title: t.1, image: UIImage(systemName: t.2), state: p.template == t.0 ? .on : .off) { _ in cmd("page-template", ["template": t.0]) }
        })
        return UIMenu(title: "Page \(i + 1)", children: [
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Copy page", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
                    self?.model.flush()
                    self?.onCommand?(["cmd": "pages-copy", "pageIds": [pageId]])
                },
                UIAction(title: "Duplicate", image: UIImage(systemName: "plus.square.on.square")) { _ in cmd("page-duplicate", [:]) },
                UIAction(title: "Rotate", image: UIImage(systemName: "rotate.right")) { _ in cmd("page-rotate", [:]) },
            ] + (p.kind == "pdf" ? [] : [background])),
            UIMenu(options: .displayInline, children: [
                UIAction(title: p.flagged ? "Unflag" : "Flag", image: UIImage(systemName: p.flagged ? "flag.slash" : "flag")) { _ in cmd("page-flag", [:]) },
                UIAction(title: "Review later", image: UIImage(systemName: "brain.head.profile")) { _ in cmd("review-page", [:]) },
                UIAction(title: "Export page…", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.openExport(selected: [pageId]) },
            ]),
            UIAction(title: "Delete page", image: UIImage(systemName: "trash"), attributes: config.pages.count <= 1 ? [.disabled, .destructive] : .destructive) { [weak self] _ in
                guard let self = self else { return }
                let n = self.model.on(p.ownerId).count
                let a = UIAlertController(title: "Remove page \(i + 1)?", message: (n > 0 ? "Its \(n) item\(n == 1 ? "" : "s") will be deleted. " : "") + "The original PDF file is not changed.", preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                a.addAction(UIAlertAction(title: "Remove page", style: .destructive) { _ in cmd("page-delete", [:]) })
                self.present(a, animated: true)
            },
        ])
    }

    func confirmDeletePage() {
        let n = config.pages.indices.contains(currentPage) ? model.on(config.pages[currentPage].ownerId).count : 0
        let a = UIAlertController(title: "Remove page \(currentPage + 1)?", message: (n > 0 ? "Its \(n) item\(n == 1 ? "" : "s") will be deleted. " : "") + "The original PDF file is not changed.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Remove page", style: .destructive) { [weak self] _ in self?.pageCommand("page-delete") })
        present(a, animated: true)
    }

    var searchHits: [(pageId: String, rects: [CGRect])] = []
    weak var searchPanel: SearchPanelController?

    // MARK: native pickers (photos, files) and the focus timer

    var focusState: FocusState?
    var focusTimer: Timer?

    func pickPhoto() {
        var c = PHPickerConfiguration(photoLibrary: .shared())
        c.filter = .images
        c.selectionLimit = 1
        let p = PHPickerViewController(configuration: c)
        p.delegate = self
        present(p, animated: true)
    }

    func pickImageFile() {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.image], asCopy: true)
        p.delegate = self
        present(p, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        if results.isEmpty { replaceTarget = nil }
        guard let item = results.first?.itemProvider, item.canLoadObject(ofClass: UIImage.self) else { return }
        item.loadObject(ofClass: UIImage.self) { [weak self] obj, _ in
            guard let img = obj as? UIImage else { return }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !self.finishReplace(img, name: (item.suggestedName ?? "Photo") + ".jpg") { self.sendImage(img, name: (item.suggestedName ?? "Photo") + ".jpg", cutOut: true) }
            }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first, let data = try? Data(contentsOf: url), let img = UIImage(data: data) else { return }
        if !finishReplace(img, name: url.lastPathComponent) { sendImage(img, name: url.lastPathComponent, cutOut: true) }
    }

    /// hand the picture to the web app to store (like the classic editor); it comes back as an item, selected
    func sendImage(_ img: UIImage, name: String, at point: CGPoint? = nil, on target: PageView? = nil, width: Double? = nil, cutOut: Bool = false, png: Data? = nil, originalFileId: String? = nil) {
        // the photo panel's "Remove background" switch: cut out first
        if cutOut, png == nil, Cutout.onAdd, Cutout.available { sendCutout(img, name: name, at: point, on: target); return }
        guard let page = target ?? (pageViews.indices.contains(currentPage) ? pageViews[currentPage] : nil) else { return }
        let visible = scroll.convert(scroll.bounds, to: page).intersection(page.bounds)
        let c = point ?? (visible.isNull ? CGPoint(x: page.bounds.midX, y: page.bounds.midY) : CGPoint(x: visible.midX, y: visible.midY))
        // big camera photos are scaled down (still sharp on the page)
        let maxSide: CGFloat = 2400
        let k = min(1, maxSide / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * k, height: img.size.height * k)
        let scaled = k < 1 ? UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) } : img
        guard let data = png ?? scaled.jpegData(compressionQuality: 0.88) else { return }
        var cmd: [String: Any] = ["cmd": "store-image", "data": data.base64EncodedString(), "name": name, "type": png == nil ? "image/jpeg" : "image/png",
                                  "ownerId": page.page.ownerId, "x": Double(c.x), "y": Double(c.y), "pageWidth": page.page.width]
        if let w = width { cmd["width"] = w }
        if let o = originalFileId { cmd["originalFileId"] = o } // (a cut-out remembers its original, for Fix cut-out)
        onCommand?(cmd)
    }

    func applyFocus(_ d: [String: Any]) {
        focusInfo = d
        focusPanel?.update()
        updateFocusPill()
        focusState = FocusState(label: d["label"] as? String ?? "Focus", mode: d["mode"] as? String ?? "focus", status: d["status"] as? String ?? "idle",
                                remainingMs: num(d["remainingMs"]), at: num(d["at"], Date().timeIntervalSince1970 * 1000), subtitle: d["subtitle"] as? String ?? "")
        redrawFocus()
        focusTimer?.invalidate()
        if focusState?.status == "running" {
            focusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.redrawFocus(); self?.updateFocusPill() }
        }
    }

    func redrawFocus() {
        for v in pageViews where v.loaded {
            v.focus = focusState
            if model.on(v.page.ownerId).contains(where: { $0.type == "focus" }) { v.render(model.on(v.page.ownerId), snaps: model.snaps) }
        }
    }

    // MARK: links & item images from the web app

    /// { snaps: { id: { png, x, y, w, h } }, links: { pageId: [{ x, y, w, h, url?, pageId? }] } }
    func applyExtras(_ d: [String: Any]) {
        applyRecording(d)
        applyHandwriting(d)
        if d["exported"] != nil || d["exportProgress"] != nil { exportSheet?.handle(d) }
        applyPictureExtras(d)
        if d["rendered"] != nil { presenter?.handle(d) }
        if let r = d["removed"] as? [String: Any], let token = r["token"] as? String {
            let n = Int(num(r["count"], 1))
            let step: String = model.pushCustom(undo: { [weak self] in self?.onCommand?(["cmd": "pages-restore", "token": token]) },
                                                redo: { [weak self] in self?.onCommand?(["cmd": "pages-redelete", "token": token]) })
            showToast(n == 1 ? "Page removed" : "\(n) pages removed", action: ("Undo", { [weak self] in self?.model.undoCustom(step) }))
        }
        if let n = d["pageClip"] as? Int {
            config.pageClip = n
            updatePageMenu()
            showToast("\(n == 1 ? "Page" : "\(n) pages") copied — paste \(n == 1 ? "it" : "them") here or in another document")
        }
        if let n = d["pasted"] as? Int { showToast(n == 1 ? "Page pasted" : "\(n) pages pasted") }
        if let r = d["remote"] as? [String: Any] {
            model.applyRemote(put: r["put"] as? [[String: Any]] ?? [], del: r["del"] as? [String] ?? [])
        }
        if let i = d["importing"] as? [String: Any] { showImporting(i) }
        if let t = d["title"] as? String, !t.isEmpty { showTitle(t) }
        if let list = d["pages"] as? [[String: Any]] {
            model.flush()
            config.pages = list.compactMap { EdPage($0, docId: config.docId) }
            model.applyRemote(put: d["objects"] as? [[String: Any]] ?? [], del: [])
            layoutPages()
            // a blank page made way for a file's: its pages may be wider
            if d["allNew"] as? Bool == true { view.setNeedsLayout(); view.layoutIfNeeded() }
            if let f = d["focus"] as? String, let i = config.pages.firstIndex(where: { $0.id == f }) { go(to: i, animated: false) }
            pageLabel.text = nil
            loadVisible()
            sidebar?.reload()
        }
        if let n = d["pdfNames"] as? [String: String] { sidebar?.contents.named(n) }
        if let sr = d["search"] as? [String: Any] { showSearchResults(sr) }
        if let sa = d["searchAll"] as? [String: Any] { searchPanel?.allResults(sa) }
        if let f = d["focus"] as? [String: Any] { applyFocus(f) }
        if let r = d["refs"] as? [String: Any], let list = r["items"] as? [[String: Any]] { refPicker?.setItems(list) }
        if let r = d["refCreated"] as? [String: Any], let k = r["kind"] as? String, let id = r["id"] as? String { placeRef(k, id) }
        if let added = d["added"] as? [[String: Any]], !added.isEmpty, let req = d["handwriting"] as? String {
            // handwriting: its answer comes next and makes it one step with what it replaces
            if HandwritingRequests.wants(req) { HandwritingRequests.arrived[req] = added } else { model.applyRemote(put: added, del: []) }
        } else if let added = d["added"] as? [[String: Any]], !added.isEmpty {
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
            OrbitTrail.note("item pictures from the web app: \(snaps.count)")
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var out: [String: (CGImage, CGRect)] = [:]
                var animated = Set<String>()
                for (id, s) in snaps {
                    guard let b64 = s["png"] as? String, let data = Data(base64Encoded: b64), let img = UIImage(data: data)?.cgImage else { continue }
                    out[id] = (img, CGRect(x: num(s["x"]), y: num(s["y"]), width: num(s["w"]), height: num(s["h"])))
                    if s["animated"] as? Bool == true { animated.insert(id) }
                }
                DispatchQueue.main.async { self?.model.setSnaps(out, animated: animated) }
            }
        }
    }

    @objc func tapped(_ g: UITapGestureRecognizer) {
        if textView != nil { endTextEditing(); return }
        if let t = textSelection { t.clear(); return }
        if playbackTap(g) { return }
        let cp = g.location(in: content)
        guard let page = pageViews.first(where: { $0.frame.contains(cp) }) else { return }
        let p = g.location(in: page)
        // a finger tap on the selection's red × deletes it, whatever the tool (with the text tool it used to
        // start typing in the box, or let it go)
        if selectionOwner == page.page.ownerId, selHit(p) == .remove { deleteSelection(); return }
        if let f = model.on(page.page.ownerId).reversed().first(where: { $0.type == "focus" && $0.pageBounds.contains(p) }) {
            _ = f
            onCommand?(["cmd": "focus-toggle"])
            return
        }
        if quizTap(page, p) { return }
        if toggleTape(page, p) { return }
        if !readingOnly, formTap(page, p) { return }
        if tool == .text { handleTextTap(page, p); return }
        if tool == .connector { handleConnectorTap(page, p); return }
        if readingOnly {
            // (a comment can still be read)
            if let c = model.on(page.page.ownerId).reversed().first(where: { $0.type == "comment" && $0.pageBounds.contains(p) }) { openComment(c); return }
        } else {
            if cardTap(page, p) { return }
            if fingerSelect(page, p) { return }
        }
        // links on items (topmost first), then the PDF's own links
        var target: (url: String?, pageId: String?)? = nil
        for o in model.on(page.page.ownerId).reversed() {
            guard let link = o.raw["link"] as? [String: Any], o.pageBounds.contains(p) else { continue }
            let url = link["url"] as? String, pid = link["pageId"] as? String
            if url != nil || pid != nil { target = (url, pid); break }
        }
        if target == nil, let hit = pdfLinks(page.page.id)?.first(where: { $0.rect.contains(p) }) { target = (hit.url, hit.pageId) }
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

}

final class TextBoxDelegate: NSObject, UITextViewDelegate {
    weak var host: EditorViewController?
    init(host: EditorViewController) { self.host = host }
    func textViewDidChangeSelection(_ tv: UITextView) {
        if host?.liveInk?.quiet == true { return }
        host?.typedSelectionMoved()
        host?.liveInk?.selectionMoved()
    }
    func textView(_ tv: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        // Return in a one-line PDF form field goes to the next field
        if let host = host, host.typeShifted(tv, at: range, text) { return false }
        if text == "\n", let host = host, host.formReturn() { return false }
        if text == "\n", let host = host, host.continueList(tv, at: range) { return false }
        return true
    }
    func textViewDidChange(_ tv: UITextView) {
        guard let host = host else { return }
        // (letters still being composed: shown, written when they're done)
        guard tv.markedTextRange == nil else { host.liveInk?.sync(); return }
        let sel = tv.selectedRange
        host.positionTextView()
        tv.selectedRange = sel
        host.keepCaretInView()
    }
}

extension EditorViewController {
    /// the line being typed stays above the keyboard
    func keepCaretInView() {
        if let tv = textView, let r = tv.selectedTextRange {
            let caret = tv.convert(tv.caretRect(for: r.end), to: scroll)
            scroll.scrollRectToVisible(caret.insetBy(dx: 0, dy: -60), animated: true)
        }
        liftCaret()
    }
}

extension EditorViewController {
    /// when the tools scroll, only whole buttons show (no half "+" at the end): the visible strip is trimmed to a
    /// whole number of buttons, the space left goes to the colours
    func fitToolsScroll() {
        let ts = chrome.toolsScroll
        let vertical = toolStack.axis == .vertical
        let along = vertical ? toolBar.bounds.height : toolBar.bounds.width
        // worked out again only when the toolbar's length changes
        if abs(chrome.toolsFitFor - along) < 0.5 { return }
        chrome.toolsFitFor = along
        chrome.toolsFit?.isActive = false
        chrome.toolsFit = nil
        toolBar.layoutIfNeeded()
        guard let first = toolStack.arrangedSubviews.first(where: { !$0.isHidden }) else { return }
        let pitch = (vertical ? first.frame.height : first.frame.width) + toolStack.spacing
        let full = vertical ? toolStack.frame.height : toolStack.frame.width
        let shown = vertical ? ts.bounds.height : ts.bounds.width
        guard pitch > 10, shown < full - 0.5 else { return } // everything shows
        let n = max(1, floor((shown + toolStack.spacing) / pitch))
        let w = n * pitch - toolStack.spacing
        guard shown - w > 0.5 else { return }
        let c = (vertical ? ts.heightAnchor : ts.widthAnchor).constraint(lessThanOrEqualToConstant: w)
        c.isActive = true
        chrome.toolsFit = c
        toolBar.layoutIfNeeded()
    }
}

extension EditorViewController {
    // the see-through toolbar looks at the page behind it again once scrolling stops
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { scrollSpeed = 0; loadVisible(); checkToolbarBackdrop(force: true) }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { scrollSpeed = 0; loadVisible(); checkToolbarBackdrop(force: true) } }

    /// one page's height on screen (with the gap below it)
    var pageStep: CGFloat {
        guard pageViews.indices.contains(currentPage) else { return scroll.bounds.height }
        return max(200, (pageViews[currentPage].frame.height + 16) * scroll.zoomScale)
    }

    /// flicks: one steady cap, 6 pages a second, both ways and the whole glide (speed changes mid-flick looked
    /// odd; racing through dozens of pages crashed Orbit)
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        let v = velocity.y * 1000 // points a second
        let most = pageStep * 6
        guard abs(v) > most * 0.8 else { return } // slower flicks: the iPad's own glide
        targetContentOffset.pointee = scroll.contentOffset
        startGlide(max(-most, min(most, v)))
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { stopGlide() }

    func startGlide(_ v: CGFloat) {
        stopGlide()
        glideSpeed = v
        glideLast = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(glideStep))
        link.add(to: .main, forMode: .common)
        glideLink = link
    }

    func stopGlide() {
        glideLink?.invalidate()
        glideLink = nil
    }

    @objc func glideStep() {
        let now = CACurrentMediaTime(), dt = CGFloat(min(0.05, now - glideLast))
        glideLast = now
        let minY = -scroll.adjustedContentInset.top
        let maxY = max(minY, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
        var y = scroll.contentOffset.y + glideSpeed * dt
        y = max(minY, min(maxY, y))
        glideSpeed *= pow(0.2, dt) // eases off (gone in about two seconds)
        scroll.contentOffset.y = y
        if abs(glideSpeed) < 25 || y == minY || y == maxY {
            stopGlide()
            scrollSpeed = 0
            loadVisible()
            checkToolbarBackdrop(force: true)
        }
    }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { checkToolbarBackdrop(force: true) }
}


/// the colour picker for "Around the pages": each pick is saved for its theme
final class DeskColourDelegate: NSObject, UIColorPickerViewControllerDelegate {
    let dark: Bool
    init(dark: Bool) { self.dark = dark }
    static func hex(_ c: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(round(max(0, min(1, r)) * 255)), Int(round(max(0, min(1, g)) * 255)), Int(round(max(0, min(1, b)) * 255)))
    }
    func colorPickerViewController(_ vc: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        EditorViewController.setDesk(DeskColourDelegate.hex(color), dark: dark)
    }
}
