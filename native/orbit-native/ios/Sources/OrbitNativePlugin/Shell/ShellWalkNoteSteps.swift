import UIKit

/// Three short tours inside a notebook: text to handwriting, staying focused, and the calculator.
/// All in the practice notebook (your own notes are not touched).
extension SamutWalk {
    /// tours that can be offered while a notebook is open
    static let inNotebook: Set<String> = ["editor", "pens", "tools", "tape", "handwrite", "notefocus", "calculator"]

    // MARK: shared

    /// the practice notebook on screen, with nothing open over it
    static func inPractice() {
        if let e = editor, e.config.title != practice {
            be("/documents") { openPractice() }
        } else {
            openPractice()
            closeOver()
        }
    }

    /// close a panel or sheet the step before left open
    static func closeOver() {
        if let e = editor, let p = e.presentedViewController, !p.isBeingDismissed { e.dismiss(animated: true) }
    }

    /// the panel or sheet that is open over the notebook, if it is this kind
    static func over<T: UIViewController>(_ type: T.Type) -> T? {
        guard let p = editor?.presentedViewController, !p.isBeingDismissed else { return nil }
        return p as? T
    }

    /// a first card to read; the practice notebook opens behind it
    static func intro(_ id: String, _ title: String, _ body: String) -> WalkStep {
        var s = bye(id, title, body)
        s.nextWord = say("Start", "เริ่มเลย")
        s.before = { inPractice() }
        return s
    }

    /// Tap a button that opens a menu, then a line in it. The dark would cover the menu, so the light goes off
    /// as soon as the menu opens and the page is free to use.
    static func menuStep(_ id: String, _ title: String, _ body: String, _ button: @escaping () -> UIButton?) -> WalkStep {
        var open = false
        weak var watched: UIButton?
        var s = WalkStep(id: id, title: title, body: body, find: {
            guard let b = button() else { return nil }
            if watched !== b {
                watched = b
                open = false
                b.addAction(UIAction(identifier: UIAction.Identifier("walk-menu")) { _ in open = true }, for: [.touchDown, .menuActionTriggered])
            }
            return open ? nil : rect(b)
        })
        s.patient = true
        return s
    }

    static var moreButton: UIButton? {
        guard let e = editor, e.presentedViewController == nil else { return nil }
        return e.pageMenuButton
    }

    // MARK: text to handwriting

    /// typed boxes with words in them, on any page
    private static func typedBoxes() -> [EdObject] {
        guard let e = editor else { return [] }
        return e.config.pages.flatMap { e.model.on($0.ownerId) }.filter { o in
            o.type == "text" && (o.data["variant"] as? String ?? "text") == "text"
                && !(o.data["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private static func inkCount() -> Int {
        guard let e = editor else { return 0 }
        return e.config.pages.flatMap { e.model.on($0.ownerId) }.filter { $0.isStroke }.count
    }

    /// a part of the page to type in, with room beside or under it for the card
    private static func writingSpot() -> CGRect? {
        guard let r = paper() else { return nil }
        return CGRect(x: r.minX, y: r.minY, width: min(r.width, max(320, r.width - 420)), height: min(r.height, 220))
    }

    private static func boxRect(_ id: String) -> CGRect? {
        guard let e = editor, e.presentedViewController == nil, let o = e.model.objects[id],
              let page = e.pageViews.first(where: { $0.page.ownerId == o.ownerId }), let w = page.window else { return nil }
        let r = page.convert(o.pageBounds, to: w).intersection(w.bounds)
        return r.isNull || r.width < 8 || r.height < 8 ? nil : r
    }

    static func handwriteSteps() -> [WalkStep] {
        var has: Bool { !EditorViewController.handwritings.isEmpty }
        var before: Set<String>? // typed boxes that were there already
        var box: String?         // the words typed in this tour
        func mine() -> String? {
            if let b = box, editor?.model.objects[b] != nil { return b }
            guard let was = before else { return nil }
            box = typedBoxes().first { !was.contains($0.id) }?.id
            return box
        }
        let sample = say("My notes", "โน้ตของฉัน")
        var out: [WalkStep] = []

        out.append(intro("hw-hello", say("Text to handwriting", "พิมพ์แล้วเป็นลายมือ"),
                         say("Type words and Samut writes them in **your own handwriting**. We’ll try it in a practice notebook.", "พิมพ์ข้อความ แล้ว Samut จะเขียนเป็น **ลายมือของคุณเอง** เราจะลองในสมุดฝึก")))

        var tool = WalkStep(id: "hw-text", title: say("The Text tool", "เครื่องมือข้อความ"), body: say("Tap **Text**.", "แตะเครื่องมือ **Text**"), find: at("tool:text"))
        tool.before = { closeOver(); bring("tool:text") }
        tool.done = { editor?.tool == .text }
        tool.act = { editor?.setTool(.text) }
        tool.patient = true
        out.append(tool)

        func panelStep(_ id: String, _ title: String, _ body: String) -> WalkStep {
            var s = WalkStep(id: id, title: title, body: body, find: at("tool:text"))
            s.before = { closeOver(); editor?.clearSelection(); editor?.setTool(.text); bring("tool:text") }
            s.done = { over(TextPanel.self) != nil }
            s.act = { if let e = editor { e.openTextToolPanel(from: view("tool:text")) } }
            s.patient = true
            return s
        }
        out.append(panelStep("hw-panel", say("Where handwriting lives", "ลายมืออยู่ตรงไหน"), say("Tap **Text** again to open its panel.", "แตะ **Text** อีกครั้งเพื่อเปิดแผงตั้งค่า")))

        // made already: where it is
        var yours = WalkStep(id: "hw-where", title: say("Your handwriting is here", "ลายมือของคุณอยู่ตรงนี้"),
                             body: say("The name opens its settings. To change your letters, go to **Settings › My handwriting**.", "แตะชื่อเพื่อปรับแต่ง ถ้าอยากแก้ตัวอักษร ไปที่ **Settings › My handwriting**"),
                             find: at("hw-settings"))
        yours.before = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { bring("hw-settings") } }
        yours.skip = { !has }
        out.append(yours)

        // not made yet: the page where you write your letters
        var make = WalkStep(id: "hw-make", title: say("Make your handwriting", "สร้างลายมือของคุณ"),
                            body: say("You haven’t made yours yet. Tap **Make my handwriting…** to see where. It is also in **Settings › My handwriting**.", "คุณยังไม่ได้สร้างลายมือ แตะ **Make my handwriting…** เพื่อดู หรือไปที่ **Settings › My handwriting**"),
                            find: at("hw-make"))
        make.before = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { bring("hw-make") } }
        make.skip = { has }
        make.done = { ShellHandwritingGrid.shown?.viewIfLoaded?.window != nil }
        // (Next goes past: the letter page isn't opened for you)
        if SelfTest.on {
            make.act = {
                guard let e = editor else { return }
                e.dismiss(animated: false)
                ShellHandwriting.open(id: nil, from: e)
            }
        }
        out.append(make)

        var letters = WalkStep(id: "hw-letters", title: say("Your letters", "ตัวอักษรของคุณ"),
                               body: say("Here you write each letter once, in its box, with your Pencil. It saves by itself. Do it any time: tap **Done** for now.", "ตรงนี้คุณเขียนตัวอักษรตัวละครั้งในช่อง ด้วย Pencil ระบบบันทึกให้เอง ค่อยมาเขียนเมื่อไหร่ก็ได้ ตอนนี้แตะ **Done**"),
                               find: at("hw-done"))
        letters.skip = { ShellHandwritingGrid.shown?.viewIfLoaded?.window == nil }
        letters.done = { ShellHandwritingGrid.shown?.viewIfLoaded?.window == nil }
        letters.act = { ShellHandwritingGrid.shown?.dismiss(animated: true) }
        out.append(letters)

        var type = WalkStep(id: "hw-type", title: say("Type some words", "ลองพิมพ์ข้อความ"),
                            body: say("Tap inside the light and type a few words. Then tap an empty spot to finish.", "แตะในช่องสว่างแล้วพิมพ์สักสองสามคำ จากนั้นแตะที่ว่างเพื่อจบ"),
                            find: writingSpot)
        type.before = {
            closeOver()
            guard let e = editor else { return }
            e.clearSelection()
            // plain words first
            if e.handwritingId != nil { e.turnHandwriting(false) }
            e.config.text["variant"] = "text"
            e.setTool(.text)
        }
        type.done = {
            guard let e = editor else { return false }
            if before == nil { before = Set(typedBoxes().map { $0.id }) }
            return e.textView == nil && mine() != nil
        }
        type.act = {
            guard let e = editor else { return }
            if before == nil { before = Set(typedBoxes().map { $0.id }) }
            if e.textView != nil { e.endTextEditing() }
            if mine() == nil { e.putCalculatorText(sample) }
        }
        type.patient = true
        out.append(type)

        var select = WalkStep(id: "hw-select", title: say("Pick your words", "เลือกข้อความ"), body: say("Tap your words **once**.", "แตะข้อความของคุณ **หนึ่งครั้ง**"),
                              find: { mine().flatMap { boxRect($0) } })
        select.before = { closeOver(); editor?.setTool(.text) }
        select.skip = { !has || mine() == nil }
        select.done = {
            guard let e = editor, let id = mine() else { return false }
            return e.selection.contains(id)
        }
        select.act = {
            guard let e = editor, let id = mine(), let o = e.model.objects[id] else { return }
            e.selection = [id]
            e.selectionOwner = o.ownerId
            e.drawSelection()
        }
        select.patient = true
        out.append(select)

        var turn = menuStep("hw-turn", say("Turn it into your writing", "เปลี่ยนเป็นลายมือ"),
                            say("Tap **⋯** on the bar, then **Turn into my handwriting**.", "แตะ **⋯** บนแถบ แล้วเลือก **Turn into my handwriting**"),
                            { view("More for the selection") as? UIButton })
        turn.skip = { !has || mine() == nil }
        turn.done = {
            guard let e = editor, let id = box else { return false }
            return e.model.objects[id] == nil
        }
        turn.act = {
            guard let e = editor, let id = mine(), let o = e.model.objects[id] else { return }
            e.turnIntoHandwriting([o])
        }
        out.append(turn)

        var again = panelStep("hw-again", say("Or type straight in your hand", "หรือพิมพ์เป็นลายมือเลย"), say("Tap **Text** again.", "แตะ **Text** อีกครั้ง"))
        again.skip = { !has }
        out.append(again)

        var on = WalkStep(id: "hw-switch", title: say("Switch it on", "เปิดใช้"), body: say("Turn on **My handwriting**.", "เปิดสวิตช์ **My handwriting**"), find: at("hw-switch"))
        on.before = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { bring("hw-switch") } }
        on.skip = { !has || over(TextPanel.self) == nil }
        on.done = { editor?.handwritingId != nil }
        on.act = { editor?.turnHandwriting(true) }
        out.append(on)

        var ink: Int?
        var live = WalkStep(id: "hw-live", title: say("Now type", "ลองพิมพ์ดู"),
                            body: say("Tap inside the light and type. Your own letters show with every key. Then tap an empty spot. The same switch turns it off.", "แตะในช่องสว่างแล้วพิมพ์ ตัวอักษรลายมือคุณจะขึ้นทุกตัวที่กด แล้วแตะที่ว่าง ปิดได้ด้วยสวิตช์เดิม"),
                            find: writingSpot)
        live.before = { closeOver(); editor?.clearSelection(); editor?.setTool(.text) }
        live.skip = { !has || editor?.handwritingId == nil }
        live.done = {
            guard let e = editor else { return false }
            if ink == nil { ink = inkCount() }
            return e.textView == nil && inkCount() > (ink ?? 0)
        }
        live.act = {
            guard let e = editor else { return }
            if e.textView != nil { e.endTextEditing(); return }
            let was = Set(typedBoxes().map { $0.id })
            e.putCalculatorText(sample)
            if let o = typedBoxes().first(where: { !was.contains($0.id) }) { e.handwriteTextBox(o) }
        }
        live.patient = true
        out.append(live)

        var later = bye("hw-later", say("When your letters are written", "เมื่อเขียนตัวอักษรแล้ว"),
                        say("Select typed words, tap **⋯**, then **Turn into my handwriting**. Or tap **Text** twice and switch on **My handwriting** to type in your hand.", "เลือกข้อความที่พิมพ์ แตะ **⋯** แล้วเลือก **Turn into my handwriting** หรือแตะ **Text** สองครั้งแล้วเปิด **My handwriting** เพื่อพิมพ์เป็นลายมือ"))
        later.before = { closeOver() }
        later.skip = { has }
        out.append(later)

        var end = bye("hw-bye", say("That’s it", "เรียบร้อย"), say("Your letters live in **Settings › My handwriting**. See this again in **Settings › About & help › Walkthrough**.", "ตัวอักษรของคุณอยู่ที่ **Settings › My handwriting** ดูทัวร์นี้อีกได้ที่ **Settings › About & help › Walkthrough**"))
        end.before = { closeOver(); editor?.clearSelection() }
        out.append(end)
        return out
    }

    // MARK: staying focused

    static func noteFocusSteps() -> [WalkStep] {
        var status: String { FocusInfo(d: editor?.focusInfo ?? [:]).status }
        var out: [WalkStep] = []

        out.append(intro("fc-hello", say("Focus in your notebook", "โฟกัสในสมุด"),
                         say("More room to write, full screen, and a timer that stays with you.", "พื้นที่เขียนกว้างขึ้น เต็มจอ และตัวจับเวลาที่อยู่กับคุณ")))

        var settings = WalkStep(id: "fc-tools", title: say("Clear the screen", "เคลียร์หน้าจอ"), body: say("Tap **Toolbar settings**.", "แตะ **Toolbar settings**"), find: at("Toolbar settings"))
        settings.before = { closeOver(); bring("Toolbar settings") }
        settings.skip = { editor?.toolbarMinimized ?? false }
        settings.done = { over(ToolbarSettingsController.self) != nil }
        settings.act = { if let e = editor, let b = view("Toolbar settings") as? UIButton { e.openToolbarSettings(b) } }
        settings.patient = true
        out.append(settings)

        var hide = WalkStep(id: "fc-min", title: say("Hide the toolbar", "ซ่อนแถบเครื่องมือ"), body: say("Tap **Minimise toolbar**.", "แตะ **Minimise toolbar**"),
                            find: { rect(over(ToolbarSettingsController.self)?.view) })
        hide.skip = { (editor?.toolbarMinimized ?? false) || over(ToolbarSettingsController.self) == nil }
        hide.done = { editor?.toolbarMinimized ?? false }
        hide.act = { closeOver(); editor?.setToolbarMinimized(true) }
        out.append(hide)

        var back = WalkStep(id: "fc-round", title: say("Just your page", "เหลือแค่หน้ากระดาษ"),
                            body: say("Your tool waits in this round button. Tap it to bring the toolbar back.", "เครื่องมือของคุณรออยู่ในปุ่มกลมนี้ แตะเพื่อเรียกแถบกลับมา"),
                            find: { editor?.presentedViewController == nil ? rect(editor?.chrome.mini) : nil })
        back.before = { closeOver() }
        back.skip = { !(editor?.toolbarMinimized ?? false) }
        back.done = { !(editor?.toolbarMinimized ?? true) }
        back.act = { editor?.setToolbarMinimized(false) }
        back.patient = true
        out.append(back)

        var present = menuStep("fc-present", say("Full screen", "เต็มจอ"), say("Tap **⋯**, then **Present**.", "แตะ **⋯** แล้วเลือก **Present**"), { moreButton })
        present.before = { closeOver() }
        present.done = { over(PresentController.self) != nil }
        present.act = {
            guard let e = editor else { return }
            e.model.flush()
            e.startPresenting(e.config.pages.map { $0.id }, annotations: true, background: true, start: e.currentPage)
        }
        out.append(present)

        var leave = WalkStep(id: "fc-present-end", title: say("How to leave", "วิธีออก"),
                             body: say("Only the page is on screen, and a swipe turns it. To come back, tap **✕**.", "บนจอมีแค่หน้ากระดาษ ปัดแล้วเปลี่ยนหน้าได้ จะกลับให้แตะ **✕**"),
                             find: at("End presentation"))
        leave.skip = { over(PresentController.self) == nil }
        leave.done = { over(PresentController.self) == nil }
        leave.act = { closeOver() }
        leave.patient = true
        out.append(leave)

        var timer = menuStep("fc-timer", say("A focus timer", "ตัวจับเวลา"), say("Tap **⋯**, then **Focus**.", "แตะ **⋯** แล้วเลือก **Focus**"), { moreButton })
        timer.before = { closeOver() }
        timer.done = { over(FocusPanelController.self) != nil }
        timer.act = { editor?.openFocusPanel() }
        out.append(timer)

        var start = WalkStep(id: "fc-start", title: say("Start a session", "เริ่มจับเวลา"),
                             body: say("Tap **Start** if you want to focus now. Not now? Tap **Next**.", "แตะ **Start** ถ้าอยากเริ่มตอนนี้ ยังไม่เริ่มก็แตะ **ถัดไป**"),
                             find: at("shell-focus-main"))
        start.skip = { over(FocusPanelController.self) == nil || status != "idle" }
        start.done = { status != "idle" }
        // (Next never starts a timer for you)
        if SelfTest.on { start.act = { editor?.focusAction("start", ["mode": "focus", "noLimit": false]) } }
        out.append(start)

        var close = WalkStep(id: "fc-close", title: say("Back to your notes", "กลับไปที่โน้ต"), body: say("Tap **✕**. A running timer carries on.", "แตะ **✕** เวลาที่จับอยู่จะเดินต่อ"),
                             find: { over(FocusPanelController.self).flatMap { rect(within($0.view, "Close")) } })
        close.skip = { over(FocusPanelController.self) == nil }
        close.done = { over(FocusPanelController.self) == nil }
        close.act = { closeOver() }
        out.append(close)

        var pill = WalkStep(id: "fc-pill", title: say("Time, at the top", "เวลาอยู่ด้านบน"),
                            body: say("Your time stays here while you write. Tap it any time to pause or stop.", "เวลาจะอยู่ตรงนี้ระหว่างที่คุณเขียน แตะเมื่อไหร่ก็ได้เพื่อพักหรือหยุด"),
                            find: { editor?.presentedViewController == nil ? rect(editor?.focusPill) : nil })
        pill.before = { closeOver() }
        pill.skip = { status == "idle" }
        out.append(pill)

        var card = WalkStep(id: "fc-card", title: say("A timer on the page", "ตัวจับเวลาบนหน้ากระดาษ"),
                            body: say("**Insert** has **Focus timer**: a small timer card on your page.", "ใน **Insert** มี **Focus timer** เป็นการ์ดตัวจับเวลาเล็ก ๆ บนหน้าของคุณ"),
                            find: at("tool:insert"))
        card.before = { closeOver(); bring("tool:insert") }
        out.append(card)

        var end = bye("fc-bye", say("Ready to focus", "พร้อมโฟกัสแล้ว"),
                      say("More room: **Toolbar settings › Minimise toolbar**. Full screen: **⋯ › Present**. Timer: **⋯ › Focus**.", "อยากได้ที่กว้าง: **Toolbar settings › Minimise toolbar** เต็มจอ: **⋯ › Present** จับเวลา: **⋯ › Focus**"))
        end.before = { closeOver() }
        out.append(end)
        return out
    }

    // MARK: the calculator

    private static var calc: CalculatorView? { editor?.view.subviews.first { $0 is CalculatorView } as? CalculatorView }

    /// a part of the calculator, in the window's points
    private static func calcPart(_ part: (CGRect) -> CGRect) -> CGRect? {
        guard let c = calc, !c.minimized, editor?.presentedViewController == nil, let w = c.window else { return nil }
        return c.convert(part(c.bounds), to: w)
    }

    /// an answer on the screen (worked out again if a mode change cleared it)
    private static func haveAnswer() {
        guard let c = calc else { return }
        c.showMenu(false)
        if c.minimized { c.setMinimized(false) }
        if c.mode != .calculate { c.switchMode(.calculate) }
        if c.result == nil || c.errorText != nil {
            c.tokens = ["7", "×", "8"]
            c.cursor = 3
            c.evaluate()
            c.refreshScreen()
        }
    }

    /// the first page of keys (they swipe sideways on a small calculator)
    private static func functionKeys() {
        if let pages = view("calc-pages") as? UIScrollView, pages.isScrollEnabled { pages.setContentOffset(.zero, animated: true) }
    }

    static func calculatorSteps() -> [WalkStep] {
        var out: [WalkStep] = []

        out.append(intro("cc-hello", say("Scientific calculator", "เครื่องคิดเลขวิทยาศาสตร์"),
                         say("It floats over your notebook, so you can work and write together.", "เครื่องคิดเลขลอยอยู่บนสมุด คิดไปจดไปได้")))

        var opener = menuStep("cc-open", say("Open it", "เปิดเครื่องคิดเลข"), say("Tap **⋯**, then **Calculator**.", "แตะ **⋯** แล้วเลือก **Calculator**"), { moreButton })
        opener.before = { closeOver() }
        opener.skip = { calc != nil }
        opener.done = { calc != nil }
        opener.act = { if calc == nil { editor?.toggleCalculator() } }
        out.append(opener)

        var sum = WalkStep(id: "cc-sum", title: say("Try a sum", "ลองคิดเลข"),
                           body: say("Try **sin 30 =**. Can’t see **sin**? Swipe the keys sideways.", "ลองกด **sin 30 =** ถ้าไม่เห็นปุ่ม **sin** ให้ปัดแถวปุ่มไปด้านข้าง"),
                           find: { calcPart { $0 } })
        sum.before = {
            guard let c = calc else { return }
            if c.minimized { c.setMinimized(false) }
            c.showMenu(false)
            if c.mode != .calculate { c.switchMode(.calculate) }
            c.press(CalculatorView.Key("AC", nil, nil, .clear))
        }
        sum.skip = { calc == nil }
        sum.done = { calc?.justEvaluated ?? false }
        sum.act = { haveAnswer() }
        out.append(sum)

        var shift = WalkStep(id: "cc-shift", title: say("Two more jobs per key", "ปุ่มหนึ่งทำได้หลายอย่าง"),
                             body: say("Tap **SHIFT**. The orange labels are what the keys do now; **ALPHA** gives the red ones.", "แตะ **SHIFT** ป้ายสีส้มคือหน้าที่ของปุ่มตอนนี้ ส่วน **ALPHA** ใช้ป้ายสีแดง"),
                             find: at("calc-key-SHIFT"))
        shift.before = {
            if let c = calc { c.shift = false; c.alphaOn = false; c.refreshAll() }
            functionKeys()
        }
        shift.skip = { calc == nil }
        shift.done = { calc?.shift ?? false }
        shift.act = { if let c = calc { c.shift = true; c.refreshAll() } }
        out.append(shift)

        var menu = WalkStep(id: "cc-menu", title: say("Other modes", "โหมดอื่น ๆ"), body: say("Tap **MENU**.", "แตะ **MENU**"), find: at("calc-key-MENU"))
        menu.before = {
            // (SHIFT + MENU would be SETUP)
            if let c = calc { c.shift = false; c.alphaOn = false; c.refreshAll() }
            functionKeys()
        }
        menu.skip = { calc == nil }
        menu.done = { view("calc-mode-0") != nil }
        menu.act = { calc?.showMenu(true) }
        out.append(menu)

        var modes = WalkStep(id: "cc-modes", title: say("12 modes and Pharmacy", "โหมดต่าง ๆ และ Pharmacy"),
                             body: say("Tables, statistics, equations, and **Pharmacy** for dose and drip sums. Pick **Calculate** to stay here. **SHIFT** then **MENU** is SETUP: degrees or radians.", "มีตาราง สถิติ สมการ และ **Pharmacy** สำหรับคำนวณขนาดยาและหยดน้ำเกลือ เลือก **Calculate** เพื่ออยู่โหมดเดิม ส่วน **SHIFT** แล้ว **MENU** คือ SETUP: องศาหรือเรเดียน"),
                             find: { rect(view("calc-mode-0")?.superview) })
        modes.skip = { view("calc-mode-0") == nil }
        modes.done = { view("calc-mode-0") == nil }
        modes.act = { calc?.switchMode(.calculate) }
        out.append(modes)

        var from: CGPoint?
        var move = WalkStep(id: "cc-move", title: say("Move it", "ย้ายได้"), body: say("Drag the calculator by its **top**.", "ลากเครื่องคิดเลขที่ **แถบบน**"),
                            find: { calcPart { CGRect(x: 0, y: 0, width: max(80, $0.width - 124), height: 38) } })
        move.before = { calc?.showMenu(false) }
        move.skip = { calc == nil }
        move.done = {
            guard let c = calc else { return false }
            if from == nil { from = c.center }
            return hypot(c.center.x - (from?.x ?? 0), c.center.y - (from?.y ?? 0)) > 24
        }
        move.act = { if let c = calc { if c.bounds.width + 100 > (c.superview?.bounds.width ?? 0) { c.center.y += c.frame.minY > 140 ? -40 : 40 } else { c.center.x += c.frame.minX > 80 ? -40 : 40 }; c.keepInside() } }
        out.append(move)

        var size: CGSize?
        var grow = WalkStep(id: "cc-size", title: say("Make it bigger or smaller", "ปรับขนาด"), body: say("Drag the **corner** at the bottom right.", "ลาก **มุมขวาล่าง**"),
                            find: { calcPart { CGRect(x: $0.width - 44, y: $0.height - 44, width: 44, height: 44) } })
        grow.skip = { calc == nil }
        grow.done = {
            guard let c = calc else { return false }
            if size == nil { size = c.bounds.size }
            return abs(c.bounds.width - (size?.width ?? 0)) + abs(c.bounds.height - (size?.height ?? 0)) > 16
        }
        grow.act = {
            if let c = calc {
                c.bounds.size.height += c.bounds.height > 420 ? -30 : 30
                c.keepInside()
                c.setNeedsLayout()
            }
        }
        out.append(grow)

        var texts: Int?
        var put = menuStep("cc-page", say("Put the answer on the page", "ใส่คำตอบลงในหน้า"),
                           say("Tap this button, then **Put answer on page**.", "แตะปุ่มนี้ แล้วเลือก **Put answer on page**"),
                           { calc?.minimized == false && editor?.presentedViewController == nil ? view("calc-to-page") as? UIButton : nil })
        put.before = { haveAnswer() }
        put.skip = { calc == nil }
        put.done = {
            guard editor != nil else { return false }
            if texts == nil { texts = typedBoxes().count }
            return typedBoxes().count > (texts ?? 0)
        }
        put.act = { if let e = editor, let a = calc?.shownResult() { e.putCalculatorText(a) } }
        out.append(put)

        var fold = WalkStep(id: "cc-min", title: say("Fold it away", "พับเก็บ"), body: say("Tap **−** to make it small.", "แตะ **−** เพื่อย่อ"), find: at("calc-min"))
        fold.skip = { calc == nil || calc?.minimized == true }
        fold.done = { calc?.minimized ?? false }
        fold.act = { calc?.setMinimized(true) }
        out.append(fold)

        var pill = WalkStep(id: "cc-pill", title: say("Still here", "ยังอยู่ตรงนี้"), body: say("Your answer shows on it. Tap to open it again.", "คำตอบยังโชว์อยู่ แตะเพื่อเปิดอีกครั้ง"), find: at("calc-pill"))
        pill.skip = { calc?.minimized != true }
        pill.done = { calc?.minimized == false }
        pill.act = { calc?.setMinimized(false) }
        out.append(pill)

        var shut = WalkStep(id: "cc-close", title: say("Close it", "ปิด"), body: say("Tap **✕**.", "แตะ **✕**"), find: at("calc-close"))
        shut.skip = { calc == nil }
        shut.done = { calc == nil }
        shut.act = { calc?.onClose() }
        out.append(shut)

        var end = bye("cc-bye", say("That’s the calculator", "จบเรื่องเครื่องคิดเลข"), say("**⋯ › Calculator** brings it back any time.", "เปิดอีกได้ทุกเมื่อที่ **⋯ › Calculator**"))
        end.before = { closeOver(); calc?.onClose() }
        out.append(end)
        return out
    }
}
