import UIKit
import OrbitInk

/// Every setting of the pens, of the other tools, and a tape of your own: three tours in the practice notebook.
/// Nothing is changed for the person: Next only passes by what they didn't try.
extension SamutWalk {
    /// the ink tool in the hand (a pen when it's something else)
    private static func holdPen() {
        guard let e = editor else { return }
        closeOver()
        e.clearSelection()
        e.setTool(.ink(e.config.penType))
    }

    /// scrolled into view once the toolbar, just made again, has its places
    private static func soon(_ key: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { editor?.view.layoutIfNeeded(); bring(key) }
    }

    /// tap a tool's button (again) to open its panel
    private static func panelStep(_ id: String, _ key: String, or other: String? = nil, _ title: String, _ body: String, hold: @escaping (EditorViewController) -> Void, shown: @escaping () -> Bool, _ act: @escaping (EditorViewController) -> Void) -> WalkStep {
        var s = WalkStep(id: id, title: title, body: body, find: other.map { at(key, $0) } ?? at(key))
        s.before = {
            closeOver()
            if let e = editor { e.clearSelection(); hold(e) }
            soon(key)
        }
        s.done = shown
        s.act = { if let e = editor { act(e) } }
        // (the first one waits for the notebook to open; a tool taken off the toolbar is passed over)
        s.patient = key == "tool:pen"
        return s
    }

    /// something to look at, or try, in a panel that is open
    private static func look(_ id: String, _ key: String, _ title: String, _ body: String) -> WalkStep {
        var s = WalkStep(id: id, title: title, body: body, find: at(key))
        s.before = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { bring(key) } }
        return s
    }

    /// done when this value isn't what it was as the step began
    private static func changes(_ value: @escaping () -> String?) -> () -> Bool {
        var was: String?
        return {
            guard let now = value() else { return false }
            if was == nil { was = now }
            return was != now
        }
    }

    // MARK: every pen setting

    static func penSteps() -> [WalkStep] {
        var pen: InkTool { editor?.config.penType ?? .ballpoint }
        var out: [WalkStep] = []

        out.append(intro("pn-hello", say("Your pen, your way", "ปากกาในแบบของคุณ"),
                         say("Every pen setting, one by one. We’ll use a **practice notebook**, so your notes stay as they are.", "ดูการตั้งค่าปากกาทีละอย่าง เราจะใช้ **สมุดฝึก** โน้ตของคุณไม่เปลี่ยน")))

        out.append(panelStep("pn-open", "tool:pen", say("The pen’s panel", "แผงตั้งค่าปากกา"), say("Tap the lit **pen again**.", "แตะ **ปากกาอีกครั้ง**"),
                        hold: { $0.setTool(.ink($0.config.penType)) }, shown: { view("pen-stab") != nil }, { $0.openPenTypePanel(from: view("tool:pen")) }))

        out.append(look("pn-types", "pen-type-" + InkTool.ballpoint.rawValue, say("Pen types", "ชนิดปากกา"),
                        say("**Fountain** gets thicker when you press. **Ballpoint** stays even. **Brush** is for big, soft lines.", "**Fountain** กดแรงเส้นหนาขึ้น **Ballpoint** เส้นเท่ากัน **Brush** เส้นใหญ่นุ่ม")))
        out.append(look("pn-text", "pen-type-write", say("Write to text", "เขียนแล้วเป็นตัวพิมพ์"),
                        say("With this pen, your handwriting turns into typed text. The font is just below.", "ปากกานี้เปลี่ยนลายมือเป็นตัวพิมพ์ เลือกฟอนต์ได้ด้านล่าง")))
        out.append(look("pn-scratch", "pen-scratch", say("Scratch to erase", "ขีดทับเพื่อลบ"),
                        say("On: scribble over a word and it’s gone. Turn it off if it erases by mistake.", "เปิดไว้: ขีดทับคำแล้วคำหายไป ถ้าลบโดยไม่ตั้งใจให้ปิด")))
        var stab = look("pn-stab", "pen-stab", say("Steadier lines", "เส้นนิ่งขึ้น"),
                        say("Drag **Stabilization**. **0%** follows your Pencil exactly; higher is smoother.", "ลาก **Stabilization** **0%** ตามมือเป๊ะ ยิ่งมากเส้นยิ่งเรียบ"))
        stab.done = changes { (view("pen-stab") as? UISlider).map { "\($0.value)" } }
        out.append(stab)
        out.append(look("pn-fav", "pen-favourites", say("Favourite pens", "ปากกาโปรด"),
                        say("**＋** keeps this pen: type, colour and size, up to five. Tap one to use it; hold one to remove it.", "**＋** เก็บปากกานี้ไว้ทั้งชนิด สี และขนาด ได้ห้าด้าม แตะเพื่อใช้ แตะค้างเพื่อลบ")))

        // colours
        var pick = WalkStep(id: "pn-colour", title: say("Change the colour", "เปลี่ยนสี"),
                            body: say("Tap another colour. To move one, **hold it, then drag**.", "แตะสีอื่น ถ้าอยากย้ายที่ ให้ **แตะค้างแล้วลาก**"),
                            find: { editor?.presentedViewController == nil ? rect(editor?.chrome.paletteStack) : nil })
        pick.before = { holdPen(); soon("pen-colour-on") }
        pick.done = changes { editor?.config.ink[pen]?.color }
        pick.patient = true
        out.append(pick)

        out.append(panelStep("pn-edit", "pen-colour-on", or: "pen-colour-0", say("Edit a colour", "แก้สี"), say("Tap the colour **in use once more**.", "แตะสี **ที่ใช้อยู่อีกครั้ง**"),
                        hold: { $0.setTool(.ink($0.config.penType)) }, shown: { over(PalettePanelController.self) != nil },
                        { e in e.openPalettePanel(e.config.penType, editIndex: view("pen-colour-on")?.tag ?? 0, from: view("pen-colour-on") ?? view("pen-colour-0")) }))
        out.append(look("pn-tabs", "colour-tabs", say("Three ways to colour", "เลือกสีได้สามแบบ"),
                        say("**Colours** has ready ones. **Custom** mixes your own or takes a code. **Palettes** keeps whole sets.", "**Colours** มีสีสำเร็จ **Custom** ผสมเองหรือใส่รหัสสี **Palettes** เก็บเป็นชุด")))
        var sets = look("pn-palettes", "palette-new", say("Your own palette", "จานสีของคุณเอง"),
                        say("This makes a new palette: from a few colours, or from a **photo**. One palette for each subject works well.", "สร้างจานสีใหม่จากสีที่เลือก หรือจาก **รูปถ่าย** ใช้หนึ่งจานต่อหนึ่งวิชาก็ดี"))
        sets.before = {
            if let s = view("colour-tabs") as? UISegmentedControl, s.selectedSegmentIndex != 2 {
                s.selectedSegmentIndex = 2
                s.sendActions(for: .valueChanged)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { bring("palette-new") }
        }
        out.append(sets)

        var plus = WalkStep(id: "pn-plus", title: say("Add a colour", "เพิ่มสี"), body: say("The rainbow **＋** adds a new colour to your toolbar.", "ปุ่มสีรุ้ง **＋** เพิ่มสีใหม่บนแถบเครื่องมือ"), find: at("pen-colour-add"))
        plus.before = { holdPen(); soon("pen-colour-add") }
        out.append(plus)

        // sizes
        out.append(panelStep("pn-size", "pen-size-on", say("Three sizes", "สามขนาด"), say("Tap a dot to change size. Now tap the **lit dot again**.", "แตะจุดเพื่อเปลี่ยนขนาด ตอนนี้แตะ **จุดที่เลือกอยู่อีกครั้ง**"),
                        hold: { $0.setTool(.ink($0.config.penType)) }, shown: { view("pen-size-slider") != nil },
                        { e in
                            let sizes = e.config.ink[e.config.penType]?.sizes ?? []
                            let now = e.config.ink[e.config.penType]?.size ?? 0
                            e.openSizeEditor(e.config.penType, slot: sizes.firstIndex { abs($0 - now) < 0.0001 } ?? 0, from: view("pen-size-on"))
                        }))
        var drag = look("pn-thick", "pen-size-slider", say("As thin as you like", "บางหนาตามใจ"), say("Drag to set this dot’s size. Each pen remembers its own three.", "ลากเพื่อตั้งขนาดของจุดนี้ ปากกาแต่ละแบบจำสามขนาดของตัวเอง"))
        drag.done = changes { (view("pen-size-slider") as? UISlider).map { "\($0.value)" } }
        out.append(drag)

        var end = bye("pn-bye", say("That’s your pen", "ครบเรื่องปากกาแล้ว"),
                      OrbitDevice.phone
                          ? say("Remember: **tap a thing again** to change it. It works for the pen, a colour and a size.", "จำง่าย ๆ: **แตะซ้ำ** เพื่อปรับแต่ง ใช้ได้กับปากกา สี และขนาด")
                          : say("Remember: **tap a thing again** to change it. Pencil pressure and double tap are in **Settings › Pencil & touch**.", "จำง่าย ๆ: **แตะซ้ำ** เพื่อปรับแต่ง ส่วนแรงกดและการแตะสองครั้งอยู่ที่ **Settings › Pencil & touch**"))
        end.before = { holdPen() }
        out.append(end)
        return out
    }

    // MARK: the other tools

    static func toolSteps() -> [WalkStep] {
        let panel: () -> Bool = { over(OptionPanel.self) != nil }
        /// the panel that just opened, to read about
        func about(_ id: String, _ title: String, _ body: String) -> WalkStep {
            var s = WalkStep(id: id, title: title, body: body, find: { rect(over(OptionPanel.self)?.view) })
            s.skip = { !panel() }
            return s
        }
        let again = say("Tap it **again** for its settings.", "แตะ **อีกครั้ง** เพื่อเปิดการตั้งค่า")
        var out: [WalkStep] = []

        out.append(intro("ts-hello", say("Settings of every tool", "ตั้งค่าทุกเครื่องมือ"),
                         say("One rule for all of them: **tap a tool again** to change how it works.", "กฎเดียวใช้ได้ทุกอัน: **แตะเครื่องมือซ้ำ** เพื่อปรับแต่ง")))

        var line = WalkStep(id: "ts-high", title: say("Straight highlighter", "ไฮไลต์เส้นตรง"), body: say("Tap this for perfectly straight lines. Tap it again for free ones.", "แตะปุ่มนี้เพื่อให้เส้นตรงเป๊ะ แตะอีกครั้งเพื่อลากอิสระ"), find: at("highlighter-straight"))
        line.before = { closeOver(); editor?.clearSelection(); editor?.setTool(.ink(.highlighter)); soon("highlighter-straight") }
        line.done = changes { editor.map { "\(($0.config.options["highlighterStraight"] as? Bool) ?? $0.config.highlighterStraight)" } }
        line.patient = true
        out.append(line)

        out.append(panelStep("ts-erase", "tool:eraser", say("Eraser", "ยางลบ"), again, hold: { $0.setTool(.eraser) }, shown: panel, { $0.openEraserPanel(from: view("tool:eraser")) }))
        out.append(about("ts-erase-how", say("What it erases", "ลบอะไรบ้าง"),
                         say("**Whole stroke** or just a part. **Erase only** can leave your pen notes and take the highlighter. **Back to pen** switches by itself.", "ลบทั้งเส้นหรือบางส่วน **Erase only** เลือกลบเฉพาะไฮไลต์ก็ได้ **Back to pen** กลับไปปากกาให้เอง")))

        out.append(panelStep("ts-shape", "tool:shape", say("Shapes", "รูปทรง"), again, hold: { e in e.leaveUnderlineKind(); e.setTool(.shape); e.rebuildTools() }, shown: panel, { $0.openShapeToolPanel(from: view("tool:shape")) }))
        out.append(about("ts-shape-how", say("Line, fill and corners", "เส้น สีพื้น และมุม"),
                         say("Pick a shape, then its line, fill, round corners or arrow heads. Scroll for more.", "เลือกรูป แล้วปรับเส้น สีพื้น มุมโค้ง หรือหัวลูกศร เลื่อนลงมีอีก")))

        out.append(panelStep("ts-under", "underline-style", say("Underline", "ขีดเส้นใต้"), say("Tap the **style**.", "แตะ **รูปแบบเส้น**"),
                        hold: { $0.setUnderlineTool() }, shown: { over(UnderlinePanel.self) != nil }, { $0.openUnderlinePanel(from: view("underline-style"), forSelection: false) }))
        out.append(about("ts-under-how", say("12 underlines", "เส้นใต้ 12 แบบ"),
                         say("Wavy, dotted, arrow and more. **Height** and **Spacing** change the waves; each style remembers its own.", "มีหยัก จุด ลูกศร และอื่น ๆ **Height** กับ **Spacing** ปรับคลื่น แต่ละแบบจำค่าของตัวเอง")))

        out.append(panelStep("ts-laser", "tool:laser", say("Laser pointer", "เลเซอร์"), again, hold: { $0.setTool(.laser) }, shown: panel, { $0.openLaserPanel(from: view("tool:laser")) }))
        out.append(about("ts-laser-how", say("Dot, arrow or spotlight", "จุด ลูกศร หรือสปอตไลต์"),
                         say("Good for teaching a friend. Set the colour, the size and how long the line stays.", "ใช้ติวเพื่อนได้ดี ตั้งสี ขนาด และเวลาที่เส้นค้างอยู่")))

        out.append(panelStep("ts-text", "tool:text", say("Text", "ข้อความ"), again, hold: { $0.setTool(.text) }, shown: { over(TextPanel.self) != nil }, { $0.openTextToolPanel(from: view("tool:text")) }))
        var words = WalkStep(id: "ts-text-how", title: say("Fonts, lists and your hand", "ฟอนต์ รายการ และลายมือ"), body: say("Headings, checklists, fonts and colours. **My handwriting** types in your own writing.", "หัวข้อ เช็กลิสต์ ฟอนต์ และสี ส่วน **My handwriting** พิมพ์เป็นลายมือคุณ"),
                             find: { rect(over(TextPanel.self)?.view) })
        words.skip = { over(TextPanel.self) == nil }
        out.append(words)

        out.append(panelStep("ts-bar", "Toolbar settings", say("Your toolbar", "แถบเครื่องมือของคุณ"), say("Tap **Toolbar settings**.", "แตะ **Toolbar settings**"),
                        hold: { $0.setTool(.ink($0.config.penType)) }, shown: { over(ToolbarSettingsController.self) != nil },
                        { e in if let b = view("Toolbar settings") as? UIButton { e.openToolbarSettings(b) } }))
        var order = WalkStep(id: "ts-bar-how", title: say("Only the tools you use", "เหลือเฉพาะที่ใช้"), body: say("Hide a tool, or drag it to a new place. The bar can also be shorter.", "ซ่อนเครื่องมือ หรือลากไปวางที่ใหม่ แถบจะสั้นลงก็ได้"),
                             find: { rect(over(ToolbarSettingsController.self)?.view) })
        order.skip = { over(ToolbarSettingsController.self) == nil }
        out.append(order)

        var end = bye("ts-bye", say("You know them all", "รู้จักครบทุกอันแล้ว"), say("Forgot one? **⋯ › Show me how** is in every notebook.", "ลืมตรงไหน ดูใหม่ได้ที่ **⋯ › สอนวิธีใช้** ในทุกสมุด"))
        end.before = { holdPen() }
        out.append(end)
        return out
    }

    // MARK: a tape of your own

    private static var tapePanel: TapePanelController? { over(TapePanelController.self) }

    /// parts of the tape panel by their headings, lit together
    private static func tapeParts(_ keys: [String]) -> CGRect? {
        guard let p = tapePanel else { return nil }
        let all = keys.flatMap { p.part($0) }.compactMap { rect($0) }
        guard let one = all.first else { return nil }
        return all.dropFirst().reduce(one) { $0.union($1) }
    }

    private static func tapes() -> [EdObject] {
        guard let e = editor else { return [] }
        return e.config.pages.flatMap { e.model.on($0.ownerId) }.filter { $0.isTape }
    }

    static func tapeSteps() -> [WalkStep] {
        func part(_ id: String, _ keys: [String], _ title: String, _ body: String, _ value: @escaping (WashiStyle) -> String) -> WalkStep {
            var s = WalkStep(id: id, title: title, body: body, find: { tapeParts(keys) })
            s.before = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { tapePanel?.bringPart(keys) } }
            s.skip = { tapePanel == nil }
            // (several to try on some of these: Next goes on)
            s.done = keys.count > 1 ? nil : changes { editor.map { value($0.washiStyleRaw) } }
            return s
        }
        var out: [WalkStep] = []

        out.append(intro("tp-hello", say("Make your own tape", "ทำเทปของตัวเอง"),
                         say("Tape makes notes pretty, and **hides answers** so you can test yourself. Let’s design one.", "เทปทำให้โน้ตสวย และ **ปิดคำตอบ** ไว้ทดสอบตัวเอง มาออกแบบกัน")))

        var tool = WalkStep(id: "tp-tool", title: say("The Tape tool", "เครื่องมือเทป"), body: say("Tap **Tape**.", "แตะเครื่องมือ **Tape**"), find: at("tool:tape"))
        tool.before = { holdPen(); soon("tool:tape") }
        tool.done = { editor?.tool == .shape && editor?.config.shape["kind"] as? String == "washi" }
        tool.act = { editor?.setTapeTool() }
        tool.patient = true
        out.append(tool)

        out.append(panelStep("tp-open", "tape-customise", say("Open the designer", "เปิดหน้าออกแบบ"), say("Tap **Customise**.", "แตะ **Customise**"),
                        hold: { $0.setTapeTool() }, shown: { tapePanel != nil }, { e in e.openTapePanel(from: view("tape-customise") ?? e.toolBar) }))

        out.append(part("tp-pattern", ["Pattern"], say("Pattern", "ลาย"), say("Tap one you like. The **last one** uses your own photo.", "แตะลายที่ชอบ **ปุ่มสุดท้าย** ใช้รูปของคุณเอง")) { $0.top.pattern + ($0.bottom?.pattern ?? "") })
        out.append(part("tp-colour", ["Base colour", "Pattern colour"], say("Two colours", "สองสี"), say("**Base** is the tape. **Pattern** is what’s drawn on it. Try them, then tap **Next**.", "**Base** คือสีเทป **Pattern** คือสีลาย ลองเลือกแล้วแตะ **ถัดไป**")) { _ in "" })
        out.append(part("tp-edge", ["Top edge", "Bottom edge", "Ends"], say("Edges and ends", "ขอบและปลายเทป"), say("Lace, waves or zigzag. **Ends** can look torn.", "ลูกไม้ คลื่น หรือซิกแซก ส่วน **Ends** ทำให้ดูเหมือนฉีกได้")) { _ in "" })
        out.append(part("tp-width", ["Width", "Opacity"], say("Width and see-through", "ความกว้างและความใส"), say("Make it as tall as your writing. For hiding answers, keep **Opacity** high.", "ให้สูงเท่าตัวหนังสือ ถ้าใช้ปิดคำตอบ ให้ **Opacity** สูงไว้")) { _ in "" })
        out.append(part("tp-parts", ["Parts"], say("Two tapes in one", "สองลายในเทปเดียว"), say("**Two parts** gives the top and the bottom their own pattern and colours.", "**Two parts** ให้ส่วนบนกับส่วนล่างมีลายและสีของตัวเอง")) { _ in "" })
        // (only shown: a second part would change what the person just made)
        out[out.count - 1].done = nil

        var save = WalkStep(id: "tp-save", title: say("Keep it", "เก็บไว้"), body: say("Tap **Save to My tapes**. Not this one? Tap **Next**.", "แตะ **Save to My tapes** ถ้ายังไม่ชอบ แตะ **ถัดไป**"), find: at("tape-save"))
        save.before = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { bring("tape-save") } }
        save.skip = { tapePanel == nil }
        save.done = changes { "\(EditorViewController.myTapes.count)" }
        out.append(save)

        var mine = WalkStep(id: "tp-mine", title: say("My tapes", "เทปของฉัน"), body: say("Your saved tapes wait here. Tap to change tape quickly.", "เทปที่บันทึกไว้อยู่ตรงนี้ แตะเพื่อเปลี่ยนเทปได้เร็ว ๆ"), find: at("tape-mine"))
        mine.before = { closeOver(); editor?.setTapeTool(); soon("tape-mine") }
        out.append(mine)

        var count: Int?
        var lay = WalkStep(id: "tp-lay", title: say("Stick it on", "ลองแปะ"), body: OrbitDevice.phone ? say("Drag your finger across the page.", "ลากนิ้วบนหน้ากระดาษ") : say("Drag your Pencil across the page. No Pencil? Tap **Next**.", "ลาก Pencil บนหน้ากระดาษ ถ้าไม่มี Pencil แตะ **ถัดไป**"), find: paper)
        lay.before = { closeOver(); editor?.setTapeTool() }
        lay.done = {
            guard editor != nil else { return false }
            if count == nil { count = tapes().count }
            return tapes().count > (count ?? 0)
        }
        lay.act = {
            guard let e = editor, let p = e.pageViews.first(where: { $0.page.ownerId == e.config.pages.first?.ownerId }) else { return }
            if count == nil { count = tapes().count }
            e.addWashi(page: p, from: CGPoint(x: 90, y: 150), to: CGPoint(x: 330, y: 150))
        }
        lay.patient = true
        out.append(lay)

        var end = bye("tp-bye", say("Now test yourself", "ลองทดสอบตัวเอง"),
                      say("Tap a tape to **peek** under it, and again to cover. **Cover all** and **Reveal all** are on the bar.", "แตะเทปเพื่อ **แอบดู** แตะอีกครั้งเพื่อปิด ปุ่ม **Cover all** และ **Reveal all** อยู่บนแถบ"))
        end.before = { closeOver(); editor?.clearSelection() }
        out.append(end)
        return out
    }
}
