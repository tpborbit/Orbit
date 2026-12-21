import UIKit
import PDFKit

/// Search like GoodNotes: this notebook or all notebooks; PDF text, text boxes, handwriting, text in pictures
/// and scanned PDF pages. Handwriting and pictures are read on the iPad (Apple's on-device recognition) once per
/// change and kept in a small index in the app's Caches folder, so later searches are instant.

struct SearchLine: Codable {
    var t: String
    var x: Double, y: Double, w: Double, h: Double
    /// "ink" handwriting, "pic" a picture, "scan" a PDF page without a text layer
    var k: String
    var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

struct SearchPageEntry: Codable {
    var key: String
    var lines: [SearchLine]
}

struct NotebookSearchIndex: Codable {
    var title: String
    var pages: [String: SearchPageEntry]
}

enum SearchIndexStore {
    static var folder: URL {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("OrbitSearch", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func url(_ docId: String) -> URL { folder.appendingPathComponent("\(docId).json") }

    static func load(_ docId: String) -> NotebookSearchIndex? {
        guard let d = try? Data(contentsOf: url(docId)) else { return nil }
        return try? JSONDecoder().decode(NotebookSearchIndex.self, from: d)
    }

    static func save(_ docId: String, _ idx: NotebookSearchIndex) {
        if let d = try? JSONEncoder().encode(idx) { try? d.write(to: url(docId), options: .atomic) }
    }

    /// every notebook that has been read on this iPad
    static func all() -> [(docId: String, index: NotebookSearchIndex)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { u in
            guard let d = try? Data(contentsOf: u), let i = try? JSONDecoder().decode(NotebookSearchIndex.self, from: d) else { return nil }
            return (u.deletingPathExtension().lastPathComponent, i)
        }
    }

    /// stable across launches (Swift's own hash is not)
    static func fnv(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return String(h, radix: 36)
    }

    /// case, accents and Thai tone marks don't stop a match
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

struct SearchResult {
    var docId: String
    var title: String
    var pageId: String?
    var page: Int
    /// "pdf", "text", "ink", "pic", "scan", "title"
    var kind: String
    var snippet: String
    var rects: [CGRect]

    var kindLabel: String {
        switch kind {
        case "pdf": return "PDF text"
        case "text": return "Text box"
        case "ink": return "Handwriting"
        case "pic": return "Text in picture"
        case "scan": return "Scanned page"
        case "title": return "Title"
        default: return kind
        }
    }

    var icon: String {
        switch kind {
        case "pdf": return "doc.text"
        case "text": return "character.textbox"
        case "ink": return "pencil.and.scribble"
        case "pic": return "photo"
        case "scan": return "doc.viewfinder"
        default: return "book.closed"
        }
    }
}

extension EditorViewController {
    /// what a page's handwriting and pictures are now (changes when anything is written, moved or erased)
    func searchKey(_ page: EdPage) -> String {
        let items = model.on(page.ownerId).filter { ($0.isStroke && $0.tool != .highlighter) || $0.type == "image" }
        let s = items.map { "\($0.id)@\($0.raw["updatedAt"] as? String ?? "")" }.sorted().joined(separator: ",")
        return SearchIndexStore.fnv("\(page.fileId ?? "")#\(page.pdfIndex)#" + s)
    }

    /// read the pages that changed since they were last read; `progress(done, total)` on the main thread
    func buildSearchIndex(cancelled: @escaping () -> Bool, progress: @escaping (Int, Int) -> Void, done: @escaping (NotebookSearchIndex) -> Void) {
        var idx = SearchIndexStore.load(config.docId) ?? NotebookSearchIndex(title: config.title, pages: [:])
        idx.title = config.title
        // pages that are gone
        let ids = Set(config.pages.map { $0.id })
        idx.pages = idx.pages.filter { ids.contains($0.key) }
        let todo = config.pages.filter { idx.pages[$0.id]?.key != searchKey($0) }
        if todo.isEmpty { done(idx); return }
        var kitDocs: [String: PDFDocument] = [:]
        var n = 0
        func next() {
            if cancelled() { SearchIndexStore.save(config.docId, idx); return }
            guard n < todo.count else { SearchIndexStore.save(config.docId, idx); done(idx); return }
            let page = todo[n]
            n += 1
            progress(n, todo.count)
            guard let pv = pageViews.first(where: { $0.page.id == page.id }) else { next(); return }
            let key = searchKey(page)
            // what to read on this page: its handwriting, each picture, the page itself when it is a scan
            var jobs: [(img: UIImage, box: CGRect, kind: String)] = []
            let objs = model.on(page.ownerId)
            if let ink = inkImage(objs, on: pv) { jobs.append((ink.0, ink.1, "ink")) }
            for o in objs where o.type == "image" {
                guard let l = pv.makeLayer(o) else { continue }
                let b = o.pageBounds
                guard b.width > 24, b.height > 24 else { continue }
                let fmt = UIGraphicsImageRendererFormat()
                fmt.scale = max(1, min(3, 1800 / max(b.width, b.height)))
                let img = UIGraphicsImageRenderer(size: b.size, format: fmt).image { c in
                    UIColor.white.setFill()
                    c.fill(CGRect(origin: .zero, size: b.size))
                    c.cgContext.translateBy(x: -b.minX, y: -b.minY)
                    l.layoutIfNeeded()
                    l.render(in: c.cgContext)
                }
                jobs.append((img, b, "pic"))
            }
            if page.kind == "pdf", let fid = page.fileId {
                if kitDocs[fid] == nil { kitDocs[fid] = PDFDocument(url: OrbitPdf.pdfURL(fid)) }
                let text = kitDocs[fid]?.page(at: page.pdfIndex)?.string ?? ""
                if text.trimmingCharacters(in: .whitespacesAndNewlines).count < 8, let cg = pdfPage(page) {
                    let w: CGFloat = 1600, h = (w * CGFloat(page.height / max(1, page.width))).rounded()
                    let fmt = UIGraphicsImageRendererFormat()
                    fmt.scale = 1
                    let img = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { r in
                        let c = r.cgContext
                        UIColor.white.setFill()
                        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
                        c.translateBy(x: 0, y: h)
                        c.scaleBy(x: 1, y: -1)
                        let box = cg.getBoxRect(.cropBox)
                        let rot = abs(cg.rotationAngle) % 180 == 90
                        let pw = rot ? box.height : box.width, ph = rot ? box.width : box.height
                        c.scaleBy(x: w / max(1, pw), y: h / max(1, ph))
                        c.concatenate(cg.getDrawingTransform(.cropBox, rect: CGRect(x: 0, y: 0, width: pw, height: ph), rotate: 0, preserveAspectRatio: true))
                        c.drawPDFPageSafely(cg)
                    }
                    jobs.append((img, CGRect(x: 0, y: 0, width: page.width, height: page.height), "scan"))
                }
            }
            var lines: [SearchLine] = []
            func read(_ j: Int) {
                guard j < jobs.count, !cancelled() else {
                    idx.pages[page.id] = SearchPageEntry(key: key, lines: lines)
                    if n % 4 == 0 { SearchIndexStore.save(config.docId, idx) }
                    next()
                    return
                }
                let job = jobs[j]
                EditorViewController.recognize(job.img) { found in
                    for (t, bb) in found {
                        // Vision's box: 0…1, origin bottom-left → the page's points
                        let r = CGRect(x: job.box.minX + bb.minX * job.box.width, y: job.box.minY + (1 - bb.maxY) * job.box.height,
                                       width: bb.width * job.box.width, height: bb.height * job.box.height)
                        lines.append(SearchLine(t: t, x: r.minX, y: r.minY, w: r.width, h: r.height, k: job.kind))
                    }
                    read(j + 1)
                }
            }
            read(0)
        }
        next()
    }

    /// the search panel (a popover from the search button)
    @objc func openSearch() {
        if let p = searchPanel, p.presentingViewController != nil { p.dismiss(animated: true); return }
        let p = SearchPanelController(host: self)
        p.modalPresentationStyle = .popover
        p.preferredContentSize = CGSize(width: 400, height: min(620, view.bounds.height - 140))
        if let pop = p.popoverPresentationController {
            if let pill = topBar.viewWithTag(202), !pill.isHidden, pill.window != nil {
                pop.sourceView = pill
                pop.sourceRect = pill.bounds
            } else {
                pop.sourceView = view
                pop.sourceRect = CGRect(x: view.bounds.width - 60, y: chromeTop + 30, width: 1, height: 1)
            }
            pop.permittedArrowDirections = [.up]
            pop.passthroughViews = [scroll]
        }
        searchPanel = p
        present(p, animated: true)
    }

    func clearSearch() {
        searchHits = []
        pageViews.forEach { $0.searchLayer.path = nil }
    }

    /// PDF text found by the web app (this notebook)
    func showSearchResults(_ d: [String: Any]) {
        let hits = d["hits"] as? [[String: Any]] ?? []
        let list: [SearchResult] = hits.compactMap { h in
            guard let pid = h["pageId"] as? String, let i = config.pages.firstIndex(where: { $0.id == pid }) else { return nil }
            let rects = ((h["rects"] as? [[String: Any]]) ?? []).map { CGRect(x: num($0["x"]), y: num($0["y"]), width: num($0["width"]), height: num($0["height"])) }
            return SearchResult(docId: config.docId, title: config.title, pageId: pid, page: i + 1, kind: "pdf", snippet: h["snippet"] as? String ?? "", rects: rects)
        }
        searchPanel?.pdfResults(q: d["q"] as? String ?? "", list)
    }

    /// light up a result on its page and go there
    func showResult(_ r: SearchResult) {
        clearSearch()
        guard let pid = r.pageId, let i = config.pages.firstIndex(where: { $0.id == pid }) else { return }
        searchHits = [(pid, r.rects)]
        if let v = pageViews.first(where: { $0.page.id == pid }) {
            let p = CGMutablePath()
            for rc in r.rects { p.addRoundedRect(in: rc.insetBy(dx: -2, dy: -2), cornerWidth: 3, cornerHeight: 3) }
            v.searchLayer.path = p
        }
        go(to: i, animated: true)
    }
}

final class SearchPanelController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    weak var host: EditorViewController?
    private let field = UISearchTextField()
    private let scope = UISegmentedControl(items: ["This notebook", "All notebooks"])
    /// only some kinds of result: all · handwriting · typed · PDF · pictures
    private let kinds = UISegmentedControl(items: ["All", "Handwriting", "Typed", "PDF", "Pictures"])
    static var lastKinds = 0
    /// recent searches (shown while the field is empty)
    static var history: [String] {
        get { UserDefaults.standard.stringArray(forKey: "orbit-search-history") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(8)), forKey: "orbit-search-history") }
    }
    private var showingHistory: Bool { query.isEmpty && !SearchPanelController.history.isEmpty }
    private let status = UILabel()
    private let table = UITableView(frame: .zero, style: .plain)
    private var results: [SearchResult] = []
    private var pdf: [SearchResult] = []
    private var local: [SearchResult] = []
    private var index: NotebookSearchIndex?
    private var indexing = false
    private var closed = false
    private var debounce: Timer?
    private var query = ""
    private var allWeb: [SearchResult] = []
    private var allDone = true
    static var lastQuery = ""
    static var lastScope = 0

    init(host: EditorViewController) {
        self.host = host
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Esc closes it too (a keyboard)
    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(closePanel))]
    }
    @objc private func closePanel() { dismiss(animated: true) }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        field.placeholder = "Search text, handwriting, pictures"
        field.returnKeyType = .search
        field.accessibilityIdentifier = "native-search"
        field.text = SearchPanelController.lastQuery
        field.addAction(UIAction { [weak self] _ in self?.typed() }, for: .editingChanged)
        field.addAction(UIAction { [weak self] _ in self?.run() }, for: .editingDidEndOnExit)
        scope.selectedSegmentIndex = SearchPanelController.lastScope
        scope.addAction(UIAction { [weak self] _ in
            SearchPanelController.lastScope = self?.scope.selectedSegmentIndex ?? 0
            self?.run()
        }, for: .valueChanged)
        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabel
        status.numberOfLines = 2
        table.dataSource = self
        table.delegate = self
        table.keyboardDismissMode = .onDrag
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 60
        // a close button beside the search field (tapping the page scrolls it, so it didn't close the panel)
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22)), for: .normal)
        close.tintColor = .secondaryLabel
        close.accessibilityLabel = "Close search"
        close.accessibilityIdentifier = "search-close"
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        close.setContentHuggingPriority(.required, for: .horizontal)
        let fieldRow = UIStackView(arrangedSubviews: [field, close])
        fieldRow.spacing = 8
        fieldRow.alignment = .center
        kinds.apportionsSegmentWidthsByContent = true
        kinds.selectedSegmentIndex = SearchPanelController.lastKinds
        kinds.addAction(UIAction { [weak self] _ in
            SearchPanelController.lastKinds = self?.kinds.selectedSegmentIndex ?? 0
            self?.merge()
        }, for: .valueChanged)
        let top = UIStackView(arrangedSubviews: [fieldRow, scope, kinds, status])
        top.axis = .vertical
        top.spacing = 10
        top.translatesAutoresizingMaskIntoConstraints = false
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)
        view.addSubview(table)
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            top.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            top.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            table.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 8),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        startIndex()
        if !(field.text ?? "").isEmpty { run() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        field.becomeFirstResponder()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil { closed = true }
    }

    /// read handwriting / pictures that changed (in the background, while you type)
    private func startIndex() {
        guard let host = host, !indexing else { return }
        indexing = true
        host.buildSearchIndex(cancelled: { [weak self] in self?.closed ?? true }, progress: { [weak self] d, t in
            self?.status.text = "Reading handwriting and pictures… \(d) of \(t) pages"
        }, done: { [weak self] idx in
            guard let self = self else { return }
            self.index = idx
            self.indexing = false
            self.updateStatus()
            if !self.query.isEmpty { self.searchLocal(); self.merge() }
        })
    }

    private func typed() {
        debounce?.invalidate()
        debounce = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in self?.run() }
    }

    private func run() {
        guard let host = host else { return }
        query = (field.text ?? "").trimmingCharacters(in: .whitespaces)
        SearchPanelController.lastQuery = query
        pdf = []
        allWeb = []
        local = []
        host.clearSearch()
        guard !query.isEmpty else { merge(); return }
        if scope.selectedSegmentIndex == 0 {
            host.onCommand?(["cmd": "search", "q": query])
        } else {
            allDone = false
            host.onCommand?(["cmd": "search-all", "q": query])
        }
        searchLocal()
        merge()
    }

    /// typed text boxes and the read handwriting / pictures
    private func searchLocal() {
        guard let host = host else { return }
        let q = SearchIndexStore.fold(query)
        guard !q.isEmpty else { local = []; return }
        var out: [SearchResult] = []
        let match = { (t: String) in SearchIndexStore.fold(t).contains(q) }
        if scope.selectedSegmentIndex == 0 {
            for (i, p) in host.config.pages.enumerated() {
                for o in host.model.on(p.ownerId) where o.type == "text" {
                    let t = o.data["text"] as? String ?? ""
                    if match(t) { out.append(SearchResult(docId: host.config.docId, title: host.config.title, pageId: p.id, page: i + 1, kind: "text", snippet: snippet(t), rects: [o.pageBounds])) }
                }
                for l in index?.pages[p.id]?.lines ?? [] where match(l.t) {
                    out.append(SearchResult(docId: host.config.docId, title: host.config.title, pageId: p.id, page: i + 1, kind: l.k, snippet: l.t, rects: [l.rect]))
                }
            }
        } else {
            // handwriting and pictures of every notebook read on this iPad (typed text and PDF text come from the app)
            for (docId, idx) in SearchIndexStore.all() {
                let order = docId == host.config.docId ? Dictionary(uniqueKeysWithValues: host.config.pages.enumerated().map { ($1.id, $0) }) : [:]
                for (pid, e) in idx.pages {
                    for l in e.lines where match(l.t) {
                        out.append(SearchResult(docId: docId, title: idx.title, pageId: pid, page: (order[pid] ?? -1) + 1, kind: l.k, snippet: l.t, rects: [l.rect]))
                    }
                }
            }
        }
        local = out
    }

    private func snippet(_ t: String) -> String {
        let flat = t.replacingOccurrences(of: "\n", with: " ")
        guard let r = flat.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) else { return String(flat.prefix(100)) }
        let a = flat.index(r.lowerBound, offsetBy: -40, limitedBy: flat.startIndex) ?? flat.startIndex
        let b = flat.index(r.upperBound, offsetBy: 60, limitedBy: flat.endIndex) ?? flat.endIndex
        return (a > flat.startIndex ? "…" : "") + String(flat[a..<b])
    }

    func pdfResults(q: String, _ list: [SearchResult]) {
        guard q == query else { return }
        pdf = list
        merge()
    }

    func allResults(_ d: [String: Any]) {
        guard (d["q"] as? String ?? "") == query else { return }
        allDone = d["done"] as? Bool ?? true
        allWeb = (d["hits"] as? [[String: Any]] ?? []).map { h in
            SearchResult(docId: h["docId"] as? String ?? "", title: h["title"] as? String ?? "", pageId: h["pageId"] as? String,
                         page: Int(num(h["page"], 0)), kind: h["kind"] as? String ?? "pdf", snippet: h["snippet"] as? String ?? "", rects: [])
        }
        merge()
    }

    private func merge() {
        guard let host = host else { return }
        defer {
            // the kind filter
            let keep: Set<String>? = [nil, ["ink"], ["text", "title"], ["pdf", "scan"], ["pic"]][max(0, kinds.selectedSegmentIndex)]
            if let k = keep { results = results.filter { k.contains($0.kind) }; table.reloadData(); updateStatus() }
        }
        if scope.selectedSegmentIndex == 0 {
            results = (pdf + local).sorted { $0.page != $1.page ? $0.page < $1.page : $0.kind < $1.kind }
        } else {
            // this notebook first, then the others by title
            let cur = host.config.docId
            results = (allWeb + local).sorted {
                if ($0.docId == cur) != ($1.docId == cur) { return $0.docId == cur }
                if $0.title != $1.title { return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
                return $0.page < $1.page
            }
        }
        table.reloadData()
        updateStatus()
    }

    private func updateStatus() {
        guard !indexing else { return }
        if query.isEmpty {
            status.text = "Finds PDF text, typed text, handwriting and text in pictures."
        } else if scope.selectedSegmentIndex == 1 && !allDone {
            status.text = "Searching all notebooks… \(results.count) found so far"
        } else {
            status.text = results.isEmpty ? "No results" : "\(results.count) result\(results.count == 1 ? "" : "s")"
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { showingHistory ? SearchPanelController.history.count : results.count }
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { showingHistory ? "Recent searches" : nil }

    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        if showingHistory {
            let c = UITableViewCell(style: .default, reuseIdentifier: nil)
            var cfg = c.defaultContentConfiguration()
            cfg.text = SearchPanelController.history[ip.row]
            cfg.image = UIImage(systemName: "clock.arrow.circlepath")
            cfg.imageProperties.tintColor = .secondaryLabel
            c.contentConfiguration = cfg
            return c
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "r") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "r")
        let r = results[ip.row]
        var c = cell.defaultContentConfiguration()
        let other = scope.selectedSegmentIndex == 1
        let where_ = r.page > 0 ? "Page \(r.page)" : (r.kind == "title" ? "" : "Page")
        c.text = ([other ? r.title : nil, where_.isEmpty ? nil : where_, r.kindLabel].compactMap { $0 }).joined(separator: " · ")
        c.textProperties.font = .systemFont(ofSize: 13, weight: .semibold)
        c.textProperties.color = .secondaryLabel
        let s = NSMutableAttributedString(string: r.snippet, attributes: [.font: UIFont.systemFont(ofSize: 15), .foregroundColor: UIColor.label])
        if let range = r.snippet.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            s.addAttributes([.font: UIFont.systemFont(ofSize: 15, weight: .bold), .backgroundColor: UIColor.systemYellow.withAlphaComponent(0.4)], range: NSRange(range, in: r.snippet))
        }
        c.secondaryAttributedText = s
        c.secondaryTextProperties.numberOfLines = 3
        c.image = UIImage(systemName: r.icon)
        c.imageProperties.tintColor = host?.accent ?? .systemBlue
        cell.contentConfiguration = c
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        guard let host = host else { return }
        if showingHistory {
            field.text = SearchPanelController.history[ip.row]
            run()
            return
        }
        // remember what was searched for (most recent first)
        SearchPanelController.history = [query] + SearchPanelController.history.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        let r = results[ip.row]
        field.resignFirstResponder()
        if r.docId == host.config.docId {
            host.showResult(r)
        } else {
            // another notebook: open it at that page
            dismiss(animated: false)
            host.close("open:\(r.docId)" + (r.pageId.map { "#\($0)" } ?? ""))
        }
    }
}
