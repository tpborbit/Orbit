import UIKit

// Add pages, Export / share / print, and Present — the web's AddPageDialog, ExportDialog and PresentMode, in Swift.
// The files themselves are built by the web (export.ts), so they are exactly what the web app makes.

/// a simple glass sheet with labelled groups
class OrbitSheet: UIViewController {
    weak var host: EditorViewController?
    let stack = UIStackView()
    let scroll = UIScrollView()
    let footer = UIStackView()

    init(host: EditorViewController, title: String) {
        self.host = host
        super.init(nibName: nil, bundle: nil)
        self.title = title
        modalPresentationStyle = .formSheet
        preferredContentSize = CGSize(width: 540, height: 640)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = host?.config.darkUI == true ? .dark : .unspecified
        view.backgroundColor = .systemBackground
        let head = UILabel()
        head.text = title
        head.font = .systemFont(ofSize: 18, weight: .bold)
        head.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(head)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        footer.spacing = 10
        footer.distribution = .fillEqually
        footer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(footer)
        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            head.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22),
            scroll.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 14),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -22),
            footer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22),
            footer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -22),
            footer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            footer.heightAnchor.constraint(equalToConstant: 48),
        ])
    }

    func group(_ label: String, _ content: UIView, note: UILabel? = nil) {
        let l = UILabel()
        l.text = label.uppercased()
        l.font = .systemFont(ofSize: 12, weight: .semibold)
        l.textColor = .secondaryLabel
        let g = UIStackView(arrangedSubviews: [l, content] + (note.map { [$0] } ?? []))
        g.axis = .vertical
        g.spacing = 8
        stack.addArrangedSubview(g)
    }

    func segmented(_ items: [String], _ selected: Int, _ changed: @escaping (Int) -> Void) -> UISegmentedControl {
        let s = UISegmentedControl(items: items)
        s.selectedSegmentIndex = selected
        if let a = host?.accentSoft { s.selectedSegmentTintColor = a }
        s.addAction(UIAction { _ in changed(s.selectedSegmentIndex) }, for: .valueChanged)
        s.heightAnchor.constraint(equalToConstant: 36).isActive = true
        return s
    }

    func button(_ title: String, primary: Bool = false, image: String? = nil, _ act: @escaping () -> Void) -> UIButton {
        var c: UIButton.Configuration = primary ? .filled() : .gray()
        c.title = title
        c.cornerStyle = .capsule
        if primary, let a = host?.accent { c.baseBackgroundColor = a; c.baseForegroundColor = a.isLight ? .black : .white }
        if let image = image { c.image = host?.icon(image, size: 17); c.imagePadding = 6 }
        let b = UIButton(configuration: c)
        b.addAction(UIAction { _ in act() }, for: .touchUpInside)
        return b
    }

    func note(_ t: String) -> UILabel {
        let l = UILabel()
        l.text = t
        l.font = .systemFont(ofSize: 12)
        l.textColor = .secondaryLabel
        l.numberOfLines = 0
        return l
    }
}

// MARK: Add pages

final class AddPagesController: OrbitSheet {
    static let templates = ["same", "blank", "lined", "dotted", "grid", "cornell"]
    static let sizes: [(id: String, label: String)] = [("same", "Same as this page"), ("a4", "A4"), ("a5", "A5"), ("b5", "B5"), ("letter", "US Letter"), ("legal", "US Legal"), ("tablet", "Tablet 4:3"), ("slide", "Slide 16:9"), ("square", "Square")]
    private var bg = "lined"
    private var size = "same"
    private var landscape = false
    private var whereKey = "after"
    private var count = 1
    private let countLabel = UILabel()
    private var addButton: UIButton!
    private var sizeButton: UIButton!
    private var orient: UISegmentedControl!

    init(host: EditorViewController) { super.init(host: host, title: "Add pages") }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let host = host else { return }
        let cur = host.config.pages.indices.contains(host.currentPage) ? host.config.pages[host.currentPage] : nil
        let isPdf = cur?.fileId != nil
        group("Background", segmented(["Same as this", "Blank", "Lined", "Dotted", "Grid", "Cornell"], 2) { [weak self] i in
            self?.bg = AddPagesController.templates[i]
            self?.refresh()
        }, note: isPdf ? note("“Same as this” adds a clean copy of this page’s PDF background — without your writing.") : nil)
        var sc = UIButton.Configuration.gray()
        sc.cornerStyle = .capsule
        sizeButton = UIButton(configuration: sc)
        sizeButton.showsMenuAsPrimaryAction = true
        sizeButton.menu = UIMenu(children: AddPagesController.sizes.map { s in
            UIAction(title: s.label) { [weak self] _ in self?.size = s.id; self?.refresh() }
        })
        orient = segmented(["Portrait", "Landscape"], 0) { [weak self] i in self?.landscape = i == 1 }
        let sizeRow = UIStackView(arrangedSubviews: [sizeButton, orient])
        sizeRow.spacing = 10
        sizeRow.distribution = .fillEqually
        group("Size", sizeRow)
        group("Where", segmented(["After this page", "Before this page", "At the end"], 0) { [weak self] i in
            self?.whereKey = ["after", "before", "end"][i]
        })
        let minus = button("", image: "minus") { [weak self] in self?.step(-1) }
        let plus = button("", image: "plus") { [weak self] in self?.step(1) }
        countLabel.font = .monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
        countLabel.textAlignment = .center
        let countRow = UIStackView(arrangedSubviews: [minus, countLabel, plus])
        countRow.distribution = .fillEqually
        countRow.heightAnchor.constraint(equalToConstant: 44).isActive = true
        group("How many", countRow)
        footer.addArrangedSubview(button("Cancel") { [weak self] in self?.dismiss(animated: true) })
        addButton = button("Add 1 page", primary: true, image: "plus") { [weak self] in self?.add() }
        footer.addArrangedSubview(addButton)
        refresh()
    }

    private func step(_ d: Int) {
        count = max(1, min(20, count + d))
        refresh()
    }

    private func refresh() {
        guard let host = host else { return }
        let cur = host.config.pages.indices.contains(host.currentPage) ? host.config.pages[host.currentPage] : nil
        let locked = bg == "same" && cur?.fileId != nil
        sizeButton.isEnabled = !locked
        orient.isEnabled = !locked && size != "same"
        sizeButton.configuration?.title = locked ? "Same as this page" : AddPagesController.sizes.first { $0.id == size }?.label
        countLabel.text = "\(count)"
        addButton.configuration?.title = "Add \(count) page\(count == 1 ? "" : "s")"
    }

    private func add() {
        host?.pageCommand("page-add", ["template": bg, "where": whereKey, "count": count, "size": size, "landscape": landscape])
        dismiss(animated: true)
    }
}

// MARK: Export / share / print

final class ExportController: OrbitSheet, UITextFieldDelegate, UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDelegateFlowLayout {
    private var range = min(2, max(0, UserDefaults.standard.integer(forKey: "orbit-export-range"))) // all, this page, flagged, choose (tiles)
    /// the pages picked on the tiles (0-based, any order)
    private var chosen = Set<Int>()
    private var tiles: UICollectionView!
    private let tileBar = UIStackView()
    private let countLabel = UILabel()
    private var share: UIButton?
    // the last choices come back next time (PDF the very first time)
    static let saved = UserDefaults.standard
    private(set) var format = ExportController.saved.string(forKey: "orbit-export-format") ?? "pdf"
    private var mode = ExportController.saved.string(forKey: "orbit-export-mode") ?? "vector"
    private var annotations = ExportController.saved.object(forKey: "orbit-export-annotations") as? Bool ?? true
    private var background = ExportController.saved.object(forKey: "orbit-export-background") as? Bool ?? true
    /// several pictures (Images with more than one page): each its own file, shared together
    private var lastURLs: [URL] = []
    /// Invert colours is on: export it the way it looks (on by default then)
    private var invert = false
    private let custom = UITextField()
    private let progress = UIProgressView(progressViewStyle: .default)
    private var buttons: [UIButton] = []
    private var pending: ((URL, Data, String) -> Void)?
    private var modeRow: UIView!
    /// tapes in the file: as they are, all covered or all removed. Always starts "as they are" (a remembered
    /// "All removed" could hand out the answers); the notebook itself never changes
    static let tapeModes = ["as", "covered", "removed"]
    private(set) var tapes = "as"
    private var tapeRow: UIView!
    private let tapeNote = UILabel()
    private var taped = Set<String>()
    private var selectedIds: [String]
    private var rangeError = UILabel()

    init(host: EditorViewController, selected: [String] = []) {
        selectedIds = selected
        super.init(host: host, title: "Export")
        if !selected.isEmpty {
            range = 3
            chosen = Set(host.config.pages.indices.filter { selected.contains(host.config.pages[$0].id) })
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let host = host else { return }
        let flagged = host.config.pages.filter { $0.flagged }.count
        let seg = segmented(["All", "This page", "Flagged (\(flagged))", "Choose"], range) { [weak self] i in
            guard let self = self else { return }
            self.range = i
            if i < 3 { ExportController.saved.set(i, forKey: "orbit-export-range") }
            // Choose starts from this page when nothing is picked yet
            if i == 3 && self.chosen.isEmpty, host.config.pages.indices.contains(host.currentPage) { self.chosen = [host.currentPage] }
            self.syncTiles(text: true)
            self.refresh()
        }
        seg.accessibilityIdentifier = "export-range"
        // the tiles: tap to pick, drag across (or two fingers) to pick several
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 14
        tiles = UICollectionView(frame: .zero, collectionViewLayout: layout)
        tiles.backgroundColor = .clear
        tiles.register(PageThumbCell.self, forCellWithReuseIdentifier: "p")
        tiles.dataSource = self
        tiles.delegate = self
        tiles.allowsMultipleSelection = true
        tiles.allowsMultipleSelectionDuringEditing = true
        tiles.isEditing = true
        tiles.accessibilityIdentifier = "export-tiles"
        tiles.heightAnchor.constraint(equalToConstant: 300).isActive = true
        countLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        countLabel.textColor = host.accent
        let quick: [(String, () -> Void)] = [
            ("Select all", { [weak self] in self?.chosen = Set(host.config.pages.indices) }),
            ("None", { [weak self] in self?.chosen = [] }),
            ("Flagged", { [weak self] in self?.chosen = Set(host.config.pages.indices.filter { host.config.pages[$0].flagged }) }),
        ]
        tileBar.addArrangedSubview(countLabel)
        tileBar.addArrangedSubview(UIView())
        for (t, act) in quick {
            var c = UIButton.Configuration.plain()
            c.title = t
            c.baseForegroundColor = host.accent
            c.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 6, bottom: 2, trailing: 6)
            let b = UIButton(configuration: c)
            b.addAction(UIAction { [weak self] _ in act(); self?.syncTiles(text: true); self?.refresh() }, for: .touchUpInside)
            tileBar.addArrangedSubview(b)
        }
        custom.placeholder = "Or type pages: 1-3, 5, 8-"
        custom.borderStyle = .roundedRect
        custom.keyboardType = .numbersAndPunctuation
        custom.delegate = self
        custom.accessibilityIdentifier = "export-range-text"
        custom.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            // typing a range lights up its tiles
            if let idx = ExportController.parseRange(self.custom.text ?? "", host.config.pages.count) { self.chosen = Set(idx) }
            else if (self.custom.text ?? "").trimmingCharacters(in: .whitespaces).isEmpty { self.chosen = [] }
            self.syncTiles(text: false)
            self.refresh()
        }, for: .editingChanged)
        rangeError = note("")
        rangeError.textColor = .systemRed
        let pagesBox = UIStackView(arrangedSubviews: [seg, tileBar, tiles, custom, rangeError])
        pagesBox.axis = .vertical
        pagesBox.spacing = 8
        group("Pages", pagesBox)
        let w = UISwitch(), b = UISwitch()
        w.isOn = annotations
        b.isOn = background
        w.addAction(UIAction { [weak self] _ in self?.annotations = w.isOn; ExportController.saved.set(w.isOn, forKey: "orbit-export-annotations"); self?.refresh() }, for: .valueChanged)
        b.addAction(UIAction { [weak self] _ in self?.background = b.isOn; ExportController.saved.set(b.isOn, forKey: "orbit-export-background"); self?.refresh() }, for: .valueChanged)
        func row(_ t: String, _ s: UISwitch) -> UIStackView {
            let l = UILabel()
            l.text = t
            let r = UIStackView(arrangedSubviews: [l, s])
            return r
        }
        var incRows = [row("Writing, shapes, text and cards", w), row("Page background (PDF / paper)", b)]
        if host.config.invert {
            invert = true
            let iv = UISwitch()
            iv.isOn = true
            iv.accessibilityLabel = "Inverted colours"
            iv.addAction(UIAction { [weak self] _ in self?.invert = iv.isOn }, for: .valueChanged)
            incRows.append(row("Inverted colours (as on screen)", iv))
        }
        let inc = UIStackView(arrangedSubviews: incRows)
        inc.axis = .vertical
        inc.spacing = 10
        group("Include", inc)
        // only when a chosen page has a tape
        taped = host.pagesWithTape
        let tapeSeg = segmented(["As they are", "All covered", "All removed"], 0) { [weak self] i in self?.setTapes(ExportController.tapeModes[i]) }
        tapeSeg.accessibilityIdentifier = "export-tapes"
        tapeRow = tapeSeg
        tapeNote.font = .systemFont(ofSize: 12)
        tapeNote.textColor = .secondaryLabel
        tapeNote.numberOfLines = 0
        group("Tapes", tapeSeg, note: tapeNote)
        setTapes("as")
        let formats = ["pdf", "png", "orbit"]
        group("Format", segmented(["PDF", "Images (PNG)", "Samut file"], formats.firstIndex(of: format) ?? 0) { [weak self] i in
            self?.format = formats[i]
            ExportController.saved.set(formats[i], forKey: "orbit-export-format")
            self?.refresh()
        }, note: note("Images: one picture per page. Samut file: the whole notebook (writing, recordings), opens fully editable in Samut, best for sending in LINE."))
        let m = segmented(["Editable (vector)", "Flattened"], mode == "flatten" ? 1 : 0) { [weak self] i in
            self?.mode = i == 0 ? "vector" : "flatten"
            ExportController.saved.set(self?.mode, forKey: "orbit-export-mode")
        }
        modeRow = m
        group("PDF", m, note: note("Editable keeps the PDF’s text selectable and your ink sharp. Flattened turns each page into one picture."))
        progress.isHidden = true
        progress.progressTintColor = host.accent
        stack.addArrangedSubview(progress)
        let present = button("Present", image: "presentation") { [weak self] in self?.present() }
        let print = button("Print", image: "printer") { [weak self] in self?.run(as: self?.format == "orbit" ? "pdf" : nil) { url, data, mime in self?.printFile(data, mime: mime, name: url.lastPathComponent) } }
        let share = button("Share / Save", primary: true, image: "share") { [weak self] in self?.run { url, _, _ in self?.share(url) } }
        self.share = share
        buttons = [present, print, share]
        buttons.forEach { footer.addArrangedSubview($0) }
        syncTiles(text: true)
        refresh()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool { textField.resignFirstResponder(); return true }

    // MARK: tiles

    /// "1, 3-5, 9" for the picked pages
    static func rangeText(_ idx: Set<Int>) -> String {
        var parts: [String] = []
        var run: (Int, Int)?
        for i in idx.sorted() {
            if let r = run, i == r.1 + 1 { run = (r.0, i); continue }
            if let r = run { parts.append(r.0 == r.1 ? "\(r.0 + 1)" : "\(r.0 + 1)-\(r.1 + 1)") }
            run = (i, i)
        }
        if let r = run { parts.append(r.0 == r.1 ? "\(r.0 + 1)" : "\(r.0 + 1)-\(r.1 + 1)") }
        return parts.joined(separator: ", ")
    }

    /// the tiles (and the range box, unless it's being typed in) show what's picked
    private func syncTiles(text: Bool) {
        guard let tiles = tiles else { return }
        if text { custom.text = ExportController.rangeText(chosen) }
        for ip in tiles.indexPathsForSelectedItems ?? [] where !chosen.contains(ip.item) { tiles.deselectItem(at: ip, animated: false) }
        for i in chosen where i < tiles.numberOfItems(inSection: 0) { tiles.selectItem(at: IndexPath(item: i, section: 0), animated: false, scrollPosition: []) }
        for ip in tiles.indexPathsForVisibleItems { configureTile(ip) }
    }

    private func configureTile(_ ip: IndexPath) {
        guard let host = host, let cell = tiles.cellForItem(at: ip) as? PageThumbCell, host.config.pages.indices.contains(ip.item) else { return }
        cell.configure(host: host, page: host.config.pages[ip.item], number: ip.item + 1, current: false, selecting: true, picked: chosen.contains(ip.item), ink: .label)
    }

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection section: Int) -> Int { host?.config.pages.count ?? 0 }

    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: "p", for: ip) as! PageThumbCell
        if let host = host { cell.configure(host: host, page: host.config.pages[ip.item], number: ip.item + 1, current: false, selecting: true, picked: chosen.contains(ip.item), ink: .label) }
        cell.accessibilityLabel = "Page \(ip.item + 1)"
        cell.accessibilityTraits = chosen.contains(ip.item) ? [.button, .selected] : .button
        return cell
    }

    /// six to a row, three in a narrow window
    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        let cols: CGFloat = cv.bounds.width >= 420 ? 6 : 3
        let w = floor((cv.bounds.width - 10 * (cols - 1)) / cols)
        let page = host?.config.pages[safe: ip.item]
        let ratio = CGFloat((page?.height ?? 842) / max(1, page?.width ?? 595))
        return CGSize(width: w, height: w * min(1.6, ratio) + 18)
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) { pick(ip, true) }
    func collectionView(_ cv: UICollectionView, didDeselectItemAt ip: IndexPath) { pick(ip, false) }
    /// a one-finger drag across tiles picks several
    func collectionView(_ cv: UICollectionView, shouldBeginMultipleSelectionInteractionAt ip: IndexPath) -> Bool { true }

    private func pick(_ ip: IndexPath, _ on: Bool) {
        if on { chosen.insert(ip.item) } else { chosen.remove(ip.item) }
        custom.text = ExportController.rangeText(chosen)
        configureTile(ip)
        refresh()
    }

    private var narrowFooter = false
    private var tileWidth: CGFloat = 0

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let t = tiles, t.bounds.width != tileWidth { tileWidth = t.bounds.width; t.collectionViewLayout.invalidateLayout() }
        // a narrow window: the footer buttons show their pictures only (no cut-off words)
        let narrow = footer.bounds.width > 0 && footer.bounds.width / CGFloat(max(1, buttons.count)) < 130
        guard narrow != narrowFooter || buttons.first?.accessibilityLabel == nil else { return }
        narrowFooter = narrow
        let titles = ["Present", "Print", "Share / Save"]
        for (i, b) in buttons.enumerated() where i < titles.count {
            b.accessibilityLabel = titles[i]
            b.configuration?.title = narrow ? nil : titles[i]
        }
        refresh()
    }

    func setTapes(_ mode: String) {
        tapes = mode
        switch mode {
        case "covered": tapeNote.text = "A practice sheet: every tape is covered. Pages with tape become pictures, so nothing under it can be read or copied."
        case "removed": tapeNote.text = "An answer sheet: no tapes. Your notebook keeps them."
        default: tapeNote.text = "Tapes you opened stay open. Words under a tape can still be copied from an editable PDF; choose All covered to hide them."
        }
    }

    /// a chosen page has a tape (an Orbit file always keeps them as they are)
    private func tapesMatter(_ format: String, _ ids: [String]) -> Bool {
        guard format != "orbit", !taped.isEmpty, let pages = host?.config.pages else { return false }
        let wanted = Set(ids)
        return pages.contains { (p: EdPage) -> Bool in wanted.contains(p.id) && taped.contains(p.ownerId) }
    }

    /// the chosen pages, in document order (nil = invalid custom range)
    private func pageIds() -> [String]? {
        guard let host = host else { return nil }
        let pages = host.config.pages
        switch range {
        case 0: return pages.map { $0.id }
        case 1: return pages.indices.contains(host.currentPage) ? [pages[host.currentPage].id] : []
        case 2: return pages.filter { $0.flagged }.map { $0.id }
        default: return chosen.sorted().filter { pages.indices.contains($0) }.map { pages[$0].id }
        }
    }

    /// "1-3, 5, 8-" → 0-based indexes in order without duplicates (ExportDialog.parseRange)
    static func parseRange(_ text: String, _ count: Int) -> [Int]? {
        var out: [Int] = []
        let parts = text.split(whereSeparator: { $0 == "," || $0 == ";" }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if parts.isEmpty { return nil }
        for part in parts {
            var a: Int, b: Int
            if let r = part.firstIndex(where: { "-–—".contains($0) }) {
                let l = part[..<r].trimmingCharacters(in: .whitespaces), h = part[part.index(after: r)...].trimmingCharacters(in: .whitespaces)
                if l.isEmpty && h.isEmpty { return nil }
                guard let la = l.isEmpty ? 1 : Int(l), let hb = h.isEmpty ? count : Int(h) else { return nil }
                a = la; b = hb
            } else if let n = Int(part) { a = n; b = n } else { return nil }
            if a < 1 || b < 1 || a > count || b > count { return nil }
            for i in min(a, b)...max(a, b) where !out.contains(i - 1) { out.append(i - 1) }
        }
        return out
    }

    private func refresh() {
        let ids = pageIds()
        let ok = !(ids ?? []).isEmpty && (annotations || background)
        let typedBad = range == 3 && !(custom.text ?? "").trimmingCharacters(in: .whitespaces).isEmpty && ExportController.parseRange(custom.text ?? "", host?.config.pages.count ?? 0) == nil
        rangeError.text = typedBad ? "Pages like 1-3, 5, 8-" : (!annotations && !background ? "Include at least one of the two." : "")
        rangeError.isHidden = rangeError.text?.isEmpty ?? true
        for v: UIView in [tileBar, tiles, custom] { v.isHidden = range != 3 }
        let n = ids?.count ?? 0
        countLabel.text = "\(chosen.count) of \(host?.config.pages.count ?? 0) pages"
        let st = n > 0 && view.bounds.width >= 460 ? "Share / Save \(n) page\(n == 1 ? "" : "s")" : "Share / Save"
        if !narrowFooter, share?.configuration?.title != st { share?.configuration?.title = st }
        modeRow.superview?.isHidden = format != "pdf"
        tapeRow.superview?.isHidden = !tapesMatter(format, ids ?? [])
        buttons.forEach { $0.isEnabled = ok && pending == nil }
    }

    /// `as`: another format for this once (printing an Orbit file prints its pages as a PDF)
    private func run(as other: String? = nil, _ then: @escaping (URL, Data, String) -> Void) {
        guard let host = host, let ids = pageIds(), !ids.isEmpty else { return }
        let format = other ?? self.format
        lastURLs = []
        pending = then
        progress.isHidden = false
        progress.progress = 0
        refresh()
        host.model.flush()
        let tapeMode: String = tapesMatter(format, ids) ? tapes : "as"
        var cmd: [String: Any] = ["cmd": "export", "pageIds": ids, "format": format, "mode": mode, "annotations": annotations, "background": background,
                                  "invert": invert && format != "orbit", "tapes": tapeMode]
        // washi drawn sharp for this file (older tapes keep a small picture; the notebook isn't changed)
        let washiShows: Bool = tapeMode != "removed" && (annotations || tapeMode == "covered")
        if format != "orbit" && washiShows {
            let wanted = Set(ids)
            let owners = Set(host.config.pages.filter { wanted.contains($0.id) }.map { $0.ownerId })
            cmd["tapePictures"] = host.tapePictures(owners: owners, covered: tapeMode == "covered")
        }
        host.onCommand?(cmd)
    }

    /// the simulator's checks: the PDF Share would make of the chosen pages
    func selfTestMake(_ tapes: String, _ then: @escaping (URL) -> Void) {
        format = "pdf"
        mode = "vector"
        annotations = true
        background = true
        setTapes(tapes)
        refresh()
        run { url, _, _ in then(url) }
    }

    /// from the web: progress, then the file
    func handle(_ d: [String: Any]) {
        if let p = d["exportProgress"] as? Double { progress.setProgress(Float(p), animated: true) }
        guard let e = d["exported"] as? [String: Any] else { return }
        let then = pending
        pending = nil
        progress.isHidden = true
        refresh()
        if let err = e["error"] as? String {
            let a = UIAlertController(title: "Export failed", message: err, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default))
            present(a, animated: true)
            return
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orbit-export", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let files = e["files"] as? [[String: Any]], !files.isEmpty {
            // pictures, one file per page (not a zip): shared, saved to Photos or printed together
            var urls: [URL] = []
            var first = Data()
            for f in files {
                guard let n = f["name"] as? String, let b = f["b64"] as? String, let d = Data(base64Encoded: b) else { continue }
                let u = dir.appendingPathComponent(n)
                try? FileManager.default.removeItem(at: u)
                if (try? d.write(to: u)) != nil { urls.append(u); if first.isEmpty { first = d } }
            }
            guard let u0 = urls.first else { return }
            lastURLs = urls
            then?(u0, first, "image/png")
            return
        }
        guard let name = e["name"] as? String, let b64 = e["b64"] as? String, let data = Data(base64Encoded: b64) else { return }
        let url = dir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        if let merge = e["merge"] as? [Any] {
            // the annotations came as their own PDF: lay them over the original pages here, one page at a
            // time, straight into the file (the original PDF is read from disk, never held in memory whole)
            progress.isHidden = false
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let ok = ExportMerge.write(overlay: data, merge: merge, to: url) { f in
                    DispatchQueue.main.async { self?.progress.setProgress(Float(0.5 + f * 0.5), animated: true) }
                }
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.progress.isHidden = true
                    guard ok, let mapped = try? Data(contentsOf: url, options: .alwaysMapped) else {
                        let a = UIAlertController(title: "Export failed", message: "Couldn’t write the PDF.", preferredStyle: .alert)
                        a.addAction(UIAlertAction(title: "OK", style: .default))
                        self.present(a, animated: true)
                        return
                    }
                    then?(url, mapped, "application/pdf")
                }
            }
            return
        }
        do { try data.write(to: url) } catch { return }
        then?(url, data, e["mime"] as? String ?? "")
    }

    private func share(_ url: URL) {
        let items: [URL] = lastURLs.count > 1 && lastURLs.contains(url) ? lastURLs : [url]
        let a = UIActivityViewController(activityItems: items, applicationActivities: nil)
        a.popoverPresentationController?.sourceView = buttons.last
        a.popoverPresentationController?.sourceRect = buttons.last?.bounds ?? .zero
        present(a, animated: true)
    }

    private func printFile(_ data: Data, mime: String, name: String) {
        let p = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = name
        info.outputType = mime == "application/pdf" ? .general : .photo
        p.printInfo = info
        if lastURLs.count > 1 {
            // several pictures: one print job
            p.printingItems = lastURLs
        } else {
            p.printingItem = data
        }
        if let b = buttons.dropLast().last { p.present(from: b.bounds, in: b, animated: true) }
    }

    private func present() {
        guard let host = host, let ids = pageIds(), !ids.isEmpty else { return }
        let start = max(0, ids.firstIndex(of: host.config.pages.indices.contains(host.currentPage) ? host.config.pages[host.currentPage].id : "") ?? 0)
        let ann = annotations, bg = background
        dismiss(animated: true) {
            host.startPresenting(ids, annotations: ann, background: bg, start: start)
        }
    }
}

// MARK: Present

/// One page at a time, full screen. Finger: swipe, or tap the left / right side. Pencil: laser pointer.
/// Keyboard: ← → space, Home / End, Esc.
final class PresentController: UIViewController {
    weak var host: EditorViewController?
    let ids: [String]
    let annotations: Bool
    let background: Bool
    private(set) var index: Int
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let chrome = UIStackView()
    private let counter = UILabel()
    private var images: [String: UIImage] = [:]
    private var asked = Set<String>()
    private let laser = CAShapeLayer()
    private var trail: [(CGPoint, CFTimeInterval, Int)] = []
    private var stroke = 0
    private var link: CADisplayLink?
    static let laserMs: CFTimeInterval = 0.7

    init(host: EditorViewController, ids: [String], annotations: Bool, background: Bool, start: Int) {
        self.host = host
        self.ids = ids
        self.annotations = annotations
        self.background = background
        index = min(max(0, start), ids.count - 1)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var canBecomeFirstResponder: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        imageView.contentMode = .scaleAspectFit
        imageView.frame = view.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(imageView)
        spinner.color = .white
        spinner.center = view.center
        spinner.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        view.addSubview(spinner)
        laser.fillColor = UIColor(red: 1, green: 0.2, blue: 0.25, alpha: 0.9).cgColor
        laser.shadowColor = UIColor.red.cgColor
        laser.shadowRadius = 8
        laser.shadowOpacity = 0.9
        laser.shadowOffset = .zero
        view.layer.addSublayer(laser)
        func b(_ ic: String, _ label: String, _ act: @escaping () -> Void) -> UIButton {
            let x = UIButton(type: .system)
            x.setImage(Lucide.image(ic, size: 22), for: .normal)
            x.tintColor = .white
            x.accessibilityLabel = label
            x.widthAnchor.constraint(equalToConstant: 48).isActive = true
            x.addAction(UIAction { _ in act() }, for: .touchUpInside)
            return x
        }
        counter.textColor = .white
        counter.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        chrome.addArrangedSubview(b("x", "End presentation") { [weak self] in self?.end() })
        chrome.addArrangedSubview(b("chevron-left", "Previous page") { [weak self] in self?.go(-1) })
        chrome.addArrangedSubview(counter)
        chrome.addArrangedSubview(b("chevron-right", "Next page") { [weak self] in self?.go(1) })
        chrome.spacing = 6
        chrome.alignment = .center
        chrome.backgroundColor = UIColor(white: 0.1, alpha: 0.75)
        chrome.layer.cornerRadius = 24
        chrome.isLayoutMarginsRelativeArrangement = true
        chrome.layoutMargins = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 14)
        chrome.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(chrome)
        NSLayoutConstraint.activate([
            chrome.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            chrome.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            chrome.heightAnchor.constraint(equalToConstant: 48),
        ])
        let l = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
        l.direction = .left
        let r = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
        r.direction = .right
        [l, r].forEach { $0.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]; view.addGestureRecognizer($0) }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        view.addGestureRecognizer(tap)
        show()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(nextPage)),
         UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [], action: #selector(nextPage)),
         UIKeyCommand(input: UIKeyCommand.inputPageDown, modifierFlags: [], action: #selector(nextPage)),
         UIKeyCommand(input: " ", modifierFlags: [], action: #selector(nextPage)),
         UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(prevPage)),
         UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [], action: #selector(prevPage)),
         UIKeyCommand(input: UIKeyCommand.inputPageUp, modifierFlags: [], action: #selector(prevPage)),
         UIKeyCommand(input: UIKeyCommand.inputHome, modifierFlags: [], action: #selector(firstPage)),
         UIKeyCommand(input: UIKeyCommand.inputEnd, modifierFlags: [], action: #selector(lastPage)),
         UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(end))]
    }

    @objc func nextPage() { go(1) }
    @objc func prevPage() { go(-1) }
    @objc func firstPage() { index = 0; show() }
    @objc func lastPage() { index = ids.count - 1; show() }
    @objc func end() {
        link?.invalidate()
        dismiss(animated: true)
    }

    @objc func swiped(_ g: UISwipeGestureRecognizer) { go(g.direction == .left ? 1 : -1) }

    @objc func tapped(_ g: UITapGestureRecognizer) {
        let x = g.location(in: view).x
        if x < view.bounds.width * 0.3 { go(-1) } else if x > view.bounds.width * 0.7 { go(1) } else {
            UIView.animate(withDuration: 0.2) { self.chrome.alpha = self.chrome.alpha > 0 ? 0 : 1 }
        }
    }

    func go(_ d: Int) {
        let n = min(max(0, index + d), ids.count - 1)
        guard n != index else { return }
        index = n
        show()
    }

    private func show() {
        counter.text = "\(index + 1) / \(ids.count)"
        let id = ids[index]
        imageView.image = images[id]
        if images[id] == nil { spinner.startAnimating() } else { spinner.stopAnimating() }
        // this page and the next two
        for k in index..<min(ids.count, index + 3) { ask(ids[k]) }
        if index > 0 { ask(ids[index - 1]) }
    }

    private func ask(_ id: String) {
        guard let host = host, !asked.contains(id), let p = host.config.pages.first(where: { $0.id == id }) else { return }
        asked.insert(id)
        let px = max(view.bounds.width, view.bounds.height) * UIScreen.main.scale
        let scale = px / CGFloat(max(p.width, p.height))
        host.onCommand?(["cmd": "render-page", "pageId": id, "scale": Double(min(4, scale)), "annotations": annotations, "background": background])
    }

    func handle(_ d: [String: Any]) {
        guard let r = d["rendered"] as? [String: Any], let id = r["pageId"] as? String, let b64 = r["png"] as? String else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let data = Data(base64Encoded: b64), let img = UIImage(data: data) else { return }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.images[id] = img
                if self.ids[self.index] == id { self.show() }
            }
        }
    }

    // Pencil: laser pointer that fades like the web's (700 ms)
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, t.type == .pencil else { return super.touchesBegan(touches, with: event) }
        stroke += 1
        add(t, event)
        if link == nil {
            link = CADisplayLink(target: self, selector: #selector(tick))
            link?.add(to: .main, forMode: .common)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, t.type == .pencil else { return super.touchesMoved(touches, with: event) }
        add(t, event)
    }

    private func add(_ t: UITouch, _ e: UIEvent?) {
        let now = CACurrentMediaTime()
        for c in e?.coalescedTouches(for: t) ?? [t] { trail.append((c.location(in: view), now, stroke)) }
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        trail.removeAll { now - $0.1 > PresentController.laserMs }
        let path = CGMutablePath()
        var prev: (CGPoint, Int)?
        for (p, at, s) in trail {
            let k = 1 - (now - at) / PresentController.laserMs
            let r = CGFloat(2 + 4 * k)
            if let q = prev, q.1 == s {
                // fill the gap so the trail is a smooth line
                let d = hypot(p.x - q.0.x, p.y - q.0.y)
                let steps = Int(d / max(1, r * 0.6))
                if steps > 1 { for i in 1..<steps { let f = CGFloat(i) / CGFloat(steps); path.addEllipse(in: CGRect(x: q.0.x + (p.x - q.0.x) * f - r, y: q.0.y + (p.y - q.0.y) * f - r, width: r * 2, height: r * 2)) } }
            }
            path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            prev = (p, s)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        laser.path = path
        CATransaction.commit()
        if trail.isEmpty { link?.invalidate(); link = nil }
    }
}

extension EditorViewController {
    func openAddPages() {
        model.flush()
        present(AddPagesController(host: self), animated: true)
    }

    func openExport(selected: [String] = []) {
        model.flush()
        let e = ExportController(host: self, selected: selected)
        exportSheet = e
        present(e, animated: true)
    }

    func startPresenting(_ ids: [String], annotations: Bool, background: Bool, start: Int) {
        let p = PresentController(host: self, ids: ids, annotations: annotations, background: background, start: start)
        presenter = p
        present(p, animated: true)
    }
}


/// Big PDFs: the original pages are drawn from the file on disk one at a time (vector, nothing rasterised),
/// with the annotations PDF from the web app laid on top, into a PDF written straight to disk.
enum ExportMerge {
    static func write(overlay: Data, merge: [Any], to url: URL, progress: (Double) -> Void) -> Bool {
        guard let provider = CGDataProvider(data: overlay as CFData), let over = CGPDFDocument(provider) else { return false }
        guard let ctx = CGContext(url as CFURL, mediaBox: nil, nil) else { return false }
        var sources: [String: CGPDFDocument] = [:]
        let n = over.numberOfPages
        for i in 0..<n {
            autoreleasepool {
                guard let top = over.page(at: i + 1) else { return }
                let box = top.getBoxRect(.mediaBox)
                var media = CGRect(origin: .zero, size: box.size)
                let info = [kCGPDFContextMediaBox as String: NSData(bytes: &media, length: MemoryLayout<CGRect>.size)] as CFDictionary
                ctx.beginPDFPage(info)
                if i < merge.count, let m = merge[i] as? [String: Any], let fid = m["fileId"] as? String, !fid.isEmpty {
                    let idx = Int(num(m["index"]))
                    if sources[fid] == nil { sources[fid] = CGPDFDocument(OrbitPdf.pdfURL(fid) as CFURL) }
                    if let src = sources[fid]?.page(at: idx + 1) {
                        ctx.saveGState()
                        ctx.concatenate(src.getDrawingTransform(.cropBox, rect: media, rotate: 0, preserveAspectRatio: true))
                        ctx.clip(to: src.getBoxRect(.cropBox))
                        ctx.drawPDFPageSafely(src)
                        ctx.restoreGState()
                    }
                }
                ctx.saveGState()
                ctx.concatenate(top.getDrawingTransform(.mediaBox, rect: media, rotate: 0, preserveAspectRatio: true))
                ctx.drawPDFPageSafely(top)
                ctx.restoreGState()
                ctx.endPDFPage()
            }
            progress(Double(i + 1) / Double(max(1, n)))
        }
        ctx.closePDF()
        return true
    }
}
