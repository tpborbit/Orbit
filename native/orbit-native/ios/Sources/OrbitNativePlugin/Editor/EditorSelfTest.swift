import UIKit
import CoreText
import UniformTypeIdentifiers
import OrbitInk

/// iPad simulator self-test (CI only: the app is launched with ORBIT_SELFTEST=1). Walks through the native
/// editor's features one by one, logging "ORBITTEST step …" before each, so a crash or a freeze shows exactly
/// which feature caused it. The workflow takes a screenshot every few seconds.
enum SelfTest {
    static let on = ProcessInfo.processInfo.environment["ORBIT_SELFTEST"] == "1" || tour
    /// the Paper tour: every page and sheet in Paper palettes, light and dark, a named screenshot each
    static let tour = ProcessInfo.processInfo.environment["ORBIT_TOUR"] == "1"
    /// only the steps with one of these in their name (quick check of one thing): "walkthrough pens,show me how"
    static let only: [String] = (ProcessInfo.processInfo.environment["ORBIT_ONLY"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    static var shot = 0
    /// runs once, from the first editor (later editors opened by a step don't start it again)
    static var started = false
    /// steps still checking something: the next step waits for them (on a slow Mac they ran into each other)
    static var busy = 0

    private static let padOnly: Set<String> = [
        "full width", "multi-window", "tabs", "shell sidebar", "shell expand", "shell empty folder", "shell select", "shell folder select", "shell paper layout",
        "shell paper notebooks", "shell paper planner", "shell back to orbit", "shell sidebar fold", "hw pencil only", "focus full screen",
    ]
    static func log(_ s: String) {
        guard on else { return }
        // iPhone has no sidebar, no top bar of tabs, no second window, and its finger writes: these look for iPad's layout
        if UIDevice.current.userInterfaceIdiom == .phone, let f = s.range(of: " FAIL"), padOnly.contains(String(s[..<f.lowerBound])) {
            NSLog("ORBITTEST %@", String(s[..<f.lowerBound]) + " SKIP (iPad's layout)")
            return
        }
        NSLog("ORBITTEST %@", s)
    }
}

extension EditorViewController {
    func runSelfTest() {
        guard SelfTest.on, !SelfTest.started else { return }
        SelfTest.started = true
        SelfTest.log("editor open")
        let full: [(String, () -> Void)] = [
            ("tool eraser", { [weak self] in self?.setTool(.eraser) }),
            ("tool lasso", { [weak self] in self?.setTool(.lasso) }),
            ("tool text", { [weak self] in self?.setTool(.text) }),
            ("tool shape", { [weak self] in self?.setTool(.shape) }),
            ("tool laser", { [weak self] in self?.setTool(.laser) }),
            ("tool hand", { [weak self] in self?.setTool(.hand) }),
            ("tool back to the first", { [weak self] in guard let s = self else { return }; s.setTool(s.selfTestFirstTool ?? .hand) }),
            ("drag check", { [weak self] in self?.selfTestDrag() }),
            ("task reminders: which tasks", {
                let day: String = ShellDates.key(Date().addingTimeInterval(2 * 86400))
                let tasks: [[String: Any]] = [
                    ["id": "a", "title": "Timed", "status": "todo", "dueDate": day, "dueTime": "09:00"],
                    ["id": "b", "title": "Done", "status": "done", "dueDate": day, "dueTime": "09:00"],
                    ["id": "c", "title": "Exam", "status": "todo", "dueDate": day, "dueTime": "09:00", "tags": ["exam"]],
                    ["id": "d", "title": "No time", "status": "todo", "dueDate": day, "dueTime": ""],
                ]
                let ids: [String] = ShellTaskReminder.plan(tasks, now: Date()).map { $0.id }
                SelfTest.log(ids == ["a"] ? "task reminder plan PASS" : "task reminder plan FAIL (\(ids))")
            }),
            ("squeeze picker opens and closes", { [weak self] in
                guard let s = self else { return }
                s.showSqueezePicker(at: CGPoint(x: s.view.bounds.midX, y: s.view.bounds.midY))
                SelfTest.log(s.presentedViewController is SqueezePicker ? "squeeze picker PASS" : "squeeze picker FAIL")
                s.dismiss(animated: false)
            }),
            ("version history in the ⋯ menu", { [weak self] in
                guard let s = self else { return }
                s.updatePageMenu()
                let all: [UIMenuElement] = s.pageMenuButton.menu?.children ?? []
                SelfTest.log(all.contains { $0.title == "Version history…" } || s.config.board ? "version history menu PASS" : "version history menu FAIL")
            }),
            ("write to text: handwriting becomes typed text", { [weak self] in self?.selfTestWriteToText() }),
            ("underline: every style makes its shapes", { [weak self] in self?.selfTestUnderline() }),
            ("underline: live style, height and spacing, restyle", { [weak self] in self?.selfTestUnderlineAdjust() }),
            ("tape: washi patterns, two parts, edges", { [weak self] in self?.selfTestWashi() }),
            ("write into a text box with the pen", { [weak self] in self?.selfTestWriteInto() }),
            ("picture: web-style bars + properties", { [weak self] in self?.selfTestPicture() }),
            ("lasso ink size + colour", { [weak self] in self?.selfTestInk() }),
            ("shape: stretch + corner like pictures", { [weak self] in self?.selfTestShapeFrame() }),
            ("since 1026: text & shape options scroll (buttons)", { [weak self] in self?.selfTestOptionButtons() }),
            ("since 1026: colour row stays put", { [weak self] in self?.selfTestPaletteStays() }),
            ("since 1026: inverted palette colours", { [weak self] in self?.selfTestInvertPalette() }),
            ("since 1026: recording stops with one tap", { [weak self] in self?.selfTestRecordTap() }),
            ("since 1026: pencil & touch modes", { [weak self] in self?.selfTestInputModes() }),
            ("since 1026: pencil grain while drawing", { [weak self] in self?.selfTestLivePencil() }),
            ("since 1026: round highlighter, same width", { SelfTest.highlighterCheck() }),
            ("crop: heart shrinks and grows from any handle", { SelfTest.cropCheck() }),
            ("since 1027: locked PDF unlocks with its password", { SelfTest.lockedCheck() }),
            ("Word → PDF", { SelfTest.officeCheck("selftest.docx") }),
            ("Word → PDF, Thai", { SelfTest.officeCheck("thai.docx") }),
            ("PowerPoint → PDF, Thai", { SelfTest.officeCheck("thai.pptx") }),
            ("PowerPoint → PDF", { SelfTest.officeCheck("selftest.pptx") }),
            ("toolbar minimised (settings)", { [weak self] in self?.setToolbarMinimized(true) }),
            ("toolbar minimised check", { [weak self] in guard let s = self else { return }; SelfTest.log(s.toolBar.isHidden && s.chrome.mini?.isHidden == false && (s.chrome.mini?.frame.width ?? 0) == 52 ? "minimised toolbar PASS (round button at \(s.chrome.mini!.frame.origin))" : "minimised toolbar FAIL (toolbar hidden \(s.toolBar.isHidden), mini \(String(describing: s.chrome.mini?.frame)))"); s.setToolbarMinimized(false) }),
            ("toolbar back", { [weak self] in guard let s = self else { return }; SelfTest.log(!s.toolBar.isHidden && s.toolBar.alpha > 0.9 ? "toolbar back PASS" : "toolbar back FAIL") }),
            ("since 1026: split view two rows", { [weak self] in self?.selfTestCompact(true) }),
            ("since 1026: split view back to one row", { [weak self] in self?.selfTestCompact(false) }),
            ("record start (microphone)", { [weak self] in self?.onCommand?(["cmd": "record-start"]) }),
            ("recording runs", { SelfTest.log("recording still alive") }),
            ("record stop", { [weak self] in self?.onCommand?(["cmd": "record-stop"]) }),
            ("colour panel + presets", { [weak self] in self?.selfTestPalette() }),
            ("toolbar size", { [weak self] in guard let s = self else { return }; SelfTest.log("toolbar frame \(s.toolBar.frame) tools seen \(s.visibleToolCount)") }),
            ("page panel open", { [weak self] in self?.togglePageList() }),
            ("page panel close", { [weak self] in self?.togglePageList() }),
            ("page grid", { [weak self] in self?.openGrid() }),
            ("invert colours on", { [weak self] in self?.toggleInvert() }),
            ("invert colours off", { [weak self] in self?.toggleInvert() }),
            ("focus start", { [weak self] in self?.focusAction("start") }),
            ("focus panel (timer)", { [weak self] in self?.openFocusPanel(room: .timer) }),
            ("focus pause", { [weak self] in self?.focusAction("pause") }),
            ("focus resume", { [weak self] in self?.focusAction("resume") }),
            ("focus panel (café)", { [weak self] in self?.openFocusPanel(room: .cafe) }),
            ("focus panel: rooms keep their places", { [weak self] in self?.focusPanelStep() }),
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
            ("since 1027: edited toolbar colour shows at once", { [weak self] in self?.selfTestLiveColour() }),
            ("since 1027: lasso ink + text use the picture frame", { [weak self] in self?.selfTestGroupFrame() }),
            ("lasso: only what you circle (not a big rectangle around it)", { [weak self] in self?.selfTestLassoOnlyCircled() }),
            ("since 1027: study tape", { [weak self] in self?.selfTestTape() }),
            ("since 1027: line across pages erases from the next page", { [weak self] in self?.selfTestCrossPageErase() }),
            ("since 1027: pasted picture beats the [obj] placeholder", { [weak self] in
                guard let s = self else { return }
                let img = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { c in UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 20, height: 20)) }
                UIPasteboard.general.items = [[UTType.png.identifier: img.pngData()!, UTType.utf8PlainText.identifier: "\u{FFFC}"]]
                let ok = s.systemPasteKind == "picture" && EditorViewController.cleanPasteText("\u{FFFC}") == nil && EditorViewController.cleanPasteText(" hi\u{FFFC} ") == "hi"
                SelfTest.log(ok ? "paste PASS" : "paste FAIL (kind \(s.systemPasteKind ?? "-"))")
                UIPasteboard.general.items = []
            }),
            ("since 1048: calculator works out sums", {
                func ev(_ x: String, deg: Bool = true) -> Double? {
                    var e = CalcEnv()
                    e.setup.angle = deg ? 0 : 1
                    e.ans = .s(Cx(7))
                    e.vars = ["A": Cx(2)]
                    return try? e.run(x).real
                }
                func near(_ a: Double?, _ b: Double, _ tol: Double = 1e-9) -> Bool { a.map { abs($0 - b) < tol * max(1, abs(b)) } ?? false }
                let cases: [(String, Double)] = [("2+3×4", 14), ("(2+3)×4", 20), ("2^(10", 1024), ("−3²", -9), ("sin(30)", 0.5), ("cos(60)", 0.5), ("2π", 2 * .pi), ("5!", 120),
                                                 ("5ᴘ2", 20), ("5ᴄ2", 10), ("√(16)", 4), ("3ˣ√(27)", 3), ("1.5ᴇ3", 1500), ("Ans+1", 8), ("3A", 6), ("50%", 0.5), ("log(1000)", 3), ("e^(0)", 1), ("4⁻¹", 0.25),
                                                 ("d/dx(X²+3X,2)", 7), ("Σ(2X+1,1,5)", 35), ("log(2,32)", 5), ("2⌟3+3⌟4", 17.0 / 12), ("10ᴄ4", 210), ("GCD(12,18)", 6), ("sinh(0)", 0)]
                let bad = cases.filter { !near(ev($0.0), $0.1) }.map { "\($0.0)=\(String(describing: ev($0.0)))" }
                let integral = near(ev("∫(X²,0,2)"), 8.0 / 3, 1e-8)
                let syntax = ev("2++×") == nil
                let fmt = CalcFormat.decimal(1.5e12, CalcSetup()) == "1.5×10¹²" && CalcFormat.decimal(0.1 + 0.2, CalcSetup()) == "0.3"
                    && CalcFormat.exact(17.0 / 12, mixed: false) == "17/12" && CalcFormat.exact(sqrt(2) / 2, mixed: false) == "√2/2" && CalcFormat.exact(.pi / 3, mixed: false) == "π/3"
                    && CalcMath.factor(1014) == "2×3×13²"
                SelfTest.log(bad.isEmpty && integral && syntax && fmt ? "calculator maths PASS" : "calculator maths FAIL \(bad) ∫=\(integral) syntax=\(syntax) fmt=\(fmt)")
            }),
            ("calculator modes: statistics, distributions, equations, matrices, base-N, complex", {
                func near(_ a: Double?, _ b: Double, _ tol: Double = 1e-4) -> Bool { a.map { abs($0 - b) < tol * max(1, abs(b)) } ?? false }
                var fails: [String] = []
                if let s = try? CalcMath.stats([(70, 0, 1), (75, 0, 1), (80, 0, 1), (85, 0, 1), (90, 0, 1)], type: 0) {
                    if !(near(s.meanX, 80) && near(s.sxPop, 7.0710678) && near(s.sx, 7.9056942) && s.med == 80) { fails.append("1-var") }
                } else { fails.append("1-var nil") }
                if let s = try? CalcMath.stats([(1, 2, 1), (2, 4, 1), (3, 6, 1), (4, 8, 1)], type: 1) { if !(near(s.a, 0, 1e-9) && near(s.b, 2) && near(s.r, 1)) { fails.append("linreg") } } else { fails.append("linreg nil") }
                if !near(CalcMath.normalCD(-1e99, 115, 15, 100), 0.841344746) { fails.append("normCD") }
                if !near(try? CalcMath.inverseNormal(0.95, 15, 100), 124.6728) { fails.append("invN") }
                if !near(try? CalcMath.binomialPD(8, 10, 0.9), 0.1937102) { fails.append("binPD") }
                if !near(try? CalcMath.poissonPD(2, 3), 0.2240418) { fails.append("poisPD") }
                if !near(try? CalcMath.poissonCD(0, 2, 3), 0.4231900) { fails.append("poisCD") }
                if let x = CalcMath.simultaneous([[2, 1, 7], [1, -1, 2]]) { if !(near(x[0], 3) && near(x[1], 1)) { fails.append("simul") } } else { fails.append("simul nil") }
                if let r = CalcMath.polyRoots([1, -5, 6]) { if !(near(r[0].re, 3) && near(r[1].re, 2)) { fails.append("quad") } } else { fails.append("quad nil") }
                if let r = CalcMath.polyRoots([1, -6, 11, -6]) { if Set(r.map { $0.re.rounded() }) != [1, 2, 3] { fails.append("cubic") } } else { fails.append("cubic nil") }
                if CalcMath.inequality([1, -5, 6], "<", format: { CalcFormat.decimal($0, CalcSetup()) }) != "2 < x < 3" { fails.append("ineq") }
                if !near(try? CalcMatrix.det([[2, 1], [1, 1]]), 1) { fails.append("det") }
                if (try? CalcMatrix.inverse([[2, 1], [1, 1]])) != [[1, -1], [-1, 2]] { fails.append("inverse") }
                if (try? CalcBase.run("1010", base: 2, ans: 0)) != 10 || CalcBase.show(555, base: 1) != "22B" { fails.append("base") }
                var e = CalcEnv(); e.complexMode = true
                if case .s(let c)? = try? e.run("(3+2i)(1+4i)") { if !(near(c.re, -5) && near(c.im, 14)) { fails.append("complex") } } else { fails.append("complex nil") }
                e.vcts = ["VctA": [1, 2], "VctB": [3, 4]]
                if !near(try? e.run("VctA•VctB").real, 11) || !near(try? e.run("Abs(VctB)").real, 5) { fails.append("vector") }
                SelfTest.log(fails.isEmpty ? "calculator modes PASS" : "calculator modes FAIL \(fails)")
            }),
            ("calculator pharmacy: dose, drip, dilution, CrCl, BSA", {
                func val(_ t: Int, _ v: [Double?], female: Bool = false, _ i: Int = 0) -> Double? { CalcPharmacy.solve(t, v, female: female).flatMap { $0.indices.contains(i) ? $0[i].1 : nil } }
                func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 1e-3 * max(1, abs(b)) } ?? false }
                var fails: [String] = []
                if !(near(val(0, [20, 15, 3, 50]), 300) && near(val(0, [20, 15, 3, 50], 1), 900) && near(val(0, [20, 15, 3, 50], 2), 6)) { fails.append("dose") }
                if !(near(val(1, [1000, 8, 20]), 125) && near(val(1, [1000, 8, 20], 1), 41.6667)) { fails.append("drip") }
                if !(near(val(2, [10, 5, 2, nil]), 25) && near(val(2, [10, 5, 2, nil], 1), 20) && near(val(2, [nil, 5, 2, 25]), 10)) { fails.append("dilute") }
                if !(near(val(3, [60, 70, 1]), 77.7778) && near(val(3, [60, 70, 1], female: true), 66.1111)) { fails.append("crcl") }
                if !(near(val(4, [170, 65]), 1.7520) && near(val(4, [170, 65], 1), 22.4913)) { fails.append("bsa") }
                if CalcPharmacy.solve(2, [10, nil, 2, nil], female: false) != nil { fails.append("dilute two empty") }
                if CalcMode.pharmacy.key != "D" || !CalcMode.pharmacy.isForm { fails.append("mode") }
                SelfTest.log(fails.isEmpty ? "calculator pharmacy PASS" : "calculator pharmacy FAIL \(fails)")
            }),
            ("since 1048: calculator floats, folds and swipes", { [weak self] in
                guard let s = self else { return }
                s.toggleCalculator()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    guard let c = s.view.subviews.first(where: { $0 is CalculatorView }) as? CalculatorView else { SelfTest.log("calculator view FAIL (not shown)"); return }
                    c.frame = CGRect(x: 40, y: 140, width: 320, height: 500)
                    c.layoutIfNeeded()
                    for k in ["7", "×", "6", "="] { if let key = CalculatorView.numKeys.joined().first(where: { $0.main == k }) { c.press(key) } }
                    func find(_ v: UIView, _ id: String) -> UIView? { v.accessibilityIdentifier == id ? v : v.subviews.lazy.compactMap { find($0, id) }.first }
                    let res = (find(c, "calc-result") as? UILabel)?.text
                    let pages = find(c, "calc-pages") as? UIScrollView
                    let swipes = (pages?.contentSize.width ?? 0) > (pages?.bounds.width ?? 0) * 1.5
                    c.setMinimized(true)
                    let small = c.bounds.height <= 50 && c.minimized
                    c.setMinimized(false)
                    SelfTest.log(res == "42" && swipes && small ? "calculator view PASS" : "calculator view FAIL result=\(res ?? "nil") swipes=\(swipes) small=\(small)")
                    c.removeFromSuperview()
                }
            }),
            ("since 1027: translation reads Google's reply", { let d = "[[[\"อุปกรณ์ต่อพ่วง\",\"peripheral\",null,null,10]],null,\"en\"]".data(using: .utf8)!; let t = LookUpController.parseTranslation(d); SelfTest.log(t == "อุปกรณ์ต่อพ่วง" ? "translate parse PASS" : "translate parse FAIL (\(t ?? "nil"))") }),
            ("since 1027: stabilization steadies a shaky line", {
                // a zig-zag at 50 %: the steadied line wobbles far less
                let k = EditorViewController.stabilizationPull(0.5)
                var last = 0.0, wob = 0.0
                for i in 1...40 { let y = i % 2 == 0 ? 4.0 : -4.0; last = last + (y - last) * (1 - k); wob = max(wob, abs(last)) }
                SelfTest.log(EditorViewController.stabilizationPull(0) == 0 && wob < 3 ? "stabilization PASS (wobble 8 → \(String(format: "%.1f", wob * 2)))" : "stabilization FAIL (\(wob))")
            }),
            ("since 1027: file opened from another app asks here", { [weak self] in
                self?.showIncoming(["names": ["Assignment.pdf"], "count": 1, "planner": false])
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { SelfTest.log(((self?.presentedViewController as? UINavigationController)?.viewControllers.first is IncomingSheet) ? "import sheet PASS" : "import sheet FAIL") }
            }),
            ("since 1027: more than one window", { SelfTest.log(UIApplication.shared.supportsMultipleScenes ? "multi-window PASS" : "multi-window FAIL (one window only)") }),
            ("since 1027: eraser clear page (one undo brings it back)", { [weak self] in
                guard let s = self, let page = s.pageViews.first else { return }
                s.go(to: 0, animated: false)
                let now = isoNow(), id = newId()
                s.addObjects([["id": id, "ownerId": page.page.ownerId, "type": "stroke", "x": 50.0, "y": 50.0, "width": 40.0, "height": 40.0, "rotation": 0, "z": 9, "locked": false,
                               "data": ["tool": "pen", "color": "#000000", "size": 2.0, "points": [0.0, 0.0, 0.5, 40.0, 40.0, 0.5]], "createdAt": now, "updatedAt": now]])
                s.clearPage(page, inkOnly: true)
                let cleared = s.model.objects[id] == nil
                s.model.undo()
                let back = s.model.objects[id] != nil
                SelfTest.log(cleared && back ? "clear page PASS" : "clear page FAIL (cleared \(cleared), undo \(back))")
                s.model.commit([(id, nil)])
            }),
            ("since 1027: hold the pen → line or shape", { [weak self] in
                // a wobbly line with hold-still jitter at the end, and a rough circle
                var line: [Double] = []
                for i in 0...60 { line += [100 + Double(i) * 4, 300 + sin(Double(i)) * 2.5, 0.5] }
                for _ in 0..<30 { line += [340 + Double.random(in: -1...1), 300 + Double.random(in: -1...1), 0.5] }
                var circle: [Double] = []
                for i in 0...64 { let a = Double(i) / 64 * 2 * .pi; circle += [200 + cos(a) * 60 + sin(a * 7) * 2, 200 + sin(a) * 50, 0.5] }
                var okLine = false, okCircle = false
                if case .line = Recognize.shape(line) { okLine = true }
                if case .ellipse = Recognize.shape(circle) { okCircle = true }
                // the hold timer runs while a touch is held (common run-loop modes)
                self?.restartHold()
                let common = self?.holdTimer.map { _ in true } ?? false
                self?.holdTimer?.invalidate()
                SelfTest.log(okLine && okCircle && common ? "hold to shape PASS (line, circle)" : "hold to shape FAIL (line \(okLine), circle \(okCircle))")
            }),
            ("pencil hold-to-shape stays pencil", { [weak self] in
                guard let s = self, let page = s.pageViews.first else { SelfTest.log("pencil shape FAIL no page"); return }
                let pts = s.pencilShapePoints(.ellipse(100, 100, 120, 80), turn: 0.3, pressure: 0.6)
                let rect = s.pencilShapePoints(.rect(50, 50, 80, 40), turn: 0, pressure: 0.6)
                let owner = page.page.ownerId
                let o = EdObject.newStroke(ownerId: owner, z: s.model.nextZ(owner), abs: pts, tool: .pencil, color: "#333333", size: 2, pressure: true)
                s.model.commit([(o.id, o)])
                let made = s.model.objects[o.id]
                let isPencil = (made?.data["tool"] as? String) == "pencil"
                let closed = pts.count > 60 && hypot(pts[0] - pts[pts.count - 3], pts[1] - pts[pts.count - 2]) < 1
                s.model.commit([(o.id, nil)])
                SelfTest.log(isPencil && closed && rect.count > 30 ? "pencil shape PASS (\(pts.count / 3) points, pencil grain kept)" : "pencil shape FAIL (pencil \(isPencil), closed \(closed), rect \(rect.count))")
            }),
            ("around the pages follows Samut's theme and changes at once", { [weak self] in
                guard let s = self else { return }
                let old = EditorViewController.desk(dark: s.config.darkUI)
                EditorViewController.setDesk("#ABCDEF", dark: s.config.darkUI)
                DispatchQueue.main.async {
                    let ok = s.view.backgroundColor.map { DeskColourDelegate.hex($0).uppercased() == "#ABCDEF" } ?? false
                    EditorViewController.setDesk(old, dark: s.config.darkUI)
                    SelfTest.log(ok ? "desk PASS (picked colour shows at once, theme \(s.config.darkUI ? "dark" : "light"))" : "desk FAIL (shows \(s.view.backgroundColor.map { DeskColourDelegate.hex($0) } ?? "none"))")
                }
            }),
            ("text & underline: sizes, tap, handwriting size, favourites, selected box", { [weak self] in self?.selfTestTextUnderline() }),
            ("colour panel: three tabs, palettes from a picture and from files", { [weak self] in self?.selfTestColourPanel() }),
            ("tools redesign: short bars, tap-again panels, erase only text, arrow heads, scratch to erase", { [weak self] in self?.selfTestToolsRedesign() }),
            ("export tiles + opened files copied in", { [weak self] in self?.selfTestExportTiles() }),
            ("tape: Customise panel and opacity", { [weak self] in
                guard let s = self, let page = s.pageViews.first else { SelfTest.log("tape panel FAIL no page"); return }
                s.config.shape["washi"] = WashiStyle().dict
                s.addWashi(page: page, from: CGPoint(x: 80, y: 600), to: CGPoint(x: 380, y: 600))
                guard let id = s.model.on(page.page.ownerId).filter({ ($0.data["kind"] as? String) == "washi" }).max(by: { $0.z < $1.z })?.id else { SelfTest.log("tape panel FAIL no tape"); return }
                s.setTapeTool()
                s.setTool(.lasso)
                s.selection = [id]
                let panel = TapePanelController(host: s)
                panel.loadViewIfNeeded()
                panel.setOpacity(0.45, final: true)
                panel.setWidth(120, final: true, rebuild: false)
                let wide = abs((s.model.objects[id]?.height ?? 0) - 120) < 0.5
                let o = s.model.objects[id]
                let op = num(((o?.data["washi"] as? [String: Any])?["opacity"]), 0)
                let hasSlider = panel.view.subviews.first.map { v -> Bool in
                    func find(_ v: UIView) -> Bool { v.accessibilityIdentifier == "tape-opacity" || v.subviews.contains(where: find) }
                    return find(v)
                } ?? false
                s.selection = []
                // tap to peek and cover, like study tape
                let opened = s.toggleTape(page, CGPoint(x: 230, y: 600)) && (s.model.objects[id]?.data["revealed"] as? Bool) == true
                let layer = s.model.objects[id].map { PageView.washiLayer($0, $0.data, frame: page.bounds) } as? CAShapeLayer
                let dashed = layer?.lineDashPattern != nil
                let covered = s.toggleTape(page, CGPoint(x: 230, y: 600)) && (s.model.objects[id]?.data["revealed"] as? Bool) == false
                SelfTest.log(opened && dashed && covered ? "washi peek PASS (tap shows a dashed outline, tap again covers)" : "washi peek FAIL (open \(opened), dashed \(dashed), cover \(covered))")
                if !SelfTest.tour { s.model.commit([(id, nil)]) }
                SelfTest.log(abs(op - 0.45) < 0.01 && hasSlider && wide ? "tape panel PASS (opacity 45% and width 120 pt on the selected tape)" : "tape panel FAIL (opacity \(op), slider \(hasSlider), width \(wide))")
            }),
            ("since 1027: text in TH Sarabun New and Times New Roman", {
                let th = EditorViewController.uiFont("sarabun", size: 16, bold: false, italic: false)
                let tm = EditorViewController.uiFont("times", size: 16, bold: false, italic: false)
                let thai = (th as CTFont).glyphs(for: "สวัสดี")
                SelfTest.log(th.fontName.contains("Sarabun") && thai && tm.fontName.contains("Times") ? "fonts PASS (\(th.fontName), \(tm.fontName))" : "fonts FAIL (\(th.fontName), \(tm.fontName), thai \(thai))")
            }),
            ("since 1027: text drawn natively (sticky, checklist), rewraps when narrower", { [weak self] in
                guard let s = self, let page = s.pageViews.first else { return }
                let now = isoNow(), a = newId(), b = newId()
                s.addObjects([
                    ["id": a, "ownerId": page.page.ownerId, "type": "text", "x": 80.0, "y": 700.0, "width": 260.0, "height": 40.0, "rotation": 0, "z": 20, "locked": false,
                     "data": ["variant": "sticky", "text": "Native text in Samut — สวัสดีครับ วันนี้เรียนอะไร", "fontSize": 18.0, "color": "#1d1d1f", "fill": "", "align": "left", "bold": false, "font": "sarabun"], "createdAt": now, "updatedAt": now],
                    ["id": b, "ownerId": page.page.ownerId, "type": "text", "x": 380.0, "y": 700.0, "width": 200.0, "height": 60.0, "rotation": 0, "z": 21, "locked": false,
                     "data": ["variant": "checklist", "text": "", "fontSize": 16.0, "color": "#1d1d1f", "fill": "", "align": "left", "bold": false, "items": [["id": "i1", "text": "Read", "done": true], ["id": "i2", "text": "Write", "done": false]]], "createdAt": now, "updatedAt": now]])
                let native = page.layer(for: a) is TextItemLayer && page.layer(for: b) is TextItemLayer
                let wide = TextDraw.fitHeight(s.model.objects[a]!)
                var narrow = s.model.objects[a]!
                narrow.width = 120
                let tall = TextDraw.fitHeight(narrow)
                SelfTest.log(native && tall > wide + 10 ? "native text PASS (height \(Int(wide)) → \(Int(tall)) when narrower)" : "native text FAIL (native \(native), \(wide) → \(tall))")
                s.model.commit([(a, nil), (b, nil)])
            }),
            ("since 1029: Return in a text box makes a new line; tool keys don't steal typing", { [weak self] in
                guard let s = self, let page = s.pageViews.first else { return }
                let now = isoNow(), id = newId()
                s.addObjects([["id": id, "ownerId": page.page.ownerId, "type": "text", "x": 100.0, "y": 200.0, "width": 220.0, "height": 30.0, "rotation": 0, "z": 30, "locked": false,
                               "data": ["variant": "text", "text": "Line one", "fontSize": 18.0, "color": "#1d1d1f", "fill": "", "align": "left", "bold": false], "createdAt": now, "updatedAt": now]])
                s.beginTextEditing(id)
                guard let tv = s.textView else { SelfTest.log("text enter FAIL (no text box)"); return }
                let h0 = tv.frame.height
                tv.selectedRange = NSRange(location: (tv.text as NSString).length, length: 0)
                tv.insertText("\nLine two")
                let grew = tv.frame.height > h0 + 5
                let keysOff = s.keyCommands == nil
                s.endTextEditing()
                let text = s.model.objects[id]?.data["text"] as? String ?? ""
                SelfTest.log(grew && keysOff && text.contains("\n") ? "text enter PASS (box \(Int(h0)) → taller, keys off while typing)" : "text enter FAIL (grew \(grew), keys off \(keysOff), text \(text))")
                s.model.commit([(id, nil)])
            }),
            ("since 1029: text recognition (OCR) reads a picture", {
                let img = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 120)).image { c in
                    UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 0, width: 600, height: 120))
                    ("Samut reads text" as NSString).draw(at: CGPoint(x: 20, y: 30), withAttributes: [.font: UIFont.systemFont(ofSize: 48, weight: .semibold), .foregroundColor: UIColor.black])
                }
                EditorViewController.recognize(img) { lines in
                    let t = lines.map { $0.0 }.joined(separator: " ")
                    SelfTest.log(t.lowercased().contains("samut") ? "ocr PASS (\(t))" : "ocr FAIL (\(t))")
                }
            }),
            ("since 1029: minimised toolbar shows its tool and can be moved", { [weak self] in
                guard let s = self else { return }
                s.setToolbarMinimized(true)
                s.view.layoutIfNeeded()
                let hasIcon = s.chrome.miniButton?.image(for: .normal) != nil
                let movable = s.chrome.mini?.gestureRecognizers?.contains { $0 is UIPanGestureRecognizer } ?? false
                s.config.options["miniPos"] = [0.5, 0.5]
                s.layoutMini()
                let c = s.chrome.mini?.center ?? .zero
                let moved = abs(c.x - s.view.bounds.midX) < 2
                s.config.options["miniPos"] = nil
                s.setToolbarMinimized(false)
                SelfTest.log(hasIcon && movable && moved ? "mini move PASS" : "mini move FAIL (icon \(hasIcon), pan \(movable), placed \(moved))")
            }),
            ("since 1029: tools strip shows whole buttons only", { [weak self] in
                guard let s = self else { return }
                s.config.options["toolbarVisibleTools"] = 6
                s.chrome.toolsFitFor = -1
                s.view.setNeedsLayout(); s.view.layoutIfNeeded()
                let ts = s.chrome.toolsScroll
                guard let first = s.toolStack.arrangedSubviews.first(where: { !$0.isHidden }) else { return }
                let pitch = first.frame.width + s.toolStack.spacing
                let k = (ts.bounds.width + s.toolStack.spacing) / pitch
                let whole = abs(k - k.rounded()) < 0.05 || ts.bounds.width >= s.toolStack.frame.width - 0.5
                s.config.options["toolbarVisibleTools"] = 0
                s.chrome.toolsFitFor = -1
                s.view.setNeedsLayout(); s.view.layoutIfNeeded()
                SelfTest.log(whole ? "whole tools PASS (\(String(format: "%.2f", k)) buttons)" : "whole tools FAIL (\(String(format: "%.2f", k)) buttons)")
            }),
            ("since 1030: notebook tabs in the header (zoom % gone, Fit kept)", { [weak self] in
                guard let s = self else { return }
                s.config.openDocs = [(s.config.docId, s.config.title), ("other-doc-1", "Skeletal muscle")]
                s.chrome.tabs?.rebuild()
                s.view.setNeedsLayout(); s.view.layoutIfNeeded()
                let t = s.chrome.tabs
                let shown = t != nil && t!.isHidden == false && t!.frame.width > 200
                let fit = t.map { tv in tv.subviews.compactMap { $0 as? UIScrollView }.first?.contentSize.width ?? 0 }.map { $0 <= (t?.bounds.width ?? 0) + 1 } ?? false
                SelfTest.log(shown && fit ? "tabs PASS (2 tabs fill \(Int(t!.frame.width)) wide)" : "tabs FAIL (shown \(shown), fill \(fit))")
            }),
            ("since 1030: search panel opens (this notebook / all notebooks)", { [weak self] in
                guard let s = self else { return }
                s.openSearch()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    let ok = s.presentedViewController is SearchPanelController
                    SelfTest.log(ok ? "search panel PASS" : "search panel FAIL (\(String(describing: s.presentedViewController)))")
                }
            }),
            ("since 1030: search finds a typed text box and handwriting index line", { [weak self] in
                guard let s = self, let p = s.config.pages.first else { return }
                var idx = SearchIndexStore.load(s.config.docId) ?? NotebookSearchIndex(title: s.config.title, pages: [:])
                idx.pages[p.id] = SearchPageEntry(key: "test", lines: [SearchLine(t: "Mitochondria ไมโทคอนเดรีย", x: 10, y: 10, w: 100, h: 20, k: "ink")])
                SearchIndexStore.save(s.config.docId, idx)
                let back = SearchIndexStore.load(s.config.docId)?.pages[p.id]?.lines.first?.t ?? ""
                let fold = SearchIndexStore.fold("MITOCHONDRIA").isEmpty == false && SearchIndexStore.fold(back).contains(SearchIndexStore.fold("mitochondria"))
                SelfTest.log(fold && back.contains("ไมโท") ? "search index PASS" : "search index FAIL")
            }),
            ("since 1030: page ⋯ menu (rotate, template, delete)", { [weak self] in
                guard let s = self, let p = s.config.pages.first else { return }
                let m = s.pageMenu(for: p.id)
                func titles(_ e: [UIMenuElement]) -> [String] { e.flatMap { x -> [String] in (x as? UIMenu).map { [$0.title] + titles($0.children) } ?? [(x as? UIAction)?.title ?? ""] } }
                let t = titles(m.children)
                let ok = t.contains("Rotate") && t.contains("Delete page") && t.contains("Copy page") && t.contains("Duplicate")
                SelfTest.log(ok ? "page menu PASS" : "page menu FAIL \(t)")
            }),
            ("since 1030: tiles draw at the zoom's own level", { [weak self] in
                guard let s = self else { return }
                let v = s.pageViews.first?.subviews.compactMap { $0 as? PdfTiledView }.first
                let l = v?.layer as? CATiledLayer
                SelfTest.log(v == nil || (l?.levelsOfDetail ?? 0) >= 7 ? "tiles PASS" : "tiles FAIL")
            }),
            ("since 1031: tapping the current tab renames, and the tab shows the new name", { [weak self] in
                guard let s = self, let tabs = s.chrome.tabs else { SelfTest.log("tab rename SKIP (no tabs)"); return }
                let old = s.config.title
                s.applyRename(old + " 2")
                func labels(_ v: UIView) -> [String] { v.subviews.flatMap { ($0 as? UILabel).map { [$0.text ?? ""] } ?? labels($0) } }
                let ok = labels(tabs).contains(old + " 2")
                s.applyRename(old)
                SelfTest.log(ok && s.topBar.backgroundColor != nil ? "tab rename PASS (see-through header)" : "tab rename FAIL \(labels(tabs))")
            }),
            ("since 1027: rename box from the title", { [weak self] in self?.renameNotebook() }),
            ("since 1027: rename applied", { [weak self] in guard let s = self else { return }; let old = s.config.title; s.applyRename(old + " ✎"); SelfTest.log(s.titleLabel.text == old + " ✎" && s.titleLabel.gestureRecognizers?.isEmpty == false ? "rename PASS" : "rename FAIL"); s.applyRename(old) }),
            ("close editor → home (pets)", { [weak self] in self?.close("back") }),
            ("native shell: sidebar beside the web page", {
                guard let r = OrbitShell.root else { SelfTest.log("shell FAIL (not started)"); return }
                // the editor may still be closing: give it a moment
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                SelfTest.log(!r.isHidden && r.sidebar.frame.width > 200 ? "shell sidebar PASS (\(OrbitShell.state.docs.count) notebooks, route \(OrbitShell.state.route))" : "shell sidebar FAIL hidden=\(r.isHidden) width=\(r.bounds.width)")
                }
            }),
            ("native shell: Settings", {
                guard let r = OrbitShell.root else { return }
                r.go("/settings")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { SelfTest.log(r.section == "settings" && !r.settings.isHidden ? "shell settings PASS" : "shell settings FAIL \(r.section)") }
            }),
            ("native shell: Today", {
                guard let r = OrbitShell.root else { return }
                r.go("/")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let p = r.pages["/"]
                    SelfTest.log(r.section == "/" && p?.isHidden == false && (p?.stack.arrangedSubviews.count ?? 0) > 1 ? "shell Today PASS" : "shell Today FAIL \(r.section)")
                }
            }),
            ("native shell: Planner", {
                guard let r = OrbitShell.root else { return }
                r.go("/planner")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let p = r.pages["/planner"]
                    SelfTest.log(r.section == "/planner" && p?.isHidden == false && (p?.stack.arrangedSubviews.count ?? 0) > 1 ? "shell Planner PASS" : "shell Planner FAIL \(r.section)")
                }
            }),
            ("native shell: Tasks", {
                guard let r = OrbitShell.root else { return }
                r.go("/tasks")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let p = r.pages["/tasks"]
                    SelfTest.log(r.section == "/tasks" && p?.isHidden == false && (p?.stack.arrangedSubviews.count ?? 0) > 1 ? "shell Tasks PASS" : "shell Tasks FAIL \(r.section)")
                }
            }),
            ("native shell: Projects", {
                guard let r = OrbitShell.root else { return }
                r.go("/projects")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let p = r.pages["/projects"]
                    SelfTest.log(r.section == "/projects" && p?.isHidden == false && (p?.stack.arrangedSubviews.count ?? 0) > 1 ? "shell Projects PASS" : "shell Projects FAIL \(r.section)")
                }
            }),
            ("native shell: Focus", {
                guard let r = OrbitShell.root else { return }
                r.go("/focus")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let p = r.pages["/focus"]
                    SelfTest.log(r.section == "/focus" && p?.isHidden == false && (p as? ShellFocus)?.stage.window != nil ? "shell Focus PASS" : "shell Focus FAIL \(r.section)")
                }
            }),
            ("native shell: Study With Me", {
                guard let r = OrbitShell.root else { return }
                r.go("/study")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let p = r.pages["/study"]
                    SelfTest.log(r.section == "/study" && p?.isHidden == false && (p?.stack.arrangedSubviews.count ?? 0) > 1 ? "shell Study With Me PASS" : "shell Study With Me FAIL \(r.section)")
                }
            }),
            ("native shell: Insights", {
                guard let r = OrbitShell.root else { return }
                r.go("/analytics")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let p = r.pages["/analytics"]
                    SelfTest.log(r.section == "/analytics" && p?.isHidden == false && (p?.stack.arrangedSubviews.count ?? 0) > 1 ? "shell Insights PASS" : "shell Insights FAIL \(r.section)")
                }
            }),
            ("native shell: Recycle Bin", {
                guard let r = OrbitShell.root else { return }
                r.go("/trash")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let p = r.pages["/trash"]
                    SelfTest.log(r.section == "/trash" && p?.isHidden == false && (p?.stack.arrangedSubviews.count ?? 0) > 1 ? "shell Recycle Bin PASS" : "shell Recycle Bin FAIL \(r.section)")
                }
            }),
            ("native shell: My Workspace", {
                guard let r = OrbitShell.root else { return }
                r.go("/workspace")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    let p = r.pages["/workspace"]
                    SelfTest.log(r.section == "/workspace" && p?.isHidden == false && (p?.stack.arrangedSubviews.count ?? 0) > 1 ? "shell My Workspace PASS" : "shell My Workspace FAIL \(r.section)")
                }
            }),
            ("native shell: collapse the sidebar", {
                guard let r = OrbitShell.root else { return }
                let was = ShellRootView.collapsed
                if was { r.toggleCollapsed() }
                r.toggleCollapsed()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    let ok = r.sidebar.frame.width == 76
                    SelfTest.log(ok ? "shell collapse PASS" : "shell collapse FAIL \(r.sidebar.frame.width)")
                }
            }),
            ("native shell: expand the sidebar again", {
                guard let r = OrbitShell.root else { return }
                if ShellRootView.collapsed { r.toggleCollapsed() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { SelfTest.log(r.sidebar.frame.width == 264 ? "shell expand PASS" : "shell expand FAIL") }
            }),
            ("native shell: Today after Notebooks (stays on Today)", {
                guard let r = OrbitShell.root else { return }
                r.go("/documents")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    r.go("/")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        SelfTest.log(r.section == "/" ? "shell today tab PASS" : "shell today tab FAIL (on \(r.section))")
                    }
                }
            }),
            ("native shell: Return adds a task", {
                guard let r = OrbitShell.root else { return }
                r.go("/")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    guard let page = r.pages["/"], let f = ShellPage.entry(in: page.stack, key: "shell-today-add") as? ShellEntry else { SelfTest.log("shell return adds FAIL (no field)"); return }
                    f.becomeFirstResponder()
                    f.text = "Selftest planned task"
                    _ = f.textFieldShouldReturn(f)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                        let ok = OrbitShell.state.tasks.contains { $0.str("title") == "Selftest planned task" }
                        let still = ShellPage.firstEntry(in: page.stack) != nil
                        SelfTest.log(ok ? "shell return adds PASS (keyboard kept \(still))" : "shell return adds FAIL")
                    }
                }
            }),
            ("native shell: search keeps the keyboard", {
                guard let r = OrbitShell.root else { return }
                r.go("/documents")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    r.notebooks.focusSearch()
                    guard let f = ShellPage.firstEntry(in: r.notebooks) else { SelfTest.log("shell search FAIL (no focus)"); return }
                    f.text = "Self"
                    f.sendActions(for: .editingChanged)
                    r.apply(OrbitShell.state)
                    f.text = "Selft"
                    f.sendActions(for: .editingChanged)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        let ok = f.isFirstResponder && f.window != nil && f.text == "Selft"
                        SelfTest.log(ok ? "shell search keeps keyboard PASS" : "shell search keeps keyboard FAIL")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                            f.text = ""
                            f.sendActions(for: .editingChanged)
                            f.resignFirstResponder()
                        }
                    }
                }
            }),
            ("native shell: folders inside folders", {
                guard let r = OrbitShell.root else { return }
                OrbitShell.command("newFolder", ["name": "Selftest School", "parentId": ""])
                // wait for the new folder (up to 6 s: the web app may be busy)
                func found(_ tries: Int, _ go: @escaping (ShellFolder) -> Void) {
                    if let a = OrbitShell.state.folders.first(where: { $0.name == "Selftest School" }) { go(a); return }
                    if tries == 0 { SelfTest.log("shell folders FAIL (no folder)"); return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { found(tries - 1, go) }
                }
                found(12) { a in
                    OrbitShell.command("newFolder", ["name": "Year 2", "parentId": a.id])
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                        r.notebooks.open(folder: a.id)
                        r.go("/documents")
                        let nested = OrbitShell.state.folders.contains { $0.name == "Year 2" && $0.parentId == a.id }
                        SelfTest.log(nested && r.notebooks.folder == a.id ? "shell folders PASS" : "shell folders FAIL nested=\(nested) open=\(r.notebooks.folder == a.id)")
                    }
                }
            }),
            ("native shell: an empty folder (the New folder tile on its own)", {
                // a folder with no folders inside it (earlier steps may have put one in Year 2)
                let fs = OrbitShell.state.folders
                guard let r = OrbitShell.root, let y2 = fs.first(where: { f in !fs.contains { $0.parentId == f.id } }) else { SelfTest.log("shell empty folder SKIP"); return }
                r.notebooks.open(folder: y2.id)
                r.go("/documents")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    // no New folder tile in a folder without folders; the New folder button sits by Import
                    func find(_ v: UIView, _ id: String) -> UIView? { v.accessibilityIdentifier == id ? v : v.subviews.lazy.compactMap { find($0, id) }.first }
                    // what's on screen (reused cells from the last folder can still hold an old tile)
                    let grid = find(r.notebooks, "shell-notebooks") as? UICollectionView
                    let tile = (grid?.numberOfItems(inSection: 1) ?? 1) > 0 ? grid : nil
                    let button = find(r.notebooks, "shell-new-folder")
                    SelfTest.log(tile == nil && button != nil ? "shell empty folder PASS" : "shell empty folder FAIL tile=\(tile != nil) button=\(button != nil)")
                }
            }),
            ("native shell: select several notebooks", {
                guard let r = OrbitShell.root else { return }
                r.notebooks.open(folder: "")
                r.go("/documents")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    func find(_ v: UIView, _ id: String) -> UIView? { v.accessibilityIdentifier == id ? v : v.subviews.lazy.compactMap { find($0, id) }.first }
                    let sel = find(r.notebooks, "shell-select") != nil
                    r.notebooks.setSelecting(true, with: OrbitShell.state.docs.first?.id)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        let done = find(r.notebooks, "shell-select-done") != nil, move = find(r.notebooks, "shell-select-move") != nil
                        let n = r.notebooks.picked.count
                        r.notebooks.setSelecting(false)
                        SelfTest.log(sel && done && move && n == (OrbitShell.state.docs.isEmpty ? 0 : 1) ? "shell select PASS" : "shell select FAIL sel=\(sel) done=\(done) move=\(move) n=\(n)")
                    }
                }
            }),
            ("native shell: select a folder, its menu and colours", {
                guard let r = OrbitShell.root, let f = OrbitShell.state.folders.first else { SelfTest.log("shell folder select PASS (no folders to pick)"); return }
                r.notebooks.open(folder: f.parentId)
                r.go("/documents")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    func find(_ v: UIView, _ label: String) -> UIView? { v.accessibilityLabel == label && !v.isHidden ? v : v.subviews.lazy.compactMap { find($0, label) }.first }
                    let chev = find(r.notebooks, "\(f.name) options") != nil
                    let colours = ShellFolderShape.colourMenu(current: ShellFolderShape.defaultColour) { _ in }.children.count == ShellFolderShape.colours.count
                    r.notebooks.setSelecting(true, with: f.id)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        let n = r.notebooks.pickedFolders.count
                        let colourBtn = find(r.notebooks, "Folder colour") != nil
                        r.notebooks.setSelecting(false)
                        SelfTest.log(chev && colours && n == 1 && colourBtn ? "shell folder select PASS" : "shell folder select FAIL chev=\(chev) colours=\(colours) n=\(n) colourBtn=\(colourBtn)")
                    }
                }
            }),
            ("native shell: focus cookie oven + presets", {
                guard let r = OrbitShell.root else { return }
                UserDefaults.standard.set("cookie", forKey: "orbit-focus-look")
                r.go("/focus")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    func find(_ v: UIView, _ id: String) -> UIView? { v.accessibilityIdentifier == id ? v : v.subviews.lazy.compactMap { find($0, id) }.first }
                    let oven = find(r, "shell-focus-oven") != nil, p50 = (r.pages["/focus"] as? ShellFocus)?.stage.lengthMenu().children.count == 5, look = find(r, "shell-focus-look") != nil
                    UserDefaults.standard.set("timer", forKey: "orbit-focus-look")
                    SelfTest.log(oven && p50 && look ? "shell cookie oven PASS" : "shell cookie oven FAIL oven=\(oven) p50=\(p50) look=\(look)")
                    r.go("/documents")
                }
            }),
            ("native shell: where should this go", {
                guard let r = OrbitShell.root else { return }
                r.notebooks.askWhere(title: "Where should this go?", subtitle: "Lecture 5.pdf", button: "Import here", start: r.notebooks.folder) { _ in }
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                    let nav = r.host?.presentedViewController as? UINavigationController
                    let ok = nav?.viewControllers.first is ShellFolderPicker
                    SelfTest.log(ok ? "shell where-to PASS" : "shell where-to FAIL")
                    nav?.dismiss(animated: false)
                    r.notebooks.open(folder: "")
                }
            }),
            ("native shell: planner day", {
                guard let r = OrbitShell.root else { return }
                let ten = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: Date())!
                OrbitShell.command("addTask", ["title": "Selftest block", "dueDate": ShellDates.key(ten), "scheduledStart": ten.timeIntervalSince1970 * 1000, "estimateMinutes": 60])
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    r.go("/planner")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        func find(_ v: UIView, _ id: String) -> UIView? { v.accessibilityIdentifier == id ? v : v.subviews.lazy.compactMap { find($0, id) }.first }
                        let page = r.pages["/planner"] ?? UIView()
                        let ok = find(page, "planner-day") != nil && find(page, "day-block-task") != nil
                        SelfTest.log(ok ? "shell planner day PASS" : "shell planner day FAIL")
                    }
                }
            }),
            ("native shell: Paper planner layout (Pink) — Today", {
                guard let r = OrbitShell.root else { return }
                OrbitShell.command("settings", ["patch": ["uiStyle": "paper", "paperPalette": "pink", "cute": false]])
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    r.go("/")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        let ok = OrbitShell.state.theme.paper && !r.paperBar.isHidden && r.sidebar.isHidden && r.content.frame.minY > 40
                        SelfTest.log(ok ? "shell paper layout PASS" : "shell paper layout FAIL paper=\(OrbitShell.state.theme.paper) bar=\(!r.paperBar.isHidden)")
                    }
                }
            }),
            ("native shell: Paper planner layout — Notebooks", {
                guard let r = OrbitShell.root else { return }
                r.notebooks.open(folder: "")
                r.go("/documents")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    SelfTest.log(r.paperBar.isHidden ? "shell paper notebooks FAIL" : "shell paper notebooks PASS")
                }
            }),
            ("native shell: Paper planner layout — Planner (Sage)", {
                guard let r = OrbitShell.root else { return }
                OrbitShell.command("settings", ["patch": ["paperPalette": "sage"]])
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { r.go("/planner") }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    SelfTest.log(r.paperBar.isHidden ? "shell paper planner FAIL" : "shell paper planner PASS")
                }
            }),
            ("native shell: Café mode is native (Focus page, keeps the tabs)", {
                guard let r = OrbitShell.root else { return }
                UserDefaults.standard.set("cafe", forKey: "orbit-focus-look")
                r.go("/focus")
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                    func find(_ v: UIView, _ id: String) -> UIView? { v.accessibilityIdentifier == id ? v : v.subviews.lazy.compactMap { find($0, id) }.first }
                    let cafe = find(r, "cafe")
                    let ok = (r.focusFull || !r.paperBar.isHidden) && !r.content.isHidden && cafe?.window != nil
                    SelfTest.log(ok ? "shell cafe native PASS" : "shell cafe native FAIL bar=\(!r.paperBar.isHidden) page=\(!r.content.isHidden) cafe=\(cafe?.window != nil)")
                    UserDefaults.standard.set("timer", forKey: "orbit-focus-look")
                }
            }),
            ("native shell: start screen gone, no web layout under the pages", {
                guard let r = OrbitShell.root, let host = r.window?.rootViewController else { return }
                let gate = ShellGate.gate(for: host)
                SelfTest.log(gate.superview == nil ? "start screen gone PASS" : "start screen gone FAIL")
            }),
            ("native shell: switch themes quickly (Paper palettes, Samut, Cute, Midnight)", {
                let looks: [[String: Any]] = [
                    ["uiStyle": "paper", "paperPalette": "muted"], ["uiStyle": "paper", "paperPalette": "blush"], ["uiStyle": "original", "cute": true],
                    ["uiStyle": "paper", "paperPalette": "ocean"], ["uiStyle": "midnight"], ["uiStyle": "paper", "paperPalette": "pink"], ["uiStyle": "minimal"],
                ]
                for (i, l) in looks.enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.35) {
                        OrbitShell.command("settings", ["patch": l])
                        OrbitShell.root?.go(["/", "/documents", "/planner", "/focus", "/settings", "/tasks", "/study"][i % 7])
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { SelfTest.log("shell theme switching PASS (no crash)") }
            }),
            ("native shell: back to Samut", {
                guard let r = OrbitShell.root else { return }
                OrbitShell.command("settings", ["patch": ["uiStyle": "original", "cute": true]])
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    r.go("/documents")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        SelfTest.log(r.paperBar.isHidden && !r.sidebar.isHidden ? "shell back to orbit PASS" : "shell back to orbit FAIL")
                    }
                }
            }),
            ("native shell: New notebook sheet", {
                guard let r = OrbitShell.root else { return }
                r.go("/documents")
                r.notebooks.newNotebook()
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                    let nav = r.host?.presentedViewController as? UINavigationController
                    let ok = nav?.viewControllers.first is ShellNewNotebook
                    SelfTest.log(ok ? "shell new notebook sheet PASS" : "shell new notebook sheet FAIL")
                    nav?.dismiss(animated: false)
                }
            }),
            ("native shell: Create in the New notebook sheet opens it by itself", {
                guard let r = OrbitShell.root else { return }
                r.go("/documents")
                r.notebooks.newNotebook()
                SelfTest.busy += 1
                func look(_ tries: Int, _ ready: @escaping () -> Bool, _ then: @escaping (Bool) -> Void) {
                    if ready() { return then(true) }
                    guard tries > 0 else { return then(false) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { look(tries - 1, ready, then) }
                }
                let sheet: () -> ShellNewNotebook? = { (r.host?.presentedViewController as? UINavigationController)?.viewControllers.first as? ShellNewNotebook }
                look(60, { sheet().map { $0.view.window != nil && $0.navigationController?.isBeingPresented == false } ?? false }) { up in
                    guard up, let s = sheet() else { SelfTest.log("new notebook opens FAIL (no sheet)"); SelfTest.busy -= 1; return }
                    let t = Date()
                    s.create()
                    look(80, { ShellNotebooks.openEditor()?.view.window != nil }) { ok in
                        SelfTest.log(ok ? "new notebook opens PASS (\(Int(Date().timeIntervalSince(t) * 1000)) ms)" : "new notebook opens FAIL")
                        let s0: String = ShellNotebooks.openEditor()?.config.docId ?? ""
                        ShellNotebooks.openEditor()?.close("back")
                        // the library is there at once, not when the web app has finished saving
                        SelfTest.log(!r.isHidden && r.section == "notebooks" ? "back at once PASS" : "back at once FAIL (hidden \(r.isHidden), \(r.section))")
                        // the same notebook tapped again straight away opens again
                        let id = s0
                        look(40, { ShellNotebooks.openEditor() == nil }) { _ in
                            OrbitShell.command("openDoc", ["id": id])
                            look(80, { ShellNotebooks.openEditor()?.view.window != nil }) { again in
                                SelfTest.log(again ? "open again at once PASS" : "open again at once FAIL")
                                ShellNotebooks.openEditor()?.close("back")
                                look(40, { ShellNotebooks.openEditor() == nil }) { _ in SelfTest.busy -= 1 }
                            }
                        }
                    }
                }
            }),
            ("native shell: import options", {
                guard let r = OrbitShell.root else { return }
                r.notebooks.askWhere(title: "Where should this go?", subtitle: "Lecture 5.pdf", button: "Import here", start: "", importing: true, extra: { _ in }) { _ in }
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                    let nav = r.host?.presentedViewController as? UINavigationController
                    let ok = (nav?.viewControllers.first as? ShellFolderPicker)?.importing == true
                    SelfTest.log(ok ? "shell import options PASS" : "shell import options FAIL")
                    nav?.dismiss(animated: false)
                }
            }),
            ("native shell: search inside notebooks", {
                guard let r = OrbitShell.root else { return }
                r.go("/documents")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    r.notebooks.search("the")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                        func find(_ v: UIView) -> Bool { (v as? UICollectionView).map { $0.numberOfSections > 3 && $0.numberOfItems(inSection: 3) > 0 } ?? v.subviews.contains(where: find) }
                        SelfTest.log(find(r.notebooks) ? "shell content search PASS" : "shell content search FAIL")
                        r.notebooks.search("")
                    }
                }
            }),
            ("native shell: sidebar open notebooks pinned, groups fold", {
                guard let r = OrbitShell.root else { return }
                r.go("/")
                ShellSidebar.closed = ["Review"]
                r.sidebar.reset()
                r.apply(OrbitShell.state)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    func labels(_ v: UIView) -> [String] { ((v as? UILabel)?.text.map { [$0] } ?? []) + v.subviews.flatMap(labels) }
                    let all = labels(r.sidebar)
                    let ok = !all.contains("Insights") && !all.contains("Recycle Bin") && !all.contains("Add to today")
                    SelfTest.log(ok ? "shell sidebar fold PASS" : "shell sidebar fold FAIL \(all.prefix(20))")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                        ShellSidebar.closed = []
                        r.sidebar.reset()
                        r.apply(OrbitShell.state)
                    }
                }
            }),
            ("native shell: project details", {
                guard let r = OrbitShell.root else { return }
                r.go("/projects")
                let id = OrbitShell.state.projects.first?.str("id") ?? "none"
                let nav = UINavigationController(rootViewController: ShellProjectDetail(id: id))
                nav.modalPresentationStyle = .formSheet
                r.present(nav)
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                    let ok = nav.viewIfLoaded?.window != nil
                    SelfTest.log(ok ? "shell project details PASS" : "shell project details FAIL")
                    nav.dismiss(animated: false)
                }
            }),
            ("native shell: import sheet", {
                guard let r = OrbitShell.root else { return }
                r.go("/documents")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    r.notebooks.importFiles()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                        let top = r.host?.presentedViewController
                        let ok = top is UIAlertController
                        SelfTest.log(ok ? "shell import sheet PASS" : "shell import sheet FAIL")
                        top?.dismiss(animated: false)
                    }
                }
            }),
            ("native shell: every settings page, and the search", {
                guard let r = OrbitShell.root else { return }
                r.go("/settings")
                var empty: [String] = []
                for id in ["account", "appearance", "bars", "menu", "pets", "pencil", "paper", "handwriting", "storage", "calendars", "reminders", "data", "about"] {
                    r.settings.open(id)
                    if r.settings.pageId != id || r.settings.rowCount == 0 { empty.append(id) }
                }
                r.settings.search("pressure")
                let hits = r.settings.rowCount
                r.settings.search("zzz")
                let none = r.settings.rowCount
                r.settings.search("")
                SelfTest.log(empty.isEmpty && hits >= 2 && none == 0 ? "shell settings pages PASS" : "shell settings pages FAIL (empty \(empty), pressure \(hits), nonsense \(none))")
                r.settings.open("appearance")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    SelfTest.picture("settings-look")
                    r.settings.open("lookup")
                    SelfTest.picture("settings-lookup")
                    r.settings.open("storage")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                        SelfTest.picture("settings-storage")
                        r.settings.open("bars")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                            SelfTest.picture("settings-bars")
                            r.settings.search("back")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { SelfTest.picture("settings-search"); r.settings.search(""); r.settings.open("appearance") }
                        }
                    }
                }
            }),
            ("native shell: settings account & calendars", {
                guard let r = OrbitShell.root else { return }
                r.go("/settings")
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                    func texts(_ v: UIView) -> [String] { ((v as? UILabel)?.text.map { [$0] } ?? []) + v.subviews.flatMap(texts) }
                    r.settings.open("account"); r.settings.layoutIfNeeded()
                    var all = texts(r.settings)
                    r.settings.open("calendars"); r.settings.layoutIfNeeded()
                    all += texts(r.settings)
                    let ok = (all.contains("Show iPad calendars") || all.contains("Show iPhone calendars")) && all.contains(where: { $0 == "Sign in" || $0 == "Sync" })
                    SelfTest.log(ok ? "shell settings account & calendars PASS" : "shell settings account & calendars FAIL")
                }
            }),
            ("native shell: import Word and PowerPoint, docx", {
                guard let r = OrbitShell.root else { return }
                let src = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("thai.docx")
                guard FileManager.default.fileExists(atPath: src.path) else { SelfTest.log("own reader SKIP (no sample)"); return }
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("Thai docx.docx")
                try? FileManager.default.removeItem(at: tmp)
                try? FileManager.default.copyItem(at: src, to: tmp)
                r.go("/documents")
                OrbitShell.command("importPaths", ["paths": [tmp.path], "names": ["Thai docx.docx"], "folderId": ""])
                SelfTest.busy += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { // (it says PASS or FAIL itself: office.ts)
                    SelfTest.picture("own-reader-docx"); SelfTest.busy -= 1
                }
            }),
            ("native shell: import Word and PowerPoint, pptx", {
                guard let r = OrbitShell.root else { return }
                let src = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("thai.pptx")
                guard FileManager.default.fileExists(atPath: src.path) else { SelfTest.log("own reader SKIP (no sample)"); return }
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("Thai pptx.pptx")
                try? FileManager.default.removeItem(at: tmp)
                try? FileManager.default.copyItem(at: src, to: tmp)
                r.go("/documents")
                OrbitShell.command("importPaths", ["paths": [tmp.path], "names": ["Thai pptx.pptx"], "folderId": ""])
                SelfTest.busy += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { // (it says PASS or FAIL itself: office.ts)
                    SelfTest.picture("own-reader-pptx"); SelfTest.busy -= 1
                }
            }),
            ("native shell: import and open a Thai PDF", {
                guard let r = OrbitShell.root else { return }
                let src = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("selftest-thai.pdf")
                guard FileManager.default.fileExists(atPath: src.path) else { SelfTest.log("thai pdf SKIP (no sample)"); return }
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("Thai test.pdf")
                try? FileManager.default.removeItem(at: tmp)
                try? FileManager.default.copyItem(at: src, to: tmp)
                r.go("/documents")
                SelfTest.log("thai pdf importing")
                OrbitShell.command("importPaths", ["paths": [tmp.path], "names": ["Thai test.pdf"], "folderId": ""])
                // the notebook is there at once, saying how far the file is; then its pages come in
                SelfTest.busy += 1
                var card = false, looks = 0
                func watch() {
                    looks += 1
                    let e = ShellNotebooks.openEditor()
                    let v = e?.view.viewWithTag(ImportingView.tagNumber)
                    if v != nil, !card { card = true; SelfTest.picture("importing") }
                    let pdf = e?.config.pages.first?.fileId != nil
                    if (card && v == nil && pdf) || looks > 200 {
                        SelfTest.log(card && pdf && v == nil ? "import opens first PASS" : "import opens first FAIL (said \(card), pages \(pdf), gone \(v == nil))")
                        SelfTest.busy -= 1
                        return
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { watch() }
                }
                watch()
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                    let ok = OrbitShell.state.docs.contains { $0.title.hasPrefix("Thai test") }
                    SelfTest.log(ok ? "thai pdf import PASS (still running after opening)" : "thai pdf import FAIL (not in the library)")
                }
            }),
            ("native shell: the imported PDF opens below the toolbar, then closes", {
                var vc = OrbitShell.root?.window?.rootViewController
                while let v = vc, !(v is EditorViewController) { vc = v.presentedViewController }
                guard let e = vc as? EditorViewController else { SelfTest.log("page below toolbar SKIP (not open)"); return }
                let y = e.scroll.contentOffset.y, top = e.scroll.contentInset.top
                SelfTest.log(abs(y + top) < 1 ? "page below toolbar PASS" : "page below toolbar FAIL (at \(y), room \(top))")
                e.close("back")
            }),
            ("native shell: Notebooks (stays for the last picture)", {
                guard let r = OrbitShell.root else { return }
                r.go("/documents")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { SelfTest.log(r.section == "notebooks" && !r.notebooks.isHidden ? "shell notebooks PASS" : "shell notebooks FAIL \(r.section)") }
            }),
        ]
        // My handwriting: its notebook steps before the editor closes, its library steps before the last one
        var all = full
        if let i = all.firstIndex(where: { $0.0 == "close editor → home (pets)" }) { all.insert(contentsOf: flashcardSelfTestSteps(), at: i) }
        if let i = all.firstIndex(where: { $0.0 == "close editor → home (pets)" }) { all.insert(contentsOf: practiceSelfTestSteps(), at: i) }
        if let i = all.firstIndex(where: { $0.0 == "close editor → home (pets)" }) { all.insert(contentsOf: handwritingSelfTestSteps(), at: i) }
        if let i = all.firstIndex(where: { $0.0 == "close editor → home (pets)" }) { all.insert(("own sticker from a drawing", { [weak self] in self?.testSticker() }), at: i) }
        if let i = all.firstIndex(where: { $0.0.hasPrefix("native shell: Notebooks (stays") }) { all.insert(contentsOf: EditorViewController.handwritingShellSteps(), at: i) }
        if let i = all.firstIndex(where: { $0.0.hasPrefix("native shell: Notebooks (stays") }) { all.insert(contentsOf: EditorViewController.todayShellSteps(), at: i) }
        if let i = all.firstIndex(where: { $0.0 == "native shell: collapse the sidebar" }) { all.insert(contentsOf: EditorViewController.designPictureSteps(), at: i) }
        if let i = all.firstIndex(where: { $0.0.hasPrefix("native shell: Notebooks (stays") }) { all.insert(contentsOf: EditorViewController.focusShellSteps(), at: i) }
        if let i = all.firstIndex(where: { $0.0 == "close editor → home (pets)" }) { all.insert(contentsOf: speedSelfTestSteps(), at: i) }
        if let i = all.firstIndex(where: { $0.0.hasPrefix("native shell: Notebooks (stays") }) { all.insert(contentsOf: EditorViewController.speedShellSteps(), at: i) }
        if let i = all.firstIndex(where: { $0.0.hasPrefix("native shell: Notebooks (stays") }) { all.insert(contentsOf: EditorViewController.widgetShellSteps(), at: i) }
        let steps: [(String, () -> Void)] = SelfTest.tour ? paperTour() : SelfTest.only.isEmpty ? all
            : all.filter { step in SelfTest.only.contains { step.0.contains($0) } }
        selfTestFirstTool = tool
        // heartbeat: when these stop, the main thread froze
        var beat = 0
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in beat += 1; SelfTest.log("alive \(beat * 2)s") }
        var i = 0
        var waited = 0
        func next() {
            if SelfTest.busy > 0, waited < 90 {
                waited += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { next() }
                return
            }
            SelfTest.busy = 0
            waited = 0
            // close what the last step opened (sheets, popovers), then the next step
            let go = {
                guard i < steps.count else {
                    // at last every button of the app, pressed once (Shell/ShellPressTest.swift)
                    if SelfTest.tour || !SelfTest.only.isEmpty { SelfTest.log("done") } else { PressTest.start { SelfTest.log("done") } }
                    return
                }
                let (name, run) = steps[i]
                i += 1
                SelfTest.log("step \(i)/\(steps.count) \(name)")
                run()
                // native shell pages stay long enough for the workflow's screenshot (one every few seconds)
                DispatchQueue.main.asyncAfter(deadline: .now() + (SelfTest.tour ? 4.5 : name.hasPrefix("native shell") ? 9 : 3)) { next() }
            }
            let keep = i < steps.count && ["focus pause", "focus resume", "focus panel (café)", "focus panel: rooms keep their places", "focus mode short break"].contains(steps[i].0)
            if let p = presentedViewController, !p.isBeingDismissed, !keep {
                SelfTest.log("dismiss \(type(of: p))")
                p.dismiss(animated: false) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { go() } }
            } else { go() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { next() }
    }

    /// every page and sheet in Paper (palettes, light and dark); "snap <name>" asks the workflow for a screenshot
    func paperTour() -> [(String, () -> Void)] {
        var out: [(String, () -> Void)] = []
        // the app draws its own window to a picture (sheets included), in Documents/tour, right when the page is ready
        func snap(_ n: String) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }).first else { return }
                let img = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in _ = w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
                let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tour", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                SelfTest.shot += 1
                try? img.jpegData(compressionQuality: 0.7)?.write(to: dir.appendingPathComponent(String(format: "%03d-%@.jpg", SelfTest.shot, n)))
                SelfTest.log("snap \(n)")
            }
        }
        // close every sheet that's open (from the top)
        func closeAll() {
            guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }).first, var top = w.rootViewController else { return }
            while let p = top.presentedViewController, !(p is EditorViewController) { top = p }
            if top !== w.rootViewController { top.presentingViewController?.dismiss(animated: false) }
        }
        // the editor's tools, each in a named screenshot (the review's pictures)
        out.append(("tour editor: sample page", { [weak self] in
            guard let self = self, let page = self.pageViews.first else { return }
            let owner = page.page.ownerId
            let now = isoNow()
            var data = self.textDefaults()
            data["variant"] = "heading"; data["text"] = "Pharmacokinetics"; data["fontSize"] = 30.0; data.removeValue(forKey: "items")
            let d: [String: Any] = ["id": newId(), "ownerId": owner, "type": "text", "x": 80.0, "y": 70.0, "width": 520.0, "height": 44.0, "rotation": 0,
                                    "z": self.model.nextZ(owner), "locked": false, "data": data, "createdAt": now, "updatedAt": now]
            if let o = EdObject(d) { self.model.commit([(o.id, o)]) }
            for (i, st) in UnderlineStyle.allCases.enumerated() {
                self.config.shape["underline"] = st.rawValue
                self.config.shape["stroke"] = i % 3 == 0 ? "#1d3a8a" : i % 3 == 1 ? "#5b9bd5" : "#1d1d1f"
                self.addUnderline(page: page, from: CGPoint(x: 90, y: 150 + CGFloat(i) * 30), to: CGPoint(x: 420, y: 150 + CGFloat(i) * 30))
            }
            self.config.shape["underline"] = "straight"; self.config.shape["stroke"] = "#1d1d1f"
            _ = self.glyphStrokes("half-life", x: 90, baseline: 500, size: 34, owner: owner)
            snap("editor-sample-underlines")
        }))
        out.append(("tour editor: underline tool", { [weak self] in self?.setUnderlineTool(); snap("editor-underline-tool") }))
        out.append(("tour editor: tape tool", { [weak self] in
            guard let self = self else { return }
            self.selfTestWashi()
            self.setTapeTool()
            snap("editor-tape-tool")
        }))
        out.append(("tour editor: tape customise panel", { [weak self] in
            guard let self = self else { return }
            func find(_ v: UIView) -> UIView? { v.accessibilityIdentifier == "tape-customise" ? v : v.subviews.lazy.compactMap(find).first }
            guard let b = find(self.view) else { snap("editor-tape-panel"); return }
            self.openTapePanel(from: b)
            snap("editor-tape-panel")
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.presentedViewController?.dismiss(animated: false) }
        }))
        out.append(("tour editor: pen panel", { [weak self] in
            guard let self = self else { return }
            self.setTool(.ink(.ballpoint))
            self.openPenTypePanel(from: self.toolStack.arrangedSubviews.first { $0.accessibilityIdentifier == "tool:pen" } ?? self.toolStack)
            snap("editor-pen-panel")
        }))
        out.append(("tour editor: laser pointer", { [weak self] in
            guard let self = self else { return }
            self.setTool(.laser); self.laserPointer = true; self.rebuildTools()
            self.movePointer(to: CGPoint(x: self.view.bounds.midX, y: self.view.bounds.midY))
            snap("editor-laser-pointer")
        }))
        out.append(("tour editor: calculator", { [weak self] in
            guard let self = self else { return }
            self.fadePointer(); self.laserPointer = false; self.setTool(.ink(.ballpoint))
            self.toggleCalculator()
            snap("editor-calculator")
        }))
        out.append(("tour editor: ruler", { [weak self] in self?.toggleCalculator(); self?.toggleRuler(); snap("editor-ruler") }))
        out.append(("tour editor: layers", { [weak self] in self?.toggleRuler(); self?.openLayers(); snap("editor-layers") }))
        out.append(("tour editor: search", { [weak self] in self?.openSearch(); snap("editor-search") }))
        out.append(("tour editor: signature", { [weak self] in self?.newSignature(); snap("editor-signature") }))
        out.append(("tour editor: pictures", { [weak self] in guard let self = self else { return }; self.openPhotoStrip(from: self.toolStack); snap("editor-pictures") }))
        out.append(("tour editor: stickers", { [weak self] in self?.openStickers(); snap("editor-stickers") }))
        out.append(("tour editor: first-run tour", { [weak self] in
            guard let self = self else { return }
            OrbitTour.show(in: self.view)
            snap("editor-tour-card")
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.view.window?.subviews.filter { $0 is TourView }.forEach { $0.removeFromSuperview() } }
        }))
        out.append(("tour: some things to show", { [weak self] in
            let now = Date().timeIntervalSince1970 * 1000
            OrbitShell.command("addTask", ["title": "Read chapter 4", "dueDate": ShellDates.key()])
            OrbitShell.command("addTask", ["title": "Lab report draft", "dueDate": ShellDates.key(Date().addingTimeInterval(86400 * 2))])
            OrbitShell.command("addProject", ["name": "COIL presentation", "color": "#af52de"])
            OrbitShell.command("saveEvent", ["title": "Pharmacology lecture", "start": now + 3_600_000, "end": now + 7_200_000, "allDay": false, "notes": "", "location": "Room 301", "url": "", "repeat": "weekly", "repeatUntil": "", "alerts": [10], "color": "#ff9500", "target": "orbit", "newId": "tour-ev"])
            OrbitShell.command("saveEvent", ["title": "Exam week", "start": now + 86400_000 * 3, "end": now + 86400_000 * 4, "allDay": true, "notes": "", "location": "", "url": "", "repeat": "", "repeatUntil": "", "alerts": [], "color": "#34c759", "target": "orbit", "newId": "tour-ev2"])
            self?.close("back")
        }))
        let looks: [(String, [String: Any])] = [("pink-light", ["uiStyle": "paper", "paperPalette": "pink", "theme": "light", "cute": false]),
                                                ("sage-light", ["uiStyle": "paper", "paperPalette": "sage", "theme": "light"]),
                                                ("ocean-dark", ["uiStyle": "paper", "paperPalette": "ocean", "theme": "dark"]),
                                                ("classic-dark", ["uiStyle": "paper", "paperPalette": "classic", "theme": "dark"])]
        for (look, patch) in OrbitDevice.phone ? Array(looks.prefix(1)) + Array(looks.suffix(1)) : looks {
            out.append(("tour \(look): theme", { OrbitShell.command("settings", ["patch": patch]) }))
            let pages: [(String, String)] = [("today", "/"), ("notebooks", "/documents"), ("planner-day", "/planner"), ("tasks", "/tasks"), ("projects", "/projects"),
                                             ("focus", "/focus"), ("study", "/study"), ("insights", "/analytics"), ("workspace", "/workspace"), ("trash", "/trash"), ("settings", "/settings")]
            for (name, route) in pages {
                out.append(("tour \(look): \(name)", {
                    closeAll()
                    guard let r = OrbitShell.root else { return }
                    if route == "/documents" { r.notebooks.open(folder: "") }
                    UserDefaults.standard.set("timer", forKey: "orbit-focus-look")
                    r.go(route)
                    // a late "back" from the notebook closing earlier can land after this: go again before the picture
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if OrbitShell.state.route != route { r.go(route) } }
                    if route == "/planner" { (r.pages["/planner"] as? ShellPlanner)?.show(mode: 0) }
                    snap("\(look)-\(name)")
                }))
            }
            out.append(("tour \(look): planner-week", { (OrbitShell.root?.pages["/planner"] as? ShellPlanner)?.show(mode: 1); OrbitShell.root?.go("/planner"); snap("\(look)-planner-week") }))
            out.append(("tour \(look): planner-month", { (OrbitShell.root?.pages["/planner"] as? ShellPlanner)?.show(mode: 2); OrbitShell.root?.go("/planner"); snap("\(look)-planner-month") }))
            out.append(("tour \(look): event editor", {
                guard let r = OrbitShell.root else { return }
                (r.pages["/planner"] as? ShellPlanner)?.openEvent(nil)
                snap("\(look)-event-editor")
            }))
            out.append(("tour \(look): close", { closeAll() }))
            out.append(("tour \(look): cookie oven", {
                UserDefaults.standard.set("cookie", forKey: "orbit-focus-look")
                OrbitShell.root?.pages["/focus"]?.invalidate()
                OrbitShell.root?.go("/focus")
                snap("\(look)-cookie-oven")
            }))
            out.append(("tour \(look): project", {
                guard let r = OrbitShell.root, let p = OrbitShell.state.projects.first else { return }
                r.go("/projects")
                (r.pages["/projects"] as? ShellProjects)?.openDetail(p.str("id"))
                snap("\(look)-project")
            }))
            out.append(("tour \(look): close 2", { closeAll() }))
            out.append(("tour \(look): select notebooks", {
                guard let r = OrbitShell.root else { return }
                r.go("/documents")
                r.notebooks.setSelecting(true, with: OrbitShell.state.docs.first?.id)
                snap("\(look)-notebooks-select")
            }))
            out.append(("tour \(look): end select", { OrbitShell.root?.notebooks.setSelecting(false) }))
            out.append(("tour \(look): search", {
                guard let r = OrbitShell.root else { return }
                r.go("/documents")
                r.notebooks.search("chapter")
                snap("\(look)-search")
            }))
            out.append(("tour \(look): end search", { OrbitShell.root?.notebooks.search("") }))
            out.append(("tour \(look): open a notebook", {
                guard let d = OrbitShell.state.docs.first else { return }
                OrbitShell.command("openDoc", ["id": d.id])
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { SelfTest.log("snap \(look)-editor") }
            }))
            out.append(("tour \(look): close notebook", { ShellNotebooks.openEditor()?.close("back") }))
        }
        if OrbitDevice.phone {
            // the iPhone's own pictures: the first theme, the sheets, settings, the start screen, and on its side
            out.append(("tour phone: Samut theme", { OrbitShell.command("settings", ["patch": ["uiStyle": "original", "cute": false, "theme": "light"]]) }))
            for (n, route) in [("today", "/"), ("notebooks", "/documents"), ("tasks", "/tasks")] {
                out.append(("tour phone: \(n)", { closeAll(); OrbitShell.root?.go(route); snap("samut-\(n)") }))
            }
            out.append(("tour phone: new notebook", { OrbitShell.root?.go("/documents"); OrbitShell.root?.notebooks.newNotebook(); snap("samut-new-notebook") }))
            out.append(("tour phone: close", { closeAll() }))
            for id in ["appearance", "bars", "menu", "storage", "pencil", "pets", "about"] {
                out.append(("tour phone: settings \(id)", { OrbitShell.root?.go("/settings"); OrbitShell.root?.settings.open(id); snap("samut-settings-\(id)") }))
            }
            out.append(("tour phone: add a card", { OrbitShell.root?.go("/"); OrbitShell.root?.pages["/"]?.openCardsAdd(deck: nil); snap("samut-card-add") }))
            out.append(("tour phone: close 2", { closeAll() }))
            out.append(("tour phone: start screen", {
                guard let host = OrbitShell.root?.host else { return }
                let g = ShellGate.gate(for: host)
                g.apply(["kind": "signin"])
                snap("samut-start")
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { g.apply(["kind": "none"]) }
            }))
            func turn(_ side: Bool) {
                let sc = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
                if #available(iOS 16.0, *) { sc?.requestGeometryUpdate(.iOS(interfaceOrientations: side ? .landscapeRight : .portrait)) { e in SelfTest.log("turn: \(e)") } }
            }
            out.append(("tour phone: on its side", { turn(true); OrbitShell.root?.go("/"); snap("side-today") }))
            out.append(("tour phone: on its side, notebooks", { OrbitShell.root?.go("/documents"); snap("side-notebooks") }))
            out.append(("tour phone: on its side, focus", { OrbitShell.root?.go("/focus"); snap("side-focus") }))
            out.append(("tour phone: on its side, a notebook", { guard let d = OrbitShell.state.docs.first else { return }; OrbitShell.root?.go("/documents"); OrbitShell.command("openDoc", ["id": d.id]) }))
            out.append(("tour phone: on its side, a notebook 2", { snap("side-editor") }))
            out.append(("tour phone: upright, a notebook", { turn(false); ShellNotebooks.openEditor()?.setTool(.ink(.ballpoint)); snap("samut-editor") }))
            out.append(("tour phone: close notebook", { ShellNotebooks.openEditor()?.close("back") }))
            out.append(("tour phone: the walkthrough", { SamutWalk.start("main"); snap("samut-walk") }))
        }
        out.append(("tour: back to Samut", { OrbitShell.command("settings", ["patch": ["uiStyle": "original", "cute": true, "theme": "system"]]) }))
        return out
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
            // the frame goes with it: nothing left on page 1, the frame drawn on page 2 (shapes use the picture frame)
            let left = page.overlay.path != nil || (page.overlay.sublayers ?? []).contains { $0.name == "picture-knobs" || $0.name == "picture-x" }
            SelfTest.log(!left && next.overlay.path != nil ? "frame follows to page 2 PASS" : "frame follows to page 2 FAIL (left on page 1 \(left), on page 2 \(next.overlay.path != nil))")
        }
        clearSelection()
        // ink: the same layer moves along (no redrawing), and it is where the stroke is
        var ink = EdObject.newStroke(ownerId: page.page.ownerId, z: 2, abs: [300, 300, 0.5, 340, 330, 0.5, 380, 300, 0.5], tool: .ballpoint, color: "#1d1d1f", size: 2, pressure: true)
        ink.rotation = 20
        model.commit([(ink.id, ink)])
        if let first = page.layer(for: ink.id) as? CAShapeLayer {
            let c0 = ink.pageBounds
            selection = [ink.id]
            selectionOwner = page.page.ownerId
            beginSelDrag(.move, at: CGPoint(x: c0.midX, y: c0.midY))
            updateSelDrag(CGPoint(x: c0.midX + 40, y: c0.midY + 25))
            updateSelDrag(CGPoint(x: c0.midX + 90, y: c0.midY + 60))
            endSelDrag()
            let kept = page.layer(for: ink.id) === first
            let was = first.path?.boundingBox ?? .zero
            let seen = was.applying(first.affineTransform())
            let right = abs(seen.minX - was.minX - 90) < 0.5 && abs(seen.minY - was.minY - 60) < 0.5
            let saved = (model.objects[ink.id]?.json()["data"] as? [String: Any])?["points"] as? [Double]
            SelfTest.log(kept && right && saved?.count == 9 ? "ink drag PASS" : "ink drag FAIL (same layer \(kept), in place \(right), points saved \(saved?.count ?? 0))")
        } else { SelfTest.log("ink drag FAIL not drawn") }
        model.commit([(ink.id, nil)])
        // Snap to grid: a moved box lands on the 24-point grid
        config.snapToGrid = true
        selection = [id]
        selectionOwner = model.objects[id]?.ownerId ?? page.page.ownerId
        beginSelDrag(.move, at: CGPoint(x: 160, y: 140))
        updateSelDrag(CGPoint(x: 197, y: 171))
        let snapped = selectionBounds()
        endSelDrag()
        let onGrid: Bool = abs(snapped.minX.remainder(dividingBy: 24)) < 0.5 && abs(snapped.minY.remainder(dividingBy: 24)) < 0.5
        SelfTest.log(onGrid ? "snap to grid PASS" : "snap to grid FAIL (\(snapped.minX), \(snapped.minY))")
        config.snapToGrid = false
        clearSelection()
        model.commit([(id, nil)])
        clearSelection()
    }

    /// Write to text: the word "hello" drawn as pen strokes (letter outlines), a moment later it's a text box
    func selfTestWriteToText() {
        guard let page = pageViews.first else { SelfTest.log("write to text FAIL no page"); return }
        let font = CTFontCreateWithName("Helvetica" as CFString, 64, nil)
        var ids: [String] = []
        var x: CGFloat = 120
        let owner = page.page.ownerId
        for ch in "hello".utf16 {
            var c = ch, g: CGGlyph = 0
            CTFontGetGlyphsForCharacters(font, &c, &g, 1)
            var adv = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &g, &adv, 1)
            if let path = CTFontCreatePathForGlyph(font, g, nil) {
                var subs: [[Double]] = [], cur: [Double] = []
                let ox = Double(x), oy = 320.0
                func pt(_ q: CGPoint) { cur += [ox + Double(q.x), oy - Double(q.y), 0.5] }
                path.applyWithBlock { e in
                    let el = e.pointee
                    switch el.type {
                    case .moveToPoint: if cur.count > 3 { subs.append(cur) }; cur = []; pt(el.points[0])
                    case .addLineToPoint: pt(el.points[0])
                    case .addQuadCurveToPoint: pt(el.points[0]); pt(el.points[1])
                    case .addCurveToPoint: pt(el.points[0]); pt(el.points[1]); pt(el.points[2])
                    case .closeSubpath: if cur.count >= 3 { cur += Array(cur[0..<3]) }
                    @unknown default: break
                    }
                }
                if cur.count > 3 { subs.append(cur) }
                for sp in subs {
                    let o = EdObject.newStroke(ownerId: owner, z: model.nextZ(owner), abs: sp, tool: .ballpoint, color: "#1d1d1f", size: 2.5, pressure: false)
                    model.commit([(o.id, o)])
                    ids.append(o.id)
                    queueWriteToText(o.id, page)
                }
            }
            x += adv.width
        }
        SelfTest.log("write to text: \(ids.count) strokes written")
        // the first handwriting read after launch loads Apple's recogniser: give it time
        SelfTest.busy += 1
        func check(_ tries: Int) {
            let left = ids.filter { self.model.objects[$0] != nil }.count
            // the reader loads the first time, slowly on a busy Mac
            if left > 0, tries > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { check(tries - 1) }; return }
            SelfTest.busy -= 1
            let texts = self.model.on(owner).filter { $0.raw["type"] as? String == "text" }.compactMap { $0.data["text"] as? String }
            let got = texts.first { $0.lowercased().contains("hel") || $0.lowercased().contains("llo") }
            SelfTest.log(got != nil && left == 0 ? "write to text PASS (\"\(got!)\")" : "write to text FAIL (strokes left \(left)/\(ids.count), texts \(texts))")
            if let t = self.model.on(owner).first(where: { ($0.data["text"] as? String) == got }) { self.model.commit([(t.id, nil)]) }
            self.model.commit(ids.filter { self.model.objects[$0] != nil }.map { ($0, nil) })
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { check(16) }
    }

    /// letter outlines of `word` as ballpoint strokes, from (x, baseline)
    func glyphStrokes(_ word: String, x start: CGFloat, baseline: CGFloat, size: CGFloat, owner: String) -> [String] {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        var ids: [String] = []
        var x = start
        for ch in word.utf16 {
            var c = ch, g: CGGlyph = 0
            CTFontGetGlyphsForCharacters(font, &c, &g, 1)
            var adv = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &g, &adv, 1)
            if let path = CTFontCreatePathForGlyph(font, g, nil) {
                var subs: [[Double]] = [], cur: [Double] = []
                let ox = Double(x), oy = Double(baseline)
                func pt(_ q: CGPoint) { cur += [ox + Double(q.x), oy - Double(q.y), 0.5] }
                path.applyWithBlock { e in
                    let el = e.pointee
                    switch el.type {
                    case .moveToPoint: if cur.count > 3 { subs.append(cur) }; cur = []; pt(el.points[0])
                    case .addLineToPoint: pt(el.points[0])
                    case .addQuadCurveToPoint: pt(el.points[0]); pt(el.points[1])
                    case .addCurveToPoint: pt(el.points[0]); pt(el.points[1]); pt(el.points[2])
                    case .closeSubpath: if cur.count >= 3 { cur += Array(cur[0..<3]) }
                    @unknown default: break
                    }
                }
                if cur.count > 3 { subs.append(cur) }
                for sp in subs {
                    let o = EdObject.newStroke(ownerId: owner, z: model.nextZ(owner), abs: sp, tool: .ballpoint, color: "#1d1d1f", size: 2.5, pressure: false)
                    model.commit([(o.id, o)])
                    ids.append(o.id)
                }
            }
            x += adv.width
        }
        return ids
    }

    func selfTestTextUnderline() {
        guard let page = pageViews.first else { SelfTest.log("text underline FAIL no page"); return }
        let owner = page.page.ownerId
        let before = Set(model.on(owner).map { $0.id })
        // copy in Orbit, then something newer copied elsewhere (a Mac screenshot): the newer one is what pastes
        var clipOK = false
        if let any = model.on(owner).first {
            selection = [any.id]
            copySelection()
            let ours = EditorViewController.hasOrbitClipboard
            UIPasteboard.general.string = "copied on the Mac"
            clipOK = ours && !EditorViewController.hasOrbitClipboard && systemPasteKind != nil
            selection = []
            SelfTest.log(clipOK ? "clipboard PASS (a newer copy elsewhere wins over Samut's own)" : "clipboard FAIL (ours \(ours), after \(EditorViewController.hasOrbitClipboard))")
        }
        // a tap with the underline tool on empty page: nothing
        setUnderlineTool()
        addUnderline(page: page, from: CGPoint(x: 300, y: 700), to: CGPoint(x: 303, y: 700))
        let tapNothing = model.on(owner).filter { !before.contains($0.id) }.isEmpty
        // three sizes: the thick one draws a thicker line than the thin one
        underlineStyle = .straight
        underlineSizeIndex = 0
        addUnderline(page: page, from: CGPoint(x: 80, y: 720), to: CGPoint(x: 260, y: 720))
        underlineSizeIndex = 2
        addUnderline(page: page, from: CGPoint(x: 80, y: 740), to: CGPoint(x: 260, y: 740))
        let lines = model.on(owner).filter { !before.contains($0.id) && ($0.data["kind"] as? String) == "line" }.sorted { $0.y < $1.y }
        let sizesOK = lines.count == 2 && num(lines[0].data["strokeWidth"], 0) < num(lines[1].data["strokeWidth"], 0)
        let endsOK = lines.first.map { abs(CGFloat($0.x + $0.width) - 260) < 2 } ?? false
        underlineSizeIndex = 1
        // a tap on a text box underlines that box
        var d = textDefaults(); d["text"] = "Hello"
        let now = isoNow()
        let boxD: [String: Any] = ["id": newId(), "ownerId": owner, "type": "text", "x": 100, "y": 780, "width": 160, "height": 40, "rotation": 0,
                                   "z": model.nextZ(owner), "locked": false, "data": d, "createdAt": now, "updatedAt": now]
        var tapBox = false
        if let box = EdObject(boxD) {
            model.commit([(box.id, box)])
            let n0 = model.on(owner).count
            addUnderline(page: page, from: CGPoint(x: 150, y: 800), to: CGPoint(x: 151, y: 800))
            tapBox = model.on(owner).count > n0
            // the Text tool's bar changes a selected box
            setTool(.text)
            selection = [box.id]
            setTextOpt("fontSize", 44)
            let sel = num(model.objects[box.id]?.data["fontSize"], 0) == 44
            // favourites: saved and used
            let had = EditorViewController.textFavourites
            config.text["font"] = "serif"; config.text["color"] = "#e04557"; config.text["fontSize"] = 30
            saveTextFavourite()
            config.text["font"] = "mono"; config.text["fontSize"] = 12
            if let f = EditorViewController.textFavourites.last { applyTextFavourite(f) }
            let favOK = config.text["font"] as? String == "serif" && num(config.text["fontSize"], 0) == 30 && (model.objects[box.id]?.data["font"] as? String) == "serif"
            EditorViewController.textFavourites = had
            selection = []
            SelfTest.log(sel && favOK ? "text box PASS (bar changes a selected box, favourite saved and used)" : "text box FAIL (selected \(sel), favourite \(favOK))")
        }
        // handwriting size: the letters of "NOTE" come out as tall as the ink
        let size = EditorViewController.textSize(matching: 60, lines: ["NOTE"], font: nil, bold: false)
        let f = EditorViewController.uiFont(nil, size: size, bold: false, italic: false)
        let h = CTLineGetImageBounds(CTLineCreateWithAttributedString(NSAttributedString(string: "NOTE", attributes: [.font: f])), nil).height
        let sizeOK = abs(h - 60) < 3
        model.commit(model.on(owner).filter { !before.contains($0.id) }.map { ($0.id, nil) })
        setTool(.ink(config.penType))
        SelfTest.log(tapNothing && sizesOK && endsOK && tapBox && sizeOK ? "underline PASS (tap draws nothing, 3 sizes, ends where lifted, tap on text underlines it; NOTE \(Int(size)) pt for 60 pt ink)" :
            "underline FAIL (tap \(tapNothing), sizes \(sizesOK), ends \(endsOK), tap box \(tapBox), NOTE height \(Int(h)) for 60)")
    }

    func selfTestExportTiles() {
        // the range box and the tiles agree
        let text = ExportController.rangeText([0, 2, 3, 4, 8])
        let back = ExportController.parseRange(text, 12).map { Set($0) } == Set([0, 2, 3, 4, 8])
        // Choose shows a tile for every page
        for k in ["format", "mode", "annotations", "background", "range"] { UserDefaults.standard.removeObject(forKey: "orbit-export-\(k)") }
        let ex = ExportController(host: self)
        ex.loadViewIfNeeded()
        ex.view.frame = CGRect(x: 0, y: 0, width: 540, height: 640)
        ex.view.layoutIfNeeded()
        func find(_ v: UIView) -> UICollectionView? {
            if let c = v as? UICollectionView, c.accessibilityIdentifier == "export-tiles" { return c }
            for s in v.subviews { if let c = find(s) { return c } }
            return nil
        }
        let tiles = find(ex.view)
        let count = tiles?.numberOfItems(inSection: 0) ?? -1
        SelfTest.log(ex.format == "pdf" ? "export pdf by default PASS" : "export pdf by default FAIL (\(ex.format))")
        UserDefaults.standard.set("png", forKey: "orbit-export-format")
        let again = ExportController(host: self)
        SelfTest.log(again.format == "png" ? "export remembers format PASS" : "export remembers format FAIL (\(again.format))")
        UserDefaults.standard.removeObject(forKey: "orbit-export-format")
        SelfTest.log(text == "1, 3-5, 9" && back && count == config.pages.count ? "export tiles PASS (\(count) tiles, \(text))" : "export tiles FAIL (text \(text), back \(back), tiles \(count)/\(config.pages.count))")
        // a file handed over by another app is copied in first (Orbit reads its own copy)
        let src = FileManager.default.temporaryDirectory.appendingPathComponent("shared test.pdf")
        try? Data("%PDF-1.4 test".utf8).write(to: src)
        let r = ShellImportPicker.stage([src])
        let ok = r.staged.count == 1 && r.staged[0].lastPathComponent == "shared test.pdf" && (try? Data(contentsOf: r.staged[0]).count) == 13
        SelfTest.log(ok ? "opened file copied in PASS" : "opened file copied in FAIL (\(r.staged) \(r.failed))")
    }

    func selfTestToolsRedesign() {
        guard let page = pageViews.first else { SelfTest.log("tools redesign FAIL no page"); return }
        let owner = page.page.ownerId
        // each bar fits without scrolling and ends with ⋯; tapping the tool again opens its panel
        var fits: [String] = [], panels: [String] = []
        let oldShape = config.shape, oldOnly = config.eraserOnly
        let cases: [(String, () -> Void, (UIView?) -> Void)] = [
            ("eraser", { self.setTool(.eraser) }, { self.openEraserPanel(from: $0) }),
            ("laser", { self.setTool(.laser) }, { self.openLaserPanel(from: $0) }),
            ("text", { self.setTool(.text) }, { self.openTextToolPanel(from: $0) }),
            ("shapes", { self.config.shape["kind"] = "rect"; self.setTool(.shape) }, { self.openShapeToolPanel(from: $0) }),
            ("arrow", { self.config.shape["kind"] = "arrow"; self.setTool(.shape) }, { self.openShapeToolPanel(from: $0) }),
        ]
        for (name, pick, open) in cases {
            pick()
            rebuildTools()
            view.layoutIfNeeded()
            let need = optionStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
            let room = chrome.optionsScroll.bounds.width
            let more = optionStack.arrangedSubviews.last?.accessibilityIdentifier == "tool-more"
            if more && (room == 0 || need <= room + 1) { fits.append(name) } else { SelfTest.log("tools bar \(name): need \(Int(need)) room \(Int(room)) more \(more)") }
            open(nil)
            if presentedViewController is OptionPanel { panels.append(name) }
            presentedViewController?.dismiss(animated: false)
        }
        SelfTest.log(fits.count == cases.count && panels.count == cases.count ? "tools bars PASS (no scrolling, ⋯ and panels for \(fits.joined(separator: ", ")))" : "tools bars FAIL (fit \(fits), panels \(panels))")
        // Erase only › Text: the text box goes, the stroke stays
        var d = textDefaults(); d["text"] = "Erase me"
        let now = isoNow()
        let boxD: [String: Any] = ["id": newId(), "ownerId": owner, "type": "text", "x": 420, "y": 860, "width": 160, "height": 40, "rotation": 0,
                                   "z": model.nextZ(owner), "locked": false, "data": d, "createdAt": now, "updatedAt": now]
        if let box = EdObject(boxD) {
            model.commit([(box.id, box)])
            let strokes = model.on(owner).filter { $0.isStroke }.count
            setTool(.eraser)
            config.eraserOnly = "text"
            model.beginGesture()
            eraseLast = nil
            eraseAt(CGPoint(x: 500, y: 880), page)
            model.endGesture()
            page.overlay.path = nil
            let gone = model.objects[box.id] == nil
            config.eraserOnly = "all"
            let kept = model.on(owner).filter { $0.isStroke }.count == strokes
            SelfTest.log(gone && kept ? "erase only text PASS" : "erase only text FAIL (gone \(gone), strokes kept \(kept))")
            if !gone { model.commit([(box.id, nil)]) }
        }
        // arrow heads at both ends: two heads drawn
        let both = PageView.arrowLayer(from: .zero, to: CGPoint(x: 100, y: 0), color: .black, width: 2, head: 12, frame: CGRect(x: 0, y: 0, width: 120, height: 20), dash: nil, opacity: 1, startHead: true)
        let one = PageView.arrowLayer(from: .zero, to: CGPoint(x: 100, y: 0), color: .black, width: 2, head: 12, frame: CGRect(x: 0, y: 0, width: 120, height: 20), dash: nil, opacity: 1)
        // laser settings are kept
        let oldC = laserColour
        laserColour = "#30d158"
        let laserOK = laserColour == "#30d158"
        laserColour = oldC
        SelfTest.log((both.sublayers?.count ?? 0) == 3 && (one.sublayers?.count ?? 0) == 2 && laserOK ? "arrow heads & laser colour PASS" : "arrow heads FAIL (both \(both.sublayers?.count ?? 0), one \(one.sublayers?.count ?? 0), laser \(laserOK))")
        // scratch to erase: a zig-zag over a line erases it; a "W" (3 turns) and a zig-zag on empty paper don't
        let line = EdObject.newStroke(ownerId: owner, z: model.nextZ(owner), abs: [300, 960, 0.5, 340, 940, 0.5, 380, 920, 0.5, 420, 900, 0.5], tool: .ballpoint, color: "#d22", size: 2, pressure: true)
        model.commit([(line.id, line)])
        var zig: [Double] = []
        for k in 0..<7 { for t in 0..<6 { let y = k % 2 == 0 ? 905 + Double(t) * 8 : 945 - Double(t) * 8; zig += [340 + Double(k) * 6 + Double(t), y, 0.5] } }
        var w: [Double] = []
        for k in 0..<4 { for t in 0..<8 { let y = k % 2 == 0 ? 1000 + Double(t) * 6 : 1042 - Double(t) * 6; w += [100 + Double(k) * 28 + Double(t) * 3.5, y, 0.5] } }
        let scribbleOK = EditorViewController.isScribble(zig, zoom: zoom) && !EditorViewController.isScribble(w, zoom: zoom)
        let empty = zig.enumerated().map { $0.offset % 3 == 1 ? $0.element + 300 : $0.element }
        let emptyKept = !scratchErased(empty, owner: owner, width: 2)
        let erased = scratchErased(zig, owner: owner, width: 2) && model.objects[line.id] == nil
        SelfTest.log(scribbleOK && emptyKept && erased ? "scratch to erase PASS" : "scratch to erase FAIL (scribble \(scribbleOK), empty \(emptyKept), erased \(erased))")
        if model.objects[line.id] != nil { model.commit([(line.id, nil)]) }
        config.shape = oldShape
        config.eraserOnly = oldOnly
        setTool(.ink(config.penType))
    }

    func selfTestColourPanel() {
        let s = self
        // a picture with four colours: the four come out
        let img = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100)).image { c in
            for (i, col) in [UIColor.red, .green, .blue, .yellow].enumerated() { col.setFill(); c.fill(CGRect(x: CGFloat(i % 2) * 50, y: CGFloat(i / 2) * 50, width: 50, height: 50)) }
        }
        let (px, w, h) = PaletteMakerController.pixels(img)
        let found = Set(PaletteMakerController.mainColours(px, w, h, count: 4).map { $0.hex })
        // within a shade or two (iPadOS converts colour spaces when drawing)
        func near(_ a: String, _ b: String) -> Bool {
            var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, x: CGFloat = 0
            parseColor(a).getRed(&r1, green: &g1, blue: &b1, alpha: &x); parseColor(b).getRed(&r2, green: &g2, blue: &b2, alpha: &x)
            return max(abs(r1 - r2), abs(g1 - g2), abs(b1 - b2)) < 4 / 255
        }
        let pictureOK = found.count == 4 && ["#ff0000", "#00ff00", "#0000ff", "#ffff00"].allSatisfy { want in found.contains { near($0, want) } }
        // palette files
        let gpl = PaletteMakerController.readPaletteFile("GIMP Palette\nName: Test\n#\n255 0 0 Red\n0 128 255 Blue\n".data(using: .utf8)!, name: "x")
        var ase = Data("ASEF".utf8)
        ase.append(Data([0, 1, 0, 0, 0, 0, 0, 1]))
        var block = Data([0, 2, 0, 65, 0, 0])
        block.append(Data("RGB ".utf8))
        for f: Float in [1, 0.5, 0] { var b = f.bitPattern.bigEndian; block.append(Data(bytes: &b, count: 4)) }
        block.append(Data([0, 2]))
        var len = UInt32(block.count).bigEndian
        ase.append(Data([0, 1]))
        ase.append(Data(bytes: &len, count: 4))
        ase.append(block)
        let aseR = PaletteMakerController.readPaletteFile(ase, name: "Adobe")
        // a Procreate .swatches: a zip (stored) with Swatches.json
        let json = Data(#"[{"name":"Proc","swatches":[{"hue":0,"saturation":1,"brightness":1},null,{"hue":0.6666667,"saturation":1,"brightness":1}]}]"#.utf8)
        func le16(_ v: Int) -> Data { Data([UInt8(v & 255), UInt8(v >> 8 & 255)]) }
        func le32(_ v: Int) -> Data { var d = le16(v & 0xffff); d.append(le16(v >> 16)); return d }
        func cat(_ parts: [Data]) -> Data { var d = Data(); for x in parts { d.append(x) }; return d }
        let nm = Data("Swatches.json".utf8)
        var zip = cat([le32(0x04034b50), le16(10), le16(0), le16(0), le16(0), le16(0), le32(0), le32(json.count), le32(json.count), le16(nm.count), le16(0), nm, json])
        let cd = zip.count
        zip.append(cat([le32(0x02014b50), le16(20), le16(10), le16(0), le16(0), le16(0), le16(0), le32(0), le32(json.count), le32(json.count), le16(nm.count), le16(0), le16(0), le16(0), le16(0), le32(0), le32(0), nm]))
        let cdLen = zip.count - cd
        zip.append(cat([le32(0x06054b50), le16(0), le16(0), le16(1), le16(1), le32(cdLen), le32(cd), le16(0)]))
        let sw = PaletteMakerController.readPaletteFile(zip, name: "z")
        let gplOK: Bool = gpl?.1 == ["#ff0000", "#0080ff"] && gpl?.0 == "Test"
        let aseOK: Bool = aseR?.1 == ["#ff7f00"]
        let swOK: Bool = sw?.0 == "Proc" && sw?.1 == ["#ff0000", "#0000ff"]
        let filesOK = gplOK && aseOK && swOK
        // the panel: three tabs, a card per palette, a new palette added
        let before = ((s.config.options["paletteSets"] as? [String: Any])?["ink"] as? [[String: Any]])?.count ?? 0
        let panel = PalettePanelController(host: s, tool: .pen, editIndex: nil)
        panel.loadViewIfNeeded()
        panel.view.frame = CGRect(x: 0, y: 0, width: 360, height: 700)
        func all(_ v: UIView, _ id: String) -> [UIView] { (v.accessibilityIdentifier == id ? [v] : []) + v.subviews.flatMap { all($0, id) } }
        guard let seg = all(panel.view, "colour-tabs").first as? UISegmentedControl else { SelfTest.log("colour panel FAIL no tabs"); return }
        seg.selectedSegmentIndex = 1; seg.sendActions(for: .valueChanged)
        let customOK = !all(panel.view, "colour-add-preset").isEmpty
        if let seg2 = all(panel.view, "colour-tabs").first as? UISegmentedControl { seg2.selectedSegmentIndex = 2; seg2.sendActions(for: .valueChanged) }
        panel.addSet("Self-test palette", ["#112233", "#445566"])
        // revert: change the new palette, then put it back
        var revertOK = false
        if var sets = (s.config.options["paletteSets"] as? [String: Any])?["ink"] as? [[String: Any]], let i = sets.firstIndex(where: { $0["name"] as? String == "Self-test palette" }), let id = sets[i]["id"] as? String {
            sets[i]["colors"] = ["#abcdef"]
            var a = s.config.options["paletteSets"] as? [String: Any] ?? [:]; a["ink"] = sets; s.config.options["paletteSets"] = a
            panel.revertNow(id)
            let now = ((s.config.options["paletteSets"] as? [String: Any])?["ink"] as? [[String: Any]])?.first { $0["id"] as? String == id }?["colors"] as? [String]
            revertOK = now == ["#112233", "#445566"]
        }
        // the panel opens on the tab last used, also when editing a toolbar colour
        let again = PalettePanelController(host: s, tool: .pen, editIndex: 0)
        again.loadViewIfNeeded()
        let tabKept = (all(again.view, "colour-tabs").first as? UISegmentedControl)?.selectedSegmentIndex == 2
        let cards = all(panel.view, "palette-card").count
        let after = ((s.config.options["paletteSets"] as? [String: Any])?["ink"] as? [[String: Any]])?.count ?? 0
        // tidy up
        if var sets = (s.config.options["paletteSets"] as? [String: Any])?["ink"] as? [[String: Any]] {
            sets.removeAll { $0["name"] as? String == "Self-test palette" }
            var a = s.config.options["paletteSets"] as? [String: Any] ?? [:]; a["ink"] = sets; s.config.options["paletteSets"] = a
        }
        UserDefaults.standard.set(0, forKey: "orbit-colour-tab")
        // the magnifier for picking from the page reads the colour under the touch
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 2
        let shot = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 200), format: fmt).image { c in
            UIColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 100, height: 200))
            UIColor(red: 1, green: 0.8, blue: 0, alpha: 1).setFill(); c.fill(CGRect(x: 100, y: 0, width: 100, height: 200))
        }
        let (spx, sw2, sh2) = PaletteMakerController.rawPixels(shot)
        let sampler = SamplerView(frame: CGRect(x: 0, y: 0, width: 200, height: 200), shot: shot, pixels: spx, width: sw2, height: sh2)
        sampler.show(at: CGPoint(x: 150, y: 150))
        let loupeOK = sampler.colour(at: CGPoint(x: 40, y: 40)) == "#336699" && sampler.accessibilityValue == "#ffcc00"
        let countsOK: Bool = after == max(1, before) + 1 && cards == after
        let ok = pictureOK && filesOK && customOK && countsOK && loupeOK && revertOK && tabKept
        SelfTest.log(ok ? "colour panel PASS (picture → 4 colours, .gpl .ase .swatches read, \(cards) palette cards)" : "colour panel FAIL picture=\(found.sorted()) files=\(filesOK) gpl=\(String(describing: gpl)) ase=\(String(describing: aseR)) sw=\(String(describing: sw)) custom=\(customOK) loupe=\(loupeOK) revert=\(revertOK) tab=\(tabKept) sets \(before)→\(after) cards=\(cards)")
    }

    func selfTestWashi() {
        guard let page = pageViews.first else { SelfTest.log("washi FAIL no page"); return }
        let owner = page.page.ownerId
        let before = Set(model.on(owner).map { $0.id })
        var st = WashiStyle()
        for (i, (k, _)) in WashiStyle.patterns.enumerated() {
            st.top.pattern = k
            st.edgeTop = WashiStyle.edges[i % WashiStyle.edges.count].0
            st.edgeBottom = WashiStyle.edges[(i + 2) % WashiStyle.edges.count].0
            st.ends = WashiStyle.endsList[i % 3].0
            st.stickers = i % 3 == 0 ? "few" : "none"
            st.bottom = i % 2 == 0 ? { var b = WashiPart(); b.pattern = "dots"; b.base = "#cfe8ff"; b.ink = "#7cc4e8"; return b }() : nil
            config.shape["washi"] = st.dict
            addWashi(page: page, from: CGPoint(x: 80, y: 120 + CGFloat(i) * 34), to: CGPoint(x: 420, y: 120 + CGFloat(i) * 34 + (i == 3 ? 60 : 0)))
        }
        let made = model.on(owner).filter { !before.contains($0.id) && ($0.data["kind"] as? String) == "washi" }
        let withPic = made.filter { ($0.data["preview"] as? String)?.isEmpty == false }.count
        let turned = made.contains { abs($0.rotation) > 1 }
        SelfTest.log(made.count == WashiStyle.patterns.count && withPic == made.count && turned ? "washi PASS (\(made.count) tapes, pictures kept, one laid at an angle)" : "washi FAIL (made \(made.count), pictures \(withPic), angled \(turned))")
        if !SelfTest.tour { model.commit(made.map { ($0.id, nil) }) }
    }

    func selfTestUnderline() {
        guard let page = pageViews.first else { SelfTest.log("underline FAIL no page"); return }
        let owner = page.page.ownerId
        let before = Set(model.on(owner).map { $0.id })
        var bad: [String] = []
        for (i, s) in UnderlineStyle.allCases.enumerated() {
            config.shape["underline"] = s.rawValue
            let n0 = model.on(owner).count
            addUnderline(page: page, from: CGPoint(x: 80, y: 420 + CGFloat(i) * 22), to: CGPoint(x: 360, y: 426 + CGFloat(i) * 22))
            if model.on(owner).count <= n0 { bad.append(s.rawValue) }
            _ = s.preview(.black)
        }
        let made = model.on(owner).filter { !before.contains($0.id) }
        SelfTest.log(bad.isEmpty ? "underline PASS (\(made.count) shapes, \(UnderlineStyle.allCases.count) styles)" : "underline FAIL \(bad)")
        model.commit(made.map { ($0.id, nil) })
        config.shape["underline"] = "straight"
    }

    func selfTestUnderlineAdjust() {
        guard let page = pageViews.first else { SelfTest.log("underline live FAIL no page"); return }
        let owner = page.page.ownerId
        let before = Set(model.on(owner).map { $0.id })
        let saved = config.shape
        let oldTool = tool
        setUnderlineTool()
        func made() -> [EdObject] { model.on(owner).filter { !before.contains($0.id) } }
        func boxes(_ layers: [CALayer]) -> [CGRect] { layers.compactMap { ($0 as? CAShapeLayer)?.path?.boundingBox.integral } }
        func clear() { model.commit(made().map { ($0.id, nil) }) }
        // while dragging (either way) the line already looks as it will
        var bad: [String] = []
        for s in UnderlineStyle.allCases {
            config.shape["underline"] = s.rawValue
            for to in [CGFloat(390), CGFloat(30)] {
                shapeDrag = (page, CGPoint(x: 210, y: 470), CGPoint(x: to, y: 488))
                drawShapePreview()
                let live = boxes(page.liveLayer.sublayers ?? [])
                finishShapeDrag()
                let final = boxes(made().sorted { $0.z < $1.z }.compactMap { page.makeLayer($0) })
                if live.isEmpty || live != final || page.liveLayer.sublayers?.isEmpty == false { bad.append(s.rawValue) }
                clear()
            }
        }
        SelfTest.log(bad.isEmpty ? "underline live PASS" : "underline live FAIL \(bad)")
        // height and spacing, kept with the tool's settings
        config.shape["underline"] = "wavy"
        config.shape["ulAdjust"] = [String: Any]()
        addUnderline(page: page, from: CGPoint(x: 80, y: 500), to: CGPoint(x: 360, y: 500))
        let plain = made().first?.height ?? 0
        clear()
        setUnderlineAdjust(.wavy, height: 2, spacing: 1.5)
        addUnderline(page: page, from: CGPoint(x: 80, y: 500), to: CGPoint(x: 360, y: 500))
        let tall = made().first?.height ?? 0
        let kept = (config.toolsJSON()["shape"] as? [String: Any])?["ulAdjust"] != nil
        SelfTest.log(plain > 2 && tall > plain * 1.7 && kept ? "underline adjust PASS" : "underline adjust FAIL (\(plain) → \(tall), kept \(kept))")
        // selected afterwards: another style and back, and a slider drag is one undo step
        selection = made().map { $0.id }
        selectionOwner = owner
        drawSelection()
        editSelectedUnderlines(.style(.double), live: false)
        let two = made().count == 2
        model.undo()
        let one = made().count == 1 && abs((made().first?.height ?? 0) - tall) < 0.5
        selection = made().map { $0.id }
        let steps = model.undoCount
        model.beginGesture()
        editSelectedUnderlines(.height(2.5), live: true)
        editSelectedUnderlines(.height(3), live: true)
        model.endGesture()
        let higher = made().first?.height ?? 0
        let oneStep = model.undoCount == steps + 1
        model.undo()
        let back = abs((made().first?.height ?? 0) - tall) < 0.5
        SelfTest.log(two && one && higher > tall && oneStep && back ? "underline restyle PASS" : "underline restyle FAIL (two \(two), undo \(one), \(tall) → \(higher), one step \(oneStep), back \(back))")
        // the panel's picture
        SelfTest.busy += 1
        selection = made().map { $0.id }
        drawSelection()
        openUnderlinePanel(from: selectionBar, forSelection: true)
        func finish() {
            presentedViewController?.dismiss(animated: false)
            clearSelection()
            clear()
            config.shape = saved
            setTool(oldTool)
            rebuildTools()
            SelfTest.busy -= 1
        }
        func wait(_ tries: Int) {
            if let p = presentedViewController as? UnderlinePanel, p.view.window != nil, !p.isBeingPresented {
                SelfTest.picture("underline-panel")
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { finish() }
            } else if tries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { wait(tries - 1) }
            } else {
                SelfTest.log("underline panel FAIL not shown")
                finish()
            }
        }
        wait(24)
    }

    /// (reading handwriting takes the test machine 5 to 70 seconds: waited for, not guessed. The box's word isn't
    /// "hello": the write to text check, still running beside this one, takes away the first box that says so)
    func selfTestWriteInto() {
        guard let page = pageViews.first else { SelfTest.log("write into FAIL no page"); return }
        let owner = page.page.ownerId
        let now = isoNow()
        var data = textDefaults()
        data["variant"] = "text"; data["text"] = "dear"; data["fontSize"] = 24.0; data.removeValue(forKey: "items")
        let d: [String: Any] = ["id": newId(), "ownerId": owner, "type": "text", "x": 100.0, "y": 560.0, "width": 520.0, "height": 40.0, "rotation": 0,
                                "z": model.nextZ(owner), "locked": false, "data": data, "createdAt": now, "updatedAt": now]
        guard let box = EdObject(d) else { return }
        model.commit([(box.id, box)])
        // "world" written starting inside the box, after "dear"
        let ids = glyphStrokes("world", x: 200, baseline: 590, size: 40, owner: owner)
        let picture: UIImage? = inkImage(ids.compactMap { model.objects[$0] }, on: page)?.0
        let hit = textBoxUnder(CGPoint(x: 205, y: 575), on: page)?.id == box.id
        for id in ids { queueWriteInto(id, page, box: box.id) }
        waitForWriteInto(box.id, ids, hit: hit, picture: picture, since: Date())
    }

    private func waitForWriteInto(_ box: String, _ ids: [String], hit: Bool, picture: UIImage?, since: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self = self else { return }
            let left = ids.filter { self.model.objects[$0] != nil }.count
            let waiting = hit && self.model.objects[box] != nil && left == ids.count
            if waiting, Date().timeIntervalSince(since) < 25 {
                self.waitForWriteInto(box, ids, hit: hit, picture: picture, since: since)
                return
            }
            guard waiting, let img = picture else { self.endWriteInto(box, ids, hit: hit, read: nil, since: since); return }
            // still nothing: the same ink read once more, to tell a slow or missing reader from a fault of Orbit's
            EditorViewController.recognize(img) { [weak self] lines in
                self?.endWriteInto(box, ids, hit: hit, read: lines.map { $0.0 }.joined(separator: " "), since: since)
            }
        }
    }

    private func endWriteInto(_ box: String, _ ids: [String], hit: Bool, read: String?, since: Date) {
        let there = model.objects[box] != nil
        let text = (model.objects[box]?.data["text"] as? String ?? "").lowercased()
        let left = ids.filter { model.objects[$0] != nil }.count
        let took = Int(Date().timeIntervalSince(since))
        if hit && text.contains("dear") && text.contains("wor") && left == 0 {
            SelfTest.log("write into PASS (\"\(text)\", \(took) s)")
        } else if hit && there && left == ids.count && read == "" {
            SelfTest.log("write into SKIP (this machine's handwriting reader found no words in the same ink)")
        } else {
            SelfTest.log("write into FAIL (hit \(hit), box there \(there), text \"\(text)\", strokes left \(left), read alone \"\(read ?? "-")\", \(took) s)")
        }
        var gone: [(String, EdObject?)] = ids.filter { model.objects[$0] != nil }.map { ($0, nil) }
        if there { gone.append((box, nil)) }
        if !gone.isEmpty { model.commit(gone) }
    }

    /// a picture: select it → the web's two bars and the Image properties card; arrange, rotate, opacity, lock
    func selfTestPicture() {
        guard let page = pageViews.first else { SelfTest.log("picture FAIL no page"); return }
        let a = newId(), b = newId(), now = isoNow()
        func pic(_ id: String, _ x: Double, _ z: Double) -> [String: Any] {
            ["id": id, "ownerId": page.page.ownerId, "type": "image", "x": x, "y": 120.0, "width": 160.0, "height": 120.0, "rotation": 0, "z": z,
             "locked": false, "data": ["fileId": "", "opacity": 1], "createdAt": now, "updatedAt": now]
        }
        addObjects([pic(a, 80, 1), pic(b, 140, 2)])
        selection = [a]
        selectionOwner = page.page.ownerId
        EditorViewController.imagePropsOpen = true
        drawSelection()
        showSelectionBar()
        var ok = true
        func check(_ name: String, _ pass: Bool) { SelfTest.log("picture \(name) \(pass ? "PASS" : "FAIL")"); if !pass { ok = false } }
        let bars = (selectionBar as? UIStackView)?.arrangedSubviews.count ?? 0
        check("two bars", bars == 2)
        check("properties card", view.viewWithTag(7310) != nil)
        stepZ(up: true)
        check("forward one (above the other)", (model.objects[a]?.z ?? 0) > (model.objects[b]?.z ?? 0))
        stepZ(up: false)
        check("backward one (below the other)", (model.objects[a]?.z ?? 0) < (model.objects[b]?.z ?? 0))
        setRotation(30)
        check("rotation 30°", abs((model.objects[a]?.rotation ?? 0) - 30) < 0.5)
        setRotation(0)
        setOpacity(0.5)
        check("opacity 50%", abs(num(model.objects[a]?.data["opacity"], 1) - 0.5) < 0.01)
        check("layer drawn", page.layer(for: a) != nil)
        // GoodNotes handles: right edge = wider, top edge = taller, corner = bigger + turned
        selection = [a]; selectionOwner = page.page.ownerId; drawSelection()
        if let o = model.objects[a] {
            let h = pictureHandles(o)
            check("hit right edge", selHit(h.right) == .stretchW)
            check("hit top edge", selHit(h.top) == .stretchH)
            check("hit corner", selHit(h.corner) == .corner)
            check("hit turn handle", selHit(h.turn) == .turn)
            check("hit left side", selHit(h.left) == .edgeL)
            beginSelDrag(.stretchW, at: h.right); updateSelDrag(CGPoint(x: h.right.x + 80, y: h.right.y)); endSelDrag()
            check("landscape (width 160 → 240)", abs((model.objects[a]?.width ?? 0) - 240) < 1)
            let bottom = (model.objects[a]?.y ?? 0) + (model.objects[a]?.height ?? 0)
            beginSelDrag(.stretchH, at: h.top); updateSelDrag(CGPoint(x: h.top.x, y: h.top.y - 100)); endSelDrag()
            let n = model.objects[a]
            check("portrait (height 120 → 220, bottom stays)", abs((n?.height ?? 0) - 220) < 1 && abs(((n?.y ?? 0) + (n?.height ?? 0)) - bottom) < 1)
            if let n = n {
                let c = CGPoint(x: n.width / 2, y: n.height / 2).applying(n.transform)
                let k = pictureHandles(n).turn
                // drag the turn handle to the point turned 45° about the middle
                let v = CGPoint(x: k.x - c.x, y: k.y - c.y), r = CGFloat.pi / 4
                let to = CGPoint(x: c.x + (v.x * cos(r) - v.y * sin(r)), y: c.y + (v.x * sin(r) + v.y * cos(r)))
                beginSelDrag(.turn, at: k); updateSelDrag(to); endSelDrag()
                let m = model.objects[a]
                let c2 = m.map { CGPoint(x: $0.width / 2, y: $0.height / 2).applying($0.transform) } ?? .zero
                check("turn handle 45° (size and middle stay)", abs((m?.width ?? 0) - n.width) < 1 && abs((m?.rotation ?? 0) - 45) < 0.5 && hypot(c2.x - c.x, c2.y - c.y) < 1)
            }
        }
        setLocked(true)
        check("lock (selection closed, card gone)", (model.objects[a]?.locked ?? false) && selection.isEmpty && view.viewWithTag(7310) == nil)
        SelfTest.log(ok ? "picture check PASS" : "picture check FAIL")
        model.commit([(a, nil), (b, nil)])
    }

    /// circling a scribble inside a big rectangle picks the scribble, not the rectangle (its middle is inside the loop,
    /// but its outline isn't); circling the whole rectangle still picks it
    func selfTestLassoOnlyCircled() {
        guard let page = pageViews.first else { SelfTest.log("lasso only circled FAIL no page"); return }
        let now = isoNow()
        let ink = newId(), box = newId()
        addObjects([
            ["id": ink, "ownerId": page.page.ownerId, "type": "stroke", "x": 300.0, "y": 380.0, "width": 60.0, "height": 40.0, "rotation": 0, "z": 7, "locked": false,
             "data": ["tool": "pen", "color": "#c0392b", "size": 2.0, "points": [0.0, 0.0, 0.5, 30.0, 40.0, 0.5, 60.0, 0.0, 0.5]], "createdAt": now, "updatedAt": now],
            ["id": box, "ownerId": page.page.ownerId, "type": "shape", "x": 120.0, "y": 260.0, "width": 420.0, "height": 280.0, "rotation": 0, "z": 6, "locked": false,
             "data": ["kind": "rect", "stroke": "#c0392b", "strokeWidth": 4.0, "fill": "transparent"], "createdAt": now, "updatedAt": now],
        ])
        let saveBox = boxMode
        boxMode = false
        func loop(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> [CGPoint] { (0..<36).map { k in let a = CGFloat(k) / 36 * 2 * .pi; return CGPoint(x: c.x + rx * cos(a), y: c.y + ry * sin(a)) } }
        lassoPage = page
        lassoPts = loop(CGPoint(x: 330, y: 400), 80, 50)
        finishLasso()
        let small = Set(selection)
        lassoPage = page
        lassoPts = loop(CGPoint(x: 330, y: 400), 260, 190)
        finishLasso()
        let big = Set(selection)
        // typed handwriting is one group: circling most of a short tone mark picks that mark only
        let mark = newId(), letter = newId(), g = newId()
        for (id, x, y, h) in [(mark, 600.0, 380.0, 40.0), (letter, 600.0, 430.0, 90.0)] {
            addObjects([["id": id, "ownerId": page.page.ownerId, "type": "stroke", "x": x, "y": y, "width": 1.0, "height": h, "rotation": 0, "z": 8, "locked": false, "groupId": g,
                         "data": ["tool": "pen", "color": "#1d1d1f", "size": 2.0, "points": [0.0, 0.0, 0.5, 1.0, h, 0.5]], "createdAt": now, "updatedAt": now]])
        }
        lassoPage = page
        lassoPts = loop(CGPoint(x: 600, y: 383), 30, 25)
        finishLasso()
        SelfTest.log(selection == [mark] ? "lasso one of a group PASS" : "lasso one of a group FAIL (\(selection.count) picked)")
        // any part touched is enough: a stroke's tip, a frame's edge, a text box's corner
        lassoPage = page
        lassoPts = loop(CGPoint(x: 600, y: 430), 12, 6)
        finishLasso()
        let tip = selection == [letter]
        lassoPage = page
        lassoPts = loop(CGPoint(x: 120, y: 500), 20, 15)
        finishLasso()
        let edge = selection == [box]
        let note = newId()
        addObjects([["id": note, "ownerId": page.page.ownerId, "type": "text", "x": 580.0, "y": 360.0, "width": 160.0, "height": 200.0, "rotation": 0, "z": 5, "locked": false,
                     "data": ["variant": "text", "text": "note", "fontSize": 16.0, "color": "#1d1d1f", "fill": "", "align": "left"], "createdAt": now, "updatedAt": now]])
        lassoPage = page
        lassoPts = loop(CGPoint(x: 740, y: 560), 14, 14)
        finishLasso()
        let corner = selection == [note]
        // ink on top of it: the ink; an empty spot of it: the box itself
        lassoPage = page
        lassoPts = loop(CGPoint(x: 600, y: 460), 15, 15)
        finishLasso()
        let onTop = selection == [letter]
        lassoPage = page
        lassoPts = loop(CGPoint(x: 690, y: 460), 15, 15)
        finishLasso()
        let itself = selection == [note]
        SelfTest.log(tip && edge && corner && onTop && itself ? "lasso any part PASS" : "lasso any part FAIL (tip \(tip), edge \(edge), corner \(corner), ink on text \(onTop), text \(itself))")
        boxMode = saveBox
        model.commit([(mark, nil), (letter, nil), (note, nil)])
        SelfTest.log(small == [ink] && big.contains(box) && big.contains(ink) ? "lasso only circled PASS" : "lasso only circled FAIL (small \(small.contains(ink))/\(small.contains(box)), big \(big.contains(box)))")
        selection = []
        drawSelection()
        model.commit([(ink, nil), (box, nil)])
    }

    /// a lasso of ink: the picture frame — right tab widens, corner sizes and turns the whole group; a text box:
    /// the same frame, its letters grow with the corner
    func selfTestGroupFrame() {
        guard let page = pageViews.first else { SelfTest.log("group frame FAIL no page"); return }
        let now = isoNow()
        let a = newId(), b = newId(), t = newId()
        func stroke(_ id: String, _ x: Double) -> [String: Any] {
            ["id": id, "ownerId": page.page.ownerId, "type": "stroke", "x": x, "y": 400.0, "width": 60.0, "height": 40.0, "rotation": 0, "z": 5, "locked": false,
             "data": ["tool": "pen", "color": "#000000", "size": 2.0, "points": [0.0, 0.0, 0.5, 30.0, 40.0, 0.5, 60.0, 0.0, 0.5]], "createdAt": now, "updatedAt": now]
        }
        addObjects([stroke(a, 100), stroke(b, 200),
                    ["id": t, "ownerId": page.page.ownerId, "type": "text", "x": 100.0, "y": 520.0, "width": 200.0, "height": 30.0, "rotation": 0, "z": 6, "locked": false,
                     "data": ["variant": "text", "text": "Frame", "fontSize": 18.0, "color": "#111111"], "createdAt": now, "updatedAt": now]])
        selection = [a, b]
        selectionOwner = page.page.ownerId
        drawSelection()
        guard let f = selectionFrame() else { SelfTest.log("group frame FAIL (no frame)"); return }
        let hitOK = selHit(f.corner) == .corner && selHit(f.right) == .stretchW && selHit(f.top) == .stretchH
        let w0 = selectionBounds().width
        beginSelDrag(.stretchW, at: f.right); updateSelDrag(CGPoint(x: f.right.x + w0, y: f.right.y)); endSelDrag()
        let w1 = selectionBounds().width
        let f2 = selectionFrame()!
        let c = CGPoint(x: (f2.outline[0].x + f2.outline[2].x) / 2, y: (f2.outline[0].y + f2.outline[2].y) / 2)
        // corner dragged a quarter turn around the middle
        let k = f2.turn
        let turned = CGPoint(x: c.x - (k.y - c.y), y: c.y + (k.x - c.x))
        beginSelDrag(.turn, at: k); updateSelDrag(turned); endSelDrag()
        let rot = model.objects[a]?.rotation ?? 0
        SelfTest.log(hitOK && w1 > w0 * 1.6 && abs(abs(rot) - 90) < 1 ? "lasso ink frame PASS (width \(Int(w0)) → \(Int(w1)), turned \(Int(rot))°)" : "lasso ink frame FAIL (hits \(hitOK), width \(Int(w0)) → \(Int(w1)), turn \(rot))")
        // zoomed in on small writing (12 units tall): a corner takes it well below that, its lines get thinner too
        let zoom0 = scroll.zoomScale
        let tiny = newId()
        addObjects([["id": tiny, "ownerId": page.page.ownerId, "type": "stroke", "x": 300.0, "y": 300.0, "width": 60.0, "height": 12.0, "rotation": 0, "z": 7, "locked": false,
                     "data": ["tool": "pen", "color": "#000000", "size": 1.0, "points": [0.0, 0.0, 0.5, 30.0, 12.0, 0.5, 60.0, 0.0, 0.5]], "createdAt": now, "updatedAt": now]])
        scroll.zoomScale = scroll.maximumZoomScale
        let zoomed = zoom
        selection = [tiny]
        drawSelection()
        if let f = selectionFrame() {
            beginSelDrag(.corner, at: f.corner)
            updateSelDrag(CGPoint(x: f.corner.x - 40, y: f.corner.y - 8))
            endSelDrag()
        }
        let small = model.objects[tiny]
        let least = min(10, 8 / Double(zoomed))
        let okSmall = abs((small?.width ?? 60) / 60 - (small?.height ?? 12) / 12) < 0.05 && abs((small?.height ?? 12) - max(4, least)) < 1 && (small?.size ?? 1) < 0.8
        SelfTest.log(okSmall ? "lasso shrink small PASS (12 → \(small?.height ?? 0) at zoom \(zoomed))" : "lasso shrink small FAIL (\(small?.width ?? 0) × \(small?.height ?? 0), line \(small?.size ?? 0), zoom \(zoomed))")
        scroll.zoomScale = zoom0
        model.commit([(tiny, nil)])
        selection = [t]
        drawSelection()
        let tf = selectionFrame()
        var size = 0.0
        if let tf = tf {
            // the left side: wider to the left, the right side stays
            let right = (model.objects[t]?.x ?? 0) + (model.objects[t]?.width ?? 0)
            beginSelDrag(.edgeL, at: tf.left)
            updateSelDrag(CGPoint(x: tf.left.x - 60, y: tf.left.y))
            endSelDrag()
            let n = model.objects[t]
            size = abs(((n?.x ?? 0) + (n?.width ?? 0)) - right) < 1 ? n?.width ?? 0 : 0
        }
        SelfTest.log(tf != nil && size > 255 ? "text frame PASS (left side: width 200 → \(Int(size)), right side stays)" : "text frame FAIL (frame \(tf != nil), width \(size))")
        clearSelection()
        model.commit([(a, nil), (b, nil), (t, nil)])
    }

    /// study tape: drawn with the shape tool's Tape, a tap opens it, another covers it again
    func selfTestTape() {
        guard let page = pageViews.first else { SelfTest.log("tape FAIL no page"); return }
        let kind = config.shape["kind"]
        config.shape["kind"] = "tape"
        shapeDrag = (page, CGPoint(x: 120, y: 620), CGPoint(x: 320, y: 650))
        drawShapePreview()
        finishShapeDrag()
        config.shape["kind"] = kind
        guard let o = model.on(page.page.ownerId).last(where: { ($0.data["kind"] as? String) == "tape" }) else { SelfTest.log("tape FAIL (not made)"); return }
        let opened = toggleTape(page, CGPoint(x: 200, y: 635)) && (model.objects[o.id]?.data["revealed"] as? Bool) == true
        let covered = toggleTape(page, CGPoint(x: 200, y: 635)) && (model.objects[o.id]?.data["revealed"] as? Bool) == false
        SelfTest.log(opened && covered ? "study tape PASS (tap opens, tap covers)" : "study tape FAIL (open \(opened), cover \(covered))")
        model.commit([(o.id, nil)])
        selfTestTapePhoto()
        selfTestTapeSharp(page)
    }

    /// your own picture tape: the photo is kept about 320 px high, JPEG (PNG when see-through), small enough to sync
    func selfTestTapePhoto() {
        func photo(clear: Bool) -> UIImage {
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            f.opaque = !clear
            return UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 900), format: f).image { c in
                for i in 0..<80 {
                    UIColor(hue: CGFloat(i % 16) / 16, saturation: 0.6, brightness: 0.95, alpha: 1).setFill()
                    let x: CGFloat = CGFloat(i % 10) * 160
                    let y: CGFloat = CGFloat(i / 10) * 112
                    c.cgContext.fillEllipse(in: CGRect(x: x, y: y, width: clear ? 120 : 220, height: clear ? 90 : 160))
                }
            }
        }
        let solid = WashiStyle.tile(from: photo(clear: false)) ?? ""
        let cut = WashiStyle.tile(from: photo(clear: true)) ?? ""
        let high: CGFloat = WashiStyle.decodedTile(solid)?.size.height ?? 0
        let jpeg = solid.hasPrefix("/9j/"), png = cut.hasPrefix("iVBOR")
        let small = solid.count <= WashiStyle.tileLimit && cut.count <= WashiStyle.tileLimit
        let ok = jpeg && png && small && high >= 256
        SelfTest.log(ok ? "tape photo PASS (\(Int(high)) px high, \(solid.count / 1000) KB JPEG, see-through kept as PNG)" : "tape photo FAIL (jpeg \(jpeg), png \(png), height \(high), sizes \(solid.count) \(cut.count))")
    }

    /// zoomed to 3×, a washi tape's picture has the pixels for it; then the Customise panel with My tapes
    func selfTestTapeSharp(_ page: PageView) {
        let before = config.shape["washi"]
        var st = WashiStyle()
        st.top.pattern = "stars"
        st.top.base = "#cfe8ff"
        st.top.ink = "#d9425f"
        st.width = 34
        config.shape["washi"] = st.dict
        let had = Set(model.on(page.page.ownerId).map { $0.id })
        addWashi(page: page, from: CGPoint(x: 100, y: 660), to: CGPoint(x: 340, y: 660))
        guard let o = model.on(page.page.ownerId).first(where: { !had.contains($0.id) }) else { SelfTest.log("tape sharp FAIL (no tape)"); config.shape["washi"] = before; return }
        SelfTest.busy += 1
        let zoom0 = scroll.zoomScale, offset0 = scroll.contentOffset
        let mine0 = EditorViewController.myTapes
        scroll.setZoomScale(3, animated: false)
        view.layoutIfNeeded()
        scroll.scrollRectToVisible(scroll.convert(o.pageBounds.insetBy(dx: -20, dy: -80), from: page), animated: false)
        loadVisible()
        let wanted: Int = Int((CGFloat(o.width) * UIScreen.main.scale * 3 * 0.98).rounded(.down))

        func later(_ s: Double, _ run: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: run) }
        func poll(_ tries: Int, _ ready: @escaping () -> Bool, _ then: @escaping (Bool) -> Void) {
            if ready() { then(true); return }
            if tries <= 0 { then(false); return }
            later(0.25) { poll(tries - 1, ready, then) }
        }
        func pixels() -> Int { (page.layer(for: o.id)?.sublayers?.first as? WashiPictureLayer)?.pixelWidth ?? 0 }
        let finish: () -> Void = { [weak self] in
            guard let self = self else { SelfTest.busy -= 1; return }
            EditorViewController.myTapes = mine0
            self.config.shape["washi"] = before
            self.model.commit([(o.id, nil)])
            self.rebuildTools()
            SelfTest.busy -= 1
        }
        poll(40, { pixels() >= wanted }) { [weak self] sharp in
            SelfTest.log(sharp ? "tape sharp PASS (\(pixels()) px wide at zoom 3)" : "tape sharp FAIL (\(pixels()) px wide, wanted \(wanted))")
            later(0.5) {
                SelfTest.picture("tape-zoomed")
                guard let self = self else { finish(); return }
                self.scroll.setZoomScale(zoom0, animated: false)
                self.scroll.setContentOffset(offset0, animated: false)
                var other = st
                other.top.pattern = "gingham"
                other.top.ink = "#7bbf6a"
                EditorViewController.myTapes = [st.dict, other.dict] + mine0
                self.setTapeTool()
                self.openTapePanel(from: self.toolBar)
                poll(40, { [weak self] in
                    guard let p = self?.presentedViewController as? TapePanelController else { return false }
                    return p.viewIfLoaded?.window != nil && !p.isBeingPresented
                }) { [weak self] up in
                    later(0.5) {
                        if up { SelfTest.picture("tape-panel") } else { SelfTest.log("tape sharp FAIL (no panel)") }
                        if let p = self?.presentedViewController as? TapePanelController { p.dismiss(animated: false, completion: finish) } else { finish() }
                    }
                }
            }
        }
    }

    /// a line drawn from page 1 down onto page 2 erases from page 2
    func selfTestCrossPageErase() {
        guard pageViews.count > 1 else { SelfTest.log("cross-page erase SKIP (one page)"); return }
        let p1 = pageViews[0], p2 = pageViews[1]
        let gap = Double(p2.frame.minY - p1.frame.minY)
        let bottom = Double(p1.bounds.height)
        let id = newId(), now = isoNow()
        let len = bottom - 50 + 120
        addObjects([["id": id, "ownerId": p1.page.ownerId, "type": "stroke", "x": 200.0, "y": 50.0, "width": 4.0, "height": len, "rotation": 0, "z": 5,
                     "locked": false, "data": ["tool": "pen", "color": "#000000", "size": 3.0, "points": [2.0, 0.0, 0.5, 2.0, len / 2, 0.5, 2.0, len, 0.5]],
                     "createdAt": now, "updatedAt": now]])
        let mode = config.eraserMode
        config.eraserMode = "stroke"
        // on page 2, at page 1's y = bottom + 100: inside the part that sticks out onto page 2
        eraseLast = nil
        model.beginGesture()
        eraseAt(CGPoint(x: 202, y: bottom + 100 - gap), p2)
        model.endGesture()
        config.eraserMode = mode
        p2.overlay.path = nil
        let gone = model.objects[id] == nil
        SelfTest.log(gone ? "cross-page erase PASS" : "cross-page erase FAIL")
        if !gone { model.commit([(id, nil)]) }
    }

    /// lasso a stroke: change its size like Notability, then its colour from the pen's palette
    func selfTestInk() {
        guard let page = pageViews.first else { SelfTest.log("ink FAIL no page"); return }
        let id = newId(), now = isoNow()
        addObjects([["id": id, "ownerId": page.page.ownerId, "type": "stroke", "x": 98.0, "y": 298.0, "width": 104.0, "height": 44.0, "rotation": 0, "z": 5,
                     "locked": false, "data": ["tool": "pen", "color": "#000000", "size": 2.0, "points": [2.0, 2.0, 0.5, 52.0, 42.0, 0.5, 102.0, 2.0, 0.5]],
                     "createdAt": now, "updatedAt": now]])
        selection = [id]
        selectionOwner = page.page.ownerId
        drawSelection()
        showSelectionBar()
        change { $0.isStroke ? $0.withInkSize(6) : nil }
        let size = model.objects[id]?.size ?? 0
        change { $0.recoloured("#ff3b30") }
        let colour = (model.objects[id]?.color ?? "").lowercased()
        SelfTest.log(abs(size - 6) < 0.01 ? "ink size PASS (2 → \(size))" : "ink size FAIL (\(size))")
        SelfTest.log(colour == "#ff3b30" ? "ink colour PASS" : "ink colour FAIL (\(colour))")
        clearSelection()
        model.commit([(id, nil)])
    }

    /// the colour panel opens; a preset can be added and removed again
    func selfTestPalette() {
        let before = presetColors
        presetColors = before + ["#123456"]
        let added = presetColors.last == "#123456"
        presetColors = before
        SelfTest.log(added ? "presets edit PASS" : "presets edit FAIL")
        openPalettePanel(.pen, editIndex: nil, from: toolBar)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            SelfTest.log(self?.presentedViewController is PalettePanelController ? "colour panel PASS" : "colour panel FAIL (\(String(describing: self?.presentedViewController)))")
        }
    }

    /// a drawn box gets the picture frame too: wider, taller, corner = bigger + turned
    func selfTestShapeFrame() {
        guard let page = pageViews.first else { SelfTest.log("shape frame FAIL no page"); return }
        let id = newId(), now = isoNow()
        addObjects([["id": id, "ownerId": page.page.ownerId, "type": "shape", "x": 200.0, "y": 300.0, "width": 120.0, "height": 60.0, "rotation": 0, "z": 3,
                     "locked": false, "data": ["kind": "rect", "stroke": "#0a84ff", "fill": "", "strokeWidth": 2, "opacity": 1], "createdAt": now, "updatedAt": now]])
        selection = [id]; selectionOwner = page.page.ownerId; drawSelection()
        guard let o = model.objects[id] else { return }
        let h = pictureHandles(o)
        var ok = selHit(h.right) == .stretchW && selHit(h.top) == .stretchH && selHit(h.corner) == .corner
        // its middle moves it, however small it is on the screen
        let middle = selHit(CGPoint(x: o.x + o.width / 2, y: o.y + o.height / 2)) == .move
        SelfTest.log(middle ? "middle moves it PASS" : "middle moves it FAIL")
        beginSelDrag(.stretchW, at: h.right); updateSelDrag(CGPoint(x: h.right.x + 60, y: h.right.y)); endSelDrag()
        ok = ok && abs((model.objects[id]?.width ?? 0) - 180) < 1
        if let n = model.objects[id] {
            let t = pictureHandles(n).top
            beginSelDrag(.stretchH, at: t); updateSelDrag(CGPoint(x: t.x, y: t.y - 40)); endSelDrag()
        }
        ok = ok && abs((model.objects[id]?.height ?? 0) - 100) < 1
        // every side: the left side and the bottom-left corner move only themselves
        if let n = model.objects[id] {
            let f = pictureHandles(n)
            let right = n.x + n.width, top = n.y
            ok = ok && selHit(f.left) == .edgeL && selHit(f.bottom) == .edgeB && selHit(f.bl) == .cornerBL && selHit(f.tr) == .cornerTR
            beginSelDrag(.cornerBL, at: f.bl); updateSelDrag(CGPoint(x: f.bl.x - 30, y: f.bl.y + 20)); endSelDrag()
            if let m = model.objects[id] {
                let sides = abs(m.x + m.width - right) < 1 && abs(m.y - top) < 1 && abs(m.width - 210) < 1 && abs(m.height - 120) < 1
                if !sides { SelfTest.log("shape frame corner: \(m.x) \(m.y) \(m.width) × \(m.height)") }
                ok = ok && sides
            }
        }
        SelfTest.log(ok ? "shape frame PASS" : "shape frame FAIL (\(model.objects[id]?.width ?? 0) × \(model.objects[id]?.height ?? 0))")
        clearSelection()
        model.commit([(id, nil)])
    }

    // MARK: what changed since build 1026

    private func allViews(_ v: UIView) -> [UIView] { [v] + v.subviews.flatMap { allViews($0) } }

    /// text styles and shape kinds are plain buttons now (a sideways drag scrolls the bar)
    func selfTestOptionButtons() {
        var ok = true
        for t in [Tool.text, Tool.shape] {
            setTool(t)
            let views = allViews(optionStack)
            let seg = views.contains { $0 is UISegmentedControl }
            let titles = views.compactMap { ($0 as? UIButton)?.configuration?.title }
            SelfTest.log("options \(t == .text ? "text" : "shape"): segmented=\(seg) buttons=\(titles.prefix(5))")
            if seg || titles.isEmpty { ok = false }
        }
        SelfTest.log(ok ? "option buttons PASS" : "option buttons FAIL")
        setTool(.ink(.pen))
    }

    /// tap a colour (toolbar rebuilt): the colour row stays where it was scrolled to
    func selfTestPaletteStays() {
        setTool(.ink(.pen))
        guard let sc = chrome.paletteStack?.superview as? UIScrollView else { SelfTest.log("colour row FAIL (no row)"); return }
        sc.layoutIfNeeded()
        let room = sc.contentSize.width - sc.bounds.width
        guard room >= 32 else { SelfTest.log("colour row SKIP (all colours fit: \(Int(sc.contentSize.width)) in \(Int(sc.bounds.width)))"); return }
        sc.setContentOffset(CGPoint(x: 32, y: 0), animated: false)
        rebuildTools()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let sc2 = self?.chrome.paletteStack?.superview as? UIScrollView else { return }
            SelfTest.log(abs(sc2.contentOffset.x - 32) < 1 ? "colour row PASS (still at 32 after rebuild)" : "colour row FAIL (now \(sc2.contentOffset.x))")
        }
    }

    /// invert on: the toolbar's colours show as they'll look on the page
    func selfTestInvertPalette() {
        setTool(.ink(.pen))
        if !config.invert { toggleInvert() }
        let swatches = (chrome.paletteStack?.arrangedSubviews ?? []).compactMap { $0 as? UIButton }.filter { $0.accessibilityLabel?.hasPrefix("Colour ") == true }
        var bad: [String] = []
        for b in swatches {
            let c = String(b.accessibilityLabel?.dropFirst(7) ?? "")
            guard let dot = b.subviews.first(where: { abs($0.bounds.width - 22) < 0.5 }) else { bad.append("\(c): no dot"); continue }
            let shown = dot.backgroundColor?.hex.lowercased() ?? "-"
            if shown != Invert.show(c, true).hex.lowercased() { bad.append("\(c) shows \(shown)") }
        }
        SelfTest.log(!swatches.isEmpty && bad.isEmpty ? "inverted palette PASS (\(swatches.count) colours shown inverted)" : "inverted palette FAIL (\(swatches.count) swatches, tool \(config.tool), \(bad.prefix(3)))")
        toggleInvert()
    }

    /// while recording, the red button stops in one tap (no menu that the clock rebuilt away)
    func selfTestRecordTap() {
        recording = true
        recordingStarted = Date().timeIntervalSince1970 * 1000
        rebuildTools()
        let b = allViews(toolBar).compactMap { $0 as? UIButton }.first { $0.accessibilityLabel == "Stop recording" }
        let ok = b != nil && b?.menu == nil && b?.showsMenuAsPrimaryAction == false
        SelfTest.log(ok ? "record one-tap stop PASS" : "record one-tap stop FAIL (button \(b != nil), menu \(b?.menu != nil))")
        recording = false
        rebuildTools()
    }

    func selfTestInputModes() {
        let was = config.inputMode
        var ok = true
        for (m, tapOn, minT) in [("pencil-only", false, 2), ("finger-draw", true, 2), ("pencil-write-finger-nav", true, 1)] {
            config.inputMode = m
            applyInputMode()
            let good = fingerTap?.isEnabled == tapOn && scroll.panGestureRecognizer.minimumNumberOfTouches == minT
            SelfTest.log("input mode \(m): finger tap \(fingerTap?.isEnabled ?? false), scroll fingers \(scroll.panGestureRecognizer.minimumNumberOfTouches) \(good ? "ok" : "wrong")")
            if !good { ok = false }
        }
        config.inputMode = was
        applyInputMode()
        SelfTest.log(ok ? "pencil & touch PASS" : "pencil & touch FAIL")
    }

    func selfTestLivePencil() {
        guard let page = pageViews.first else { return }
        setTool(.ink(.pencil))
        page.startLivePencil(.black, opacity: 0.86)
        let p = CGMutablePath()
        p.addEllipse(in: CGRect(x: 100, y: 100, width: 80, height: 20))
        page.livePencilShape.path = p
        let ok = !page.livePencil.isHidden && page.livePencil.mask === page.livePencilShape
        page.endLivePencil()
        SelfTest.log(ok && page.livePencil.isHidden ? "live pencil grain PASS" : "live pencil grain FAIL")
        setTool(.ink(.pen))
    }

    func selfTestLiveColour() {
        setTool(.ink(.pen))
        guard let pal = chrome.paletteStack, let b = pal.arrangedSubviews.first(where: { $0.tag == 0 && $0 is UIButton }) else { SelfTest.log("live colour FAIL (no palette)"); return }
        livePaletteColor(.pen, index: 0, "#12ab34")
        let got = b.viewWithTag(7700)?.backgroundColor?.hex.lowercased() ?? "-"
        SelfTest.log(got == (parseColor("#12ab34").hex.lowercased()) || config.invert ? "live colour PASS" : "live colour FAIL (\(got))")
        rebuildTools()
    }

    func selfTestCompact(_ on: Bool) {
        EditorViewController.forceCompact = on ? true : nil
        applyToolbarSide()
        updatePageMenu()
        view.setNeedsLayout()
        view.layoutIfNeeded()
        let h = toolBar.frame.height
        let zoomHidden = chrome.headerRight.viewWithTag(202)?.isHidden ?? false
        if on {
            let ok = chrome.thinRow != nil && h > 60 && zoomHidden
            SelfTest.log(ok ? "split view PASS (two rows, toolbar \(Int(h)) tall, zoom in ⋯)" : "split view FAIL (thin row \(chrome.thinRow != nil), height \(Int(h)), zoom hidden \(zoomHidden))")
        } else {
            let ok = chrome.thinRow == nil && abs(h - 52) < 1 && !zoomHidden
            SelfTest.log(ok ? "full width PASS (one row, 52 tall)" : "full width FAIL (height \(Int(h)))")
        }
    }
}

extension CTFont {
    /// every character of `s` has a glyph in this font (not a fallback)
    func glyphs(for s: String) -> Bool {
        let u = Array(s.utf16)
        var g = [CGGlyph](repeating: 0, count: u.count)
        return CTFontGetGlyphsForCharacters(self, u, &g, u.count)
    }
}

extension SelfTest {
    /// the highlighter: same width all along, round ends as wide as the line (no bigger start blob)
    static func highlighterCheck() {
        var pts: [Double] = []
        for i in 0...20 { pts += [Double(i) * 5, 50, 0.5] }
        let o = Ink.outline(pts, tool: .highlighter, size: 10, pressure: true)
        let xs = o.map { $0.x }, ys = o.map { $0.y }
        let ok = (xs.max() ?? 0) > 104.5 && (xs.min() ?? 0) < -4.5 && abs(((ys.max() ?? 0) - (ys.min() ?? 0)) - 10) < 0.2
        log(ok ? "highlighter PASS (round ends, 10 wide all along)" : "highlighter FAIL x \(xs.min() ?? 0)…\(xs.max() ?? 0) y \(ys.min() ?? 0)…\(ys.max() ?? 0)")
    }

    /// crop with a locked shape (heart): dragging a side handle in makes it smaller, out makes it bigger
    static func cropCheck() {
        let c = CropCanvas(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        c.nw = 1000; c.nh = 1400
        c.mode = "heart"; c.lock = true
        let c0 = CGRect(x: 100, y: 100, width: 600, height: 600)
        let smaller = c.moved("r", c0, dx: -200, dy: 0)
        let bigger = c.moved("b", c0, dx: 0, dy: 150)
        let corner = c.moved("tl", c0, dx: 120, dy: 20)
        let ok = smaller.width < c0.width - 150 && bigger.width > c0.width + 100 && corner.width < c0.width - 80
        log(ok ? "crop PASS (shrink \(Int(smaller.width)), grow \(Int(bigger.width)), corner \(Int(corner.width)))" : "crop FAIL (shrink \(Int(smaller.width)), grow \(Int(bigger.width)), corner \(Int(corner.width)))")
    }

    /// a locked PDF (password "orbit", copied in by the test run): the wrong password is refused, the right one
    /// gives an unlocked PDF with the same pages
    static func lockedCheck() {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("selftest-locked.pdf")
        guard let data = try? Data(contentsOf: url) else { log("locked pdf SKIP (no sample)"); return }
        var wrong = false
        if case .failure(let e) = PdfUnlock.unlock(data, password: "nope"), e.message == "wrong-password" { wrong = true }
        var pages = 0, locked = true
        if case .success(let out) = PdfUnlock.unlock(data, password: "orbit"), let doc = CGDataProvider(data: out as CFData).flatMap({ CGPDFDocument($0) }) {
            pages = doc.numberOfPages
            locked = doc.isEncrypted
        }
        log(wrong && pages > 0 && !locked ? "locked pdf PASS (\(pages) pages unlocked)" : "locked pdf FAIL (wrong refused \(wrong), pages \(pages), still locked \(locked))")
    }

    /// .docx / .pptx samples (copied in by the test run) turn into PDFs with pages
    static func officeCheck(_ name: String) {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { log("office \(name) SKIP (no sample)"); return }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("st-\(name)")
        try? FileManager.default.removeItem(at: tmp)
        try? FileManager.default.copyItem(at: url, to: tmp)
        let win = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first
        OfficeConverter.convert(tmp, slides: name.hasSuffix("pptx"), in: win) { pdf in
            let pages = pdf.flatMap { CGDataProvider(data: $0 as CFData) }.flatMap { CGPDFDocument($0) }?.numberOfPages ?? 0
            try? pdf?.write(to: url.appendingPathExtension("pdf")) // (the workflow keeps it, to look at)
            log(pages > 0 ? "office \(name) PASS (\(pages) pages, \(pdf?.count ?? 0) bytes)" : "office \(name) FAIL (no PDF)")
        }
    }
}
