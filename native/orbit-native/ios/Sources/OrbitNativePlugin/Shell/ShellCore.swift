import UIKit

/*
 * The native shell of the iPad app: the sidebar, Notebooks and Settings drawn by the iPad, with the web app
 * underneath as the data and sync engine (the same code as Android and the web). The web app sends the whole
 * state as JSON ("shellStart" / "shellState"); everything the person does goes back as a command ("shellCommand").
 * Screens that aren't native yet stay web pages, shown beside the native sidebar.
 */

/// a CSS colour as the browser resolved it: "rgb(…)", "rgba(…)", "color(srgb r g b / a)" or "#hex"
func shellColor(_ s: String?, _ fallback: UIColor = .clear) -> UIColor {
    guard var t = s?.trimmingCharacters(in: .whitespaces).lowercased(), !t.isEmpty else { return fallback }
    if t.hasPrefix("color(") {
        // color(srgb 0.29 0.23 0.19 / 0.14)
        t = String(t.dropFirst(6).prefix(while: { $0 != ")" }))
        let parts = t.replacingOccurrences(of: "/", with: " ").split(separator: " ").map(String.init)
        guard parts.count >= 4, parts[0] == "srgb" || parts[0] == "display-p3" else { return fallback }
        let n = parts.dropFirst().compactMap { Double($0) }
        guard n.count >= 3 else { return fallback }
        return UIColor(red: n[0], green: n[1], blue: n[2], alpha: n.count > 3 ? n[3] : 1)
    }
    if t.hasPrefix("rgb") || t.hasPrefix("#") { return parseColor(t) }
    return fallback
}

/// the app's look right now (every theme, colour and light/dark comes from the web app's CSS)
struct ShellTheme {
    var dark = false
    var style = "original"
    var bg = UIColor(white: 0.94, alpha: 1)
    var text = UIColor(white: 0.11, alpha: 1)
    var text2 = UIColor(white: 0.11, alpha: 0.64)
    var text3 = UIColor(white: 0.11, alpha: 0.42)
    var panel = UIColor(white: 0.98, alpha: 1)
    var separator = UIColor(white: 0, alpha: 0.08)
    var hover = UIColor(white: 0, alpha: 0.05)
    var accent = UIColor.systemBlue
    var onAccent = UIColor.white
    var accentText = UIColor.systemBlue
    var accentSoft = UIColor.systemBlue.withAlphaComponent(0.14)
    var paperDark: UIColor?
    /// the Paper palette (Muted, Sage, Blush, Ocean or Pink): folder tabs and covers
    var pDark = UIColor(red: 0.29, green: 0.23, blue: 0.19, alpha: 1)
    var pMid = UIColor(red: 0.73, green: 0.78, blue: 0.80, alpha: 1)
    var pLight = UIColor(red: 0.91, green: 0.79, blue: 0.80, alpha: 1)
    var pSand = UIColor(red: 0.79, green: 0.69, blue: 0.54, alpha: 1)
    var pInk = UIColor(red: 0.23, green: 0.18, blue: 0.15, alpha: 1)
    var paper: Bool { style == "paper" }
    var serif = false
    var rounded = false
    /// the app fonts chosen in Settings › Appearance (their files), or nil for the iPad's own
    var headingFiles: [String: String]?
    var bodyFiles: [String: String]?
    var reduceMotion = false
    var reduceTransparency = false

    init() {}
    init(_ d: [String: Any]) {
        dark = d["dark"] as? Bool ?? false
        style = d["style"] as? String ?? "original"
        bg = shellColor(d["bg"] as? String, bg)
        text = shellColor(d["text"] as? String, text)
        text2 = shellColor(d["text2"] as? String, text2)
        text3 = shellColor(d["text3"] as? String, text3)
        // small labels must stay readable: the web's faint grey is too faint for them here
        if text3.cgColor.alpha < 0.56 { text3 = text3.withAlphaComponent(0.56) }
        panel = shellColor(d["panel"] as? String, panel)
        separator = shellColor(d["separator"] as? String, separator)
        hover = shellColor(d["hover"] as? String, hover)
        accent = shellColor(d["accent"] as? String, accent)
        onAccent = shellColor(d["onAccent"] as? String, onAccent)
        accentText = shellColor(d["accentText"] as? String, accentText)
        accentSoft = shellColor(d["accentSoft"] as? String, accent.withAlphaComponent(0.14))
        if let f = d["fonts"] as? [String: Any] {
            headingFiles = f["heading"] as? [String: String]
            bodyFiles = f["body"] as? [String: String]
        }
        if let p = d["paperDark"] as? String, !p.isEmpty { paperDark = shellColor(p) }
        if let p = d["paperSet"] as? [String: Any] {
            pDark = shellColor(p["dark"] as? String, pDark)
            pMid = shellColor(p["mid"] as? String, pMid)
            pLight = shellColor(p["light"] as? String, pLight)
            pSand = shellColor(p["sand"] as? String, pSand)
            pInk = shellColor((dark ? p["inkDark"] : p["ink"]) as? String, pInk)
        }
        serif = d["serif"] as? Bool ?? false
        rounded = d["rounded"] as? Bool ?? false
        reduceMotion = d["reduceMotion"] as? Bool ?? false
        reduceTransparency = d["reduceTransparency"] as? Bool ?? false
    }

    func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        // your text font (Settings › Appearance), bold from semibold up
        if let files = bodyFiles, let f = OrbitAppFonts.font(files, size: size, bold: weight >= .semibold) { return f }
        let f = UIFont.systemFont(ofSize: size, weight: weight)
        if rounded, let d = f.fontDescriptor.withDesign(.rounded) { return UIFont(descriptor: d, size: size) }
        return f
    }
    /// page titles: serif in Paper, rounded in Cute
    func title(_ size: CGFloat) -> UIFont {
        // your heading font (Settings › Appearance)
        if let files = headingFiles, let f = OrbitAppFonts.font(files, size: size, bold: true) { return f }
        if serif, let d = UIFont.systemFont(ofSize: size, weight: .semibold).fontDescriptor.withDesign(.serif) { return UIFont(descriptor: d, size: size) }
        return font(size, .bold)
    }
    /// Paper's page titles: italic serif, like a planner's handwritten headings
    func paperTitle(_ size: CGFloat) -> UIFont {
        if let files = headingFiles, let f = OrbitAppFonts.font(files, size: size, bold: false) { return f }
        let base = UIFont.systemFont(ofSize: size, weight: .medium).fontDescriptor
        if let d = base.withDesign(.serif)?.withSymbolicTraits(.traitItalic) { return UIFont(descriptor: d, size: size) }
        return title(size)
    }
    /// small caps labels (LIBRARY, TODAY'S PLAN…)
    func caps(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text.uppercased(), attributes: [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .kern: 1.6, .foregroundColor: text3])
    }
    var radius: CGFloat { style == "minimal" ? 8 : rounded ? 18 : 12 }
}

struct ShellDoc {
    var id = "", title = "", kind = "", folderId = "", updatedAt = "", paper = ""
    var favorite = false, planner = false, locked = false
    var pages = 0, page = 1
    var pageIds: [String] = []
    var firstKind = "", fileId = "", template = "", index = 0
    var w: Double = 595, h: Double = 842
    init(_ d: [String: Any]) {
        id = d["id"] as? String ?? ""
        title = d["title"] as? String ?? ""
        kind = d["kind"] as? String ?? ""
        folderId = d["folderId"] as? String ?? ""
        updatedAt = d["updatedAt"] as? String ?? ""
        paper = d["paper"] as? String ?? ""
        pageIds = d["pageIds"] as? [String] ?? []
        favorite = d["favorite"] as? Bool ?? false
        locked = d["locked"] as? Bool ?? false
        planner = d["planner"] as? Bool ?? false
        pages = (d["pages"] as? NSNumber)?.intValue ?? 0
        page = (d["page"] as? NSNumber)?.intValue ?? 1
        if let f = d["first"] as? [String: Any] {
            firstKind = f["kind"] as? String ?? ""
            fileId = f["fileId"] as? String ?? ""
            template = f["template"] as? String ?? ""
            index = (f["index"] as? NSNumber)?.intValue ?? 0
            w = (f["w"] as? NSNumber)?.doubleValue ?? 595
            h = (f["h"] as? NSNumber)?.doubleValue ?? 842
        }
    }
}

struct ShellFolder {
    var id = "", name = "", color = "", parentId = ""
}

/// everything the shell shows, as the web app last sent it
struct ShellState {
    var raw: [String: Any] = [:]
    var theme = ShellTheme()
    var route = "/"
    var docs: [ShellDoc] = []
    var folders: [ShellFolder] = []
    var open: [String] = []
    var settings: [String: Any] = [:]
    var options: [String: Any] = [:]
    var focusStatus = "idle", focusMode = "focus"
    var focusLeftMs: Double = 0, focusAt: Double = 0
    var storage: Double = 0
    var timeZone = ""
    var nativeEditorAvailable = false
    var tasks: [[String: Any]] = []
    var projects: [[String: Any]] = []
    var sessions: [[String: Any]] = []
    var videos: [[String: Any]] = []
    var categories: [[String: Any]] = []
    var playlists: [[String: Any]] = []
    var trash: [[String: Any]] = []
    /// Version history of the notebook being looked at: docId, title, list [{id, at, pages, changed}]
    var versions: [String: Any] = [:]
    /// backups: "close" | "day" | "week"
    var backupPlan = "close"
    var boards: [[String: Any]] = []
    var focusPrefs: [String: Any] = [:]
    var focusLink: [String: Any] = [:]
    var video: [String: Any] = [:]
    var account: [String: Any] = [:]
    var calendars: [String: Any] = [:]
    var toolbar: [String: Any] = [:]
    var projectsFull: [[String: Any]] = []

    /// another number whenever something a page draws changed (pages draw again only then)
    private(set) var rev = 0
    private static var revs = 0

    init() {}
    init(_ d: [String: Any]) { take(d) }

    /// what the web app sent: everything, or only the parts that changed ("partial"); parts not in it stay as they are.
    /// "docsPut" / "cardsPut": only the notebooks / cards that changed, in lists that are otherwise the same
    mutating func take(_ d: [String: Any]) {
        for (k, v) in d where k != "partial" && k != "docs" && k != "docsPut" && k != "cardsPut" { raw[k] = v }
        if let v = d["theme"] as? [String: Any] { theme = ShellTheme(v) }
        if let v = d["route"] as? String { route = v }
        if let v = d["docs"] as? [[String: Any]] { docs = v.map { ShellDoc($0) } }
        if let put = d["docsPut"] as? [[String: Any]] {
            var fresh: [String: ShellDoc] = [:]
            for x in put { let n = ShellDoc(x); fresh[n.id] = n }
            for i in docs.indices { if let n = fresh[docs[i].id] { docs[i] = n } }
        }
        if let put = d["cardsPut"] as? [[String: Any]], var list = raw["cards"] as? [[String: Any]] {
            var fresh: [String: [String: Any]] = [:]
            for x in put { if let id = x["id"] as? String { fresh[id] = x } }
            for i in list.indices { if let id = list[i]["id"] as? String, let n = fresh[id] { list[i] = n } }
            raw["cards"] = list
        }
        if let v = d["folders"] as? [[String: Any]] {
            folders = v.map { ShellFolder(id: $0["id"] as? String ?? "", name: $0["name"] as? String ?? "", color: $0["color"] as? String ?? "", parentId: $0["parentId"] as? String ?? "") }
        }
        if let v = d["open"] as? [String] { open = v }
        if let v = d["settings"] as? [String: Any] { settings = v }
        if let v = d["options"] as? [String: Any] { options = v }
        if let f = d["focus"] as? [String: Any] {
            focusStatus = f["status"] as? String ?? "idle"
            focusMode = f["mode"] as? String ?? "focus"
            focusLeftMs = (f["leftMs"] as? NSNumber)?.doubleValue ?? 0
            focusAt = (f["at"] as? NSNumber)?.doubleValue ?? 0
        }
        if let v = d["storage"] as? NSNumber { storage = v.doubleValue }
        if let v = d["timeZone"] as? String { timeZone = v }
        if let v = d["nativeEditorAvailable"] as? Bool { nativeEditorAvailable = v }
        if let v = d["tasks"] as? [[String: Any]] { tasks = v }
        if let v = d["projects"] as? [[String: Any]] { projects = v }
        if let v = d["sessions"] as? [[String: Any]] { sessions = v }
        if let v = d["videos"] as? [[String: Any]] { videos = v }
        if let v = d["categories"] as? [[String: Any]] { categories = v }
        if let v = d["playlists"] as? [[String: Any]] { playlists = v }
        if let v = d["trash"] as? [[String: Any]] { trash = v }
        if let v = d["versions"] as? [String: Any] { versions = v }
        if let v = d["backupPlan"] as? String { backupPlan = v }
        if let v = d["boards"] as? [[String: Any]] { boards = v }
        if let v = d["focusPrefs"] as? [String: Any] { focusPrefs = v }
        if let v = d["focusLink"] as? [String: Any] { focusLink = v }
        if let v = d["video"] as? [String: Any] { video = v }
        if let v = d["account"] as? [String: Any] {
            let other = account.str("email") != v.str("email")
            account = v
            // (signed in: the server is told what was bought)
            if other, !v.str("email").isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Task { @MainActor in SamutStore.shared.tellServer() } } }
        }
        if let v = d["calendars"] as? [String: Any] { calendars = v }
        if let v = d["toolbar"] as? [String: Any] { toolbar = v }
        if let v = d["projectsFull"] as? [[String: Any]] { projectsFull = v }
        if !ShellState.quiet(d) {
            ShellState.revs += 1
            rev = ShellState.revs
        }
    }

    /// only how syncing is going, or the space used: just Settings shows those
    static func quiet(_ d: [String: Any]) -> Bool {
        d.keys.allSatisfy { $0 == "partial" || $0 == "account" || $0 == "storage" }
    }

    /// seconds left on the focus timer right now
    var focusLeft: Double {
        var left = focusLeftMs
        if focusStatus == "running" { left -= Date().timeIntervalSince1970 * 1000 - focusAt }
        return max(0, left / 1000)
    }

    func setting<T>(_ k: String, _ fallback: T) -> T { settings[k] as? T ?? fallback }
    func option(_ k: String) -> [[String: Any]] { options[k] as? [[String: Any]] ?? [] }
    func doc(_ id: String) -> ShellDoc? { docs.first { $0.id == id } }
}

/// one window's native layout: every Orbit window (Split View, a notebook dragged out beside) has its own,
/// talking to its own web app
final class ShellInstance {
    weak var host: UIViewController?
    weak var root: ShellRootView?
    var state = ShellState()
    var send: (([String: Any]) -> Void)?
    init(host: UIViewController) { self.host = host }
}

enum OrbitShell {
    static var instances: [ShellInstance] = []
    private static let empty = ShellState()

    /// the window you last touched (in Split View each side counts as "key", so that can't tell them apart)
    static weak var touched: ShellInstance?
    static func touch(_ r: ShellRootView) { touched = instances.first { $0.root === r } }

    /// the window being used: the one last touched, else the key one, else one on screen
    static var current: ShellInstance? {
        instances.removeAll { $0.host == nil }
        if let t = touched, t.host != nil, t.root?.window != nil { return t }
        return instances.first { $0.root?.window?.isKeyWindow == true } ?? instances.first { $0.root?.window != nil } ?? instances.first
    }
    static func instance(for host: UIViewController?) -> ShellInstance? { instances.first { $0.host != nil && $0.host === host } }

    static var send: (([String: Any]) -> Void)? { current?.send }
    static var root: ShellRootView? { current?.root }
    static var state: ShellState {
        get { current?.state ?? empty }
        set { current?.state = newValue }
    }

    /// a command for the web app (of the window being used)
    static func command(_ cmd: String, _ extra: [String: Any] = [:]) {
        var d = extra
        d["cmd"] = cmd
        guard SamutPlan.allows(cmd, d) else { return }
        if cmd.hasPrefix("import"), let n = SamutPlan.mostPages { d["maxPages"] = n }
        ShellTaskReminder.person(cmd)
        send?(d)
    }

    static func start(in host: UIViewController, json: [String: Any], send: @escaping ([String: Any]) -> Void) {
        let inst = instance(for: host) ?? { let i = ShellInstance(host: host); instances.append(i); return i }()
        inst.send = send
        inst.state = ShellState(json)
        Task { @MainActor in SamutStore.shared.begin() }
        if inst.root == nil {
            let r = ShellRootView(host: host)
            r.frame = host.view.bounds
            r.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.view.addSubview(r)
            inst.root = r
            // the start screen stays over it until the page is ready
            ShellGate.gate(for: host).keepOnTop()
        }
        if let th = json["theme"] as? [String: Any] { ShellGate.remember(theme: th) }
        inst.root?.apply(inst.state)
        OrbitWidgets.started()
        ShellTaskReminder.schedule(inst.state.tasks)
        ShellNotificationTap.openTasks()
        SamutPlan.lookAtEnd()
        OrbitNet.start()
        PackLoader.shared.resume()
    }

    /// what changed (or, without "partial", everything); false: it couldn't be taken in, the web app sends it all again
    static func update(json: [String: Any], host: UIViewController?) -> Bool {
        guard !json.isEmpty, let inst = instance(for: host) else { return false }
        if json["partial"] as? Bool == true { inst.state.take(json) } else { inst.state = ShellState(json) }
        // nothing of it is on screen: under an open notebook the pages wait (they draw when you go back: the route
        // changes then), and how syncing is going only shows in Settings
        let quiet = ShellState.quiet(json)
        if let root = inst.root, !(quiet && root.section != "settings"), !(root.covered && json["route"] == nil && json["theme"] == nil) { root.apply(inst.state) }
        if quiet { return true }
        OrbitWidgets.changed()
        NotificationCenter.default.post(name: OrbitShell.changed, object: nil)
        // the study reminder follows what's due (only when it's on)
        if ShellStudyReminder.minute != nil { ShellStudyReminder.schedule(inst.state) }
        ShellTaskReminder.schedule(inst.state.tasks)
        SamutPlan.lookAtEnd()
        return true
    }

    /// posted after every new state from the web app (open sheets that show live data refresh on it)
    static let changed = Notification.Name("orbit-shell-changed")

    /// answers from the web app (a backup file to share, a PDF now copied for previews)
    static func reply(_ d: [String: Any], host: UIViewController? = nil) {
        // this window's layout (the answer is for the window that asked)
        let root = instance(for: host)?.root ?? OrbitShell.root
        switch d["kind"] as? String {
        case "file":
            guard let name = d["name"] as? String, let b64 = d["data"] as? String, let data = Data(base64Encoded: b64) else { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try? data.write(to: url)
            root?.share(url)
        case "cardsPreview", "cardsImportProgress", "cardsImported":
            // Flashcards › Import: a file's preview, then the import's progress
            ShellCardsImport.reply(d)
        case "cardFile":
            // a card's picture: its bytes (base64), or a path the app can read
            if let id = d["id"] as? String {
                if let b = d["data"] as? String, let data = Data(base64Encoded: b) { ShellCardPictures.loaded(id, data: data) }
                else if let path = d["path"] as? String { ShellCardPictures.loaded(id, path: path) }
            }
        case "bigRoom":
            FocusBig.got(d)
        case "deckMade":
            root?.refreshPage()
        case "handwriting":
            // My handwriting: the record the grid asked for (handwritingGet)
            ShellHandwritingGrid.shown?.load(d["json"])
        case "handwritingFont": ShellHandwriting.gotFont(d)
        case "handwritingLearned":
            HandwritingLearnController.shown?.learned(d)
        case "fileReady":
            if let id = d["fileId"] as? String { root?.notebooks.fileReady(id) }
        case "events":
            ShellEvents.store(d)
            OrbitWidgets.changed()
            root?.refreshPage()
        case "eventsChanged":
            ShellEvents.clear()
            OrbitWidgets.changed()
            root?.refreshPage()
        case "widgetDone":
            // what was pressed on the widgets is carried out
            OrbitWidgets.done(d["ids"] as? [String] ?? [])
        case "widgetOpen":
            OrbitWidgets.open(d.str("place"), d.str("id"))
        case "icons":
            ShellIconsController.shown?.load(d)
        case "access":
            ShellAccessController.shown?.load(d)
        case "openAccess":
            // the "wants to join" email: the list, with that request marked
            let a = ShellAccessController()
            a.highlight = d["token"] as? String
            root?.present(UINavigationController(rootViewController: a))
        case "selfTestQuiz":
            // the simulator's self-test: the flashcards quiz on screen for its picture
            guard SelfTest.on, let deck = d["deck"] as? String else { return }
            root?.pages["/"]?.openCardQuiz(deck: deck)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
                // whatever it showed (the quiz, or "not enough cards"), wherever it sits in the chain: closed before the notebook opens
                var vc = OrbitShell.root?.window?.rootViewController
                while let next = vc?.presentedViewController {
                    if next is ShellCardQuiz || next is UIAlertController { next.dismiss(animated: false); break }
                    vc = next
                }
            }
        case "toast":
            // every message of the web app shows natively (over a notebook too), with its button (Undo…) if it has one
            guard let v: UIView = (root as UIView?) ?? host?.view else { return }
            let id = d["actionId"] as? String
            ShellToast.show(in: v, d["text"] as? String ?? "", error: d["error"] as? Bool ?? false, action: d["action"] as? String) {
                if let id = id { OrbitShell.command("toastAction", ["id": id]) }
            }
        case "search":
            root?.notebooks.searchResults(d)
        case "incoming":
            // a file shared or opened from another app: where should it go?
            root?.notebooks.incoming(d["key"] as? String ?? "", name: d["name"] as? String ?? "file")
        case "cover":
            if let id = d["id"] as? String, let key = d["key"] as? String, let b = d["data"] as? String {
                // (a locked notebook's page is never kept on the disk)
                let now: ShellState = instance(for: host)?.state ?? OrbitShell.state
                let locked = now.doc(id)?.locked ?? true
                SavedCovers.take(id, key: key, base64: b, save: !locked) { [weak root] in
                    root?.notebooks.coverReady(id)
                    if !locked { OrbitWidgets.coverReady(id, key: key) }
                }
            }
        default: break
        }
    }
}

/// the whole shell, over the web app: the sidebar, the native pages and the focus pill. Where it draws nothing
/// (beside the sidebar on a web page) touches go straight through to the web app.
final class ShellRootView: UIView {
    weak var host: UIViewController?
    let sidebar = ShellSidebar()
    let content = UIView()
    let notebooks = ShellNotebooks()
    let settings = ShellSettings()
    /// the other native pages, by route
    lazy var pages: [String: ShellPage] = [
        "/": ShellToday(),
        "/planner": ShellPlanner(),
        "/tasks": ShellTasks(),
        "/projects": ShellProjects(),
        "/focus": ShellFocus(),
        "/study": ShellStudy(),
        "/analytics": ShellInsights(),
        "/trash": ShellTrash(),
        "/versions": ShellVersions(),
        "/workspace": ShellWorkspace(),
    ]
    let pill = ShellFocusPill()
    private(set) var section: String = "web"
    /// a web page asked for from a native one (Import, classic settings): shown until you go somewhere else
    private var forceWeb = false
    private var lastLayout = ""
    /// the page shown before: a new one settles in
    private var shown = ""
    /// the theme drawn now: another one fades in over it
    private var themeKey = ""
    private var immersive = false
    /// a notebook or whiteboard is open over the shell (nothing of it shows)
    var covered: Bool { immersive && isHidden }
    /// the sidebar can be collapsed to its icons (remembered on this iPad)
    static var chosenCollapsed = UserDefaults.standard.bool(forKey: "orbit-shell-collapsed")
    /// a narrow window (Split View, Slide Over, portrait mini): the sidebar folds to its icons by itself
    static var narrow = false
    static var collapsed: Bool {
        get { chosenCollapsed || narrow }
        set { chosenCollapsed = newValue }
    }
    static var sidebarWidth: CGFloat { collapsed ? 76 : 264 }

    func toggleCollapsed() {
        if ShellRootView.narrow {
            toast("The window is narrow, so the sidebar stays folded")
            return
        }
        ShellRootView.chosenCollapsed.toggle()
        UserDefaults.standard.set(ShellRootView.chosenCollapsed, forKey: "orbit-shell-collapsed")
        lastLayout = ""
        sidebar.reset()
        apply(OrbitShell.state)
        UIView.animate(withDuration: OrbitShell.state.theme.reduceMotion ? 0 : 0.25) { self.layoutIfNeeded() }
    }

    init(host: UIViewController) {
        self.host = host
        super.init(frame: .zero)
        accessibilityIdentifier = "native-shell"
        addSubview(content)
        content.addSubview(notebooks)
        content.addSubview(settings)
        addSubview(sidebar)
        addSubview(paperBar)
        paperBar.root = self
        paperBar.isHidden = true
        phoneBar.root = self
        phoneBar.isHidden = !phone
        addSubview(phoneBar)
        clockStrip.isUserInteractionEnabled = false
        clockStrip.isHidden = true
        addSubview(clockStrip)
        addSubview(pill)
        sidebar.onPick = { [weak self] route in
            // Notebooks opens the folder you were in; tapped again while there, it goes to the top
            if route == "/documents" && self?.section == "/documents" { self?.notebooks.open(folder: "") }
            self?.go(route)
        }
        sidebar.onCollapse = { [weak self] in self?.toggleCollapsed() }
        sidebar.onFolder = { [weak self] id in
            self?.notebooks.open(folder: id)
            self?.go("/documents")
        }
        sidebar.onSearch = { [weak self] in
            self?.go("/documents")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.notebooks.focusSearch() }
        }
        pill.onTap = { OrbitShell.command("nav", ["to": "/focus"]) }
        sidebar.coverFor = { [weak self] d in self?.notebooks.cover(d) }
        sidebar.onRedraw = { [weak self] in self?.apply(OrbitShell.state) }
        notebooks.root = self
        settings.root = self
        for p in pages.values {
            p.root = self
            p.isHidden = true
            content.addSubview(p)
        }
    }

    func refreshPage() {
        if let p = pages[section] { p.refresh() }
    }

    func toast(_ text: String) { ShellToast.show(in: self, text) }
    required init?(coder: NSCoder) { fatalError() }

    /// sidebar tap: native pages show here; web pages are the web app's
    /// a page asked for here, until the web app has caught up (older states still on their way don't undo it)
    private var pending: (route: String, at: Date, from: String)?
    /// the page you were on before a notebook was opened over it
    private var beforeNotebook = "/documents"

    /// Back from a notebook: the page is there at once. (The web app first finishes saving the notebook, then says where
    /// it is: until then nothing native showed, and the old web page came through for a while)
    func cameBack() {
        let was = OrbitShell.state.route
        guard was.hasPrefix("/doc/") || was.hasPrefix("/board/") else { return }
        pending = (beforeNotebook, Date(), was)
        apply(OrbitShell.state)
    }


    func go(_ route: String) {
        forceWeb = false
        pages[route]?.invalidate()
        pending = (route, Date(), OrbitShell.state.route)
        OrbitShell.command("nav", ["to": route])
        // show the native page at once (the web app's state follows)
        var s = OrbitShell.state
        s.route = route
        apply(s)
    }

    func showWeb() {
        forceWeb = true
        apply(OrbitShell.state)
    }

    /// the native layout works down to Split View's narrowest iPad window
    var active: Bool { bounds.width >= 320 }
    /// Paper: folder tabs across the top instead of the sidebar (web pages keep the sidebar)
    let paperBar = ShellPaperBar()
    /// (web pages too: the tab bar stays on top and the page sits under it)
    var paperLayout: Bool { OrbitShell.state.theme.paper && !phone }
    /// iPhone: the sections along the bottom, no sidebar and no folder tabs
    let phone = UIDevice.current.userInterfaceIdiom == .phone
    let phoneBar = ShellPhoneBar()
    /// iPhone: the page's own colour behind the clock, so a scrolled page doesn't show through it
    private let clockStrip = UIView()
    var phoneBarH: CGFloat { phone && !focusFull ? safeAreaInsets.bottom + ShellPhoneBar.height : 0 }
    var paperBarH: CGFloat { paperLayout && !focusFull ? safeAreaInsets.top + 58 : 0 }
    var sideW: CGFloat { phone || paperLayout || focusFull ? 0 : ShellRootView.sidebarWidth }
    /// Focus fills the whole screen: no tabs, no sidebar (its own buttons leave it)
    var focusFull: Bool { section == "/focus" && FocusBig.on }
    /// where the Focus page's × goes back to
    private(set) var beforeFocus = "/"

    func apply(_ s: ShellState) {
        var r = s.route
        if let p = pending {
            // (a notebook opened meanwhile wins)
            if p.route == r || Date().timeIntervalSince(p.at) > (p.from.hasPrefix("/doc/") || p.from.hasPrefix("/board/") ? 12 : 2) || (r.hasPrefix("/doc/") && p.from != r) { pending = nil } else { r = p.route }
        }
        let look = "\(s.theme.dark)|\(s.theme.style)|\(s.theme.accent)|\(s.theme.bg)|\(s.theme.pDark)"
        let old = !themeKey.isEmpty && look != themeKey && !isHidden && window != nil ? snapshotView(afterScreenUpdates: false) : nil
        themeKey = look
        defer {
            if let o = old {
                o.frame = bounds
                o.isUserInteractionEnabled = false
                addSubview(o)
                OrbitMotion.fade(0.3, { o.alpha = 0 }, done: { o.removeFromSuperview() })
            }
        }
        immersive = r.hasPrefix("/board/") || r.hasPrefix("/doc/")
        section = forceWeb ? "web" : r == "/documents" ? "notebooks" : r == "/settings" ? "settings" : pages[r] != nil ? r : "web"
        isHidden = immersive || !active
        if !immersive { beforeNotebook = r }
        if section != "/focus", !immersive { beforeFocus = section == "notebooks" ? "/documents" : section == "settings" ? "/settings" : section == "web" ? "/" : section }
        // system controls on the pages (date pills, switches, menus) follow the theme's light or dark
        overrideUserInterfaceStyle = s.theme.dark ? .dark : .light
        let paper = s.theme.paper
        let paperBg = s.theme.dark ? UIColor(white: 0.09, alpha: 1) : UIColor(red: 0.914, green: 0.898, blue: 0.867, alpha: 1)
        // a web page (Café, sounds…) shows through below the tabs: only the tab bar is painted then
        backgroundColor = paper && section != "web" ? paperBg : .clear
        paperBar.backgroundColor = paper ? paperBg : .clear
        content.backgroundColor = paper ? (s.theme.dark ? UIColor(white: 0.13, alpha: 1) : UIColor(red: 0.98, green: 0.973, blue: 0.957, alpha: 1)) : s.theme.bg
        // iPhone on its side: beside the camera the page's own colour goes on
        if phone, section != "web" { backgroundColor = content.backgroundColor }
        content.layer.cornerRadius = paper && !phone && !focusFull ? 14 : 0
        content.layer.maskedCorners = [.layerMaxXMinYCorner]
        sidebar.isHidden = phone || paper || focusFull
        paperBar.isHidden = phone || !paper || focusFull
        phoneBar.isHidden = !phone || focusFull
        clockStrip.isHidden = !phone || section == "web" || section == "/focus"
        clockStrip.backgroundColor = content.backgroundColor
        if phone, !immersive { phoneBar.apply(s, current: r) }
        if paper && !phone && !immersive { paperBar.apply(s, current: r) }
        content.isHidden = section == "web"
        notebooks.isHidden = section != "notebooks"
        settings.isHidden = section != "settings"
        if !immersive { sidebar.apply(s, current: r, folder: notebooks.folder) }
        if section == "notebooks" { notebooks.apply(s) }
        if section == "settings" { settings.apply(s) }
        for (k, p) in pages {
            p.isHidden = section != k
            if section == k { p.apply(s) }
        }
        pill.apply(s)
        if !immersive, active, shown != section {
            let v: UIView? = section == "notebooks" ? notebooks : section == "settings" ? settings : pages[section]
            if !shown.isEmpty, shown != "web", window != nil, let v = v { OrbitMotion.arrive(v, dy: 10) }
            shown = section
            SamutWalk.arrived(SamutWalk.here())
        }
        setNeedsLayout()
        sendLayout(immersive: immersive)
    }

    private func sendLayout(immersive: Bool) {
        let on = active && !immersive
        let k = "\(on)|\(section)|\(sideW)|\(paperBarH)"
        guard k != lastLayout else { return }
        lastLayout = k
        OrbitShell.command("layout", ["active": active, "width": active ? sideW : 0, "top": active ? paperBarH : 0, "native": section != "web"])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Split View / Slide Over: fold the sidebar when the window gets narrow, unfold when it's wide again
        let narrow = bounds.width < 820
        if narrow != ShellRootView.narrow {
            ShellRootView.narrow = narrow
            sidebar.reset()
            DispatchQueue.main.async { [weak self] in self?.apply(OrbitShell.state) }
        }
        let w = sideW
        sidebar.frame = CGRect(x: 0, y: 0, width: ShellRootView.sidebarWidth, height: bounds.height)
        let barH = paperBarH
        paperBar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: barH)
        let sl: CGFloat = phone ? safeAreaInsets.left : 0, sr: CGFloat = phone ? safeAreaInsets.right : 0
        content.frame = CGRect(x: w + sl, y: barH, width: bounds.width - w - sl - sr, height: bounds.height - barH - phoneBarH)
        phoneBar.frame = CGRect(x: 0, y: bounds.height - phoneBarH, width: bounds.width, height: phoneBarH)
        clockStrip.frame = CGRect(x: 0, y: 0, width: bounds.width, height: safeAreaInsets.top)
        // (bounds and centre: a page may still be settling in)
        var all: [UIView] = [notebooks, settings]
        for p in pages.values { all.append(p) }
        for p in all {
            p.bounds.size = content.bounds.size
            p.center = CGPoint(x: content.bounds.midX, y: content.bounds.midY)
        }
        let ps = pill.sizeThatFits(.zero)
        if phone {
            // over the tabs, on the right: the page's own title and buttons keep the top
            pill.frame = CGRect(x: bounds.width - ps.width - 14, y: bounds.height - phoneBarH - ps.height - 10, width: ps.width, height: ps.height)
        } else if paperLayout {
            // in the bar, after + Add to today · search · insights · settings (as in the Paper design)
            pill.frame = CGRect(x: paperBar.leftEnd + 10, y: safeAreaInsets.top + 10, width: ps.width, height: ps.height)
        } else {
            pill.frame = CGRect(x: bounds.width - ps.width - 16, y: safeAreaInsets.top + 10, width: ps.width, height: ps.height)
        }
        // the window resized (split view): tell the web app whether the shell is on
        if window != nil {
            isHidden = immersive || !active
            sendLayout(immersive: immersive)
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden else { return nil }
        // this window is the one in use: its taps go to its own web app (Split View)
        if event?.type == .touches { OrbitShell.touch(self) }
        let hit = super.hitTest(point, with: event)
        // beside the sidebar on a web page: the web app gets the touch
        if hit === self || (hit === content && content.isHidden) { return nil }
        return hit
    }

    func share(_ url: URL) {
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = self
        vc.popoverPresentationController?.sourceRect = CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)
        host?.present(vc, animated: true)
    }

    /// from whatever is in front (an open notebook, another sheet)
    func present(_ vc: UIViewController) {
        var top = host
        while let p = top?.presentedViewController, !p.isBeingDismissed { top = p }
        // sheets follow the theme: light or dark, and its colour (Paper: the palette's ink)
        let t = OrbitShell.state.theme
        vc.overrideUserInterfaceStyle = t.dark ? .dark : .light
        let tint = t.paper ? (t.dark ? t.pInk : t.pDark) : t.accentText
        vc.view.tintColor = tint
        // the bar's own buttons (Add / Done, drawn on glass) don't always take the view's tint
        if let nav = vc as? UINavigationController {
            nav.navigationBar.tintColor = tint
            nav.viewControllers.forEach { v in
                [v.navigationItem.rightBarButtonItem, v.navigationItem.leftBarButtonItem].forEach { $0?.tintColor = tint }
                v.navigationItem.rightBarButtonItems?.forEach { $0.tintColor = tint }
            }
        }
        top?.present(vc, animated: true)
    }
}

/// the small floating focus pill: stopwatch, time left, "Focus" — tap to open Focus
final class ShellFocusPill: UIControl {
    var onTap: (() -> Void)?
    private let icon = UIImageView(image: UIImage(systemName: "stopwatch", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)))
    private let time = UILabel()
    private let label = UILabel()
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
    private var timer: Timer?
    private var st = ShellState()

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "focus-pill"
        accessibilityLabel = "Open focus timer"
        accessibilityTraits = .button
        isAccessibilityElement = true
        blur.isUserInteractionEnabled = false
        blur.clipsToBounds = true
        addSubview(blur)
        [icon, time, label].forEach { addSubview($0) }
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 4)
        addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }

    func apply(_ s: ShellState) {
        st = s
        FocusKeeper.update(s)
        isHidden = s.focusStatus == "idle" || s.route == "/focus"
        let t = s.theme
        blur.effect = UIBlurEffect(style: t.dark ? .systemThickMaterialDark : .systemThickMaterialLight)
        if t.reduceTransparency { blur.effect = nil; blur.backgroundColor = t.panel } else { blur.backgroundColor = .clear }
        icon.tintColor = s.focusMode == "focus" ? t.accentText : .systemGreen
        time.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        time.textColor = t.text
        label.font = t.font(13, .medium)
        label.textColor = t.text2
        label.text = s.focusStatus == "paused" ? "Paused" : s.focusMode == "focus" ? "Focus" : s.focusMode == "long_break" ? "Long break" : "Break"
        tick()
        timer?.invalidate()
        if !isHidden { timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() } }
    }

    private func tick() {
        // (not while a notebook covers it: the next state after closing draws it again)
        if superview?.isHidden == true { return }
        // the same clock as in the focus rooms (it counts up when there's no limit)
        let d: [String: Any] = ["status": st.focusStatus, "mode": st.focusMode, "plannedMs": st.focusLink.num("planned"), "remainingMs": st.focusLeftMs, "at": st.focusAt, "prefs": st.focusPrefs]
        let was = time.text?.count
        time.text = FocusInfo(d: d).clock
        // every digit is as wide: only a longer or shorter time moves anything (this laid out the whole app each second)
        if was != time.text?.count { superview?.setNeedsLayout() }
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let w = 14 + 18 + 8 + time.intrinsicContentSize.width + 6 + label.intrinsicContentSize.width + 16
        return CGSize(width: w, height: 40)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        blur.frame = bounds
        blur.layer.cornerRadius = bounds.height / 2
        icon.frame = CGRect(x: 14, y: (bounds.height - 18) / 2, width: 18, height: 18)
        let tw = time.intrinsicContentSize.width
        time.frame = CGRect(x: icon.frame.maxX + 8, y: 0, width: tw, height: bounds.height)
        label.frame = CGRect(x: time.frame.maxX + 6, y: 0, width: label.intrinsicContentSize.width, height: bounds.height)
    }
}

/// a small button that looks the part in every theme
func shellButton(_ title: String, symbol: String? = nil, theme t: ShellTheme, primary: Bool = false, action: @escaping () -> Void) -> UIButton {
    var c = primary ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
    c.title = title
    if let s = symbol { c.image = UIImage(systemName: s, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)) }
    c.imagePadding = 6
    c.cornerStyle = t.rounded ? .capsule : .medium
    c.baseBackgroundColor = primary ? t.accent : t.hover
    c.baseForegroundColor = primary ? t.onAccent : t.text
    c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
        var a = a
        a.font = t.font(14, .semibold)
        return a
    }
    c.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 14)
    let b = ShellHitButton(configuration: c)
    b.addAction(UIAction { _ in action() }, for: .touchUpInside)
    return b
}


/// a short message at the bottom of the window (over everything, a notebook too), with an optional button
enum ShellToast {
    static func show(in v: UIView, _ text: String, error: Bool = false, action: String? = nil, run: (() -> Void)? = nil) {
        guard !text.isEmpty else { return }
        let target: UIView = v.window ?? v
        target.viewWithTag(0x7057)?.removeFromSuperview()
        let box = UIView()
        box.tag = 0x7057
        box.backgroundColor = error ? UIColor(red: 0.55, green: 0.12, blue: 0.12, alpha: 0.94) : UIColor(white: 0.1, alpha: 0.9)
        box.layer.cornerRadius = 18
        box.layer.cornerCurve = .continuous
        let l = UILabel()
        l.text = text
        l.font = .systemFont(ofSize: 14, weight: .semibold)
        l.textColor = .white
        l.numberOfLines = 2
        let row = UIStackView(arrangedSubviews: [l])
        row.spacing = 12
        row.alignment = .center
        if let a = action, let run = run {
            let b = UIButton(type: .system)
            b.setTitle(a, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
            b.tintColor = UIColor(red: 1, green: 0.84, blue: 0.4, alpha: 1)
            b.addAction(UIAction { [weak box] _ in run(); box?.removeFromSuperview() }, for: .touchUpInside)
            row.addArrangedSubview(b)
        }
        row.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16), row.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -16),
            row.topAnchor.constraint(equalTo: box.topAnchor, constant: 9), row.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -9),
        ])
        let maxW = min(target.bounds.width - 40, 560)
        let size = box.systemLayoutSizeFitting(CGSize(width: maxW, height: 0), withHorizontalFittingPriority: .fittingSizeLevel, verticalFittingPriority: .fittingSizeLevel)
        let w = min(maxW, size.width)
        let h = box.systemLayoutSizeFitting(CGSize(width: w, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        // on a full-screen focus room the bottom is the timer's own panel (Start break was under the message): there it
        // comes in below the rooms at the top
        let room: Bool = OrbitShell.instances.contains { (i: ShellInstance) -> Bool in
            guard let r = i.root, r.window === target else { return false }
            return r.focusFull && !r.isHidden && r.bounds.height >= 640
        }
        let y: CGFloat = room ? target.safeAreaInsets.top + 120 : target.bounds.height - target.safeAreaInsets.bottom - h - 36
        box.frame = CGRect(x: (target.bounds.width - w) / 2, y: y, width: w, height: h)
        box.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, room ? .flexibleBottomMargin : .flexibleTopMargin]
        box.alpha = 0
        target.addSubview(box)
        if !OrbitMotion.reduced { box.transform = CGAffineTransform(translationX: 0, y: room ? -18 : 18); OrbitMotion.spring { box.transform = .identity } }
        // the fade starts only after the wait: a fade with a delay makes the toast count as gone at once, so its
        // button (Copy report, Undo…) took no taps
        UIView.animate(withDuration: 0.2) { box.alpha = 1 } completion: { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + (action == nil ? (error ? 5 : 2.6) : 8)) { [weak box] in
                guard let box = box, box.superview != nil else { return }
                UIView.animate(withDuration: 0.3) { box.alpha = 0 } completion: { _ in box.removeFromSuperview() }
            }
        }
    }
}
