import UIKit
import OrbitInk

/// The self-test's "press everything", in a notebook: every tool's options and its panel, the bars under a selection,
/// the panels and sheets, the calculator, and at last the header with its ⋯ menu. How it works: Shell/ShellPressTest.swift.
extension PressTest {
    /// the notebook's commands that are held back: the microphone, new windows, other notebooks, exports, and what deletes
    static let stoppedInEditor: Set<String> = [
        "record-start", "new-window", "handout", "export", "close-open-doc", "recording-delete", "page-delete", "pages-delete", "pages-redelete", "delete-sticker",
        "transcribe-again", "incoming", "giphy-key", "giphy-search",
    ]

    private static let notebook = "selftest-doc"
    private var ed: EditorViewController? { ShellNotebooks.openEditor() }

    /// opens the self-test's notebook (asked again when nothing came of it for a while)
    func askEditor() {
        guard Date().timeIntervalSince(editorAsked) > 9 else { return }
        editorAsked = Date()
        heardEditor = nil
        realSend?(["cmd": "openDoc", "id": PressTest.notebook])
    }

    /// listens to the notebook's commands too, and holds some back
    func hearEditor(_ e: EditorViewController) {
        guard heardEditor !== e else { return }
        heardEditor = e
        let real = e.onCommand
        e.onCommand = { [weak self] (cmd: [String: Any]) in
            let name = cmd["cmd"] as? String ?? ""
            if let me = self, !me.hear(name) { return }
            real?(cmd)
        }
        // (a picker of the web app's would close the notebook)
        e.onRequest = { [weak self] (req: [String: Any]) in
            self?.sent += 1
            SelfTest.log("press held back: picker \(req["kind"] as? String ?? "")")
        }
    }

    func leaveEditor() async {
        for _ in 0..<20 {
            guard let e = ed else { return }
            if e.presentedViewController != nil { e.dismiss(animated: false) } else { e.close("back") }
            await nap(0.5)
        }
    }

    // MARK: the places

    private func place(_ name: String, _ weight: Double, _ roots: @escaping (EditorViewController) -> [UIView]) -> PressPlace {
        let p = PressPlace("editor-" + name, weight: weight)
        p.isEditor = true
        p.slow = true
        p.roots = {
            guard let e = ShellNotebooks.openEditor() else { return [] }
            return roots(e)
        }
        return p
    }

    /// a tool: its options, and its own button (tapped again it opens its panel)
    private func tool(_ name: String, _ weight: Double, button: String, on: @escaping (EditorViewController) -> Bool, set: @escaping (EditorViewController) -> Void) -> PressPlace {
        let p = place(name, weight) { (e: EditorViewController) -> [UIView] in
            var out: [UIView] = [e.optionStack]
            if let b = e.toolStack.arrangedSubviews.first(where: { $0.accessibilityIdentifier == "tool:" + button }) { out.append(b) }
            return out
        }
        p.isHere = {
            guard let e = ShellNotebooks.openEditor() else { return false }
            return on(e)
        }
        p.bring = {
            guard let e = ShellNotebooks.openEditor() else { return }
            set(e)
        }
        return p
    }

    private func panel(_ name: String, _ weight: Double, over parent: PressPlace, kind: String, _ open: @escaping (EditorViewController) -> Void) -> PressPlace {
        let p = PressPlace("editor-" + name, weight: weight)
        p.scope = kind
        p.isSheet = true
        p.parent = parent
        p.open = { if let e = ShellNotebooks.openEditor() { open(e) } }
        return p
    }

    /// something on the page, circled: the bar under it
    private func selected(_ name: String, _ weight: Double, make: @escaping (EditorViewController, PageView) -> [String]) -> PressPlace {
        var ids: [String] = []
        let p = place(name, weight) { (e: EditorViewController) -> [UIView] in
            var out: [UIView] = []
            if let b = e.selectionBar { out.append(b) }
            // (a picture's properties card)
            if let c = e.view.viewWithTag(7310) { out.append(c) }
            return out
        }
        p.isHere = {
            guard let e = ShellNotebooks.openEditor() else { return false }
            return e.selectionBar != nil && !ids.isEmpty && Set(e.selection) == Set(ids)
        }
        p.bring = {
            guard let e = ShellNotebooks.openEditor(), let page = e.pageViews.first else { return }
            e.go(to: 0, animated: false)
            // (Cut took them away: new ones)
            let there = ids.filter { (id: String) -> Bool in e.model.objects[id] != nil && e.model.objects[id]?.locked == false }
            if there.isEmpty || there.count != ids.count { ids = make(e, page) }
            guard !ids.isEmpty else { return }
            e.setTool(.lasso)
            e.selection = ids
            e.selectionOwner = page.page.ownerId
            e.drawSelection()
        }
        p.after = {
            guard let e = ShellNotebooks.openEditor() else { return }
            e.clearSelection()
            let gone = ids.filter { (id: String) -> Bool in e.model.objects[id] != nil }
            e.model.commit(gone.map { (id: String) -> (String, EdObject?) in (id, nil) })
        }
        return p
    }

    func editorPlaces() -> [PressPlace] {
        var out: [PressPlace] = []
        let pen = tool("pen", 5, button: "pen", on: { (e: EditorViewController) -> Bool in
            if case .ink(let t) = e.tool { return t != .pencil && t != .highlighter }
            return false
        }, set: { (e: EditorViewController) in e.setTool(.ink(e.config.penType)) })
        out.append(pen)
        out.append(tool("pencil", 2, button: "pencil", on: { $0.tool == .ink(.pencil) }, set: { $0.setTool(.ink(.pencil)) }))
        out.append(tool("highlighter", 2.5, button: "highlighter", on: { $0.tool == .ink(.highlighter) }, set: { $0.setTool(.ink(.highlighter)) }))
        out.append(tool("eraser", 2.5, button: "eraser", on: { $0.tool == .eraser }, set: { $0.setTool(.eraser) }))
        out.append(tool("select", 1.5, button: "select", on: { $0.tool == .lasso }, set: { $0.setTool(.lasso) }))
        out.append(tool("text", 5, button: "text", on: { $0.tool == .text }, set: { $0.setTool(.text) }))
        out.append(tool("shapes", 4, button: "shape", on: { (e: EditorViewController) -> Bool in e.tool == .shape && !e.isUnderlineTool && !e.isTapeTool }, set: { (e: EditorViewController) in
            e.leaveUnderlineKind()
            e.setTool(.shape)
            e.rebuildTools()
        }))
        out.append(tool("underline", 2.5, button: "underline", on: { $0.isUnderlineTool }, set: { $0.setUnderlineTool() }))
        out.append(tool("tape", 4, button: "tape", on: { $0.isTapeTool }, set: { $0.setTapeTool() }))
        out.append(tool("laser", 2, button: "laser", on: { $0.tool == .laser }, set: { $0.setTool(.laser) }))

        // what's under a selection
        out.append(selected("sel-ink", 4) { (e: EditorViewController, page: PageView) -> [String] in
            e.glyphStrokes("ok", x: 120, baseline: 320, size: 60, owner: page.page.ownerId)
        })
        out.append(selected("sel-text", 3) { (e: EditorViewController, page: PageView) -> [String] in
            let id = newId(), now = isoNow()
            let data: [String: Any] = ["variant": "text", "text": "Press me", "fontSize": 18.0, "color": "#1d1d1f", "fill": "", "align": "left", "bold": false]
            let o: [String: Any] = ["id": id, "ownerId": page.page.ownerId, "type": "text", "x": 120.0, "y": 260.0, "width": 200.0, "height": 30.0, "rotation": 0, "z": 40, "locked": false,
                                    "data": data, "createdAt": now, "updatedAt": now]
            e.addObjects([o])
            return [id]
        })
        out.append(selected("sel-shape", 3) { (e: EditorViewController, page: PageView) -> [String] in
            let id = newId(), now = isoNow()
            let data: [String: Any] = ["kind": "rect", "stroke": "#1d1d1f", "fill": "", "strokeWidth": 2.0]
            let o: [String: Any] = ["id": id, "ownerId": page.page.ownerId, "type": "shape", "x": 120.0, "y": 260.0, "width": 160.0, "height": 90.0, "rotation": 0, "z": 41, "locked": false,
                                    "data": data, "createdAt": now, "updatedAt": now]
            e.addObjects([o])
            return [id]
        })
        out.append(selected("sel-picture", 4) { (e: EditorViewController, page: PageView) -> [String] in
            // one the web app has stored; it comes back a moment later
            EditorViewController.imagePropsOpen = true
            let mine = e.model.on(page.page.ownerId).filter { (o: EdObject) -> Bool in o.type == "image" && !o.locked && !((o.data["fileId"] as? String) ?? "").isEmpty }
            if let o = mine.last { return [o.id] }
            if Date().timeIntervalSince(PressTest.pictureAsked) > 5 {
                PressTest.pictureAsked = Date()
                e.sendImage(EditorViewController.selfTestDiagram(), name: "Press.jpg", at: CGPoint(x: 280, y: 300), on: page, width: 220)
            }
            return []
        })

        // panels and sheets
        out.append(panel("export", 2.5, over: pen, kind: "ExportController") { (e: EditorViewController) in e.openExport() })
        out.append(panel("add-pages", 2.5, over: pen, kind: "AddPagesController") { (e: EditorViewController) in e.openAddPages() })
        out.append(panel("stickers", 2, over: pen, kind: "StickerPanelController") { (e: EditorViewController) in e.openStickers() })
        out.append(panel("pictures", 1, over: pen, kind: "PhotoStripController") { (e: EditorViewController) in e.openPhotoStrip(from: e.toolStack) })
        out.append(panel("layers", 1.5, over: pen, kind: "LayersPanel") { (e: EditorViewController) in e.openLayers() })
        out.append(panel("search", 1.5, over: pen, kind: "SearchPanelController") { (e: EditorViewController) in e.openSearch() })
        out.append(panel("grid", 2, over: pen, kind: "PageGridController") { (e: EditorViewController) in e.openGrid() })
        out.append(panel("signature", 1, over: pen, kind: "SignatureController") { (e: EditorViewController) in e.newSignature() })
        out.append(panel("flashcard", 1.5, over: pen, kind: "FlashcardMaker") { (e: EditorViewController) in e.openFlashcardMaker(EditorViewController.selfTestDiagram()) })
        out.append(panel("focus", 3, over: pen, kind: "FocusPanelController") { (e: EditorViewController) in e.openFocusPanel(room: .timer) })
        out.append(panel("present", 1, over: pen, kind: "PresentController") { (e: EditorViewController) in
            e.startPresenting(e.config.pages.map { $0.id }, annotations: true, background: true, start: 0)
        })

        // the pages at the side
        let pages = place("pages", 3) { (e: EditorViewController) -> [UIView] in
            guard let s = e.sidebar else { return [] }
            return [s]
        }
        pages.isHere = { ShellNotebooks.openEditor()?.sidebar != nil }
        pages.bring = {
            guard let e = ShellNotebooks.openEditor(), e.sidebar == nil else { return }
            e.togglePageList()
        }
        pages.after = {
            guard let e = ShellNotebooks.openEditor(), e.sidebar != nil else { return }
            e.togglePageList()
        }
        out.append(pages)

        func calculator(_ e: EditorViewController?) -> CalculatorView? { e?.view.subviews.first(where: { $0 is CalculatorView }) as? CalculatorView }
        let calc = place("calculator", 5) { (e: EditorViewController) -> [UIView] in
            guard let c = calculator(e) else { return [] }
            return [c]
        }
        calc.isHere = { calculator(ShellNotebooks.openEditor()) != nil }
        calc.bring = {
            guard let e = ShellNotebooks.openEditor(), calculator(e) == nil else { return }
            e.toggleCalculator()
        }
        calc.after = { calculator(ShellNotebooks.openEditor())?.onClose() }
        out.append(calc)

        let mini = place("small-toolbar", 1) { (e: EditorViewController) -> [UIView] in
            guard let m = e.chrome.mini else { return [] }
            return [m]
        }
        mini.isHere = { ShellNotebooks.openEditor()?.toolbarMinimized ?? false }
        mini.bring = { ShellNotebooks.openEditor()?.setToolbarMinimized(true) }
        mini.after = { ShellNotebooks.openEditor()?.setToolbarMinimized(false) }
        out.append(mini)

        // the whole toolbar, then the header (its ⋯ menu changes the pages: last)
        let bar = place("toolbar", 4) { (e: EditorViewController) -> [UIView] in [e.toolBar] }
        bar.without = {
            guard let e = ShellNotebooks.openEditor() else { return [] }
            return [e.optionStack]
        }
        bar.isHere = {
            guard let e = ShellNotebooks.openEditor() else { return false }
            return !e.toolbarMinimized
        }
        bar.bring = { ShellNotebooks.openEditor()?.setToolbarMinimized(false) }
        bar.after = {
            guard let e = ShellNotebooks.openEditor() else { return }
            if e.ruler != nil { e.toggleRuler() }
            e.setToolbarSide("top")
        }
        out.append(bar)
        let head = place("header", 6) { (e: EditorViewController) -> [UIView] in [e.topBar] }
        head.isHere = { ShellNotebooks.openEditor() != nil }
        // (Back, a tab's × and ＋ leave the notebook: that's how this ends)
        head.never = "^(back|open another notebook|close )"
        head.fine = "› export / share"
        head.after = {
            guard let e = ShellNotebooks.openEditor() else { return }
            if e.config.invert { e.toggleInvert() }
            if !e.quizColours.isEmpty { e.quizEnd() }
        }
        out.append(head)
        return out
    }

    private static var pictureAsked = Date.distantPast
}
