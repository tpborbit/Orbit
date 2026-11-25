import UIKit

/// iPad simulator self-test (CI only: the app is launched with ORBIT_SELFTEST=1). Walks through the native
/// editor's features one by one, logging "ORBITTEST step …" before each, so a crash or a freeze shows exactly
/// which feature caused it. The workflow takes a screenshot every few seconds.
enum SelfTest {
    static let on = ProcessInfo.processInfo.environment["ORBIT_SELFTEST"] == "1"

    static func log(_ s: String) {
        guard on else { return }
        NSLog("ORBITTEST %@", s)
    }
}

extension EditorViewController {
    func runSelfTest() {
        guard SelfTest.on else { return }
        SelfTest.log("editor open")
        let steps: [(String, () -> Void)] = [
            ("tool eraser", { [weak self] in self?.setTool(.eraser) }),
            ("tool lasso", { [weak self] in self?.setTool(.lasso) }),
            ("tool text", { [weak self] in self?.setTool(.text) }),
            ("tool shape", { [weak self] in self?.setTool(.shape) }),
            ("tool laser", { [weak self] in self?.setTool(.laser) }),
            ("tool hand", { [weak self] in self?.setTool(.hand) }),
            ("tool back to the first", { [weak self] in guard let s = self else { return }; s.setTool(s.selfTestFirstTool ?? .hand) }),
            ("drag check", { [weak self] in self?.selfTestDrag() }),
            ("page panel open", { [weak self] in self?.togglePageList() }),
            ("page panel close", { [weak self] in self?.togglePageList() }),
            ("page grid", { [weak self] in self?.openGrid() }),
            ("invert colours on", { [weak self] in self?.toggleInvert() }),
            ("invert colours off", { [weak self] in self?.toggleInvert() }),
            ("focus start", { [weak self] in self?.focusAction("start") }),
            ("focus panel (timer)", { [weak self] in self?.openFocusPanel(tab: 0) }),
            ("focus pause", { [weak self] in self?.focusAction("pause") }),
            ("focus resume", { [weak self] in self?.focusAction("resume") }),
            ("focus panel (café)", { [weak self] in self?.openFocusPanel(tab: 1) }),
            ("focus mode short break", { [weak self] in self?.focusAction("mode", ["mode": "short_break"]) }),
            ("focus reset", { [weak self] in self?.focusAction("reset") }),
            ("focus start again (pill)", { [weak self] in self?.focusAction("mode", ["mode": "focus"]); self?.focusAction("start") }),
            ("toolbar left", { [weak self] in self?.setToolbarSide("left") }),
            ("toolbar bottom", { [weak self] in self?.setToolbarSide("bottom") }),
            ("toolbar right", { [weak self] in self?.setToolbarSide("right") }),
            ("toolbar top", { [weak self] in self?.setToolbarSide("top") }),
            ("toolbar side chooser", { [weak self] in self?.chooseToolbarSide() }),
            ("add pages sheet", { [weak self] in self?.openAddPages() }),
            ("export sheet", { [weak self] in self?.openExport() }),
            ("stickers", { [weak self] in self?.openStickers() }),
            ("focus reset (end)", { [weak self] in self?.focusAction("reset") }),
            ("close editor → home (pets)", { [weak self] in self?.close("back") }),
        ]
        selfTestFirstTool = tool
        // heartbeat: when these stop, the main thread froze
        var beat = 0
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in beat += 1; SelfTest.log("alive \(beat * 2)s") }
        var i = 0
        func next() {
            // close what the last step opened (sheets, popovers), then the next step
            let go = {
                guard i < steps.count else { SelfTest.log("done"); return }
                let (name, run) = steps[i]
                i += 1
                SelfTest.log("step \(i)/\(steps.count) \(name)")
                run()
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { next() }
            }
            let keep = i < steps.count && ["focus pause", "focus resume", "focus panel (café)", "focus mode short break"].contains(steps[i].0)
            if let p = presentedViewController, !p.isBeingDismissed, !keep {
                SelfTest.log("dismiss \(type(of: p))")
                p.dismiss(animated: false) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { go() } }
            } else { go() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { next() }
    }

    /// add a box, select it, drag it in steps like a finger: the drawing on the page must follow every step
    func selfTestDrag() {
        guard let page = pageViews.first else { SelfTest.log("drag check FAIL no page"); return }
        let id = newId()
        let now = isoNow()
        addObjects([["id": id, "ownerId": page.page.ownerId, "type": "shape", "x": 100.0, "y": 100.0, "width": 120.0, "height": 80.0, "rotation": 0, "z": 1,
                     "locked": false, "data": ["kind": "rect", "stroke": "#ff3b30", "fill": "", "strokeWidth": 3, "opacity": 1], "createdAt": now, "updatedAt": now]])
        beginSelDrag(.move, at: CGPoint(x: 160, y: 140))
        var followed = 0
        for k in 1...8 {
            let before = page.layer(for: id)
            updateSelDrag(CGPoint(x: 160 + Double(k) * 12, y: 140 + Double(k) * 9))
            if let after = page.layer(for: id), after !== before || after.affineTransform() != before?.affineTransform() { followed += 1 }
        }
        endSelDrag()
        SelfTest.log(followed == 8 ? "drag check PASS (8/8 steps redrawn)" : "drag check FAIL (\(followed)/8 steps redrawn)")
        // drag it down onto the next page
        if pageViews.count > 1 {
            let next = pageViews[1]
            beginSelDrag(.move, at: CGPoint(x: 260, y: 212))
            updateSelDrag(CGPoint(x: 260, y: 212 + Double(next.frame.minY - page.frame.minY)))
            endSelDrag()
            let owner = model.objects[id]?.ownerId
            SelfTest.log(owner == next.page.ownerId ? "page move PASS (now on page 2, drawn: \(next.layer(for: id) != nil))" : "page move FAIL (owner \(owner ?? "-"))")
        }
        model.commit([(id, nil)])
        clearSelection()
    }
}
