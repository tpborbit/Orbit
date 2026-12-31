import UIKit
import UniformTypeIdentifiers

/// Native Settings: pages in four groups on the left (with what each is set to), one page at a time on the right,
/// and a search over everything. Everything is the same setting the web app keeps (and syncs).
final class ShellSettings: UIView, UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate, UITextFieldDelegate {
    weak var root: ShellRootView?
    private var st = ShellState()
    /// the theme the bar colour preview was drawn with (its toolbar tap opens a picker)
    fileprivate var previewTheme: ShellTheme?
    struct Group { var title: String?; var rows: [Row]; var footer: String? = nil }
    struct Page { let id: String; let title: String; let hint: String; let symbol: String; let tint: UIColor; let status: String; let groups: [Group]
        /// opened from this page, not from the list
        var parent: String? = nil
    }
    /// the left side's groups of pages
    private var pages: [(String?, [Page])] = []
    private(set) var pageId = UserDefaults.standard.string(forKey: "orbit-settings-page") ?? "appearance"
    private var translateState: OfflineTranslate.State?
    /// narrow windows show the list or a page, not both
    private var narrowPage = false
    private var narrow: Bool { bounds.width < 700 }
    /// the left side marks the open page only when both show: drawn again when the window becomes narrow or wide
    private var indexNarrow: Bool?
    private let index = UIStackView()
    private let indexScroll = UIScrollView()
    private let searchBox = UITextField()
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let titleLabel = UILabel()
    private let pageTitle = UILabel()
    private let pageHint = UILabel()
    private let backButton = UIButton(type: .system)
    private let emptyLabel = UILabel()
    /// what the table shows now: the page's groups, or what the search found
    private var sections: [Group] = []
    private var query = ""
    /// a switch was just moved: its own animation finishes before the list is drawn again
    private var holdUntil = Date.distantPast

    enum Row {
        case toggle(String, String?, Bool, (Bool) -> Void)
        case segment(String, String?, [(String, String)], String, (String) -> Void)
        case menu(String, String?, [(String, String)], String, (String) -> Void)
        case info(String, String)
        case button(String, String?, String, Bool, () -> Void)
        case link(String, String?, () -> Void)
        /// a link that also says what it's set to
        case value(String, String, () -> Void)
        /// one of several, the chosen one with a tick
        case choice(String, String?, String, Bool, () -> Void)
        case view(CGFloat, (ShellTheme) -> UIView)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "shell-settings"
        // (a Wikipedia pack is coming down: how far it is)
        NotificationCenter.default.addObserver(forName: OfflineWiki.changed, object: nil, queue: .main) { [weak self] _ in
            guard let self = self, self.window != nil, self.pageId == "lookup" else { return }
            self.apply(self.st)
        }
        index.axis = .vertical
        index.spacing = 2
        indexScroll.showsVerticalScrollIndicator = false
        indexScroll.addSubview(index)
        searchBox.placeholder = "Search settings"
        searchBox.accessibilityIdentifier = "settings-search"
        searchBox.clearButtonMode = .whileEditing
        searchBox.returnKeyType = .search
        searchBox.autocorrectionType = .no
        searchBox.delegate = self
        let glass = UIImageView(image: UIImage(systemName: "magnifyingglass", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)))
        glass.contentMode = .center
        // (a box around it: a text field shrinks a bare picture to its own size)
        let glassBox = UIView(frame: CGRect(x: 0, y: 0, width: 36, height: 38))
        glass.frame = CGRect(x: 4, y: 0, width: 28, height: 38)
        glassBox.addSubview(glass)
        glassBox.widthAnchor.constraint(equalToConstant: 36).isActive = true
        glassBox.heightAnchor.constraint(equalToConstant: 38).isActive = true
        searchBox.leftView = glassBox
        searchBox.leftViewMode = .always
        searchBox.addAction(UIAction { [weak self] _ in self?.searched() }, for: .editingChanged)
        backButton.setImage(UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)), for: .normal)
        backButton.accessibilityLabel = "All settings"
        backButton.addAction(UIAction { [weak self] _ in self?.back() }, for: .touchUpInside)
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.sectionHeaderTopPadding = 6
        table.keyboardDismissMode = .onDrag
        table.accessibilityIdentifier = "shell-settings-table"
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        [titleLabel, indexScroll, table, searchBox, pageTitle, pageHint, backButton, emptyLabel].forEach { addSubview($0) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func apply(_ s: ShellState) {
        st = s
        let wait = holdUntil.timeIntervalSinceNow
        if wait > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.02) { [weak self] in guard let self = self else { return }; self.apply(self.st) }
            return
        }
        draw()
    }

    private func draw() {
        let t = st.theme
        titleLabel.text = "Settings"
        // Paper: the planner's italic serif title in the palette's ink
        titleLabel.font = t.paper ? t.paperTitle(44) : t.title(34)
        titleLabel.textColor = t.paper ? t.pInk : t.text
        pageTitle.font = t.font(22, .bold)
        pageTitle.textColor = t.text
        pageHint.font = t.font(13)
        pageHint.textColor = t.text2
        backButton.tintColor = t.accentText
        emptyLabel.font = t.font(15)
        emptyLabel.textColor = t.text2
        searchBox.font = t.font(15)
        searchBox.textColor = t.text
        searchBox.tintColor = t.accent
        searchBox.leftView?.subviews.first?.tintColor = t.text3
        searchBox.attributedPlaceholder = NSAttributedString(string: "Search settings", attributes: [.foregroundColor: t.text3])
        searchBox.backgroundColor = t.hover
        searchBox.layer.cornerRadius = 11
        searchBox.layer.cornerCurve = .continuous
        table.separatorColor = t.separator
        build()
        if !pages.contains(where: { $0.1.contains { $0.id == pageId } }) { pageId = "appearance" }
        drawIndex()
        fill()
        setNeedsLayout()
    }

    /// the left side: each page with its icon and what it's set to
    private func drawIndex() {
        let t = st.theme
        index.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (name, list) in pages {
            if let n = name {
                let l = UILabel()
                l.text = n
                l.font = t.font(12, .semibold)
                l.textColor = t.text3
                let box = UIView()
                box.addSubview(l)
                l.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 12), l.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -5), box.heightAnchor.constraint(equalToConstant: 34)])
                index.addArrangedSubview(box)
            }
            for p in list where p.parent == nil { index.addArrangedSubview(indexRow(p, t)) }
        }
    }

    private func indexRow(_ p: Page, _ t: ShellTheme) -> UIControl {
        let on = (p.id == pageId || p.id == openPage?.parent) && query.isEmpty && !narrow
        let b = SettingsIndexRow()
        b.accessibilityIdentifier = "settings-page-\(p.id)"
        b.accessibilityLabel = p.title
        b.accessibilityValue = p.status
        b.accessibilityTraits = on ? [.button, .selected] : .button
        b.isAccessibilityElement = true
        b.rest = on ? t.accentSoft : .clear
        b.pressed = on ? t.accentSoft : t.hover
        b.layer.cornerRadius = 12
        b.layer.cornerCurve = .continuous
        let tile = UIView()
        tile.backgroundColor = t.paper ? t.pDark : p.tint
        tile.layer.cornerRadius = 8
        tile.layer.cornerCurve = .continuous
        let iv = UIImageView(image: UIImage(systemName: p.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)))
        iv.tintColor = .white
        iv.contentMode = .center
        let l = UILabel()
        l.text = p.title
        l.font = t.font(15, on ? .semibold : .medium)
        l.textColor = t.text
        let v = UILabel()
        v.text = p.status
        v.font = t.font(12)
        v.textColor = t.text2
        v.isHidden = p.status.isEmpty
        let words = UIStackView(arrangedSubviews: [l, v])
        words.axis = .vertical
        words.spacing = 1
        for x in [tile, words] as [UIView] { x.isUserInteractionEnabled = false; x.translatesAutoresizingMaskIntoConstraints = false; b.addSubview(x) }
        iv.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(iv)
        NSLayoutConstraint.activate([
            b.heightAnchor.constraint(equalToConstant: 50),
            tile.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: 10), tile.centerYAnchor.constraint(equalTo: b.centerYAnchor),
            tile.widthAnchor.constraint(equalToConstant: 30), tile.heightAnchor.constraint(equalToConstant: 30),
            iv.centerXAnchor.constraint(equalTo: tile.centerXAnchor), iv.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            words.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: 11), words.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -8),
            words.centerYAnchor.constraint(equalTo: b.centerYAnchor),
        ])
        b.addAction(UIAction { [weak self] _ in self?.open(p.id) }, for: .touchUpInside)
        return b
    }

    /// shows a page (also from elsewhere in the app)
    func open(_ id: String) {
        pageId = id
        UserDefaults.standard.set(id, forKey: "orbit-settings-page")
        query = ""
        searchBox.text = nil
        searchBox.resignFirstResponder()
        narrowPage = true
        showPage(animated: true)
    }

    private var openPage: Page? { pages.lazy.flatMap { $0.1 }.first { $0.id == self.pageId } }
    private func back() {
        if let up = openPage?.parent { return open(up) }
        narrowPage = false
        query = ""
        searchBox.text = nil
        showPage(animated: true)
    }

    /// the list of pages (a narrow window shows the list or a page)
    func showList() { if narrow, narrowPage { narrowPage = false; showPage(animated: false) } }

    var rowCount: Int { sections.reduce(0) { $0 + $1.rows.count } }
    func search(_ q: String) { searchBox.text = q; searched() }

    private func showPage(animated: Bool) {
        drawIndex()
        fill()
        setNeedsLayout()
        layoutIfNeeded()
        table.setContentOffset(CGPoint(x: 0, y: -table.adjustedContentInset.top), animated: false)
        guard animated, !OrbitMotion.reduced else { return }
        for v in [table, pageTitle, pageHint] as [UIView] {
            v.alpha = 0
            v.transform = CGAffineTransform(translationX: 0, y: 10)
        }
        OrbitMotion.spring { [table, pageTitle, pageHint] in for v in [table, pageTitle, pageHint] as [UIView] { v.alpha = 1; v.transform = .identity } }
    }

    private func searched() {
        let q = (searchBox.text ?? "").trimmingCharacters(in: .whitespaces)
        let was = query
        query = q
        if q.isEmpty != was.isEmpty { drawIndex() }
        fill()
        setNeedsLayout()
    }

    /// the page's groups, or everything the search finds (as working rows, not links to them)
    private func fill() {
        let all = pages.flatMap { $0.1 }
        if query.isEmpty {
            let p = all.first { $0.id == pageId }
            sections = p?.groups.filter { !$0.rows.isEmpty } ?? []
            pageTitle.text = p?.title
            pageHint.text = p?.hint
            setNeedsLayout()
        } else {
            let q = query.lowercased()
            var out: [Group] = []
            for p in all {
                for g in p.groups {
                    let head = p.title + (g.title.map { " · " + $0 } ?? "")
                    let rows = head.lowercased().contains(q) ? g.rows : g.rows.filter { ShellSettings.words($0).lowercased().contains(q) }
                    if !rows.isEmpty { out.append(Group(title: head, rows: rows)) }
                }
            }
            sections = out
            pageTitle.text = "Results"
            pageHint.text = out.isEmpty ? "" : "For “\(query)”"
        }
        emptyLabel.text = "No setting called “\(query)”"
        emptyLabel.isHidden = !(query.count > 0 && sections.isEmpty)
        table.reloadData()
    }

    private static func words(_ r: Row) -> String {
        switch r {
        case .toggle(let a, let b, _, _): return a + " " + (b ?? "")
        case .segment(let a, let b, let o, _, _), .menu(let a, let b, let o, _, _): return ([a, b ?? ""] + o.map { $0.1 }).joined(separator: " ")
        case .info(let a, let b): return a + " " + b
        case .button(let a, let b, let c, _, _): return a + " " + (b ?? "") + " " + c
        case .link(let a, let b, _): return a + " " + (b ?? "")
        case .choice(let a, let b, _, _, _): return a + " " + (b ?? "")
        case .value(let a, let b, _): return a + " " + b
        case .view: return ""
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool { textField.resignFirstResponder(); return true }

    override func layoutSubviews() {
        super.layoutSubviews()
        if indexNarrow != narrow, !pages.isEmpty { indexNarrow = narrow; drawIndex() }
        let top = safeAreaInsets.top + 10
        let onPage = !narrow || narrowPage || !query.isEmpty
        let onList = !narrow || !onPage
        let iw: CGFloat = narrow ? bounds.width - 32 : min(280, max(230, bounds.width * 0.27))
        titleLabel.frame = CGRect(x: narrow ? 18 : 28, y: top, width: iw, height: 52)
        titleLabel.isHidden = !onList
        let sy = top + 58
        // the search stays in reach on a narrow page's results too
        searchBox.isHidden = narrow && narrowPage && query.isEmpty
        searchBox.frame = CGRect(x: narrow ? 16 : 24, y: narrow && !query.isEmpty ? top + 3 : sy, width: narrow && !query.isEmpty ? bounds.width - 32 : iw, height: 38)
        indexScroll.isHidden = !onList
        indexScroll.frame = CGRect(x: narrow ? 16 : 24, y: sy + 48, width: iw, height: max(0, bounds.height - sy - 48))
        let ih = index.systemLayoutSizeFitting(CGSize(width: iw, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        index.frame = CGRect(x: 0, y: 0, width: iw, height: ih)
        indexScroll.contentSize = CGSize(width: iw, height: ih + 24)
        // the page: as wide as reads well
        let tx: CGFloat = narrow ? 0 : 24 + iw + 14
        let tw = narrow ? bounds.width : min(780, bounds.width - tx - 8)
        let sub = openPage?.parent != nil
        backButton.isHidden = !(query.isEmpty && (narrow ? narrowPage : sub))
        backButton.frame = CGRect(x: narrow ? 8 : tx + 12, y: top + 2, width: 40, height: 40)
        let hx = narrow ? (backButton.isHidden ? 20 : 50) : tx + (backButton.isHidden ? 20 : 54)
        let hy = narrow && !query.isEmpty ? top + 48 : top + 6
        // the line under the title: two lines when it doesn't fit in one
        pageHint.numberOfLines = 2
        let hw: CGFloat = max(60, tx + tw - hx - 16)
        let hh: CGFloat = min(38, max(18, ceil(pageHint.sizeThatFits(CGSize(width: hw, height: 60)).height)))
        let ty: CGFloat = hy + 32 + hh
        // (frames only while not mid-animation)
        let spots: [(UIView, CGRect)] = [(pageTitle, CGRect(x: hx, y: hy, width: hw, height: 28)), (pageHint, CGRect(x: hx, y: hy + 29, width: hw, height: hh)),
                       (table, CGRect(x: tx, y: ty, width: tw, height: max(0, bounds.height - ty)))]
        for (v, f) in spots {
            v.isHidden = !onPage
            v.bounds.size = f.size
            v.center = CGPoint(x: f.midX, y: f.midY)
        }
        emptyLabel.frame = CGRect(x: tx + 20, y: hy + 120, width: tw - 40, height: 60)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        table.contentInset.bottom = 40
    }

    // MARK: the settings

    private func set(_ patch: [String: Any]) { OrbitShell.command("settings", ["patch": patch]) }
    private func s<T>(_ k: String, _ f: T) -> T { st.setting(k, f) }
    private func opts(_ k: String) -> [(String, String)] { st.option(k).map { ($0["k"] as? String ?? "", $0["label"] as? String ?? "") } }

    private func build() {
        let style: String = s("uiStyle", "original")
        var look: [Row] = [
            .view(318, { [weak self] t in self?.themePicker(t) ?? UIView() }),
            .segment("Light or dark", style == "midnight" ? "Midnight is always dark" : nil, [("light", "Light"), ("dark", "Dark"), ("system", "System")], s("theme", "system"), { [weak self] v in self?.set(["theme": v]) }),
        ]
        if style == "original" {
            look.append(.view(92, { [weak self] t in self?.swatches(t, title: "Accent colour", items: self?.st.option("accents") ?? [], current: self?.s("accent", "blue") ?? "") { k in self?.set(["accent": k]) } ?? UIView() }))
        }
        if style == "cute" {
            look.append(.view(92, { [weak self] t in self?.swatches(t, title: "Cute colour", items: self?.st.option("cute") ?? [], current: self?.s("cuteAccent", "pink") ?? "") { k in self?.set(["cuteAccent": k]) } ?? UIView() }))
        }
        let fonts: [Row] = [.menu("Heading font", "Titles and headings", opts("fonts"), s("headingFont", "default"), { [weak self] v in self?.set(["headingFont": v]) }),
            .menu("Text font", "Lists, buttons, menus and typed notes", opts("fonts"), s("bodyFont", "default"), { [weak self] v in self?.set(["bodyFont": v]) })]

        let penNames = ["pencil-write-finger-nav": "Pencil writes", "pencil-only": "Pencil only", "finger-draw": "Finger draws"]
        let snap = Row.toggle("Snap to grid", "Objects snap to a 24-point grid while dragging", s("snapToGrid", false), { [weak self] v in self?.set(["snapToGrid": v]) })
        let touch: [Row] = OrbitDevice.phone ? [.info("Fingers", "One writes, two move the page"), snap] : [
            .menu("Fingers and Pencil", "How fingers behave on the writing surface", [("pencil-write-finger-nav", "Pencil writes, finger navigates"), ("pencil-only", "Pencil only"), ("finger-draw", "Finger draws too")], OrbitDevice.inputMode(s("inputMode", "pencil-write-finger-nav")), { [weak self] v in self?.set(["inputMode": v]) }), snap,
        ]
        let pencil: [Row] = OrbitDevice.phone ? [
            .toggle("Scratch to erase", "Scribble over ink with a pen to erase it", UserDefaults.standard.object(forKey: "orbit-scratch-erase") as? Bool ?? true, { v in UserDefaults.standard.set(v, forKey: "orbit-scratch-erase") }),
        ] : [
            .toggle("Pressure sensitivity", "Uses Apple Pencil pressure", s("pressure", true), { [weak self] v in self?.set(["pressure": v]) }),
            .segment("Pencil pressure", "Soft: a light hand gets bold lines. Firm: press harder for bold.", [("soft", "Soft"), ("normal", "Normal"), ("firm", "Firm")], UserDefaults.standard.string(forKey: "orbit-pencil-pressure") ?? "normal", { v in UserDefaults.standard.set(v, forKey: "orbit-pencil-pressure") }),
            .toggle("Scratch to erase", "Scribble over ink with a pen to erase it", UserDefaults.standard.object(forKey: "orbit-scratch-erase") as? Bool ?? true, { v in UserDefaults.standard.set(v, forKey: "orbit-scratch-erase") }),
        ]
        let paper: [Row] = [
            .menu("Paper colour", "For new boards", opts("paperColors"), s("paperColor", "white"), { [weak self] v in self?.set(["paperColor": v]) }),
            .menu("Paper pattern", nil, opts("paperPatterns"), s("paperPattern", "blank"), { [weak self] v in self?.set(["paperPattern": v]) }),
        ]
        let toolbarPlace: [Row] = [
            .segment("Toolbar position", "On this \(OrbitDevice.name). You can also drag the toolbar's grip to any side.", [("top", "Top"), ("bottom", "Bottom"), ("left", "Left"), ("right", "Right")], s("toolbarSide", "top"), { [weak self] v in self?.set(["toolbarSide": v]) })
        ]

        let used = ByteCountFormatter.string(fromByteCount: Int64(st.storage), countStyle: .file)
        let themeName: String = {
            if style == "paper" {
                let k: String = s("paperPalette", "")
                return "Paper" + (st.option("paper").first { $0["k"] as? String == k }.flatMap { $0["label"] as? String }.map { " · " + $0 } ?? "")
            }
            return style.prefix(1).uppercased() + style.dropFirst()
        }()
        let mode = ["light": "Light", "dark": "Dark"][s("theme", "system") as String] ?? "System"
        let store = storageRows()
        let account = st.account
        let signedIn = !account.str("email").isEmpty
        let backups = OrbitBackup.slots.filter { OrbitBackup.isOn($0.id) }.count
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let petCount = s("pets", [String]()).count
        let petStatus = petCount == 0 ? "None out" : "\(petCount) out"
        let hands = ShellHandwriting.list
        let handStatus: String = hands.isEmpty ? "Not made yet" : hands.count == 1 ? hands[0].str("name") : "\(hands.count) handwritings"
        var backupStatus = backups == 0 ? "No backup folder" : "On"
        if backups > 0, let d = OrbitBackup.last { backupStatus = "Backed up " + RelativeDateTimeFormatter().localizedString(for: d, relativeTo: Date()) }
        let paperNow: String = s("paperPattern", "blank")
        let paperStatus = opts("paperPatterns").first { $0.0 == paperNow }?.1 ?? ""
        let penStatus = penNames[OrbitDevice.inputMode(s("inputMode", "pencil-write-finger-nav"))] ?? ""
        let versionText = version.isEmpty ? "" : "Version \(version) (\(build))"
        let calm = [Row.toggle("Reduce transparency", "Solid panels instead of frosted glass", s("reduceTransparency", false), { [weak self] v in self?.set(["reduceTransparency": v]) }),
                    Row.toggle("Reduce motion", "Pages and panels fade instead of moving. Also follows your \(OrbitDevice.name)'s setting", s("reduceMotion", false), { [weak self] v in self?.set(["reduceMotion": v]) })]
        func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor { UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1) }

        let pAccount = Page(id: "account", title: signedIn ? "Account" : "Sign in", hint: "Notebooks, PDFs, ink, tasks and settings on every device you sign in to", symbol: "person.fill", tint: col(91, 110, 225),
             status: signedIn ? account.str("email") : "Sync with your other devices", groups: [Group(title: nil, rows: accountRows())])
        let pAppearance = Page(id: "appearance", title: "Theme & fonts", hint: "Your notes, notebooks and paper don't change with the theme", symbol: "paintpalette.fill", tint: col(226, 98, 134), status: "\(themeName) · \(mode)", groups: [
            Group(title: "Theme", rows: look), Group(title: "Fonts", rows: fonts), Group(title: "Comfort", rows: calm),
        ])
        let pBars = Page(id: "bars", title: "Toolbar & bars", hint: "The notebook's toolbar, its tools and the bars' colours", symbol: "slider.horizontal.3", tint: col(84, 134, 178),
             status: "\(st.toolbar.strs("items").count) tools", groups: [
            Group(title: "Toolbar", rows: toolbarPlace), Group(title: "Ink colours", rows: colourRows(), footer: "Tap a colour to change it, hold for more."),
            Group(title: "Bar colours", rows: barColourRows(), footer: "Auto icons turn dark over light backgrounds and light over dark ones, so they always show."),
            Group(title: "Tools", rows: toolbarRows(), footer: "The arrows change the order. Hidden tools can come back any time."),
        ])
        let pMenu = Page(id: "menu", title: OrbitDevice.phone ? "Menu & icons" : "Sidebar & icons", hint: OrbitDevice.phone ? "What the menu shows, and Samut's icons" : "What the sidebar shows, and Samut's icons", symbol: "sidebar.left", tint: col(120, 124, 138),
             status: ShellSidebar.hidden.isEmpty ? "Everything shown" : "\(ShellSidebar.hidden.count) hidden", groups: [
            Group(title: "Icons", rows: [.link("App icons", "Swap any icon for Samut's icons, an emoji or your own picture", { [weak self] in self?.web("icons") })]),
            Group(title: OrbitDevice.phone ? "Show in the menu" : "Show in the sidebar", rows: sidebarRows(), footer: "Hidden sections stay one search away; Notebooks, Today and Settings always show."),
        ])
        let pPets = Page(id: "pets", title: "Pets", hint: "They wander around in every theme. Tap one, or drag it anywhere", symbol: "pawprint.fill", tint: col(214, 140, 70),
             status: petStatus, groups: [Group(title: nil, rows: [.view(petsHeight(), { [weak self] t in self?.petsGrid(t) ?? UIView() })])])
        let pPencil = Page(id: "pencil", title: OrbitDevice.phone ? "Writing" : "Pencil & touch", hint: OrbitDevice.phone ? "How your fingers behave on a page" : "How the Pencil and your fingers behave on a page", symbol: "pencil.tip", tint: col(236, 122, 60),
             status: penStatus, groups: [Group(title: "Touch", rows: touch), Group(title: OrbitDevice.phone ? "Ink" : "Pencil", rows: pencil)])
        let pReminders = Page(id: "reminders", title: "Reminders", hint: "A notification when a task is due", symbol: "bell.fill", tint: col(214, 140, 70),
             status: ShellTaskReminder.on ? "On" : "Off", groups: [Group(title: nil, rows: [
        .toggle("Remind me of tasks with a time", ShellTaskReminder.denied ? "Allow notifications for Samut in the \(OrbitDevice.name)'s Settings" : "At the time they're due. Not for exams", ShellTaskReminder.on, { [weak self] v in
            ShellTaskReminder.on = v
            ShellTaskReminder.schedule(OrbitShell.state.tasks, ask: v)
            if let s = self { s.apply(s.st) }
        }),
        ])])
        let pPaper = Page(id: "paper", title: "Paper & page", hint: "New pages, and what's around them", symbol: "doc.fill", tint: col(72, 158, 128),
             status: paperStatus, groups: [
            Group(title: "New pages", rows: paper), Group(title: "Around the pages", rows: [deskRow(dark: false), deskRow(dark: true)]),
        ])
        let pHandwriting = Page(id: "handwriting", title: "My handwriting", hint: "Type, and it comes out in your hand: Text tool › My handwriting", symbol: "signature", tint: col(140, 98, 206),
             status: handStatus,
             groups: [Group(title: nil, rows: ShellHandwriting.settingsRows(root), footer: "It syncs and is backed up with your notes.")])
        let pKeep = Page(id: "keep", title: "Sync & backup", hint: "Your notes on your other devices, and safe copies of them", symbol: "arrow.triangle.2.circlepath", tint: col(62, 146, 204),
             status: keepStatus.short, groups: keepGroups(backupStatus))
        let pStorage = Page(id: "storage", title: "Backup", hint: "Copies on this \(OrbitDevice.name) and in your cloud folders", symbol: "externaldrive.fill", tint: col(62, 146, 204),
             status: backupStatus, groups: [
            Group(title: "Automatic backup", rows: store.backup, footer: "A copy of every notebook is kept on this \(OrbitDevice.name) (Files → On My \(OrbitDevice.name) → Samut → Orbit Backups), and in any cloud folder you turn on."),
            Group(title: "Everything in one file", rows: [
        .button("Back up everything", "One .zip with all records plus your PDFs and pictures", "Back up", false, { [weak self] in self?.backup() }),
        .button("Restore from backup", "Replaces all data on this \(OrbitDevice.name)", "Restore…", false, { [weak self] in self?.restore() }),
            ]),
            Group(title: "Bring files in", rows: store.bring),
        ], parent: "keep")
        if pageId == "lookup" { DispatchQueue.main.async { OfflineWiki.ask() } }
        let packs = WikiPack.all.filter { OfflineWiki.has($0.id) }.count
        let loading = PackLoader.shared.going.count
        let pLookUp = Page(id: "lookup", title: "Look Up offline", hint: "Look up and translate words without internet", symbol: "character.book.closed.fill", tint: col(72, 158, 128),
             status: loading > 0 ? "Downloading…" : packs > 1 ? "\(packs) Wikipedias on this \(OrbitDevice.name)" : "Medicine is on this \(OrbitDevice.name)", groups: [
            Group(title: "Translate", rows: [translateRow()], footer: "By your \(OrbitDevice.name)'s own translator. With internet, Samut uses Google Translate."),
            Group(title: "Wikipedia", rows: WikiPack.all.filter(OfflineLookUpUI.shown).map { p in
                if p.inside { return Row.info(p.name, "Comes with Samut") }
                let w = OfflineLookUpUI.words(p)
                return Row.button(p.name, w.sub, w.button, w.remove, { [weak self] in self?.packTap(p) })
            }, footer: "Medicine & pharmacy has 72,000 English articles about drugs, diseases and anatomy. The first paragraphs of each article, without pictures. Text from Wikipedia, CC BY-SA 4.0."),
            Group(title: "Dictionary", rows: [.info("Your \(OrbitDevice.name)'s dictionaries", "Used by itself")], footer: "Without internet, Samut opens your \(OrbitDevice.name)'s own Look Up when nothing above has the word. Add languages in the \(OrbitDevice.name)'s Settings › General › Dictionary."),
        ])
        let pCalendars = Page(id: "calendars", title: "Calendars", hint: "Your \(OrbitDevice.name)'s calendars in the Planner and Today, where you can add and change events", symbol: "calendar", tint: col(214, 78, 78),
             status: st.calendars.bool("connected") ? "Connected" : "Off", groups: [Group(title: nil, rows: calendarRows())])
        let pData = Page(id: "data", title: "Privacy & data", hint: "What's stored, what's sent, and what's deleted", symbol: "lock.fill", tint: col(96, 104, 120), status: "\(used) used", groups: [
            Group(title: "On this \(OrbitDevice.name)", rows: [
        .info("Storage", "\(used) used"),
        .info("Time zone", st.timeZone),
        .link("Recycle Bin", "Deleted notebooks, tasks and boards", { [weak self] in self?.root?.go("/trash") }),
            ]),
            Group(title: "Crash reports", rows: [
        .toggle("Send crash reports automatically", "What went wrong and on which screen — never your notes", OrbitTrail.autoSend, { v in OrbitTrail.autoSend = v }),
        .link("See what was sent", OrbitTrail.lastSent == nil ? "Nothing sent yet" : nil, { [weak self] in self?.showReport(OrbitTrail.lastSent ?? "Nothing has been sent.") }),
        .link("Copy last report", OrbitTrail.lastReport == nil ? "No report yet" : nil, { [weak self] in
                    guard let r = OrbitTrail.lastReport, let v = self else { return }
                    UIPasteboard.general.string = r
                    ShellToast.show(in: v, "Report copied")
        }),
            ]),
            Group(title: "Danger zone", rows: [
        .button("Delete all data", "Removes everything from this \(OrbitDevice.name). This can’t be undone.", "Delete…", true, { [weak self] in self?.deleteAll() }),
            ]),
        ])
        let pAbout = Page(id: "about", title: "About & help", hint: "Walkthrough, tips and this version", symbol: "sparkles", tint: col(196, 160, 60), status: versionText, groups: [
            Group(title: nil, rows: (SamutPlan.visible ? [Row.link("Your plan", SamutPlan.name, { [weak self] in if let r = self?.root { SamutPlans.show(from: r) } })] : []) + [
        .link("What's new", "The latest changes, in a minute", { [weak self] in if let r = self?.root { OrbitNews.show(from: r) } }),
        .link("Walkthrough", "Samut shows you round: you tap the real buttons", { [weak self] in if let r = self?.root { SamutWalk.list(from: r) } }),
        .link("Full list", "Everything Samut can do, chapter by chapter, with search", { [weak self] in if let r = self?.root { SamutGuide.show(from: r) } }),
        .link("Quick tips", "The gestures you can't see, in a minute", { [weak self] in if let v = self { OrbitTour.show(in: v) } }),
        .link("Help and contact", "Answers, and our email", { UIApplication.shared.open(URL(string: "https://orbit-app-pb-e2c0.vercel.app/samut/#help")!) }),
        .link("Privacy", "What Samut keeps, and where", { UIApplication.shared.open(SamutPlans.privacy) }),
        .link("Terms", "The rules, in plain words", { UIApplication.shared.open(SamutPlans.terms) }),
        .info("Name", "SamutNotes & Study Planner"),
        .info("Version", version.isEmpty ? "Samut for \(OrbitDevice.name)" : "\(version) (\(build))"),
            ]),
        ])
        pages = [
            (nil, [pAccount]),
            ("Look", [pAppearance, pBars, pMenu, pPets]),
            ("Notes", [pPencil, pPaper, pHandwriting]),
            ("Library", [pKeep, pStorage, pLookUp, pCalendars, pReminders, pData]),
            ("Samut", [pAbout]),
        ]
    }

    /// Thai ↔ English on the iPad: iPadOS downloads the languages itself
    private func translateRow() -> Row {
        if translateState == nil {
            translateState = .no
            OfflineTranslate.state { [weak self] s in
                guard let self = self else { return }
                self.translateState = s
                if s != .no, self.window != nil { self.apply(self.st) }
            }
        }
        switch translateState ?? .no {
        case .ready: return .info("Thai ↔ English", "On this \(OrbitDevice.name)")
        case .canDownload: return .button("Thai ↔ English", "Your \(OrbitDevice.name) asks once, then downloads both languages", "Download", false, { [weak self] in
            guard let self = self, let host = self.window?.rootViewController else { return }
            OfflineTranslate.download(in: host) { [weak self] in
                guard let self = self else { return }
                self.translateState = nil
                self.apply(self.st)
            }
        })
        case .no: return .info("Thai ↔ English", "Needs iPadOS 18 or later")
        }
    }

    private func packTap(_ p: WikiPack) {
        guard OfflineWiki.has(p.id), PackLoader.shared.going[p.id] == nil else { OfflineLookUpUI.tap(p); return }
        let a = UIAlertController(title: "Remove \(p.name)?", message: "It frees \(OfflineWiki.mb(p)) MB. You can download it again.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Remove", style: .destructive) { _ in OfflineLookUpUI.tap(p) })
        root?.present(a)
    }

    /// Around the pages, one row per theme: a few colours, or any colour
    private func deskRow(dark: Bool) -> Row {
        let cur = EditorViewController.desk(dark: dark).uppercased()
        var opts = dark ? EditorViewController.deskPresetsDark : EditorViewController.deskPresetsLight
        if !opts.contains(where: { $0.0 == cur }) { opts.append((cur, "Custom \(cur)")) }
        opts.append(("custom", "Custom colour…"))
        return .menu(dark ? "Around the pages · dark theme" : "Around the pages · light theme",
                     dark ? "Behind the pages while Samut is dark" : "Behind the pages while Samut is light", opts, cur, { [weak self] v in
            guard v == "custom" else { EditorViewController.setDesk(v, dark: dark); return }
            let picker = UIColorPickerViewController()
            picker.selectedColor = shellColor(EditorViewController.desk(dark: dark))
            picker.supportsAlpha = false
            picker.title = dark ? "Around the pages · dark theme" : "Around the pages · light theme"
            let d = DeskColourDelegate(dark: dark)
            self?.deskDelegate = d
            picker.delegate = d
            self?.present(picker)
        })
    }
    private var deskDelegate: DeskColourDelegate?

    private func showReport(_ text: String) {
        let c = UIViewController()
        c.title = "Last crash report"
        let tv = UITextView()
        tv.text = text
        tv.isEditable = false
        tv.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        c.view = tv
        c.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak c] _ in c?.dismiss(animated: true) })
        let nav = UINavigationController(rootViewController: c)
        nav.modalPresentationStyle = .formSheet
        present(nav)
    }

    private func accountRows() -> [Row] {
        let a = st.account
        let email = a.str("email")
        guard !email.isEmpty else {
            return [.link("Sign in", "Sign in to sync with your other devices", { OrbitShell.command("signInNow") })]
        }
        let state = a.str("state")
        let last = a.num("lastSync")
        var status: String
        switch state {
        case "syncing": status = "Syncing…"
        case "offline": status = "Offline · changes wait on this \(OrbitDevice.name)"
        case "error": status = "Couldn't sync: \(a.str("error"))"
        default:
            if last > 0 {
                let f = RelativeDateTimeFormatter()
                f.unitsStyle = .full
                status = "Up to date · synced \(f.localizedString(for: Date(timeIntervalSince1970: last / 1000), relativeTo: Date()))"
            } else { status = "Up to date" }
        }
        if a.num("pending") > 0 { status += " · \(Int(a.num("pending"))) waiting" }
        var rows: [Row] = [
            .info("Signed in as", email),
            .button("Sync", status, "Sync now", false, { OrbitShell.command("syncNow") }),
            .button("Sign out", "Your notebooks stay on this \(OrbitDevice.name)", "Sign out", true, { [weak self] in
                let al = UIAlertController(title: "Sign out of \(email)?", message: "Your notebooks stay on this iPad; they stop syncing until you sign in again.", preferredStyle: .alert)
                al.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                al.addAction(UIAlertAction(title: "Sign out", style: .destructive) { _ in OrbitShell.command("signOut") })
                self?.root?.present(al)
            }),
        ]
        if a.bool("admin") { rows.append(.link("Access requests", "People asking to join", { [weak self] in self?.web("account") })) }
        guard a.bool("canDelete") else { return rows }
        return rows + [.link("Delete my account…", "Everything in Samut’s cloud goes; this \(OrbitDevice.name) keeps its notes", { [weak self] in self?.deleteAccount(email) })]
    }

    // MARK: where your notes are kept (features/sync/folderSync.ts says how far it is)

    private var keep: [String: Any] { st.raw["keep"] as? [String: Any] ?? [:] }
    private var keepSlot: OrbitBackup.Slot? {
        let on = keep.strs("on")
        return OrbitBackup.slots.first { on.contains($0.id) }
    }

    /// how it stands, in plain words: for the list on the left, and the card on top of the page
    private var keepStatus: (short: String, title: String, long: String, symbol: String, good: Bool) {
        func ago(_ ms: Double) -> String {
            let past = Date().timeIntervalSince1970 - ms / 1000
            if past < 90 { return "just now" }
            return RelativeDateTimeFormatter().localizedString(for: Date(timeIntervalSince1970: ms / 1000), relativeTo: Date())
        }
        guard let slot = keepSlot else {
            let a = st.account
            guard !a.str("email").isEmpty else {
                return ("Only on this \(OrbitDevice.name)", "Only on this \(OrbitDevice.name)", "Choose iCloud below to have your notes on your other iPads too.", "ipad", true)
            }
            switch a.str("state") {
            case "syncing": return ("Syncing…", "Syncing…", "With your Samut account. You can go on working.", "arrow.triangle.2.circlepath", true)
            case "offline": return ("Offline", "Waiting for the internet", "Your changes are safe on this \(OrbitDevice.name) and go up when you're online.", "wifi.slash", false)
            case "error": return ("Couldn't sync", "Couldn't sync", a.str("error") + " Your notes are safe on this \(OrbitDevice.name).", "exclamationmark.icloud", false)
            default: break
            }
            if a.num("noRoom") > 0 { return ("Samut cloud is full", "Samut cloud is full", "New files stay on this \(OrbitDevice.name), where they're safe. Free some space, or choose your own storage below.", "exclamationmark.icloud", false) }
            let left = Int(a.num("pending"))
            if left > 0 { return ("\(left) left", "\(left) change\(left == 1 ? "" : "s") left to go up", "With your Samut account. It goes on by itself.", "arrow.up.circle", true) }
            if a.bool("noCloud") { return ("Notebooks on this \(OrbitDevice.name) only", "Notebooks are only on this \(OrbitDevice.name)", "Tasks, planner and cards are in your Samut account. Choose iCloud below for your notebooks.", "ipad", true) }
            let last = a.num("lastSync")
            return ("Everything is synced", "Everything is synced", "On this \(OrbitDevice.name) and in your Samut account" + (last > 0 ? " · \(ago(last))" : ""), "checkmark.icloud.fill", true)
        }
        let place = slot.id == "icloud" ? "iCloud" : slot.id == "other" ? "your folder" : slot.name
        let out = Int(keep.num("out")), into = Int(keep.num("in"))
        switch keep.str("problem") {
        case "full": return ("\(place) is full", "\(place) is full", "New notes wait on this \(OrbitDevice.name), where they're safe. Free some space there, and Samut goes on by itself.", "exclamationmark.icloud", false)
        case "folder": return ("Can’t reach \(place)", "Can’t reach \(place)", "Your notes are safe on this \(OrbitDevice.name) and go when it can be reached. If this stays, choose \(place) again below.", "exclamationmark.icloud", false)
        default: break
        }
        if keep.str("phase") == "working" {
            let n = Int(keep.num("total"))
            return ("Syncing…", "Syncing…", n > 0 ? "\(Int(keep.num("done"))) of \(n) notebooks. You can go on working." : "You can go on working.", "arrow.triangle.2.circlepath", true)
        }
        let up = Int(keep.num("up"))
        if out > 0 || into > 0 {
            var words: [String] = []
            if out > 0 { words.append("\(out) to go to \(place)") }
            if into > 0 { words.append("\(into) to come to this \(OrbitDevice.name)") }
            return ("\(out + into) left", "\(out + into) left to sync", words.joined(separator: " · ") + ". It goes on by itself.", "arrow.triangle.2.circlepath", true)
        }
        // (everything is in the folder: only the cloud's own upload is left, and that goes by itself)
        if up > 0 { return ("Uploading…", "Uploading to \(place)", "\(up) file\(up == 1 ? "" : "s") left. It goes on by itself while you're online.", "arrow.up.circle", true) }
        let at = keep.num("at")
        return ("Everything is synced", "Everything is synced", "Notebooks in \(place)" + (st.account.str("email").isEmpty ? "" : ", the rest in your Samut account") + (at > 0 ? " · \(ago(at))" : ""), "checkmark.icloud.fill", true)
    }

    /// the card on top of Sync & backup: how it stands, and Sync now
    private func keepCard(_ t: ShellTheme) -> UIView {
        let k = keepStatus
        let v = UIView()
        v.accessibilityIdentifier = "sync-card"
        let tint: UIColor = !k.good ? .systemOrange : k.symbol == "checkmark.icloud.fill" ? .systemGreen : t.accentText
        let circle = UIView()
        circle.backgroundColor = tint.withAlphaComponent(0.14)
        circle.layer.cornerRadius = 23
        let iv = UIImageView(image: UIImage(systemName: k.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)))
        iv.tintColor = tint
        iv.contentMode = .center
        circle.addSubview(iv)
        let a = UILabel()
        a.text = k.title
        a.font = t.font(18, .semibold)
        a.textColor = t.text
        a.adjustsFontSizeToFitWidth = true
        a.minimumScaleFactor = 0.8
        let b = UILabel()
        b.text = k.long
        b.font = t.font(13)
        b.textColor = t.text2
        b.numberOfLines = 3
        let words = UIStackView(arrangedSubviews: [a, b])
        words.axis = .vertical
        words.spacing = 3
        for x in [circle, iv, words] as [UIView] { x.translatesAutoresizingMaskIntoConstraints = false }
        v.addSubview(circle)
        v.addSubview(words)
        var end = words.trailingAnchor.constraint(equalTo: v.trailingAnchor)
        let slot = keepSlot
        if slot != nil || !st.account.str("email").isEmpty {
            var bc = UIButton.Configuration.gray()
            bc.title = "Sync now"
            bc.baseForegroundColor = t.accentText
            bc.baseBackgroundColor = t.hover
            bc.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = t.font(14, .semibold); return a }
            let go = UIButton(configuration: bc)
            go.accessibilityIdentifier = "sync-now"
            go.translatesAutoresizingMaskIntoConstraints = false
            go.setContentCompressionResistancePriority(.required, for: .horizontal)
            go.setContentHuggingPriority(.required, for: .horizontal)
            go.addAction(UIAction { _ in
                if slot != nil { OrbitShell.command("keepCheck") }
                OrbitShell.command("syncNow")
            }, for: .touchUpInside)
            v.addSubview(go)
            NSLayoutConstraint.activate([go.trailingAnchor.constraint(equalTo: v.trailingAnchor), go.centerYAnchor.constraint(equalTo: v.centerYAnchor)])
            end = words.trailingAnchor.constraint(equalTo: go.leadingAnchor, constant: -10)
        }
        NSLayoutConstraint.activate([
            circle.leadingAnchor.constraint(equalTo: v.leadingAnchor), circle.centerYAnchor.constraint(equalTo: v.centerYAnchor),
            circle.widthAnchor.constraint(equalToConstant: 46), circle.heightAnchor.constraint(equalToConstant: 46),
            iv.centerXAnchor.constraint(equalTo: circle.centerXAnchor), iv.centerYAnchor.constraint(equalTo: circle.centerYAnchor),
            words.leadingAnchor.constraint(equalTo: circle.trailingAnchor, constant: 13), words.centerYAnchor.constraint(equalTo: v.centerYAnchor), end,
        ])
        return v
    }

    /// "0.9 GB of 20 GB used", and a bar: orange from 80 %
    private func spaceBar(_ t: ShellTheme) -> UIView {
        let used = st.account.num("used"), cap = max(1, st.account.num("cap"))
        let part = min(1, max(0, used / cap))
        func gb(_ n: Double) -> String {
            let g = n / 1_073_741_824
            return g >= 10 || g == g.rounded() ? "\(Int(g.rounded())) GB" : g < 0.1 ? "\(Int((n / 1_048_576).rounded(.up))) MB" : String(format: "%.1f GB", g)
        }
        let v = UIView()
        v.isAccessibilityElement = true
        v.accessibilityIdentifier = "cloud-space"
        let words = UILabel()
        words.text = "Samut cloud: \(gb(used)) of \(gb(cap)) used" + (part >= 1 ? " · full" : part >= 0.8 ? " · almost full" : "")
        words.font = t.font(14, .medium)
        words.textColor = t.text
        words.adjustsFontSizeToFitWidth = true
        words.minimumScaleFactor = 0.8
        v.accessibilityLabel = words.text
        let bar = UIProgressView(progressViewStyle: .bar)
        bar.progress = Float(used > 0 ? max(0.01, part) : 0)
        bar.progressTintColor = part >= 0.8 ? .systemOrange : t.accentText
        bar.trackTintColor = t.hover
        bar.layer.cornerRadius = 4
        bar.clipsToBounds = true
        for x in [words, bar] as [UIView] { x.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(x) }
        NSLayoutConstraint.activate([
            words.leadingAnchor.constraint(equalTo: v.leadingAnchor), words.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            words.bottomAnchor.constraint(equalTo: v.centerYAnchor, constant: 1),
            bar.leadingAnchor.constraint(equalTo: v.leadingAnchor), bar.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            bar.topAnchor.constraint(equalTo: v.centerYAnchor, constant: 9), bar.heightAnchor.constraint(equalToConstant: 8),
        ])
        return v
    }

    private func keepGroups(_ backup: String) -> [Group] {
        var out: [Group] = [Group(title: nil, rows: [.view(96, { [weak self] t in self?.keepCard(t) ?? UIView() })])]
        // (notebooks in Samut's cloud: how much of its room they take)
        if keepSlot == nil, !st.account.str("email").isEmpty, st.account.num("cap") > 0 { out[0].rows.append(.view(66, { [weak self] t in self?.spaceBar(t) ?? UIView() })) }
        let slot = keepSlot
        let signedIn = !st.account.str("email").isEmpty
        var rows: [Row] = []
        for (id, symbol, words) in [("icloud", "icloud", "Best for your iPads. Your own storage"), ("gdrive", "externaldrive.connected.to.line.below", "Its app must be on this \(OrbitDevice.name)"),
                                    ("onedrive", "cloud", "Its app must be on this \(OrbitDevice.name)"), ("other", "folder", "A USB drive, or another place in Files")]
            where !["gdrive", "onedrive"].contains(id) || slot?.id == id || OrbitBackup.offered.contains(where: { $0.id == id }) {
            let on = slot?.id == id
            let name = id == "icloud" ? "iCloud" : id == "other" ? "Another folder" : OrbitBackup.slots.first { $0.id == id }?.name ?? id
            rows.append(.choice(name, on ? "In " + (OrbitSyncFolder.folderName(id) ?? (id == "icloud" ? "your iCloud Drive" : "your folder")) : words, symbol, on, { [weak self] in if !on { self?.keepChoose(id) } }))
        }
        // (from before there was one list: Dropbox had a line of its own)
        if slot?.id == "dropbox" { rows.append(.choice("Dropbox", "In " + (OrbitSyncFolder.folderName("dropbox") ?? "your folder"), "shippingbox", true, {})) }
        // two separate things: where notebooks are kept, and what goes with the account
        let noCloud = st.account.bool("noCloud")
        if signedIn {
            rows.append(.choice("Samut cloud", noCloud ? "Comes with Monthly, Yearly or the cloud add-on" : "Also for the website", "books.vertical", slot == nil && !noCloud, { [weak self] in
                guard let self = self else { return }
                if noCloud { if SamutPlan.visible { SamutPlan.show(.cloud) } } else if slot != nil { self.keepNone() }
            }))
        }
        if !signedIn || noCloud {
            rows.append(.choice("Only this \(OrbitDevice.name)", "No syncing", "ipad", slot == nil, { [weak self] in if slot != nil { self?.keepNone() } }))
        }
        out.append(Group(title: "Notebooks are kept in", rows: rows, footer: "Notebooks are always saved on this \(OrbitDevice.name) first, also without internet. Choose the same place on your other \(OrbitDevice.name)."))
        var small: [Row] = signedIn
            ? [.choice("Samut account", "Syncing by itself · " + st.account.str("email"), "person.crop.circle", true, {})]
            : [.button("Samut account", "Only on this \(OrbitDevice.name) now. Sign in to have them everywhere", "Sign in", false, { OrbitShell.command("signInNow") })]
        if signedIn, let s = slot, !noCloud {
            // (only once everything is safely in the folder can the second copy stop)
            let sure = keep.str("phase") == "done", cloud = keep["cloud"] as? Bool ?? true
            small.append(sure || !cloud
                ? .toggle("Notebooks in Samut cloud too", cloud ? "A second place, also for the website" : "Off: notebooks are only in \(s.name)", cloud, { [weak self] v in self?.keepCloud(v) })
                : .info("Notebooks", "On their way to \(s.name)"))
        }
        out.append(Group(title: "Tasks, planner, cards and focus history", rows: small, footer: signedIn && slot != nil ? "Both work at the same time: notebooks through \(slot!.name), the rest with your account." : nil))
        if let s = slot, s.id == "icloud", OrbitSyncFolder.home != nil, !OrbitSyncFolder.inHome {
            out.append(Group(title: nil, rows: [.button("Samut has its own place in iCloud now", "Nothing to pick on your next \(OrbitDevice.name). The old folder stays as it is", "Move", false, { [weak self] in self?.keepMove() })]))
        }
        let places = OrbitBackup.slots.filter { OrbitBackup.isOn($0.id) }.map { $0.id == "local" ? "This \(OrbitDevice.name)" : $0.name }
        out.append(Group(title: "Backup", rows: [
            .value("Copies are kept in", places.isEmpty ? "Off" : places.joined(separator: ", "), { [weak self] in self?.open("storage") }),
            .button("Back up now", backup, "Back up", false, { [weak self] in
                guard OrbitBackup.anyOn else { self?.root?.toast("Choose where copies are kept first"); return }
                OrbitShell.command("backupNow", ["all": true])
            }),
            .link("Bring a notebook back from a copy", "Pick it in “Orbit Backups”. It's added, nothing is replaced", { [weak self] in
                self?.root?.go("/documents")
                self?.root?.notebooks.importFiles()
            }),
        ], footer: "Syncing keeps your iPads the same, so something deleted goes everywhere. A backup is a separate copy, with older versions, that stays."))
        return out
    }

    private func keepChoose(_ slot: String) {
        let name = slot == "icloud" ? "iCloud" : slot == "other" ? "that folder" : OrbitBackup.slots.first { $0.id == slot }?.name ?? "that folder"
        let ready = OrbitSyncFolder.root(slot) != nil
        let was = keepSlot
        if ready, was == nil { OrbitShell.command("keepIn", ["slot": slot, "on": true]); return }
        var words: [String] = []
        if let w = was { words.append("Your notes stay on this \(OrbitDevice.name) and in \(w.name). From now on they sync with \(name).") }
        if !ready {
            words.append(slot == "icloud" ? "In the next window, tap iCloud Drive on the left, then Open at the top." : "In the next window, go to the folder you want, then tap Open.")
            words.append("Samut makes its own folder there. On your other \(OrbitDevice.name), choose the same place.")
        }
        let a = UIAlertController(title: "Sync with \(name)?", message: words.joined(separator: "\n\n"), preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Continue", style: .default) { _ in OrbitShell.command("keepIn", ["slot": slot, "on": true]) })
        root?.present(a)
    }

    private func keepNone() {
        guard let s = keepSlot else { return }
        let account = !st.account.str("email").isEmpty
        let a = UIAlertController(title: "Stop syncing with \(s.name)?", message: "Your notes stay on this \(OrbitDevice.name), and what is in \(s.name) stays there." + (account ? " Notebooks go with your Samut account again." : " New notes are on this \(OrbitDevice.name) only."), preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Stop", style: .default) { _ in OrbitShell.command("keepIn", ["slot": s.id, "on": false]) })
        root?.present(a)
    }

    private func keepMove() {
        let a = UIAlertController(title: "Move to Samut’s own place in iCloud?", message: "All your notes are copied to iCloud Drive › Samut. The old folder stays as it is. Do the same on your other iPads, so they go on sharing.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Move", style: .default) { _ in OrbitShell.command("keepIn", ["slot": "icloud", "on": true, "home": true]) })
        root?.present(a)
    }

    private func keepCloud(_ on: Bool) {
        if on { OrbitShell.command("keepCloud", ["on": true]); return }
        let a = UIAlertController(title: "Keep notebooks out of Samut’s cloud?", message: "They go on through \(keepSlot?.name ?? "your folder"). A device that doesn’t use that folder (the website, or an iPad that isn’t in it) stops getting new notes. Nothing is deleted.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in guard let self = self else { return }; self.apply(self.st) })
        a.addAction(UIAlertAction(title: "Keep them out", style: .default) { _ in OrbitShell.command("keepCloud", ["on": false]) })
        root?.present(a)
    }

    private func deleteAccount(_ email: String) {
        let a = UIAlertController(title: "Delete your Samut account?", message: "Everything in Samut’s cloud for \(email) is deleted for good: notebooks, files, tasks and the account itself. What is on this \(OrbitDevice.name) stays here. Other devices stop syncing.\n\nA subscription is stopped with Apple, not here: Settings › your name › Subscriptions. If you signed in with Apple, also remove Samut in Settings › your name › Sign in with Apple.\n\nType DELETE to confirm.", preferredStyle: .alert)
        a.addTextField { f in f.placeholder = "DELETE"; f.autocapitalizationType = .allCharacters }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Delete account", style: .destructive) { [weak a] _ in
            if a?.textFields?.first?.text == "DELETE" { OrbitShell.command("deleteAccount") }
        })
        root?.present(a)
    }

    /// Storage: backup folders (iCloud Drive, Google Drive, OneDrive, any folder), Back up now, Import from
    private func storageRows() -> (backup: [Row], bring: [Row]) {
        var rows: [Row] = [], bring: [Row] = []
        for slot in OrbitBackup.offered {
            let has = OrbitBackup.place(slot.id) != nil
            let sub = has ? (OrbitBackup.folderName(slot.id) ?? "Folder chosen") : "Off · turn on to choose a folder"
            rows.append(.toggle(slot.id == "local" ? "Save copies on this \(OrbitDevice.name)" : "Back up to \(slot.name)", sub, OrbitBackup.isOn(slot.id), { [weak self] on in
                guard let self = self else { return }
                if on && !has, let host = self.root?.host {
                    OrbitBackup.pickFolder(slot.id, from: host) { ok in
                        DispatchQueue.main.async {
                            if ok { OrbitShell.command("backupNow") }
                            self.apply(self.st)
                        }
                    }
                } else {
                    OrbitBackup.setOn(slot.id, on)
                    if on { OrbitShell.command("backupNow") }
                    self.apply(self.st)
                }
            }))
        }
        let lastText: String = {
            guard let d = OrbitBackup.last else { return "Not backed up yet" }
            let f = RelativeDateTimeFormatter()
            return "Last backup " + f.localizedString(for: d, relativeTo: Date())
        }()
        rows.append(.menu("How often", "Notebooks that changed since their last backup", [("close", "When a notebook closes"), ("day", "Once a day"), ("week", "Once a week")], st.backupPlan, { v in
            OrbitShell.command("setBackupPlan", ["every": v])
        }))
        rows.append(.menu("Older copies kept", "Per notebook, in the backup folder's Versions", [("5", "5"), ("10", "10"), ("20", "20"), ("30", "30")], "\(OrbitBackup.keep)", { [weak self] v in
            OrbitBackup.keep = Int(v) ?? 10
            if let s = self { s.apply(s.st) }
        }))
        rows.append(.button("Back up now", lastText, "Back up now", false, { [weak self] in
            guard OrbitBackup.anyOn else { self?.root?.toast("Turn on a backup folder first"); return }
            OrbitShell.command("backupNow", ["all": true])
        }))
        rows.append(.button("Change a backup folder", nil, "Change…", false, { [weak self] in
            guard let self = self, let host = self.root?.host else { return }
            let a = UIAlertController(title: "Change which folder?", message: nil, preferredStyle: .actionSheet)
            for slot in OrbitBackup.offered where slot.id != "local" { a.addAction(UIAlertAction(title: slot.name, style: .default) { _ in OrbitBackup.pickFolder(slot.id, from: host) { _ in DispatchQueue.main.async { self.apply(self.st) } } }) }
            a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            a.popoverPresentationController?.sourceView = self
            a.popoverPresentationController?.sourceRect = CGRect(x: self.bounds.midX, y: self.bounds.midY, width: 1, height: 1)
            host.present(a, animated: true)
        }))
        bring.append(.button("Import from iCloud Drive, Google Drive, OneDrive or Dropbox", "PDFs, Word, PowerPoint, pictures, Samut and Goodnotes files", "Import…", false, { [weak self] in
            self?.root?.go("/documents")
            self?.root?.notebooks.importFiles()
        }))
        return (rows, bring)
    }

    private func calendarRows() -> [Row] {
        let c = st.calendars
        let connected = c.bool("connected")
        var rows: [Row] = [.toggle("Show \(OrbitDevice.name) calendars", c.str("access") == "denied" ? "Allow Samut in the \(OrbitDevice.name)'s Settings › Privacy › Calendars" : "In the Planner and Today", connected, { v in OrbitShell.command(v ? "calConnect" : "calDisconnect") })]
        guard connected else { return rows }
        let list = c["list"] as? [[String: Any]] ?? []
        let accounts = c.strs("accounts")
        var seen: [String] = []
        for x in list where !seen.contains(x.str("account")) { seen.append(x.str("account")) }
        for acc in seen {
            rows.append(.toggle(acc, "Account", accounts.contains(acc), { v in OrbitShell.command("calAccount", ["account": acc, "shown": v]) }))
            if accounts.contains(acc) {
                for x in list where x.str("account") == acc {
                    rows.append(.toggle("    ● \(x.str("title"))", nil, x.bool("shown"), { v in OrbitShell.command("calShown", ["id": x.str("id"), "shown": v]) }))
                }
            }
        }
        return rows
    }

    private func sidebarRows() -> [Row] {
        var rows: [Row] = []
        for (_, items) in ShellSidebar.groups {
            for it in items where it.route != "/documents" && it.route != "/" {
                rows.append(.toggle(it.label, nil, !ShellSidebar.hidden.contains(it.route), { [weak self] v in
                    var h = ShellSidebar.hidden
                    if v { h.remove(it.route) } else { h.insert(it.route) }
                    ShellSidebar.hidden = h
                    self?.root?.sidebar.reset()
                    self?.root?.apply(OrbitShell.state)
                }))
            }
        }
        return rows
    }

    /// the editor bars' colours: backgrounds (Auto: see-through toolbar / the theme's top bar) and icons (Auto: dark
    /// over light, light over dark, so they always show)
    static let barBackgrounds: [(String, String)] = [("", "Auto"), ("theme", "Theme"), ("#ffffff", "White"), ("#f2efe9", "Cream"), ("#e6e8ec", "Mist"), ("#fde2ea", "Blush"), ("#dcefe3", "Mint"), ("#dde8f7", "Sky"), ("#2c2c2e", "Graphite"), ("#1f3a5f", "Navy"), ("#24493a", "Forest"), ("#4b2a4f", "Plum"), ("#7a2e4a", "Berry"), ("#000000", "Black")]
    static let barInks: [(String, String)] = [("", "Auto"), ("theme", "Theme"), ("#111111", "Black"), ("#ffffff", "White"), ("#5b5b66", "Grey"), ("#1f3a5f", "Navy"), ("#2563eb", "Blue"), ("#16a34a", "Green"), ("#e11d48", "Red"), ("#ff5fa2", "Pink"), ("#7c3aed", "Purple"), ("#b45309", "Amber")]

    /// the theme's own colours, offered first in each bar colour row (named, so they follow theme changes)
    static func themeColours(_ t: ShellTheme) -> [(String, String, UIColor)] {
        [("theme:accent", "Theme accent", t.accent), ("theme:accentText", "Theme accent text", t.accentText), ("theme:bg", "Theme background", t.bg),
         ("theme:panel", "Theme panel", t.panel), ("theme:text", "Theme text", t.text), ("theme:pDark", "Theme dark", t.pDark),
         ("theme:pMid", "Theme mid", t.pMid), ("theme:pLight", "Theme light", t.pLight), ("theme:pSand", "Theme sand", t.pSand)]
    }

    private func barColourRow(_ title: String, key: String, cur: String, colours: [(String, String)], _ t: ShellTheme) -> UIView {
        let l = UILabel()
        l.text = title
        l.font = t.font(15, .medium)
        l.textColor = t.text
        let dots = UIStackView()
        dots.spacing = 8
        dots.alignment = .center
        // Auto and Theme, then every colour of the theme, a gap, then fixed colours
        let themed = ShellSettings.themeColours(t)
        let all: [(String, String)] = Array(colours.prefix(2)) + themed.map { ($0.0, $0.1) } + [("|", "")] + Array(colours.dropFirst(2))
        for (hex, name) in all {
            if hex == "|" {
                let gap = UIView()
                gap.backgroundColor = t.separator
                gap.widthAnchor.constraint(equalToConstant: 1).isActive = true
                dots.addArrangedSubview(gap)
                continue
            }
            let b = UIButton(type: .custom)
            let tc = themed.first(where: { $0.0 == hex })?.2
            b.backgroundColor = hex.isEmpty ? UIColor(red: 0.3, green: 0.27, blue: 0.3, alpha: 1) : hex == "theme" ? t.accent : tc ?? shellColor(hex, .darkGray)
            b.layer.cornerRadius = 15
            b.layer.borderWidth = hex == cur ? 3 : 1
            b.layer.borderColor = (hex == cur ? t.accent : t.separator).cgColor
            if hex == "theme" {
                // the theme's own colour (follows the theme when it changes)
                b.setImage(UIImage(systemName: "paintpalette.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)), for: .normal)
                b.tintColor = .white
            } else if hex.isEmpty {
                b.setImage(UIImage(systemName: "sparkles", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)), for: .normal)
                b.tintColor = .white
            }
            b.widthAnchor.constraint(equalToConstant: 30).isActive = true
            b.heightAnchor.constraint(equalToConstant: 30).isActive = true
            b.accessibilityLabel = "\(title) \(name)"
            b.accessibilityTraits = hex == cur ? [.button, .selected] : .button
            b.addAction(UIAction { _ in OrbitShell.command("toolbarColor", ["key": key, "hex": hex]) }, for: .touchUpInside)
            dots.addArrangedSubview(b)
        }
        let sc = UIScrollView()
        sc.showsHorizontalScrollIndicator = false
        dots.translatesAutoresizingMaskIntoConstraints = false
        sc.addSubview(dots)
        NSLayoutConstraint.activate([dots.leadingAnchor.constraint(equalTo: sc.contentLayoutGuide.leadingAnchor), dots.trailingAnchor.constraint(equalTo: sc.contentLayoutGuide.trailingAnchor), dots.topAnchor.constraint(equalTo: sc.contentLayoutGuide.topAnchor), dots.bottomAnchor.constraint(equalTo: sc.contentLayoutGuide.bottomAnchor), dots.heightAnchor.constraint(equalTo: sc.frameLayoutGuide.heightAnchor)])
        sc.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let col = UIStackView(arrangedSubviews: [l, sc])
        col.axis = .vertical
        col.spacing = 8
        return col
    }

    private func colourRows() -> [Row] {
        let c = st.raw["toolColors"] as? [String: Any] ?? [:]
        return [("ink", "Pen colours"), ("highlighter", "Highlighter colours")].map { k, title in
            let colors = c[k] as? [String] ?? []
            return .view(92, { [weak self] t in self?.swatchRow(title, kind: k, colors: colors, t: t) ?? UIView() })
        }
    }

    private var picking: (kind: String, index: Int, colors: [String])?
    private lazy var pickerDelegate = ShellColourPick { [weak self] hex in
        guard let self = self, var p = self.picking else { return }
        if p.index < p.colors.count { p.colors[p.index] = hex } else { p.colors.append(hex) }
        self.picking = nil
        OrbitShell.command("toolColors", ["kind": p.kind, "colors": p.colors])
    }

    private func pick(_ kind: String, _ index: Int, _ colors: [String]) {
        picking = (kind, index, colors)
        let vc = UIColorPickerViewController()
        vc.supportsAlpha = false
        if index < colors.count { vc.selectedColor = shellColor(colors[index], .black) }
        vc.delegate = pickerDelegate
        root?.present(vc)
    }

    private func swatchRow(_ title: String, kind: String, colors: [String], t: ShellTheme) -> UIView {
        let l = UILabel()
        l.text = title
        l.font = t.font(15, .medium)
        l.textColor = t.text
        let reset = UIButton(type: .system)
        reset.setTitle("Reset", for: .normal)
        reset.titleLabel?.font = t.font(13, .medium)
        reset.tintColor = t.accentText
        reset.addAction(UIAction { _ in OrbitShell.command("toolColors", ["kind": kind, "reset": true]) }, for: .touchUpInside)
        let head = UIStackView(arrangedSubviews: [l, UIView(), reset])
        head.arrangedSubviews[1].setContentHuggingPriority(.init(1), for: .horizontal)
        let dots = UIStackView()
        dots.spacing = 8
        dots.alignment = .center
        for (i, hex) in colors.enumerated() {
            let b = UIButton(type: .custom)
            b.backgroundColor = shellColor(hex, .black)
            b.layer.cornerRadius = 15
            b.layer.borderWidth = 1
            b.layer.borderColor = t.separator.cgColor
            b.widthAnchor.constraint(equalToConstant: 30).isActive = true
            b.heightAnchor.constraint(equalToConstant: 30).isActive = true
            b.accessibilityLabel = "\(title) \(i + 1)"
            b.addAction(UIAction { [weak self] _ in self?.pick(kind, i, colors) }, for: .touchUpInside)
            b.addInteraction(UIContextMenuInteraction(delegate: ShellMenuDelegate.shared))
            ShellMenuDelegate.shared.menus[ObjectIdentifier(b)] = UIMenu(children: [
                UIAction(title: "Change colour", image: UIImage(systemName: "eyedropper")) { [weak self] _ in self?.pick(kind, i, colors) },
                UIAction(title: "Move left", image: UIImage(systemName: "arrow.left"), attributes: i == 0 ? .disabled : []) { _ in
                    var n = colors; n.swapAt(i, i - 1); OrbitShell.command("toolColors", ["kind": kind, "colors": n])
                },
                UIAction(title: "Remove", image: UIImage(systemName: "trash"), attributes: colors.count <= 1 ? [.disabled, .destructive] : .destructive) { _ in
                    var n = colors; n.remove(at: i); OrbitShell.command("toolColors", ["kind": kind, "colors": n])
                },
            ])
            dots.addArrangedSubview(b)
        }
        let add = UIButton(type: .system)
        add.setImage(UIImage(systemName: "plus.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        add.tintColor = t.text2
        add.accessibilityLabel = "Add a colour to \(title)"
        add.addAction(UIAction { [weak self] _ in self?.pick(kind, colors.count, colors) }, for: .touchUpInside)
        dots.addArrangedSubview(add)
        let sc = UIScrollView()
        sc.showsHorizontalScrollIndicator = false
        dots.translatesAutoresizingMaskIntoConstraints = false
        sc.addSubview(dots)
        NSLayoutConstraint.activate([dots.leadingAnchor.constraint(equalTo: sc.contentLayoutGuide.leadingAnchor), dots.trailingAnchor.constraint(equalTo: sc.contentLayoutGuide.trailingAnchor), dots.topAnchor.constraint(equalTo: sc.contentLayoutGuide.topAnchor), dots.bottomAnchor.constraint(equalTo: sc.contentLayoutGuide.bottomAnchor), dots.heightAnchor.constraint(equalTo: sc.frameLayoutGuide.heightAnchor)])
        sc.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let col = UIStackView(arrangedSubviews: [head, sc])
        col.axis = .vertical
        col.spacing = 8
        return col
    }

    private func toolbarRows() -> [Row] {
        let items = st.toolbar.strs("items")
        let all = st.toolbar["all"] as? [[String: Any]] ?? []
        let label = { (k: String) in all.first { $0.str("k") == k }?.str("label") ?? k }
        var rows: [Row] = []
        for (i, k) in items.enumerated() {
            rows.append(.view(48, { [weak self] t in self?.toolRow(label(k), on: true, t: t, up: i > 0 ? { var n = items; n.swapAt(i, i - 1); OrbitShell.command("toolbarItems", ["items": n]) } : nil, down: i < items.count - 1 ? { var n = items; n.swapAt(i, i + 1); OrbitShell.command("toolbarItems", ["items": n]) } : nil, toggle: { if items.count > 1 { OrbitShell.command("toolbarItems", ["items": items.filter { $0 != k }]) } }) ?? UIView() }))
        }
        for x in all where !items.contains(x.str("k")) {
            let k = x.str("k")
            rows.append(.view(48, { [weak self] t in self?.toolRow(x.str("label"), on: false, t: t, up: nil, down: nil, toggle: { OrbitShell.command("toolbarItems", ["items": items + [k]]) }) ?? UIView() }))
        }
        return rows
    }

    private func toolRow(_ title: String, on: Bool, t: ShellTheme, up: (() -> Void)?, down: (() -> Void)?, toggle: @escaping () -> Void) -> UIView {
        let l = UILabel()
        l.text = title
        l.font = t.font(15, .medium)
        l.textColor = on ? t.text : t.text2
        func arrow(_ sym: String, _ act: (() -> Void)?, _ name: String) -> UIButton {
            let b = UIButton(type: .system)
            b.setImage(UIImage(systemName: sym), for: .normal)
            b.tintColor = t.text2
            b.isEnabled = act != nil
            b.alpha = act == nil ? 0.3 : 1
            b.accessibilityLabel = "Move \(title) \(name)"
            if let a = act { b.addAction(UIAction { _ in a() }, for: .touchUpInside) }
            b.widthAnchor.constraint(equalToConstant: 36).isActive = true
            return b
        }
        let sw = UISwitch()
        sw.isOn = on
        sw.onTintColor = t.accent
        sw.accessibilityLabel = "Show \(title)"
        sw.addAction(UIAction { _ in toggle() }, for: .valueChanged)
        let views: [UIView] = on ? [l, UIView(), arrow("arrow.up", up, "up"), arrow("arrow.down", down, "down"), sw] : [l, UIView(), sw]
        let r = UIStackView(arrangedSubviews: views)
        r.spacing = 6
        r.alignment = .center
        views[1].setContentHuggingPriority(.init(1), for: .horizontal)
        return r
    }

    /// the sections that used to be web pages: native now
    private func web(_ section: String) {
        switch section {
        case "icons":
            root?.present(UINavigationController(rootViewController: ShellIconsController()))
        default:
            // Account: people with access (the admin) — signing in itself happens on Orbit's own sign-in screen
            root?.present(UINavigationController(rootViewController: ShellAccessController()))
        }
    }

    // MARK: table

    func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].rows.count }
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].title }
    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? { sections[section].footer }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let h = view as? UITableViewHeaderFooterView else { return }
        h.textLabel?.font = st.theme.font(13, .semibold)
        h.textLabel?.textColor = st.theme.text2
    }
    func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        (view as? UITableViewHeaderFooterView)?.textLabel?.textColor = st.theme.text3
    }

    func tableView(_ tableView: UITableView, heightForRowAt ip: IndexPath) -> CGFloat {
        if case .view(let h, _) = sections[ip.section].rows[ip.row] { return h }
        return UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let t = st.theme
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = t.paper ? (t.dark ? UIColor(white: 0.17, alpha: 1) : UIColor(white: 1, alpha: 0.7)) : t.panel
        cell.selectionStyle = .none
        var c = cell.defaultContentConfiguration()
        c.textProperties.font = t.font(15, .medium)
        c.textProperties.color = t.text
        c.secondaryTextProperties.font = t.font(12)
        c.secondaryTextProperties.color = t.text2
        // a narrow page: long choices as a menu (beside a row of them the words had room for one letter a line)
        var row = sections[ip.section].rows[ip.row]
        if narrow, case .segment(let a, let b, let o, let cur, let act) = row, o.count > 3 || (b?.count ?? 0) > 24 { row = .menu(a, b, o, cur, act) }
        switch row {
        case .toggle(let title, let hint, let on, let act):
            c.text = title
            c.secondaryText = hint
            let sw = UISwitch()
            sw.isOn = on
            sw.onTintColor = t.accent
            sw.accessibilityLabel = title
            sw.addAction(UIAction { [weak self, weak sw] _ in self?.holdUntil = Date(timeIntervalSinceNow: 0.3); act(sw?.isOn ?? on) }, for: .valueChanged)
            cell.accessoryView = sw
        case .segment(let title, let hint, let items, let cur, let act):
            c.text = title
            c.secondaryText = hint
            let sc = UISegmentedControl(items: items.map { $0.1 })
            sc.selectedSegmentIndex = items.firstIndex { $0.0 == cur } ?? 0
            sc.selectedSegmentTintColor = t.accent
            sc.setTitleTextAttributes([.foregroundColor: t.onAccent, .font: t.font(13, .semibold)], for: .selected)
            sc.setTitleTextAttributes([.foregroundColor: t.text, .font: t.font(13)], for: .normal)
            sc.accessibilityLabel = title
            sc.addAction(UIAction { [weak self, weak sc] _ in
                guard let sc = sc else { return }
                self?.holdUntil = Date(timeIntervalSinceNow: 0.3)
                act(items[sc.selectedSegmentIndex].0)
            }, for: .valueChanged)
            sc.sizeToFit()
            cell.accessoryView = sc
        case .menu(let title, let hint, let items, let cur, let act):
            c.text = title
            c.secondaryText = hint
            var bc = UIButton.Configuration.gray()
            bc.title = items.first { $0.0 == cur }?.1 ?? cur
            bc.image = UIImage(systemName: "chevron.up.chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11))
            bc.imagePlacement = .trailing
            bc.imagePadding = 6
            bc.baseForegroundColor = t.text
            bc.baseBackgroundColor = t.hover
            bc.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = t.font(14); return a }
            let b = UIButton(configuration: bc)
            // the row shows the pick at once (tick and label), whether the setting is kept here or in the app
            func fill(_ b: UIButton, _ now: String) {
                b.menu = UIMenu(children: items.map { it in UIAction(title: it.1, state: it.0 == now ? .on : .off) { [weak b] _ in
                    act(it.0)
                    guard let b = b, it.0 != "custom" else { return }
                    var cfg = b.configuration
                    cfg?.title = it.1
                    b.configuration = cfg
                    b.sizeToFit()
                    b.frame.size.width = min(260, b.frame.width + 8)
                    fill(b, it.0)
                } })
            }
            fill(b, cur)
            b.showsMenuAsPrimaryAction = true
            b.accessibilityLabel = title
            b.sizeToFit()
            b.frame.size.width = min(260, b.frame.width + 8)
            cell.accessoryView = b
        case .info(let title, let value):
            c.text = title
            let l = UILabel()
            l.text = value
            l.font = t.font(14)
            l.textColor = t.text2
            l.sizeToFit()
            cell.accessoryView = l
        case .button(let title, let hint, let label, let danger, let act):
            c.text = title
            c.secondaryText = hint
            var bc = UIButton.Configuration.gray()
            bc.title = label
            bc.baseForegroundColor = danger ? .systemRed : t.accentText
            bc.baseBackgroundColor = t.hover
            bc.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = t.font(14, .semibold); return a }
            let b = UIButton(configuration: bc)
            b.addAction(UIAction { _ in act() }, for: .touchUpInside)
            b.sizeToFit()
            cell.accessoryView = b
        case .link(let title, let hint, _):
            c.text = title
            c.secondaryText = hint
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
        case .choice(let title, let hint, let symbol, let on, _):
            c.text = title
            c.secondaryText = hint
            c.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))
            c.imageProperties.tintColor = on ? t.accentText : t.text2
            c.imageProperties.reservedLayoutSize = CGSize(width: 28, height: 28)
            let tick = UIImageView(image: UIImage(systemName: on ? "checkmark.circle.fill" : "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: .regular)))
            tick.tintColor = on ? t.accent : t.text3
            cell.accessoryView = tick
            cell.selectionStyle = .default
            cell.accessibilityTraits = on ? [.button, .selected] : .button
        case .value(let title, let value, _):
            c.text = title
            c.secondaryText = value
            c.prefersSideBySideTextAndSecondaryText = true
            c.secondaryTextProperties.font = t.font(14)
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
            cell.accessibilityTraits = .button
        case .view(_, let make):
            let v = make(t)
            v.frame = cell.contentView.bounds.insetBy(dx: 16, dy: 10)
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cell.contentView.addSubview(v)
            return cell
        }
        cell.contentConfiguration = c
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        switch sections[ip.section].rows[ip.row] {
        case .link(_, _, let act), .value(_, _, let act), .choice(_, _, _, _, let act): act()
        default: break
        }
    }

    // MARK: theme picker: Orbit (Original, Cute, Minimal, Midnight) and Paper (Classic, Muted, Sage, Blush, Ocean)

    private func themePicker(_ t: ShellTheme) -> UIView {
        let style: String = s("uiStyle", "original")
        let paper: String = s("paperPalette", "")
        let v = UIView()
        v.accessibilityIdentifier = "shell-theme-picker"
        func head(_ text: String, y: CGFloat) {
            let l = UILabel(frame: CGRect(x: 0, y: y, width: 300, height: 18))
            l.text = text.uppercased()
            l.font = t.font(11, .semibold)
            l.textColor = t.text3
            v.addSubview(l)
        }
        head("Samut", y: 0)
        let looks: [(String, String, String, UIColor, UIColor, UIColor)] = [
            ("original", "Original", "Frosted glass", UIColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 1), .white, UIColor(red: 0.04, green: 0.52, blue: 1, alpha: 1)),
            ("cute", "Cute", "Soft & round", UIColor(red: 0.99, green: 0.95, blue: 0.97, alpha: 1), .white, UIColor(red: 1, green: 0.62, blue: 0.78, alpha: 1)),
            ("minimal", "Minimal", "Black & white", .white, UIColor(white: 0.95, alpha: 1), UIColor(white: 0.07, alpha: 1)),
            ("midnight", "Midnight", "Always dark", UIColor(red: 0.035, green: 0.035, blue: 0.045, alpha: 1), UIColor(white: 0.12, alpha: 1), UIColor(red: 0.55, green: 0.36, blue: 0.96, alpha: 1)),
        ]
        let row = UIStackView(frame: CGRect(x: 0, y: 22, width: 10, height: 120))
        row.distribution = .fillEqually
        row.spacing = 10
        for l in looks {
            row.addArrangedSubview(card(l.1, l.2, on: style == l.0, t: t, bg: l.3, panel: l.4, accent: l.5) { [weak self] in self?.set(["uiStyle": l.0]) })
        }
        v.addSubview(row)
        head("Paper", y: 156)
        let prow = UIStackView(frame: CGRect(x: 0, y: 178, width: 10, height: 120))
        prow.distribution = .fillEqually
        prow.spacing = 10
        for p in st.option("paper") {
            let k = p["k"] as? String ?? ""
            let dark = shellColor(p["dark"] as? String), mid = shellColor(p["mid"] as? String), light = shellColor(p["light"] as? String)
            prow.addArrangedSubview(card(p["label"] as? String ?? "", "Paper", on: style == "paper" && paper == k, t: t, bg: light, panel: .white, accent: dark, band: mid) { [weak self] in
                self?.set(["uiStyle": "paper", "paperPalette": k])
            })
        }
        v.addSubview(prow)
        let lay = ShellLayout { box in
            row.frame = CGRect(x: 0, y: 22, width: box.width, height: 120)
            prow.frame = CGRect(x: 0, y: 178, width: box.width, height: 120)
        }
        v.addSubview(lay)
        lay.frame = v.bounds
        lay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        lay.isUserInteractionEnabled = false
        return v
    }

    private func card(_ title: String, _ hint: String, on: Bool, t: ShellTheme, bg: UIColor, panel: UIColor, accent: UIColor, band: UIColor? = nil, action: @escaping () -> Void) -> UIControl {
        let b = UIControl()
        b.accessibilityLabel = band == nil ? title : "Paper colours: \(title)"
        b.accessibilityTraits = on ? [.button, .selected] : .button
        b.isAccessibilityElement = true
        b.layer.cornerRadius = 14
        b.layer.cornerCurve = .continuous
        b.layer.borderWidth = on ? 2.5 : 1
        b.layer.borderColor = (on ? t.accent : t.separator).cgColor
        b.clipsToBounds = true
        b.backgroundColor = t.panel
        let prev = UIView()
        prev.backgroundColor = bg
        prev.isUserInteractionEnabled = false
        let side = UIView()
        side.backgroundColor = band ?? panel
        side.layer.cornerRadius = 5
        let btn = UIView()
        btn.backgroundColor = accent
        btn.layer.cornerRadius = 4
        let page = UIView()
        page.backgroundColor = panel
        page.layer.cornerRadius = 5
        [side, page, btn].forEach { prev.addSubview($0) }
        let l = UILabel()
        l.text = title
        l.font = t.font(13, .semibold)
        l.textColor = t.text
        // six Paper colours in a row: the whole name, a little smaller if it must
        l.adjustsFontSizeToFitWidth = true
        l.minimumScaleFactor = 0.75
        let h = UILabel()
        h.text = hint
        h.font = t.font(11)
        h.textColor = t.text2
        [prev, l, h].forEach { b.addSubview($0); $0.isUserInteractionEnabled = false }
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        // simple frames once laid out
        let lay = ShellLayout { box in
            prev.frame = CGRect(x: 0, y: 0, width: box.width, height: 72)
            side.frame = CGRect(x: 8, y: 8, width: box.width * 0.28, height: 56)
            page.frame = CGRect(x: box.width * 0.28 + 14, y: 8, width: box.width * 0.72 - 22, height: 56)
            btn.frame = CGRect(x: page.frame.minX + 6, y: page.frame.maxY - 16, width: max(8, min(34, page.frame.width - 12)), height: 10)
            l.frame = CGRect(x: 8, y: 78, width: box.width - 16, height: 18)
            h.frame = CGRect(x: 8, y: 96, width: box.width - 16, height: 16)
        }
        b.addSubview(lay)
        lay.frame = b.bounds
        lay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        lay.isUserInteractionEnabled = false
        return b
    }

    private func swatches(_ t: ShellTheme, title: String, items: [[String: Any]], current: String, pick: @escaping (String) -> Void) -> UIView {
        let v = UIView()
        let l = UILabel(frame: CGRect(x: 0, y: 0, width: 300, height: 20))
        l.text = title
        l.font = t.font(15, .medium)
        l.textColor = t.text
        v.addSubview(l)
        let row = UIStackView(frame: CGRect(x: 0, y: 30, width: CGFloat(items.count) * 46 - 10, height: 38))
        row.spacing = 10
        row.alignment = .center
        for it in items {
            let k = it["k"] as? String ?? ""
            let b = UIButton(type: .custom)
            b.backgroundColor = shellColor(it["color"] as? String, .gray)
            b.layer.cornerRadius = 18
            b.layer.borderWidth = k == current ? 3 : 0.5
            b.layer.borderColor = (k == current ? t.text : t.separator).cgColor
            b.accessibilityLabel = it["label"] as? String
            b.accessibilityTraits = k == current ? [.button, .selected] : .button
            b.widthAnchor.constraint(equalToConstant: 36).isActive = true
            b.heightAnchor.constraint(equalToConstant: 36).isActive = true
            b.addAction(UIAction { _ in pick(k) }, for: .touchUpInside)
            row.addArrangedSubview(b)
        }
        v.addSubview(row)
        return v
    }

    // MARK: pets

    private var petCols: Int { bounds.width > 0 && narrow ? 4 : 7 }
    private func petsHeight() -> CGFloat {
        let n = st.option("pets").count
        return CGFloat((n + petCols - 1) / petCols) * 96 + 4
    }

    private func petsGrid(_ t: ShellTheme) -> UIView {
        let v = UIView()
        v.accessibilityIdentifier = "desk-pets"
        let on = Set(s("pets", [String]()))
        let pets = st.option("pets")
        let cols = petCols
        for (i, p) in pets.enumerated() {
            let k = p["k"] as? String ?? ""
            let sel = on.contains(k)
            var c = UIButton.Configuration.plain()
            let sym: String
            switch p["species"] as? String {
            case "cat": sym = "cat.fill"
            case "dog": sym = "dog.fill"
            case "goose", "penguin": sym = "bird.fill"
            default: sym = "pawprint.fill"
            }
            // the pet's own picture (the same art that walks over the screen); a symbol until it has been drawn
            if let b64 = p["thumb"] as? String, !b64.isEmpty, let data = Data(base64Encoded: b64), let img = UIImage(data: data) {
                let side: CGFloat = 46
                let scale = min(side / img.size.width, side / img.size.height)
                c.image = UIGraphicsImageRenderer(size: CGSize(width: img.size.width * scale, height: img.size.height * scale)).image { _ in
                    img.draw(in: CGRect(x: 0, y: 0, width: img.size.width * scale, height: img.size.height * scale))
                }.withRenderingMode(.alwaysOriginal)
            } else {
                c.image = (UIImage(systemName: sym) ?? UIImage(systemName: "pawprint.fill"))?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 22))
            }
            c.title = p["label"] as? String
            c.imagePlacement = .top
            c.imagePadding = 4
            c.titleLineBreakMode = .byTruncatingTail
            c.background.strokeColor = sel ? t.accent : .clear
            c.background.strokeWidth = sel ? 2 : 0
            c.baseForegroundColor = sel ? t.accentText : t.text2
            c.background.backgroundColor = sel ? t.accentSoft : t.hover
            c.background.cornerRadius = 14
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = t.font(11, .semibold); return a }
            let b = UIButton(configuration: c)
            b.accessibilityLabel = "\(p["label"] as? String ?? "") pet"
            b.accessibilityTraits = sel ? [.button, .selected] : .button
            b.addAction(UIAction { [weak self] _ in
                var list = self?.s("pets", [String]()) ?? []
                if let i = list.firstIndex(of: k) { list.remove(at: i) } else {
                    guard k == "cat" || SamutPlan.ask(.pets) else { return }
                    list.append(k)
                }
                self?.set(["pets": list])
            }, for: .touchUpInside)
            b.tag = i
            v.addSubview(b)
        }
        let lay = ShellLayout { box in
            let w = (box.width - CGFloat(cols - 1) * 8) / CGFloat(cols)
            for b in v.subviews where b is UIButton {
                b.frame = CGRect(x: CGFloat(b.tag % cols) * (w + 8), y: CGFloat(b.tag / cols) * 96, width: w, height: 88)
            }
        }
        v.addSubview(lay)
        lay.frame = v.bounds
        lay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        lay.isUserInteractionEnabled = false
        return v
    }

    // MARK: data

    private func backup() {
        OrbitShell.command("backup")
        root?.present(ShellSettings.note("Preparing your backup…"))
    }

    private func restore() {
        let a = UIAlertController(title: "Replace all data with a backup?", message: "Everything currently in Samut on this \(OrbitDevice.name) will be replaced.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Choose backup…", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            let p = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.zip], asCopy: true)
            p.delegate = self
            self.root?.present(p)
        })
        root?.present(a)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let u = urls.first else { return }
        guard let data = try? Data(contentsOf: u) else {
            root?.toast("That backup couldn’t be read. Check that it has finished downloading, then try again.")
            return
        }
        OrbitShell.command("restore", ["data": data.base64EncodedString()])
    }

    private func deleteAll() {
        let a = UIAlertController(title: "Delete all data?", message: "This can’t be undone. Download a backup first if you might need anything. Type DELETE to confirm.", preferredStyle: .alert)
        a.addTextField { f in f.placeholder = "DELETE"; f.autocapitalizationType = .allCharacters }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Delete everything", style: .destructive) { [weak a] _ in
            if a?.textFields?.first?.text == "DELETE" { OrbitShell.command("deleteAll") }
        })
        root?.present(a)
    }

    static func note(_ text: String) -> UIAlertController {
        let a = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { a.dismiss(animated: true) }
        return a
    }
}

/// lays out its siblings whenever it is resized (for the small hand-laid views in settings)
final class ShellLayout: UIView {
    let lay: (CGRect) -> Void
    init(_ lay: @escaping (CGRect) -> Void) {
        self.lay = lay
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        lay(bounds)
    }
}


/// the colour picker's answer (a hex colour) when it closes
final class ShellColourPick: NSObject, UIColorPickerViewControllerDelegate {
    let done: (String) -> Void
    init(_ done: @escaping (String) -> Void) { self.done = done }
    func colorPickerViewControllerDidFinish(_ vc: UIColorPickerViewController) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        vc.selectedColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        done(String(format: "#%02x%02x%02x", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255)))
    }
}

/// context menus for plain buttons (held)
final class ShellMenuDelegate: NSObject, UIContextMenuInteractionDelegate {
    static let shared = ShellMenuDelegate()
    var menus: [ObjectIdentifier: UIMenu] = [:]
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let v = interaction.view, let m = menus[ObjectIdentifier(v)] else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in m }
    }
}


// MARK: bar colours — a live preview, ready-made styles, notebook tabs by position, then a short customise list

extension ShellSettings {
    /// the app's own folder-tab colours in order (Notebooks, Today, Planner, Tasks, Focus, Study): tab n and tab n+6 match
    static func paperTabs(_ t: ShellTheme) -> [UIColor] {
        [UIColor(red: 0.94, green: 0.925, blue: 0.894, alpha: 1), t.pMid, t.pDark, t.pSand,
         UIColor(red: 0.847, green: 0.812, blue: 0.769, alpha: 1), t.pLight]
    }

    private var barOpts: [String: Any] { st.raw["toolColors"] as? [String: Any] ?? [:] }
    private var barItemMap: [String: [String: String]] { barOpts["barItems"] as? [String: [String: String]] ?? [:] }

    /// a stored bar colour as shown here ("" = Auto → nil)
    private func resolveBar(_ v: String, ink: Bool, _ t: ShellTheme) -> UIColor? {
        if v.isEmpty { return nil }
        if v == "theme" {
            if ink { return t.accent }
            return t.dark ? t.accent.blendTo(UIColor(red: 0.08, green: 0.07, blue: 0.09, alpha: 1), 0.72) : t.accent.blendTo(.white, 0.82)
        }
        if let c = ShellSettings.themeColours(t).first(where: { $0.0 == v }) { return c.2 }
        return shellColor(v, .darkGray)
    }
    private func colourName(_ v: String, _ t: ShellTheme) -> String {
        if v.isEmpty { return "Auto" }
        if v == "theme" { return "Theme" }
        if let c = ShellSettings.themeColours(t).first(where: { $0.0 == v }) { return c.1 }
        return (ShellSettings.barBackgrounds + ShellSettings.barInks).first { $0.0 == v }?.1 ?? v
    }
    private func inkOver(_ c: UIColor) -> UIColor { ShellSettings.lightColour(c) ? UIColor(white: 0.12, alpha: 1) : .white }

    private func barColourRows() -> [Row] {
        let o = barOpts
        let str = { (k: String) in o[k] as? String ?? "" }
        var rows: [Row] = [
            .view(150, { [weak self] t in self?.barPreview(t) ?? UIView() }),
            .view(104, { [weak self] t in self?.barStyles(t) ?? UIView() }),
            .view(112, { [weak self] t in self?.tabColourCard(t) ?? UIView() }),
            .view(52, { [weak self] t in self?.pairRow("Whole top bar", bg: str("headerColor"), ink: str("headerInk"), t, set: { part, v in OrbitShell.command("toolbarColor", ["key": part == "bg" ? "headerColor" : "headerInk", "hex": v]) }) ?? UIView() }),
            .view(52, { [weak self] t in self?.pairRow("Whole toolbar", bg: str("toolbar"), ink: str("toolbarInk"), t, bgAuto: "Clear", set: { part, v in OrbitShell.command("toolbarColor", ["key": part == "bg" ? "toolbarColor" : "toolbarInk", "hex": v]) }) ?? UIView() }),
        ]
        let all = st.toolbar["all"] as? [[String: Any]] ?? []
        let order = st.toolbar.strs("items") + all.map { $0.str("k") }.filter { !st.toolbar.strs("items").contains($0) }
        let groups: [(String, String, [(String, String)])] = [
            ("Top bar parts", "Back, search, page counter, ⋯", [("bar:nav", "Back, pages and title"), ("bar:view", "Search and fit"), ("bar:pages", "Page counter"), ("bar:more", "⋯ menu")]),
            ("Toolbar rows", "Tools, options", [("row:tools", "Tools row"), ("row:options", "Options row (colours, sizes, styles)")]),
            ("Each tool", "\(order.count) tools", order.map { k in ("tool:\(k)", all.first { $0.str("k") == k }?.str("label") ?? k) }),
        ]
        for (title, hint, items) in groups {
            rows.append(.link(title, hint, { [weak self] in self?.itemSheet(title, items) }))
        }
        rows.append(.button("Reset bar colours", "Back to how Samut comes", "Reset", false, { OrbitShell.command("barStyle", ["style": "paper"]) }))
        return rows
    }

    private func caption(_ s: String, _ t: ShellTheme) -> UILabel {
        let l = UILabel()
        l.text = s
        l.font = t.font(12, .regular)
        l.textColor = t.text2
        l.numberOfLines = 2
        return l
    }

    /// the bars as they'll look; tap a part to change just that part
    private func barPreview(_ t: ShellTheme) -> UIView {
        let o = barOpts, items = barItemMap
        let str = { (k: String) in o[k] as? String ?? "" }
        let headerBg = resolveBar(str("headerColor"), ink: false, t) ?? (t.dark ? UIColor(red: 0.13, green: 0.12, blue: 0.14, alpha: 1) : UIColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1))
        let headerInk = resolveBar(str("headerInk"), ink: true, t)
        func part(_ key: String) -> (UIColor, UIColor) {
            let bg = resolveBar(items[key]?["bg"] ?? "", ink: false, t) ?? headerBg
            let ink = resolveBar(items[key]?["ink"] ?? "", ink: true, t) ?? (items[key]?["bg"].map { _ in inkOver(bg) } ?? headerInk ?? inkOver(bg))
            return (bg, ink)
        }
        func chip(_ text: String?, _ symbol: String?, _ c: (UIColor, UIColor), tab: Bool = false, tap: @escaping () -> Void) -> UIButton {
            var cf = UIButton.Configuration.filled()
            cf.baseBackgroundColor = c.0
            cf.baseForegroundColor = c.1
            cf.title = text
            if let s = symbol { cf.image = UIImage(systemName: s, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .medium)) }
            cf.imagePadding = 6
            cf.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
            cf.background.cornerRadius = 9
            cf.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { var a = $0; a.font = t.font(12, .medium); return a }
            let b = UIButton(configuration: cf)
            if tab { b.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner] }
            b.layer.borderWidth = 0.5
            b.layer.borderColor = t.separator.cgColor
            b.layer.cornerRadius = 9
            b.addAction(UIAction { _ in tap() }, for: .touchUpInside)
            return b
        }
        let tabMode = str("tabMode")
        let seq = ShellSettings.paperTabs(t)
        var top: [UIView] = [chip(nil, "chevron.left", part("bar:nav")) { [weak self] in self?.pickItem("Back, pages and title", "bar:nav", t) }]
        for i in 0..<4 {
            var c = part("bar:tabs")
            if tabMode == "paper" {
                let bg = resolveBar(items["tabpos:\(i % 6)"]?["bg"] ?? "", ink: false, t) ?? seq[i % 6]
                c = (bg, resolveBar(items["bar:tabs"]?["ink"] ?? "", ink: true, t) ?? inkOver(bg))
            }
            top.append(chip("Tab \(i + 1)", nil, c, tab: true) { [weak self] in
                if tabMode == "paper" { self?.pickItem("Tab \(i + 1) (and \(i + 7), \(i + 13)…)", "tabpos:\(i % 6)", t, inkToo: false) } else { self?.pickItem("Notebook tabs", "bar:tabs", t) }
            })
        }
        let gap = UIView()
        gap.setContentHuggingPriority(.defaultLow, for: .horizontal)
        top += [gap, chip(nil, "magnifyingglass", part("bar:view")) { [weak self] in self?.pickItem("Search and fit", "bar:view", t) },
                chip("1 / 10", nil, part("bar:pages")) { [weak self] in self?.pickItem("Page counter", "bar:pages", t) },
                chip(nil, "ellipsis", part("bar:more")) { [weak self] in self?.pickItem("⋯ menu", "bar:more", t) }]
        let row1 = UIStackView(arrangedSubviews: top)
        row1.spacing = 6
        row1.alignment = .center
        // the toolbar over white paper (Auto icons: dark there)
        let tbBg = resolveBar(str("toolbar"), ink: false, t)
        let tbInk = resolveBar(str("toolbarInk"), ink: true, t) ?? inkOver(tbBg ?? .white)
        let icons = ["lasso", "pencil.tip", "highlighter", "eraser", "textformat", "square.on.circle"].map { name -> UIView in
            let iv = UIImageView(image: UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .regular)))
            iv.tintColor = tbInk
            return iv
        }
        let tools = UIStackView(arrangedSubviews: icons)
        tools.spacing = 16
        tools.isLayoutMarginsRelativeArrangement = true
        tools.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        tools.backgroundColor = tbBg ?? .clear
        tools.layer.cornerRadius = 17
        tools.layer.borderWidth = tbBg == nil ? 1 : 0.5
        tools.layer.borderColor = (tbBg == nil ? t.text3 : t.separator).cgColor
        tools.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(previewToolbarTapped)))
        let paper = UIView()
        paper.backgroundColor = .white
        paper.layer.cornerRadius = 12
        paper.layer.borderWidth = 0.5
        paper.layer.borderColor = t.separator.cgColor
        let inner = UIStackView(arrangedSubviews: [row1, tools, caption("Tap any part to change just that part", t)])
        inner.axis = .vertical
        inner.spacing = 8
        inner.alignment = .leading
        row1.widthAnchor.constraint(equalTo: inner.widthAnchor).isActive = true
        inner.translatesAutoresizingMaskIntoConstraints = false
        paper.addSubview(inner)
        NSLayoutConstraint.activate([inner.topAnchor.constraint(equalTo: paper.topAnchor, constant: 12), inner.leadingAnchor.constraint(equalTo: paper.leadingAnchor, constant: 12),
                                     inner.trailingAnchor.constraint(equalTo: paper.trailingAnchor, constant: -12), inner.bottomAnchor.constraint(lessThanOrEqualTo: paper.bottomAnchor, constant: -10)])
        previewTheme = t
        return paper
    }

    @objc private func previewToolbarTapped() {
        guard let t = previewTheme else { return }
        let o = barOpts
        pickOverall("Whole toolbar — background", key: "toolbarColor", cur: o["toolbar"] as? String ?? "", ink: false, autoName: "Clear", t, from: self)
    }

    /// ready-made looks: the paper theme's colours, the theme accent, clear, or your own mix
    private func barStyles(_ t: ShellTheme) -> UIView {
        let cur = barOpts["barStyle"] as? String ?? ""
        let seq = ShellSettings.paperTabs(t)
        let looks: [(String, String, [UIColor]?)] = [("paper", "Paper theme", Array(seq.prefix(4))), ("accent", "Theme accent", [t.accent]), ("auto", "Clear (Auto)", nil), ("own", "My own", [t.separator])]
        let cards = looks.map { key, name, cols -> UIView in
            let swatch = UIStackView()
            swatch.spacing = 2
            swatch.distribution = .fillEqually
            for c in cols ?? [.clear] {
                let v = UIView()
                v.backgroundColor = c
                v.layer.cornerRadius = 3
                if cols == nil { v.layer.borderWidth = 1; v.layer.borderColor = t.text3.cgColor }
                swatch.addArrangedSubview(v)
            }
            swatch.heightAnchor.constraint(equalToConstant: 12).isActive = true
            let l = UILabel()
            l.text = name
            l.font = t.font(13, .medium)
            l.textColor = t.text
            l.textAlignment = .center
            let col = UIStackView(arrangedSubviews: [swatch, l])
            col.axis = .vertical
            col.spacing = 8
            col.isLayoutMarginsRelativeArrangement = true
            col.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12)
            let on = (cur.isEmpty ? "auto" : cur) == key
            col.backgroundColor = t.panel
            col.layer.cornerRadius = 12
            col.layer.borderWidth = on ? 2 : 0.5
            col.layer.borderColor = (on ? t.accent : t.separator).cgColor
            col.accessibilityLabel = name
            col.accessibilityTraits = on ? [.button, .selected] : .button
            col.isAccessibilityElement = true
            let tap = ShellTapGesture { _ in OrbitShell.command("barStyle", ["style": key]) }
            col.addGestureRecognizer(tap)
            return col
        }
        let row = UIStackView(arrangedSubviews: cards)
        row.spacing = 10
        row.distribution = .fillEqually
        let col = UIStackView(arrangedSubviews: [row, caption("A style sets everything at once; any change after it is \"My own\".", t)])
        col.axis = .vertical
        col.spacing = 8
        return col
    }

    /// notebook tabs: Auto, the paper theme's colours in turn (tab n and n+6 match), or one colour
    private func tabColourCard(_ t: ShellTheme) -> UIView {
        let mode = barOpts["tabMode"] as? String ?? ""
        let seg = UISegmentedControl(items: ["Auto", "Paper theme, in turn", "One colour"])
        seg.selectedSegmentIndex = mode == "paper" ? 1 : mode == "one" ? 2 : 0
        seg.addAction(UIAction { [weak seg] _ in
            let m = ["", "paper", "one"][seg?.selectedSegmentIndex ?? 0]
            OrbitShell.command("tabMode", ["mode": m])
        }, for: .valueChanged)
        let items = barItemMap
        let seq = ShellSettings.paperTabs(t)
        var dots: [UIView] = []
        if mode == "paper" {
            for i in 0..<6 {
                let c = resolveBar(items["tabpos:\(i)"]?["bg"] ?? "", ink: false, t) ?? seq[i]
                let b = UIButton(type: .custom)
                b.backgroundColor = c
                b.layer.cornerRadius = 12
                b.layer.borderWidth = 0.5
                b.layer.borderColor = t.separator.cgColor
                b.setTitle("\(i + 1)", for: .normal)
                b.setTitleColor(inkOver(c), for: .normal)
                b.titleLabel?.font = t.font(11, .semibold)
                b.widthAnchor.constraint(equalToConstant: 24).isActive = true
                b.heightAnchor.constraint(equalToConstant: 24).isActive = true
                b.accessibilityLabel = "Tab \(i + 1) colour"
                b.addAction(UIAction { [weak self] _ in self?.pickItem("Tab \(i + 1) (and \(i + 7), \(i + 13)…)", "tabpos:\(i)", t, inkToo: false) }, for: .touchUpInside)
                dots.append(b)
            }
        } else if mode == "one" {
            dots.append(pairRow("All tabs", bg: items["bar:tabs"]?["bg"] ?? "", ink: items["bar:tabs"]?["ink"] ?? "", t, set: { part, v in OrbitShell.command("barItemColor", ["item": "bar:tabs", "part": part, "hex": v]) }))
        }
        let dotRow = UIStackView(arrangedSubviews: dots)
        dotRow.spacing = 10
        let hint = mode == "paper" ? "Tab 7 matches tab 1, tab 8 tab 2, and so on. Tap a number to change it. Icons pick dark or light by themselves."
            : mode == "one" ? "Every tab in the same colour." : "Tabs follow the top bar's colour."
        let col = UIStackView(arrangedSubviews: [seg, dotRow, caption(hint, t)])
        col.axis = .vertical
        col.spacing = 10
        col.alignment = .leading
        return col
    }

    /// a row with two chips: background and icons
    private func pairRow(_ title: String, bg: String, ink: String, _ t: ShellTheme, bgAuto: String = "Auto", set: @escaping (String, String) -> Void) -> UIView {
        let l = UILabel()
        l.text = title
        l.font = t.font(15, .medium)
        l.textColor = t.text
        l.numberOfLines = 2
        l.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bgChip = colourChip("Background", bg, ink: false, autoName: bgAuto, t)
        let inkChip = colourChip("Icons", ink, ink: true, autoName: "Auto", t)
        bgChip.addAction(UIAction { [weak self, weak bgChip] _ in
            guard let self = self, let c = bgChip else { return }
            self.pickColour("\(title) — background", cur: bg, ink: false, autoName: bgAuto, t, from: c) { v in
                set("bg", v)
                self.styleChip(c, "Background", v, ink: false, autoName: bgAuto, t)
            }
        }, for: .touchUpInside)
        inkChip.addAction(UIAction { [weak self, weak inkChip] _ in
            guard let self = self, let c = inkChip else { return }
            self.pickColour("\(title) — icons", cur: ink, ink: true, autoName: "Auto", t, from: c) { v in
                set("ink", v)
                self.styleChip(c, "Icons", v, ink: true, autoName: "Auto", t)
            }
        }, for: .touchUpInside)
        let row = UIStackView(arrangedSubviews: [l, bgChip, inkChip])
        row.spacing = 10
        row.alignment = .center
        return row
    }

    private func colourChip(_ label: String, _ v: String, ink: Bool, autoName: String, _ t: ShellTheme) -> UIButton {
        let b = UIButton(configuration: .plain())
        styleChip(b, label, v, ink: ink, autoName: autoName, t)
        b.layer.cornerRadius = 15
        b.layer.borderWidth = 0.5
        b.layer.borderColor = t.separator.cgColor
        b.setContentHuggingPriority(.required, for: .horizontal)
        b.setContentCompressionResistancePriority(.required, for: .horizontal)
        return b
    }

    private func styleChip(_ b: UIButton, _ label: String, _ v: String, ink: Bool, autoName: String, _ t: ShellTheme) {
        var cf = b.configuration ?? .plain()
        let c = resolveBar(v, ink: ink, t)
        let name = v.isEmpty ? autoName : colourName(v, t)
        cf.title = "\(label) · \(name)"
        cf.baseForegroundColor = t.text
        cf.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { var a = $0; a.font = t.font(13, .medium); return a }
        let size = CGSize(width: 16, height: 16)
        cf.image = UIGraphicsImageRenderer(size: size).image { ctx in
            let r = CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)
            if let c = c {
                c.setFill()
                UIBezierPath(ovalIn: r).fill()
                t.separator.setStroke()
                UIBezierPath(ovalIn: r).stroke()
            } else {
                t.text3.setStroke()
                let p = UIBezierPath(ovalIn: r)
                p.setLineDash([2, 2], count: 2, phase: 0)
                p.stroke()
            }
        }.withRenderingMode(.alwaysOriginal)
        cf.imagePadding = 6
        cf.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 12)
        b.configuration = cf
        b.accessibilityLabel = "\(label): \(name)"
    }

    /// a list of parts (top bar parts, toolbar rows, each tool), each with background and icon chips
    private func itemSheet(_ title: String, _ items: [(String, String)]) {
        let t = previewTheme ?? st.theme
        let map = barItemMap
        let vc = UIViewController()
        vc.view.backgroundColor = t.panel
        vc.title = title
        let list = UIStackView()
        list.axis = .vertical
        list.spacing = 12
        for (key, name) in items {
            let cur = map[key] ?? [:]
            list.addArrangedSubview(pairRow(name, bg: cur["bg"] ?? "", ink: cur["ink"] ?? "", t, set: { part, v in OrbitShell.command("barItemColor", ["item": key, "part": part, "hex": v]) }))
        }
        let sc = UIScrollView()
        sc.translatesAutoresizingMaskIntoConstraints = false
        list.translatesAutoresizingMaskIntoConstraints = false
        sc.addSubview(list)
        vc.view.addSubview(sc)
        NSLayoutConstraint.activate([
            sc.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor), sc.bottomAnchor.constraint(equalTo: vc.view.bottomAnchor),
            sc.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor), sc.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
            list.topAnchor.constraint(equalTo: sc.contentLayoutGuide.topAnchor, constant: 16), list.bottomAnchor.constraint(equalTo: sc.contentLayoutGuide.bottomAnchor, constant: -16),
            list.leadingAnchor.constraint(equalTo: sc.frameLayoutGuide.leadingAnchor, constant: 20), list.trailingAnchor.constraint(equalTo: sc.frameLayoutGuide.trailingAnchor, constant: -20),
        ])
        vc.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak vc] _ in vc?.dismiss(animated: true) })
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        present(nav)
    }

    private func present(_ vc: UIViewController) {
        var top = root?.host ?? window?.rootViewController
        while let p = top?.presentedViewController { top = p }
        top?.present(vc, animated: true)
    }

    private func pickItem(_ title: String, _ key: String, _ t: ShellTheme, inkToo: Bool = true) {
        let cur = barItemMap[key] ?? [:]
        let src = self
        if !inkToo {
            pickColour(title, cur: cur["bg"] ?? "", ink: false, autoName: "Auto", t, from: src) { v in OrbitShell.command("barItemColor", ["item": key, "part": "bg", "hex": v]) }
            return
        }
        // background and icons together, in a small sheet
        itemSheet(title, [(key, title)])
    }

    private func pickOverall(_ title: String, key: String, cur: String, ink: Bool, autoName: String, _ t: ShellTheme, from: UIView) {
        pickColour(title, cur: cur, ink: ink, autoName: autoName, t, from: from) { v in OrbitShell.command("toolbarColor", ["key": key, "hex": v]) }
    }

    /// a sheet of colours: Auto, Theme, the theme's colours, then fixed colours
    private func pickColour(_ title: String, cur: String, ink: Bool, autoName: String, _ t: ShellTheme, from: UIView, done: @escaping (String) -> Void) {
        let vc = UIViewController()
        vc.view.backgroundColor = t.panel
        let head = UILabel()
        head.text = title
        head.font = t.font(15, .semibold)
        head.textColor = t.text
        head.numberOfLines = 2
        let fixed = ink ? ShellSettings.barInks : ShellSettings.barBackgrounds
        let themed = ShellSettings.themeColours(t)
        let choices: [(String, String, UIColor?)] = [("", autoName, nil), ("theme", "Theme", resolveBar("theme", ink: ink, t))] + themed.map { ($0.0, $0.1, $0.2) } + fixed.dropFirst(2).map { ($0.0, $0.1, shellColor($0.0, .darkGray)) }
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 10
        var line: UIStackView?
        for (i, ch) in choices.enumerated() {
            if i % 7 == 0 {
                let s = UIStackView()
                s.spacing = 10
                grid.addArrangedSubview(s)
                line = s
            }
            let b = UIButton(type: .custom)
            b.backgroundColor = ch.2 ?? t.panel
            b.layer.cornerRadius = 17
            b.layer.borderWidth = ch.0 == cur ? 3 : (ch.2 == nil ? 1 : 0.5)
            b.layer.borderColor = (ch.0 == cur ? t.accent : ch.2 == nil ? t.text3 : t.separator).cgColor
            if ch.0.isEmpty { b.setImage(UIImage(systemName: "sparkles"), for: .normal); b.tintColor = t.text2 }
            if ch.0 == "theme" { b.setImage(UIImage(systemName: "paintpalette.fill"), for: .normal); b.tintColor = inkOver(ch.2 ?? t.accent) }
            b.widthAnchor.constraint(equalToConstant: 34).isActive = true
            b.heightAnchor.constraint(equalToConstant: 34).isActive = true
            b.accessibilityLabel = ch.1
            b.addAction(UIAction { [weak vc] _ in
                done(ch.0)
                vc?.dismiss(animated: true)
            }, for: .touchUpInside)
            line?.addArrangedSubview(b)
        }
        let col = UIStackView(arrangedSubviews: [head, grid])
        col.axis = .vertical
        col.spacing = 14
        col.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(col)
        NSLayoutConstraint.activate([
            col.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor, constant: 18),
            col.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor, constant: 18),
            col.trailingAnchor.constraint(lessThanOrEqualTo: vc.view.trailingAnchor, constant: -18),
        ])
        let rows = CGFloat((choices.count + 6) / 7)
        vc.preferredContentSize = CGSize(width: 7 * 34 + 6 * 10 + 36, height: 18 + 44 + 14 + rows * 34 + (rows - 1) * 10 + 22)
        vc.modalPresentationStyle = .popover
        vc.popoverPresentationController?.sourceView = from
        vc.popoverPresentationController?.sourceRect = from.bounds
        present(vc)
    }

    static func lightColour(_ c: UIColor) -> Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.6
    }
}

extension UIColor {
    func blendTo(_ o: UIColor, _ k: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        o.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r + (r2 - r) * k, green: g + (g2 - g) * k, blue: b + (b2 - b) * k, alpha: a)
    }
}
