import UIKit

/// Keyboard shortcuts with a hardware keyboard, the same as the web editor (EditorWorkspace.tsx):
/// ⌘Z / ⇧⌘Z / ⌘Y, ⌘D, ⌘C, ⌘X, ⌘V, ⌘A, ⌘G / ⇧⌘G, ⌘] / ⌘[, ⌘+ / ⌘- / ⌘0, Delete, Esc, arrows (⇧ = 10),
/// and tool keys V H L P N R B I K E T S C.
extension EditorViewController {
    var editorKeyCommands: [UIKeyCommand] {
        func k(_ input: String, _ mods: UIKeyModifierFlags = [], _ title: String? = nil, _ sel: Selector) -> UIKeyCommand {
            let c = UIKeyCommand(input: input, modifierFlags: mods, action: sel)
            if let t = title { c.discoverabilityTitle = t }
            c.wantsPriorityOverSystemBehavior = true
            return c
        }
        var list: [UIKeyCommand] = [
            k("z", .command, "Undo", #selector(keyUndo)),
            k("z", [.command, .shift], "Redo", #selector(keyRedo)),
            k("y", .command, nil, #selector(keyRedo)),
            k("d", .command, "Duplicate", #selector(keyDuplicate)),
            k("c", .command, "Copy", #selector(keyCopy)),
            k("x", .command, "Cut", #selector(keyCut)),
            k("v", .command, "Paste", #selector(keyPaste)),
            k("a", .command, "Select all on this page", #selector(keySelectAll)),
            k("g", .command, "Group", #selector(keyGroup)),
            k("g", [.command, .shift], "Ungroup", #selector(keyUngroup)),
            k("]", .command, "Bring forward", #selector(keyFront)),
            k("]", [.command, .shift], "Bring to front", #selector(keyFront)),
            k("[", .command, "Send backward", #selector(keyBack)),
            k("[", [.command, .shift], "Send to back", #selector(keyBack)),
            k("=", .command, "Zoom in", #selector(keyZoomIn)),
            k("+", .command, nil, #selector(keyZoomIn)),
            k("-", .command, "Zoom out", #selector(keyZoomOut)),
            k("0", .command, "Actual size", #selector(keyZoomReset)),
            k("1", .shift, "Fit page", #selector(keyZoomFit)),
            k("\u{8}", [], nil, #selector(keyDelete)),
            k(UIKeyCommand.inputDelete, [], nil, #selector(keyDelete)),
            k(UIKeyCommand.inputEscape, [], nil, #selector(keyEscape)),
        ]
        for input in [UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow, UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow] {
            list.append(k(input, [], nil, #selector(keyArrow(_:))))
            list.append(k(input, .shift, nil, #selector(keyArrow(_:))))
        }
        for ch in "vhlpnrbiketsc" { list.append(k(String(ch), [], nil, #selector(keyTool(_:)))) }
        return list
    }

    @objc func keyUndo() { clearSelection(); model.undo() }
    @objc func keyRedo() { clearSelection(); model.redo() }
    @objc func keyDuplicate() { if !selection.isEmpty { duplicateSelection() } }
    @objc func keyCopy() { if !selection.isEmpty { copySelection() } }
    @objc func keyCut() { if !selection.isEmpty { copySelection(); deleteSelection() } }
    @objc func keyPaste() {
        guard pageViews.indices.contains(currentPage) else { return }
        let page = pageViews[currentPage]
        let visible = scroll.convert(scroll.bounds, to: page).intersection(page.bounds)
        let c = visible.isNull ? CGPoint(x: page.bounds.midX, y: page.bounds.midY) : CGPoint(x: visible.midX, y: visible.midY)
        if !EditorViewController.clipboard.isEmpty { pasteClipboard(at: c, on: page) }
        else if let img = UIPasteboard.general.image { sendImage(img, name: "Pasted.png", at: c, on: page) }
        else if let t = UIPasteboard.general.string, !t.isEmpty { pasteText(t, at: c, on: page) }
    }
    @objc func keySelectAll() { setTool(.lasso); selectAllOnPage() }
    @objc func keyGroup() { if selection.count > 1 { groupSelection(true) } }
    @objc func keyUngroup() { if !selection.isEmpty { groupSelection(false) } }
    @objc func keyFront() { if !selection.isEmpty { reorder(front: true) } }
    @objc func keyBack() { if !selection.isEmpty { reorder(front: false) } }
    @objc func keyZoomIn() { zoomKey(1.25) }
    @objc func keyZoomOut() { zoomKey(0.8) }
    @objc func keyZoomReset() { zoomKey(nil) }
    @objc func keyZoomFit() { scroll.setZoomScale(scroll.minimumZoomScale * 2, animated: true) }
    @objc func keyDelete() { if !selection.isEmpty { deleteSelection() } }
    @objc func keyEscape() {
        if let t = textSelection { t.clear(); return }
        clearSelection()
    }

    private func zoomKey(_ by: CGFloat?) {
        let z = by.map { scroll.zoomScale * $0 } ?? 1
        let centre = CGPoint(x: scroll.bounds.midX, y: scroll.bounds.midY)
        let inContent = scroll.convert(centre, to: content)
        let nz = max(scroll.minimumZoomScale, min(scroll.maximumZoomScale, z))
        let w = scroll.bounds.width / nz, h = scroll.bounds.height / nz
        scroll.zoom(to: CGRect(x: inContent.x - w / 2, y: inContent.y - h / 2, width: w, height: h), animated: true)
    }

    @objc func keyArrow(_ c: UIKeyCommand) {
        guard !selection.isEmpty else { return }
        let d = c.modifierFlags.contains(.shift) ? 10.0 : 1.0
        var dx = 0.0, dy = 0.0
        switch c.input ?? "" {
        case UIKeyCommand.inputLeftArrow: dx = -d
        case UIKeyCommand.inputRightArrow: dx = d
        case UIKeyCommand.inputUpArrow: dy = -d
        default: dy = d
        }
        change { $0.locked ? nil : $0.moved(dx, dy) }
        drawSelection()
    }

    @objc func keyTool(_ c: UIKeyCommand) {
        switch c.input ?? "" {
        case "v": setTool(.lasso)
        case "h": setTool(.hand)
        case "l": setTool(.lasso)
        case "p": setTool(.ink(.fountain))
        case "n": setTool(.ink(.ballpoint))
        case "r": setTool(.ink(.brush))
        case "b": setTool(.ink(.pencil))
        case "i": setTool(.ink(.highlighter))
        case "k": setTool(.laser)
        case "e": setTool(.eraser)
        case "t": setTool(.text)
        case "s": setTool(.shape)
        case "c": setTool(.connector)
        default: return
        }
        rebuildTools()
    }
}
