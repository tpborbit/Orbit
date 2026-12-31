import UIKit
import OrbitInk

/// What the walkthrough says and where it points (ShellWalk.swift runs it). Buttons keep their English names in Thai too:
/// that is what is written on them.
extension SamutWalk {
    static var tours: [WalkTour] { [
        WalkTour(id: "main", title: say("Start here", "เริ่มตรงนี้"), line: say("The main things, about 2 minutes", "เรื่องหลัก ๆ ประมาณ 2 นาที"), symbol: "play.circle.fill", steps: mainSteps),
        WalkTour(id: "notebooks", title: "Notebooks", line: say("Folders, imports and search", "โฟลเดอร์ นำเข้าไฟล์ และค้นหา"), symbol: "books.vertical", steps: notebookSteps),
        WalkTour(id: "editor", title: say("Writing", "การเขียน"), line: say("Every tool, in a practice notebook", "เครื่องมือทั้งหมด ในสมุดฝึก"), symbol: "pencil.tip", steps: editorSteps),
        WalkTour(id: "pens", title: say("All pen settings", "ตั้งค่าปากกาทั้งหมด"), line: say("Types, colours, palettes, sizes and favourites", "ชนิด สี จานสี ขนาด และปากกาโปรด"), symbol: "paintpalette", steps: penSteps),
        WalkTour(id: "tools", title: say("Settings of every tool", "ตั้งค่าเครื่องมืออื่น ๆ"), line: say("Highlighter, eraser, shapes, underline, laser and toolbar", "ไฮไลต์ ยางลบ รูปทรง ขีดเส้นใต้ เลเซอร์ และแถบเครื่องมือ"), symbol: "slider.horizontal.3", steps: toolSteps),
        WalkTour(id: "tape", title: say("Make your own tape", "ทำเทปของตัวเอง"), line: say("Patterns, colours, edges, and saving it", "ลาย สี ขอบ และการบันทึกเก็บไว้"), symbol: "bandage", steps: tapeSteps),
        WalkTour(id: "handwrite", title: say("Text to handwriting", "พิมพ์เป็นลายมือ"), line: say("Typed words, in your own hand", "ข้อความที่พิมพ์ เป็นลายมือคุณ"), symbol: "signature", steps: handwriteSteps),
        WalkTour(id: "notefocus", title: say("Focus in the notebook", "โฟกัสในสมุด"), line: say("More room, full screen and a timer", "ที่กว้างขึ้น เต็มจอ และจับเวลา"), symbol: "scope", steps: noteFocusSteps),
        WalkTour(id: "calculator", title: say("Scientific calculator", "เครื่องคิดเลข"), line: say("Open it, use it, put answers on the page", "เปิด ใช้ และใส่คำตอบลงหน้า"), symbol: "plus.forwardslash.minus", steps: calculatorSteps),
        WalkTour(id: "today", title: "Today", line: say("Your day on one page", "วันของคุณในหน้าเดียว"), symbol: "sun.max", steps: todaySteps),
        WalkTour(id: "tasks", title: "Tasks", line: say("Tasks, exams and projects", "งาน สอบ และโปรเจกต์"), symbol: "checklist", steps: taskSteps),
        WalkTour(id: "planner", title: "Planner", line: say("Day, week and month", "วัน สัปดาห์ และเดือน"), symbol: "calendar", steps: plannerSteps),
        WalkTour(id: "focus", title: "Focus", line: say("Four rooms and one timer", "สี่ห้อง กับตัวจับเวลาเดียว"), symbol: "timer", steps: focusSteps),
        WalkTour(id: "study", title: "Study With Me", line: say("Videos that keep you company", "วิดีโอนั่งเรียนเป็นเพื่อน"), symbol: "play.rectangle", steps: studySteps),
        WalkTour(id: "cards", title: "Flashcards", line: say("Make decks, or bring them from Anki", "ทำการ์ดเอง หรือนำเข้าจาก Anki"), symbol: "rectangle.on.rectangle", steps: cardSteps),
        WalkTour(id: "settings", title: "Settings", line: say("Looks, pets, handwriting and backups", "หน้าตา สัตว์เลี้ยง ลายมือ และสำรองข้อมูล"), symbol: "gearshape", steps: settingSteps),
    ] }

    // MARK: moving about

    static var editor: EditorViewController? { ShellNotebooks.openEditor() }
    private static var section: String { OrbitShell.root?.section ?? "" }

    /// this page, with nothing open over it
    static func be(_ route: String, then: (() -> Void)? = nil) {
        guard let r = OrbitShell.root else { return }
        let want = route == "/documents" ? "notebooks" : route == "/settings" ? "settings" : route
        func settle(_ tries: Int) {
            if let e = editor {
                if tries % 8 == 0 { e.close("back") }
            } else if let up = r.host?.presentedViewController {
                if !up.isBeingDismissed, !up.isBeingPresented { r.host?.dismiss(animated: true) }
            } else if r.section != want {
                if tries % 5 == 0 { r.go(route) }
            } else {
                then?()
                return
            }
            guard tries < 60 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { settle(tries + 1) }
        }
        settle(0)
    }

    private static func show(_ route: String, _ key: String) -> () -> Void {
        { be(route) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { bring(key) } } }
    }

    /// a page's tab: the paper tabs on top, or the row in the sidebar
    private static func tab(_ name: String) -> () -> CGRect? {
        {
            guard let r = OrbitShell.root else { return nil }
            if r.phone { return rect(within(r.phoneBar, "phone-tab-" + name) ?? within(r.phoneBar, "phone-tab-More")) }
            return rect(r.paperLayout ? within(r.paperBar, "paper-tab-" + name) : within(r.sidebar, name))
        }
    }

    /// a step to read
    private static func read(_ id: String, _ title: String, _ body: String, _ route: String, _ keys: String...) -> WalkStep {
        var s = WalkStep(id: id, title: title, body: body, find: first(keys))
        s.before = { be(route) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { for k in keys where view(k) != nil { bring(k); return } } } }
        return s
    }

    private static func first(_ keys: [String]) -> () -> CGRect? {
        weak var last: UIView?
        return {
            if let v = last, v.window != nil, let r = rect(v) { return r }
            for k in keys { if let v = view(k), let r = rect(v) { last = v; return r } }
            for k in keys { if let v = view(k) { return fetch(v) } }
            return nil
        }
    }

    static func bye(_ id: String, _ title: String, _ body: String) -> WalkStep {
        var s = WalkStep(id: id, title: title, body: body, find: { nil })
        s.plain = true
        return s
    }

    static let practices: Set<String> = ["Practice notebook", "สมุดฝึก"]
    static var practice: String { say("Practice notebook", "สมุดฝึก") }

    /// the practice notebook (the one from before, or a new one)
    static func openPractice() {
        if editor != nil { return }
        be("/documents") {
            if let d = OrbitShell.state.docs.first(where: { $0.title == practice }) {
                OrbitShell.command("openDoc", ["id": d.id])
            } else {
                OrbitShell.command("newNotebook", ["title": practice, "template": "lined", "paper": "white", "size": "a4", "landscape": false, "count": 3, "folderId": ""])
            }
        }
    }

    /// the writing part of the page, with room left for the card
    static func paper() -> CGRect? {
        guard let e = editor, e.presentedViewController == nil, let v = e.view, let w = v.window else { return nil }
        let bar = e.toolBar.convert(e.toolBar.bounds, to: v)
        let head = e.topBar.convert(e.topBar.bounds, to: v)
        var r = v.bounds.inset(by: v.safeAreaInsets)
        let top: CGFloat = max(head.maxY, bar.width > bar.height && bar.midY < v.bounds.midY ? bar.maxY : 0) + 10
        r = CGRect(x: r.minX + 14, y: top, width: r.width - 28, height: max(140, r.maxY - top - 250))
        return v.convert(r, to: w)
    }

    // MARK: the main tour

    private static func mainSteps() -> [WalkStep] {
        var out: [WalkStep] = []

        var hello = bye("hello", say("Welcome to Samut", "ยินดีต้อนรับสู่ Samut"),
                        say("Let’s walk through it together. It takes about **2 minutes**. When something lights up, tap it.", "มาเดินดูด้วยกัน ใช้เวลาประมาณ **2 นาที** ถ้าปุ่มไหนสว่างขึ้น ให้แตะปุ่มนั้น"))
        hello.nextWord = say("Start", "เริ่มเลย")
        hello.before = { be("/") }
        out.append(hello)

        var a = WalkStep(id: "tab-notebooks", title: say("Your notebooks live here", "สมุดของคุณอยู่ที่นี่"), body: say("Tap **Notebooks**.", "แตะ **Notebooks**"), find: tab("Notebooks"))
        a.done = { section == "notebooks" }
        a.act = { OrbitShell.root?.go("/documents") }
        a.before = { be("/") { if let r = OrbitShell.root, r.paperLayout { bring("paper-tab-Notebooks") } } }
        a.patient = true
        out.append(a)

        var b = WalkStep(id: "new-notebook", title: say("Make your first one", "สร้างเล่มแรก"), body: say("Tap **New notebook**.", "แตะ **New notebook**"), find: at("shell-new-notebook"))
        b.done = { view("new-notebook-sheet") != nil }
        b.act = { OrbitShell.root?.notebooks.newNotebook() }
        b.before = { be("/documents") }
        b.patient = true
        out.append(b)

        var c = WalkStep(id: "create", title: say("Name it, choose the paper", "ตั้งชื่อ แล้วเลือกกระดาษ"), body: say("Then tap **Create** at the top right.", "แล้วแตะ **Create** มุมขวาบน"),
                         find: { rect(OrbitShell.root?.host?.presentedViewController?.view) })
        c.done = { editor != nil }
        c.act = { openPractice() }
        c.patient = true
        out.append(c)

        var mark: Int?
        var d = WalkStep(id: "write", title: say("Write something", "ลองเขียนดู"), body: OrbitDevice.phone ? say("Write or draw here with your finger.", "เขียนหรือวาดตรงนี้ด้วยนิ้ว") : say("Write or draw here with your Pencil. No Pencil with you? Tap **Next**.", "เขียนหรือวาดตรงนี้ด้วย Pencil ถ้าไม่มี Pencil แตะ **ถัดไป**"), find: paper)
        d.done = {
            guard let e = editor else { return false }
            if mark == nil { mark = e.model.undoCount; e.setTool(.ink(e.config.penType)) }
            return e.model.undoCount > (mark ?? 0)
        }
        d.patient = true
        out.append(d)

        var u = WalkStep(id: "undo", title: say("Take it back", "ย้อนกลับ"), body: say("Tap the page with **two fingers** to undo. Three fingers bring it back.", "แตะหน้ากระดาษด้วย **สองนิ้ว** เพื่อย้อนกลับ ใช้สามนิ้วเพื่อทำซ้ำ"), find: paper)
        u.skip = { !(editor?.model.canUndo ?? false) }
        u.done = { editor?.model.canRedo ?? false }
        out.append(u)

        var e = WalkStep(id: "back", title: say("Saved by itself", "บันทึกให้เอง"), body: say("There is no save button. Tap **‹** to go back.", "ไม่ต้องกดบันทึก แตะ **‹** เพื่อกลับ"), find: at("Back"))
        e.done = { editor == nil }
        e.act = { be("/documents") }
        out.append(e)

        var f = WalkStep(id: "tab-today", title: say("Your day on one page", "วันของคุณในหน้าเดียว"), body: say("Tap **Today**.", "แตะ **Today**"), find: tab("Today"))
        f.done = { section == "/" && editor == nil }
        f.act = { be("/") }
        f.before = { if section == "/" { be("/documents") } }
        f.patient = true
        out.append(f)

        var tasks: Int?
        var g = WalkStep(id: "add-task", title: say("Add a task the way you say it", "เพิ่มงานแบบที่พูด"), body: say("Type **Read chapter 3 5pm**, then return. Samut understands the time.", "พิมพ์ **Read chapter 3 5pm** แล้วกด return Samut เข้าใจเวลาเอง"), find: at("shell-today-add"))
        g.done = {
            guard section == "/" else { return false }
            if tasks == nil { tasks = OrbitShell.state.tasks.count }
            return OrbitShell.state.tasks.count > (tasks ?? 0)
        }
        g.before = show("/", "shell-today-add")
        out.append(g)

        var h = WalkStep(id: "tab-focus", title: say("Time to study", "ได้เวลาอ่าน"), body: say("Tap **Focus**.", "แตะ **Focus**"), find: tab("Focus"))
        h.done = { section == "/focus" }
        h.act = { be("/focus") }
        h.before = { be("/") { if let r = OrbitShell.root, r.paperLayout { bring("paper-tab-Focus") } } }
        h.skip = { ShellSidebar.hidden.contains("/focus") }
        h.patient = true
        out.append(h)

        var i = read("rooms", say("Pick a room", "เลือกห้อง"), say("A plain timer, an oven that bakes a cookie, a café, or a study video. The timer is the same in all four.", "ตัวจับเวลาธรรมดา เตาอบคุกกี้ คาเฟ่ หรือวิดีโอเรียน ทุกห้องใช้ตัวจับเวลาเดียวกัน"), "/focus", "shell-focus-look")
        i.skip = { ShellSidebar.hidden.contains("/focus") }
        out.append(i)
        var j = read("start-focus", say("Start when you’re ready", "พร้อมเมื่อไหร่ก็เริ่ม"), say("Samut counts the time and keeps it in **Insights**.", "Samut จะจับเวลาและเก็บสถิติไว้ใน **Insights**"), "/focus", "shell-focus-main")
        j.skip = { ShellSidebar.hidden.contains("/focus") }
        out.append(j)

        var z = bye("bye", say("That’s the main part", "จบเรื่องหลักแล้ว"),
                    say("Each page has its own small tour. It offers itself the first time you’re there. To see one again: **Settings › About & help › Walkthrough**.", "แต่ละหน้ามีทัวร์เล็ก ๆ ของตัวเอง จะขึ้นมาตอนเข้าครั้งแรก ดูอีกครั้งได้ที่ **Settings › About & help › Walkthrough**"))
        z.before = { be("/") }
        out.append(z)
        return out
    }

    // MARK: a page each

    private static func notebookSteps() -> [WalkStep] {
        let r = "/documents"
        // iPhone, narrow windows: Select, New folder and Import are in ⋯
        let small = (OrbitShell.root?.content.bounds.width ?? 1000) < 520
        let more = read("nb-more", say("The rest is in ⋯", "ที่เหลืออยู่ใน ⋯"), say("Tap **⋯** for **Select**, **New folder** and **Import**: PDF, Word, PowerPoint, pictures, GoodNotes and Notability files.", "แตะ **⋯** เพื่อเลือกหลายเล่ม (**Select**) สร้างโฟลเดอร์ (**New folder**) และนำไฟล์เข้า (**Import**) ทั้ง PDF, Word, PowerPoint, รูป, GoodNotes และ Notability"), r, "shell-more")
        let all = [
            read("nb-folder", say("Folders", "โฟลเดอร์"), say("Make one for each subject. Drag notebooks into it.", "สร้างโฟลเดอร์ให้แต่ละวิชา แล้วลากสมุดเข้าไป"), r, "shell-new-folder"),
            read("nb-import", say("Bring files in", "นำไฟล์เข้า"), say("PDF, Word, PowerPoint, pictures, GoodNotes and Notability files. You can also drop files on this page.", "PDF, Word, PowerPoint, รูป และไฟล์ GoodNotes หรือ Notability จะลากไฟล์มาวางบนหน้านี้ก็ได้"), r, "Import"),
            read("nb-new", say("New notebook", "สมุดเล่มใหม่"), say("Lined, dotted, grid, Cornell or blank, in the size you like.", "เส้นบรรทัด จุด ตาราง Cornell หรือหน้าเปล่า เลือกขนาดได้"), r, "shell-new-notebook"),
            read("nb-search", say("Find one fast", "หาให้เจอเร็ว"), say("Type part of a name. Notebooks and folders come up as you type.", "พิมพ์บางส่วนของชื่อ สมุดและโฟลเดอร์จะขึ้นมาทันที"), r, "shell-search"),
            read("nb-select", say("Several at once", "ทำหลายเล่มพร้อมกัน"), say("Tap **Select** to move, star or delete many together.", "แตะ **Select** เพื่อย้าย ติดดาว หรือลบหลายเล่มพร้อมกัน"), r, "shell-select"),
            read("nb-hold", say("Hold a notebook", "แตะสมุดค้างไว้"), say("Rename, move, share, lock, or go back to an older version.", "เปลี่ยนชื่อ ย้าย แชร์ ล็อก หรือย้อนกลับไปเวอร์ชันเก่า"), r, "shell-doc", "shell-continue"),
        ]
        return small ? [more] + all.filter { !["nb-folder", "nb-import", "nb-select"].contains($0.id) } : all
    }

    private static func editorSteps() -> [WalkStep] {
        func pick(_ id: String, _ key: String, _ title: String, _ body: String, _ is_: @escaping (EditorViewController) -> Bool, _ to: @escaping (EditorViewController) -> Void) -> WalkStep {
            var s = WalkStep(id: id, title: title, body: body, find: at("tool:" + key))
            s.done = { editor.map(is_) ?? false }
            s.act = { if let e = editor { to(e) } }
            s.before = {
                if let e = editor, e.presentedViewController != nil { e.dismiss(animated: true) }
                bring("tool:" + key)
            }
            s.skip = { editor.map(is_) ?? false }
            return s
        }
        var out: [WalkStep] = []

        var pen = WalkStep(id: "ed-pen", title: say("Your pens", "ปากกาของคุณ"), body: say("Tap the lit **pen again** to see the pen types.", "แตะ **ปากกาอีกครั้ง** เพื่อดูชนิดของปากกา"), find: at("tool:pen"))
        var ready = false
        pen.done = {
            guard let e = editor else { return false }
            if !ready { ready = true; e.setTool(.ink(e.config.penType)); return false }
            return e.presentedViewController != nil
        }
        pen.act = { if let e = editor { e.openPenTypePanel(from: view("tool:pen")) } }
        pen.before = { openPractice() }
        pen.patient = true
        out.append(pen)

        out.append(WalkStep(id: "ed-types", title: say("Pick how it writes", "เลือกหัวปากกา"), body: say("Stabilization makes your lines smoother. You can keep up to five favourite pens.", "Stabilization ทำให้เส้นเรียบขึ้น เก็บปากกาโปรดได้ห้าแบบ"),
                            find: { rect(editor?.presentedViewController?.view) }))

        var colour = WalkStep(id: "ed-colour", title: say("Colours and sizes", "สีและขนาดเส้น"), body: say("Tap a colour or a size. The rainbow **+** adds your own colour or palette.", "แตะเลือกสีหรือขนาด ปุ่มสีรุ้ง **+** ใช้เพิ่มสีหรือพาเลตของคุณเอง"),
                              find: { editor?.presentedViewController == nil ? rect(editor?.optionStack) : nil })
        colour.before = { if let e = editor { if e.presentedViewController != nil { e.dismiss(animated: true) }; e.setTool(.ink(e.config.penType)) } }
        out.append(colour)

        out.append(pick("ed-high", "highlighter", say("Highlighter", "ปากกาเน้นข้อความ"), say("Tap it. It goes behind your words, and can draw straight lines.", "แตะเลย สีจะอยู่หลังตัวหนังสือ และลากเป็นเส้นตรงได้"),
                        { $0.tool == .ink(.highlighter) }, { $0.setTool(.ink(.highlighter)) }))
        out.append(pick("ed-erase", "eraser", say("Eraser", "ยางลบ"), say("Tap it. Even quicker: **scribble over** a word with your pen to erase it.", "แตะเลย เร็วกว่านั้นคือใช้ปากกา **ขีดทับ** คำที่อยากลบ"),
                        { $0.tool == .eraser }, { $0.setTool(.eraser) }))
        out.append(pick("ed-select", "select", say("Select", "เลือก"), say("Tap it, then circle anything to move it, change its colour, or make a flash card.", "แตะเลย แล้ววงรอบสิ่งที่ต้องการ เพื่อย้าย เปลี่ยนสี หรือทำแฟลชการ์ด"),
                        { $0.tool == .lasso }, { $0.setTool(.lasso) }))
        out.append(pick("ed-text", "text", say("Text", "ข้อความ"), say("Tap it to type anywhere. Tap it twice for fonts, and to type in **your own handwriting**.", "แตะเพื่อพิมพ์ตรงไหนก็ได้ แตะอีกครั้งเพื่อเลือกฟอนต์ หรือพิมพ์ด้วย **ลายมือของคุณเอง**"),
                        { $0.tool == .text }, { $0.setTool(.text) }))
        out.append(pick("ed-shape", "shape", say("Shapes", "รูปทรง"), say("Tap it. Or draw a circle with your pen and **hold still**: it turns perfect.", "แตะเลย หรือใช้ปากกาวาดวงกลมแล้ว **ค้างไว้** เส้นจะกลายเป็นวงกลมสวย ๆ"),
                        { $0.tool == .shape }, { e in e.setTool(.shape) }))

        out.append(WalkStep(id: "ed-tape", title: say("Tape hides answers", "เทปปิดคำตอบ"), body: say("Cover a word with tape, then tap the tape to check yourself.", "แปะเทปทับคำ แล้วแตะที่เทปเพื่อเช็กคำตอบ"), find: at("tool:tape")))
        out[out.count - 1].before = { bring("tool:tape") }
        out.append(WalkStep(id: "ed-insert", title: say("More to put in", "ใส่อย่างอื่นได้อีก"), body: say("Scan a paper, sign your name, or add a task or calendar card.", "สแกนเอกสาร เซ็นชื่อ หรือใส่การ์ดงานและปฏิทิน"), find: at("tool:insert")))
        out[out.count - 1].before = { bring("tool:insert") }

        var pages = WalkStep(id: "ed-pages", title: say("All your pages", "ดูทุกหน้า"), body: say("Tap this button.", "แตะปุ่มนี้"), find: at("Pages"))
        pages.skip = { editor?.sidebar != nil || editor == nil }
        pages.done = { editor?.sidebar != nil }
        pages.act = { if let e = editor, e.sidebar == nil { e.togglePageList() } }
        out.append(pages)
        var list = WalkStep(id: "ed-list", title: say("Pages and open notebooks", "หน้าและสมุดที่เปิดอยู่"), body: say("Hold a page and drag it to move it. **Contents** shows the headings of a PDF.", "แตะหน้าค้างไว้แล้วลากเพื่อย้าย ส่วน **Contents** แสดงหัวข้อของ PDF"), find: at("page-sidebar"))
        list.skip = { editor?.sidebar == nil }
        out.append(list)

        var find = WalkStep(id: "ed-search", title: say("Search inside", "ค้นหาในสมุด"), body: say("It finds typed words, PDF text and **your handwriting**.", "หาได้ทั้งคำที่พิมพ์ ข้อความใน PDF และ **ลายมือของคุณ**"), find: at("Search"))
        find.before = { if let e = editor, e.sidebar != nil { e.togglePageList() } }
        out.append(find)
        out.append(WalkStep(id: "ed-more", title: say("Everything else", "ที่เหลืออยู่ตรงนี้"), body: say("Export, print, add pages, present, lock and version history.", "ส่งออก พิมพ์ เพิ่มหน้า นำเสนอ ล็อก และประวัติเวอร์ชัน"), find: at("More")))
        out.append(WalkStep(id: "ed-move", title: say("Your toolbar, your way", "จัดแถบเครื่องมือเอง"), body: say("Drag this grip to any side of the screen. The button at the other end chooses your tools.", "ลากตรงนี้ไปไว้ด้านไหนของจอก็ได้ ปุ่มอีกฝั่งใช้เลือกเครื่องมือ"), find: at("Move toolbar")))

        var more = WalkStep(id: "ed-more", title: say("Calculator and more", "เครื่องคิดเลขและอื่น ๆ"), body: say("**⋯** has the **Calculator**, a focus timer, and **Show me how** for every tool.", "ใน **⋯** มี **Calculator** ตัวจับเวลาโฟกัส และ **สอนวิธีใช้** ของทุกเครื่องมือ"), find: { rect(moreButton) })
        more.before = { closeOver() }
        out.append(more)

        var last = bye("ed-bye", say("Now it’s your page", "ตาคุณแล้ว"), say("Keep playing in this practice notebook. You can delete it any time.", "ลองเล่นในสมุดฝึกนี้ต่อได้เลย จะลบทิ้งเมื่อไหร่ก็ได้"))
        last.before = { if let e = editor { if e.presentedViewController != nil { e.dismiss(animated: true) }; e.setTool(.ink(e.config.penType)) } }
        out.append(last)
        return out
    }

    private static func todaySteps() -> [WalkStep] {
        let r = "/"
        return [
            read("td-day", say("Your day", "วันของคุณ"), say("Focus you’ve done is solid. Plans and events are dotted.", "ช่วงที่โฟกัสแล้วเป็นแถบทึบ แผนและกิจกรรมเป็นเส้นประ"), r, "card:Your day"),
            read("td-plan", say("Today’s plan", "แผนวันนี้"), say("Tap a circle when it’s done. Tap the words to change the task.", "แตะวงกลมเมื่อทำเสร็จ แตะที่ชื่องานเพื่อแก้ไข"), r, "card:Today’s plan"),
            read("td-log", say("Study log", "บันทึกการเรียน"), say("One line about what you learned. Samut adds up the rest.", "เขียนสั้น ๆ ว่าวันนี้ได้อะไร ที่เหลือ Samut รวมให้"), r, "card:Study log"),
            read("td-week", say("This week", "สัปดาห์นี้"), say("Your focus for each day. Tap **Insights** for more.", "เวลาโฟกัสของแต่ละวัน แตะ **Insights** เพื่อดูเพิ่ม"), r, "card:This week"),
            read("td-cards", say("Flash cards", "แฟลชการ์ด"), say("What’s due today is waiting here.", "การ์ดที่ถึงเวลาทบทวนรออยู่ตรงนี้"), r, "card:Flashcards"),
            read("td-custom", say("Make it yours", "จัดหน้าเอง"), say("Hide what you don’t need, and move the rest up or down.", "ซ่อนส่วนที่ไม่ใช้ แล้วเลื่อนส่วนที่เหลือขึ้นลงได้"), r, "Customise"),
        ]
    }

    private static func taskSteps() -> [WalkStep] {
        let r = "/tasks"
        var n: Int?
        var add = WalkStep(id: "tk-add", title: say("Say it, Samut dates it", "พิมพ์แบบที่พูด"), body: say("Try **Lab report fri 3pm**, then return.", "ลองพิมพ์ **Lab report fri 3pm** แล้วกด return"), find: at("shell-task-add"))
        add.before = show(r, "shell-task-add")
        add.done = {
            guard section == r else { return false }
            if n == nil { n = OrbitShell.state.tasks.count }
            return OrbitShell.state.tasks.count > (n ?? 0)
        }
        add.patient = true
        return [
            add,
            read("tk-lists", say("Where it went", "งานไปอยู่ไหน"), say("Friday’s task is under **Upcoming**.", "งานวันศุกร์อยู่ใน **Upcoming**"), r, "task-filters"),
            read("tk-exam", say("Add an exam", "เพิ่มวันสอบ"), say("Tell Samut the date and topics. It makes a study plan, and changes it when you fall behind.", "ใส่วันสอบและหัวข้อ Samut จะวางแผนอ่านให้ และปรับแผนให้เองถ้าอ่านไม่ทัน"), r, "shell-exam-new"),
            read("tk-project", "Projects", say("Group tasks, notes and notebooks for one piece of work.", "รวมงาน โน้ต และสมุดของเรื่องเดียวกันไว้ด้วยกัน"), r, "Projects"),
        ]
    }

    private static func plannerSteps() -> [WalkStep] {
        let r = "/planner"
        var was: Int?
        var range = WalkStep(id: "pl-range", title: say("Day, week or month", "วัน สัปดาห์ หรือเดือน"), body: say("Tap another one.", "ลองแตะอันอื่นดู"), find: at("planner-range"))
        range.before = show(r, "planner-range")
        range.done = {
            guard section == r, let s = view("planner-range") as? UISegmentedControl else { return false }
            if was == nil { was = s.selectedSegmentIndex }
            return s.selectedSegmentIndex != (was ?? 0)
        }
        range.patient = true
        return [
            range,
            read("pl-event", say("Add an event", "เพิ่มกิจกรรม"), say("Classes can repeat every week. Your \(OrbitDevice.name)’s calendars show here too.", "คาบเรียนตั้งให้ซ้ำทุกสัปดาห์ได้ ปฏิทินใน \(OrbitDevice.name) ก็แสดงที่นี่ด้วย"), r, "Add event"),
            read("pl-move", say("Go back and forth", "เลื่อนวันไปมา"), say("The arrows move one day, week or month. **Today** brings you back.", "ลูกศรเลื่อนทีละวัน สัปดาห์ หรือเดือน แตะ **Today** เพื่อกลับมาวันนี้"), r, "Today"),
        ]
    }

    private static func focusSteps() -> [WalkStep] {
        let r = "/focus"
        return [
            read("fo-rooms", say("Four rooms", "สี่ห้อง"), say("Timer, Cookie, Café and Video. Swipe the page to go from one to the next.", "Timer, Cookie, Café และ Video ปัดหน้าจอเพื่อเปลี่ยนห้อง"), r, "shell-focus-look"),
            read("fo-length", say("How long?", "นานแค่ไหน"), say("Tap here to change the length, or count without an end.", "แตะตรงนี้เพื่อเปลี่ยนเวลา หรือจับเวลาแบบไม่มีกำหนด"), r, "shell-focus-length"),
            read("fo-work", say("What are you working on?", "กำลังทำอะไรอยู่"), say("Pick a task. Its time is added up for you.", "เลือกงาน แล้ว Samut จะรวมเวลาของงานนั้นให้"), r, "shell-focus-work"),
            read("fo-order", say("Order something", "สั่งอะไรสักอย่าง"), say("A ring colour, a cookie or a drink, depending on the room.", "เลือกสีวงแหวน คุกกี้ หรือเครื่องดื่ม ตามห้องที่อยู่"), r, "shell-focus-extra-1"),
            read("fo-gear", say("Breaks and sounds", "พักและเสียง"), say("Set break lengths, and let the next round start by itself.", "ตั้งเวลาพัก และให้รอบต่อไปเริ่มเองได้"), r, "shell-focus-settings"),
            read("fo-start", say("Start", "เริ่มเลย"), say("Keep writing in a notebook if you like: the time stays with you.", "จะเปิดสมุดเขียนไปด้วยก็ได้ เวลาจะตามไปด้วย"), r, "shell-focus-main"),
        ]
    }

    private static func studySteps() -> [WalkStep] {
        let r = "/study"
        return [
            read("st-add", say("Add a video", "เพิ่มวิดีโอ"), say("Paste a YouTube link of a study video you like.", "วางลิงก์ YouTube ของวิดีโอเรียนที่ชอบ"), r, "Add video"),
            read("st-list", say("Playlists", "เพลย์ลิสต์"), say("Put a few together and they play one after another.", "รวมหลายวิดีโอไว้ แล้วเล่นต่อกันไป"), r, "New playlist"),
            read("st-play", say("Tap to play", "แตะเพื่อเล่น"), say("The video floats in a corner while you take notes.", "วิดีโอจะลอยอยู่มุมจอ ระหว่างที่คุณจดโน้ต"), r, "shell-video"),
            read("st-find", say("Search", "ค้นหา"), say("By name, creator or group.", "หาจากชื่อ ผู้ทำ หรือกลุ่ม"), r, "shell-study-search"),
        ]
    }

    private static func cardSteps() -> [WalkStep] {
        let r = "/"
        return [
            read("cd-first", say("Your first deck", "สำรับแรก"), say("Type a word, two colons and its meaning. Or tap **Import Anki…** and choose your .apkg file.", "พิมพ์คำ ตามด้วยโคลอนสองตัว แล้วความหมาย หรือแตะ **Import Anki…** แล้วเลือกไฟล์ .apkg"), r, "shell-cards-empty"),
            read("cd-now", say("Study what’s due", "ทบทวนที่ถึงเวลา"), say("Tap a card to flip it, then say how well you knew it. The buttons on top open **Study options** (random order, how many cards) and **full screen**.", "แตะการ์ดเพื่อพลิก แล้วบอกว่าจำได้แค่ไหน ปุ่มด้านบนใช้เปิด **Study options** (สุ่มลำดับ จำนวนการ์ด) และ **เต็มจอ**"), r, "shell-cards-study-now"),
            read("cd-decks", say("Your decks", "สำรับของคุณ"), say("Tap a deck to study it. Hold it for a quiz, edits and sharing.", "แตะสำรับเพื่อเรียน แตะค้างไว้เพื่อทำควิซ แก้ไข หรือแชร์"), r, "shell-deck-shelf"),
            read("cd-remind", say("A nudge each day", "เตือนทุกวัน"), say("Choose a time and Samut reminds you.", "เลือกเวลา แล้ว Samut จะเตือน"), r, "shell-cards-remind"),
            { () -> WalkStep in
                var s: WalkStep = read("cd-import", say("From Anki, Quizlet or a PDF", "จาก Anki, Quizlet หรือ PDF"), say("Tap **Import** on this card any time. Pictures and hidden labels come too.", "แตะ **Import** ตรงนี้ได้ทุกเมื่อ รูปและส่วนที่ปิดไว้ก็มาด้วย"), r, "card:Flashcards")
                s.nextWord = say("Done", "เสร็จแล้ว")
                return s
            }(),
        ]
    }

    private static func settingSteps() -> [WalkStep] {
        let r = "/settings"
        let steps: [WalkStep] = [
            read("se-look", say("Change the look", "เปลี่ยนหน้าตา"), say("Themes, colours, fonts and dark mode.", "ธีม สี ฟอนต์ และโหมดมืด"), r, "settings-page-appearance"),
            read("se-pets", say("Pets", "สัตว์เลี้ยง"), say("Choose who walks around your pages.", "เลือกว่าให้ใครมาเดินเล่นบนหน้าของคุณ"), r, "settings-page-pets"),
            read("se-hand", say("My handwriting", "ลายมือของฉัน"), say("Write each letter once. After that you can type in your own hand, in Thai and English.", "เขียนตัวอักษรตัวละครั้ง แล้วพิมพ์ออกมาเป็นลายมือคุณเองได้ ทั้งไทยและอังกฤษ"), r, "settings-page-handwriting"),
            read("se-keep", say("Keep your notes safe", "เก็บโน้ตให้ปลอดภัย"), say("Your notes stay on this \(OrbitDevice.name). Choose **iCloud** in Sync & backup to have them on another one too.", "โน้ตอยู่ใน \(OrbitDevice.name) เครื่องนี้เสมอ เลือก **iCloud** ใน Sync & backup ถ้าอยากใช้กับอีกเครื่อง"), r, "settings-page-keep"),
            read("se-help", say("See a tour again", "ดูทัวร์อีกครั้ง"), say("**About & help** has the walkthrough and the full list of everything Samut can do.", "ใน **About & help** มีทัวร์นี้ และรายการทุกอย่างที่ Samut ทำได้"), r, "settings-page-about"),
        ]
        // (an iPhone shows the list or a page: the list, for these)
        return steps.map { one in
            var w = one
            let go = one.before
            w.before = { OrbitShell.root?.settings.showList(); go() }
            return w
        }
    }
}
