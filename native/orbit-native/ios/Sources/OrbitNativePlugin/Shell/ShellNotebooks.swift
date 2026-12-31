import UIKit
import UniformTypeIdentifiers

/// Native Notebooks (the home of Orbit): Today canvas and continue, then real folders you tap into (folders inside
/// folders, a path at the top), then the notebooks in the folder you're in. Favourites and search look everywhere.
final class ShellNotebooks: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UICollectionViewDragDelegate, UICollectionViewDropDelegate {
    weak var root: ShellRootView?
    private var st = ShellState()
    /// the folder you're in ("" = the top) — remembered, so Notebooks opens where you left it
    private(set) var folder = UserDefaults.standard.string(forKey: "orbit-shell-folder") ?? "" {
        didSet { UserDefaults.standard.set(folder, forKey: "orbit-shell-folder") }
    }
    private var favourites = false
    private var query = ""
    /// Select: tap notebooks to pick several, then move / favourite / delete them together
    private(set) var selecting = false
    private(set) var picked = Set<String>()
    /// folders picked in Select mode
    private(set) var pickedFolders = Set<String>()
    private var shown: [ShellDoc] = []
    private var subfolders: [ShellFolder] = []
    private var recent: [ShellDoc] = []
    private var asked = Set<String>()
    /// matches inside notebooks: PDF text, typed text, handwriting and text in pictures
    struct Hit { var docId = "", title = "", pageId = "", page = 0, kind = "", snippet = "" }
    private var hits: [Hit] = []
    private var localHits: [Hit] = []
    private var webHits: [Hit] = []
    private var searching = false
    private var searchTimer: Timer?
    /// where a new notebook or import goes by default
    var filter: String { folder }
    private let top = ShellNotebooksTop()
    /// Paper: the folders listed down the left, and a note to yourself
    private let paperSide = ShellPaperFolders()
    /// an empty folder, no favourites, nothing found: said in words, with the next thing to do
    private var nothing: UIView?
    private var nothingKey = ""
    private lazy var grid: UICollectionView = {
        let l = UICollectionViewFlowLayout()
        let c = UICollectionView(frame: .zero, collectionViewLayout: l)
        c.backgroundColor = .clear
        c.alwaysBounceVertical = true
        c.dataSource = self
        c.delegate = self
        c.register(ShellDocCell.self, forCellWithReuseIdentifier: "doc")
        c.register(ShellRecentCell.self, forCellWithReuseIdentifier: "recent")
        c.register(ShellRecentStrip.self, forCellWithReuseIdentifier: "strip")
        c.register(ShellFolderCell.self, forCellWithReuseIdentifier: "folder")
        c.register(ShellHitCell.self, forCellWithReuseIdentifier: "hit")
        c.register(ShellLabelHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "head")
        c.keyboardDismissMode = .onDrag
        c.accessibilityIdentifier = "shell-notebooks"
        // hold and drag a notebook or folder onto a folder; drop files from other apps here
        c.dragDelegate = self
        c.dropDelegate = self
        c.dragInteractionEnabled = true
        return c
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(grid)
        addSubview(top)
        addSubview(paperSide)
        top.owner = self
        paperSide.owner = self
    }
    required init?(coder: NSCoder) { fatalError() }

    /// the white at each side, the same as every other page's (less in a narrow window)
    static func margin(_ width: CGFloat) -> CGFloat { width < 500 ? 16 : 28 }

    private var lastW: CGFloat = 0
    override func layoutSubviews() {
        super.layoutSubviews()
        if abs(bounds.width - lastW) > 1 {
            lastW = bounds.width
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.top.set(self.st, folder: self.folder, favourites: self.favourites, query: self.query)
            }
        }
        let th: CGFloat = 164
        let paper = st.theme.paper
        top.frame = CGRect(x: 0, y: safeAreaInsets.top + 8, width: bounds.width, height: th)
        let y = top.frame.maxY
        // Split View / narrow: no Paper folder column, so the notebooks keep their room
        let side: CGFloat = paper && bounds.width >= 760 ? 250 : 0
        paperSide.isHidden = side == 0
        paperSide.frame = CGRect(x: 28, y: y + 4, width: 220, height: bounds.height - y - 10)
        grid.frame = CGRect(x: side, y: y, width: bounds.width - side, height: bounds.height - y)
        grid.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 40, right: 0)
        grid.collectionViewLayout.invalidateLayout()
        if let n = nothing {
            // under the Today canvas strip at the top of the library
            let from: CGFloat = atHome ? 170 : 20
            let h = n.systemLayoutSizeFitting(CGSize(width: grid.frame.width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
            n.frame = CGRect(x: 0, y: from, width: grid.frame.width, height: h)
        }
    }

    /// shows (or takes away) the words for an empty place
    private func updateNothing() {
        let q = query.trimmingCharacters(in: .whitespaces)
        let bare = shown.isEmpty && subfolders.isEmpty && q.isEmpty && !selecting
        let t = st.theme
        let place = favourites ? "fav" : folder.isEmpty ? "top" : "folder"
        let key = bare ? "\(place)|\(t.dark)|\(t.style)|\(t.accent)" : ""
        guard key != nothingKey else { return }
        nothingKey = key
        nothing?.removeFromSuperview()
        nothing = nil
        guard bare else { return }
        let new: (String, String, () -> Void) = ("New notebook", "plus", { [weak self] in self?.newNotebook() })
        let v: UIView
        switch place {
        case "fav": v = shellEmptyState("star", "No favourites yet", "Tap the arrow by a notebook’s name, then Add to favourites.", theme: t, top: 40)
        case "top": v = shellEmptyState("books.vertical", "Your notebooks live here", "Start a new one, or bring in a PDF, Word or PowerPoint file with Import.", theme: t, top: 40, action: new)
        default: v = shellEmptyState("folder", "This folder is empty", "Start a notebook in it, or hold and drag one here from your library.", theme: t, top: 40, action: new)
        }
        // (in the grid, so a notebook dragged onto it still lands in this folder)
        grid.addSubview(v)
        nothing = v
        setNeedsLayout()
    }

    func apply(_ s: ShellState) {
        st = s
        SavedCovers.tidy(s.docs.filter { !$0.locked }.map { $0.id }, any: !s.docs.isEmpty)
        if !folder.isEmpty && !st.folders.contains(where: { $0.id == folder }) { folder = "" }
        recompute()
        top.set(st, folder: folder, favourites: favourites, query: query)
        if st.theme.paper { paperSide.set(st, folder: folder) }
        grid.reloadData()
        setNeedsLayout()
    }

    func open(folder id: String) {
        folder = id
        favourites = false
        query = ""
        top.clearSearch()
        recompute()
        top.set(st, folder: folder, favourites: favourites, query: query)
        if st.theme.paper { paperSide.set(st, folder: folder) }
        grid.reloadData()
        grid.setContentOffset(.zero, animated: false)
        OrbitMotion.arrive(grid, dy: 10)
    }

    /// where a notebook's cover is on screen now (it closes back into it)
    func coverRect(_ id: String) -> CGRect? {
        for c in grid.visibleCells {
            if let d = c as? ShellDocCell, let ip = grid.indexPath(for: d), ip.section > 1, ip.section != 3, shown.indices.contains(ip.item), shown[ip.item].id == id { return d.coverView.convert(d.coverView.bounds, to: nil) }
        }
        return nil
    }

    func focusSearch() { top.focusSearch() }

    func setSelecting(_ on: Bool, with id: String? = nil) {
        selecting = on
        picked = []
        pickedFolders = []
        if on, let id = id { if st.folders.contains(where: { $0.id == id }) { pickedFolders.insert(id) } else { picked.insert(id) } }
        updateNothing()
        top.set(st, folder: folder, favourites: favourites, query: query)
        grid.reloadData()
    }

    func selectAll() {
        let everything = picked.count == shown.count && pickedFolders.count == subfolders.count
        picked = everything ? [] : Set(shown.map { $0.id })
        pickedFolders = everything ? [] : Set(subfolders.map { $0.id })
        top.set(st, folder: folder, favourites: favourites, query: query)
        grid.reloadSections(IndexSet([1, 2]))
    }

    /// "2 folders, 1 notebook"
    var pickedSummary: String {
        var parts: [String] = []
        if !pickedFolders.isEmpty { parts.append("\(pickedFolders.count) folder\(pickedFolders.count == 1 ? "" : "s")") }
        if !picked.isEmpty { parts.append("\(picked.count) notebook\(picked.count == 1 ? "" : "s")") }
        return parts.joined(separator: ", ")
    }

    func movePicked() {
        let ids = Array(picked), fids = Array(pickedFolders)
        guard !ids.isEmpty || !fids.isEmpty else { return }
        // a folder can't go inside itself (or a folder inside it)
        let blocked = fids.count == 1 ? fids[0] : nil
        askWhere(title: "Move to", subtitle: pickedSummary, button: "Move here", start: folder, excluding: blocked) { [weak self] id in
            guard let self = self else { return }
            for f in fids where f != id && !self.path(id).contains(where: { $0.id == f }) { OrbitShell.command("moveFolder", ["id": f, "parentId": id]) }
            for d in ids { OrbitShell.command("moveDoc", ["id": d, "folderId": id]) }
            self.setSelecting(false)
        }
    }

    func colourPicked(_ c: String) {
        for f in pickedFolders { OrbitShell.command("folderColor", ["id": f, "color": c]) }
        setSelecting(false)
    }

    func favouritePicked() {
        let docs = st.docs.filter { picked.contains($0.id) }
        let on = !docs.allSatisfy { $0.favorite }
        for d in docs { OrbitShell.command("favoriteDoc", ["id": d.id, "on": on]) }
        setSelecting(false)
    }

    func deletePicked() {
        let ids = Array(picked), fids = Array(pickedFolders)
        guard !ids.isEmpty || !fids.isEmpty, let vc = window?.rootViewController.map({ var v = $0; while let p = v.presentedViewController { v = p }; return v }) else { return }
        let title = fids.isEmpty ? "Move \(ids.count) notebook\(ids.count == 1 ? "" : "s") to the Recycle Bin?" : "Delete \(pickedSummary)?"
        let msg = fids.isEmpty ? "You can put them back from the Recycle Bin." : ids.isEmpty ? "The notebooks inside the folders stay in your library." : "The notebooks inside the folders stay in your library. The picked notebooks go to the Recycle Bin."
        let a = UIAlertController(title: title, message: msg, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: fids.isEmpty ? "Move to Recycle Bin" : "Delete", style: .destructive) { [weak self] _ in
            for f in fids { OrbitShell.command("deleteFolder", ["id": f]) }
            for d in ids { OrbitShell.command("deleteDoc", ["id": d]) }
            self?.setSelecting(false)
        })
        vc.present(a, animated: true)
    }

    func path(_ id: String) -> [ShellFolder] {
        var out: [ShellFolder] = []
        var cur = st.folders.first { $0.id == id }
        while let c = cur, out.count < 20 {
            out.insert(c, at: 0)
            cur = st.folders.first { $0.id == c.parentId }
        }
        return out
    }

    private func children(_ id: String) -> [ShellFolder] {
        st.folders.filter { f in id.isEmpty ? (f.parentId.isEmpty || !st.folders.contains { $0.id == f.parentId }) : f.parentId == id }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func counts(_ f: ShellFolder) -> String {
        let sub = st.folders.filter { $0.parentId == f.id }.count
        let n = st.docs.filter { $0.folderId == f.id }.count
        var parts: [String] = []
        if sub > 0 { parts.append("\(sub) folder\(sub == 1 ? "" : "s")") }
        parts.append("\(n) notebook\(n == 1 ? "" : "s")")
        return parts.joined(separator: " · ")
    }

    private var atHome: Bool { folder.isEmpty && !favourites && query.trimmingCharacters(in: .whitespaces).isEmpty }

    private func recompute() {
        // planner notebooks too (they also show in the Planner): a notebook you add to a folder is always there
        let docs = st.docs
        recent = Array(docs.sorted { $0.updatedAt > $1.updatedAt }.prefix(15))
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            subfolders = st.folders.filter { $0.name.lowercased().contains(q) }
            shown = st.docs.filter { $0.title.lowercased().contains(q) }
        } else if favourites {
            subfolders = []
            shown = docs.filter { $0.favorite }
        } else {
            subfolders = children(folder)
            let known = Set(st.folders.map { $0.id })
            shown = docs.filter { folder.isEmpty ? ($0.folderId.isEmpty || !known.contains($0.folderId)) : $0.folderId == folder }
        }
        shown.sort { $0.updatedAt > $1.updatedAt }
        updateNothing()
    }

    func fileReady(_ id: String) {
        guard !isHidden else { return }
        grid.reloadData()
    }

    // MARK: from the top bar

    func pick(_ f: String) {
        if f == "★" {
            favourites.toggle()
            if favourites { folder = "" }
        } else {
            open(folder: f)
            return
        }
        recompute()
        top.set(st, folder: folder, favourites: favourites, query: query)
        grid.reloadData()
    }

    func search(_ q: String) {
        query = q
        recompute()
        // inside the notebooks too (after a short pause in typing)
        searchTimer?.invalidate()
        webHits = []
        localHits = []
        hits = []
        let t = q.trimmingCharacters(in: .whitespaces)
        searching = t.count >= 2
        if searching {
            searchTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
                guard let self = self, self.query.trimmingCharacters(in: .whitespaces) == t else { return }
                self.localHits = self.searchHandwriting(t)
                self.mergeHits()
                OrbitShell.command("searchAll", ["q": t])
            }
        }
        // only the grid changes: the search field above keeps the keyboard
        UIView.performWithoutAnimation { grid.reloadData() }
    }

    /// handwriting and text in pictures, read on this iPad
    private func searchHandwriting(_ q: String) -> [Hit] {
        let f = SearchIndexStore.fold(q)
        var out: [Hit] = []
        for (docId, idx) in SearchIndexStore.all() where st.doc(docId) != nil {
            let pages = st.doc(docId)?.pageIds ?? []
            for (pid, e) in idx.pages {
                for l in e.lines where SearchIndexStore.fold(l.t).contains(f) {
                    out.append(Hit(docId: docId, title: st.doc(docId)?.title ?? idx.title, pageId: pid, page: (pages.firstIndex(of: pid) ?? -1) + 1, kind: l.k, snippet: l.t))
                    break
                }
            }
        }
        return out
    }

    func searchResults(_ d: [String: Any]) {
        guard (d["q"] as? String ?? "") == query.trimmingCharacters(in: .whitespaces) else { return }
        webHits = (d["hits"] as? [[String: Any]] ?? []).compactMap { h in
            let k = h["kind"] as? String ?? ""
            guard k != "title" else { return nil }
            return Hit(docId: h.str("docId"), title: h.str("title"), pageId: h.str("pageId"), page: Int(h.num("page")), kind: k, snippet: h.str("snippet"))
        }
        searching = !(d["done"] as? Bool ?? true)
        mergeHits()
    }

    private func mergeHits() {
        hits = (webHits + localHits).sorted { $0.title != $1.title ? $0.title < $1.title : $0.page < $1.page }
        UIView.performWithoutAnimation { grid.reloadSections(IndexSet(integer: 3)) }
    }

    // MARK: sections: 0 = Today canvas + continue (at the top only), 1 = folders, 2 = notebooks

    func numberOfSections(in collectionView: UICollectionView) -> Int { 4 }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        switch section {
        case 0: return atHome ? 1 : 0   // one strip: Today canvas + your recent notebooks, scrolling sideways
        // the New folder tile only beside other folders (it's also next to Import at the top)
        case 1: return subfolders.isEmpty ? 0 : subfolders.count + (query.isEmpty && !favourites && !selecting ? 1 : 0)
        case 2: return shown.count
        default: return query.trimmingCharacters(in: .whitespaces).count >= 2 ? max(hits.count, 1) : 0
        }
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let t = st.theme
        switch ip.section {
        case 0:
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "strip", for: ip) as! ShellRecentStrip
            c.set(recent, theme: t, owner: self)
            return c
        case 1:
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "folder", for: ip) as! ShellFolderCell
            if ip.item < subfolders.count {
                let f = subfolders[ip.item]
                c.set(f.name, sub: counts(f), color: shellColor(f.color.isEmpty ? ShellFolderShape.defaultColour : f.color), theme: t, menu: selecting ? nil : folderMenu(f))
                c.mark(selecting ? pickedFolders.contains(f.id) : nil, theme: t)
            } else {
                c.setNew(t)
            }
            return c
        case 3:
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "hit", for: ip) as! ShellHitCell
            if hits.isEmpty {
                c.set(title: searching ? "Searching inside your notebooks…" : "Nothing inside your notebooks matches", page: "", snippet: "", kind: "", query: "", theme: t)
            } else {
                let h = hits[ip.item]
                c.set(title: h.title, page: h.page > 0 ? "Page \(h.page)" : "", snippet: h.snippet, kind: h.kind, query: query, theme: t)
            }
            return c
        default:
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "doc", for: ip) as! ShellDocCell
            let d = shown[ip.item]
            c.set(d, theme: t, folder: (favourites || !query.isEmpty) ? st.folders.first { $0.id == d.folderId } : nil, cover: cover(d), menu: selecting ? nil : menu(for: d))
            c.mark(selecting ? picked.contains(d.id) : nil, theme: t)
            return c
        }
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at ip: IndexPath) -> UICollectionReusableView {
        let h = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "head", for: ip) as! ShellLabelHeader
        let text: String
        switch ip.section {
        case 0: text = "Continue where you left off"
        case 1: text = query.isEmpty ? "Folders" : "Folders found"
        case 3: text = "Inside your notebooks: text, handwriting and pictures"
        default: text = !query.isEmpty ? "Notebooks found" : favourites ? "Favourites" : folder.isEmpty ? "Notebooks" : "In this folder"
        }
        h.set(text, theme: st.theme)
        return h
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, referenceSizeForHeaderInSection section: Int) -> CGSize {
        let n = self.collectionView(collectionView, numberOfItemsInSection: section)
        return CGSize(width: collectionView.bounds.width, height: n == 0 ? 0 : 40)
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
        let n = self.collectionView(collectionView, numberOfItemsInSection: section)
        if section == 0 { return n == 0 ? .zero : UIEdgeInsets(top: 4, left: 0, bottom: 18, right: 0) }
        return n == 0 ? .zero : UIEdgeInsets(top: 4, left: ShellNotebooks.margin(bounds.width), bottom: 18, right: ShellNotebooks.margin(bounds.width))
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, minimumInteritemSpacingForSectionAt section: Int) -> CGFloat { 16 }
    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, minimumLineSpacingForSectionAt section: Int) -> CGFloat { section == 3 ? 8 : 18 }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        let w = collectionView.bounds.width - ShellNotebooks.margin(bounds.width) * 2
        if ip.section == 0 { return CGSize(width: collectionView.bounds.width, height: 96) }
        if ip.section == 3 { return CGSize(width: w, height: 64) }
        if ip.section == 1 {
            // big folders, like Goodnotes: same columns as the notebooks
            let n = max(w < 500 ? 2 : 3, floor((w + 16) / 150))
            let cw = floor((w - 16 * (n - 1)) / n)
            return CGSize(width: cw, height: cw * 0.78 + 46)
        }
        let n = max(w < 500 ? 2 : 3, floor((w + 16) / 150))
        let cw = floor((w - 16 * (n - 1)) / n)
        return CGSize(width: cw, height: cw * 4 / 3 + 46)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt ip: IndexPath) {
        switch ip.section {
        case 0:
            break   // the strip's own tiles open things
        case 1:
            if selecting, ip.item < subfolders.count {
                let id = subfolders[ip.item].id
                if pickedFolders.contains(id) { pickedFolders.remove(id) } else { pickedFolders.insert(id) }
                top.set(st, folder: folder, favourites: favourites, query: query)
                grid.reloadItems(at: [ip])
                return
            }
            if ip.item < subfolders.count { open(folder: subfolders[ip.item].id) } else { newFolder() }
        case 3:
            guard ip.item < hits.count else { return }
            let h = hits[ip.item]
            OrbitShell.command("openDoc", h.pageId.isEmpty ? ["id": h.docId] : ["id": h.docId, "pageId": h.pageId])
        default:
            let id = shown[ip.item].id
            if selecting {
                if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
                top.set(st, folder: folder, favourites: favourites, query: query)
                grid.reloadItems(at: [ip])
                return
            }
            if let c = collectionView.cellForItem(at: ip) as? ShellDocCell { OrbitZoom.tapped(id, cover: c.coverView) }
            OrbitShell.command("openDoc", ["id": id])
        }
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemAt ip: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        if ip.section == 0 || ip.section == 3 || selecting { return nil }
        if ip.section == 1 {
            guard ip.item < subfolders.count else { return nil }
            let f = subfolders[ip.item]
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in self?.folderMenu(f) }
        }
        let d = shown[ip.item]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in self?.menu(for: d) }
    }

    /// the notebook open in the editor right now (shown over the app), if any
    static func openEditor() -> EditorViewController? {
        var top = OrbitShell.root?.host
        while let p = top?.presentedViewController {
            if let e = p as? EditorViewController { return e }
            if let n = p as? UINavigationController, let e = n.viewControllers.first as? EditorViewController { return e }
            top = p
        }
        return nil
    }

    // MARK: files from other apps (shared, "Open in Orbit", dropped)

    /// a file the app was handed: ask where it goes, then bring it in
    func incoming(_ key: String, name: String) {
        var opts: [String: Any] = [:]
        // the file is held by THIS window's web app: the answer must go back to it, even when iPadOS opened the
        // file in a new Orbit window, or another window was the last one touched
        let mine = sequence(first: self as UIView, next: { $0.superview }).first { $0 is ShellRootView } as? ShellRootView
        if let r = mine { OrbitShell.touch(r) }
        askWhere(title: "Where should this go?", subtitle: name, button: "Import here", start: folder, importing: true, extra: { opts = $0 }) { id in
            if let r = mine { OrbitShell.touch(r) }
            OrbitShell.command("importIncoming", ["key": key, "name": name, "folderId": id].merging(opts) { a, _ in a })
            OrbitShell.root?.toast("Importing “\(name)”…")
        }
    }

    static let fileTypes: [UTType] = [.pdf, .image, .data]

    /// files dropped from Files, Mail, Safari… (copied, then the same import as Files)
    func importDropped(_ providers: [NSItemProvider], into target: String?) {
        let group = DispatchGroup()
        var urls: [URL] = []
        let lock = NSLock()
        for p in providers {
            let type = p.registeredTypeIdentifiers.first { id in [UTType.pdf, .image, .data].contains { UTType(id)?.conforms(to: $0) ?? false } } ?? UTType.data.identifier
            group.enter()
            p.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                defer { group.leave() }
                guard let url = url else { return }
                let name = p.suggestedName.map { n in n.contains(".") ? n : n + "." + (url.pathExtension.isEmpty ? (UTType(type)?.preferredFilenameExtension ?? "pdf") : url.pathExtension) } ?? url.lastPathComponent
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("drop-\(UUID().uuidString.prefix(6))-\(name)")
                try? FileManager.default.copyItem(at: url, to: dest)
                lock.lock(); urls.append(dest); lock.unlock()
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self = self, !urls.isEmpty else { return }
            let names = urls.map { String($0.lastPathComponent.split(separator: "-", maxSplits: 2).last ?? Substring($0.lastPathComponent)) }
            let send = { (id: String, opts: [String: Any]) in
                OrbitShell.command("importPaths", ["paths": urls.map { $0.path }, "names": names, "folderId": id].merging(opts) { a, _ in a })
                OrbitShell.root?.toast("Importing \(urls.count) file\(urls.count == 1 ? "" : "s")…")
            }
            // dropped on a folder: straight in there; elsewhere: ask
            if let t = target { send(t, [:]); return }
            var opts: [String: Any] = [:]
            self.askWhere(title: "Where should \(urls.count == 1 ? "this" : "these") go?", subtitle: names.joined(separator: ", "), button: "Import here", start: self.folder, importing: true, extra: { opts = $0 }) { id in send(id, opts) }
        }
    }

    // MARK: drag notebooks and folders onto folders

    func collectionView(_ collectionView: UICollectionView, itemsForBeginning session: UIDragSession, at ip: IndexPath) -> [UIDragItem] {
        var key = ""
        if ip.section == 1, ip.item < subfolders.count { key = "folder:" + subfolders[ip.item].id }
        if ip.section == 2 { key = "doc:" + shown[ip.item].id }
        guard !key.isEmpty else { return [] }
        let p = NSItemProvider()
        if key.hasPrefix("doc:"), let d = st.doc(String(key.dropFirst(4))) {
            // drag a notebook out of Orbit's window: a new window for it
            p.registerObject(OrbitWindows.activity(d.id, title: d.title), visibility: .all)
            p.suggestedName = d.title
        }
        let item = UIDragItem(itemProvider: p)
        item.localObject = key
        return [item]
    }

    func collectionView(_ collectionView: UICollectionView, canHandle session: UIDropSession) -> Bool {
        session.localDragSession != nil || session.hasItemsConforming(toTypeIdentifiers: [UTType.pdf.identifier, UTType.image.identifier, UTType.data.identifier])
    }

    private func folderAt(_ ip: IndexPath?) -> ShellFolder? {
        guard let ip = ip, ip.section == 1, ip.item < subfolders.count else { return nil }
        return subfolders[ip.item]
    }

    func collectionView(_ collectionView: UICollectionView, dropSessionDidUpdate session: UIDropSession, withDestinationIndexPath ip: IndexPath?) -> UICollectionViewDropProposal {
        if session.localDragSession != nil {
            guard let f = folderAt(ip) else { return UICollectionViewDropProposal(operation: .forbidden) }
            let key = session.localDragSession?.items.first?.localObject as? String ?? ""
            if key == "folder:" + f.id { return UICollectionViewDropProposal(operation: .forbidden) }
            return UICollectionViewDropProposal(operation: .move, intent: .insertIntoDestinationIndexPath)
        }
        return folderAt(ip) != nil ? UICollectionViewDropProposal(operation: .copy, intent: .insertIntoDestinationIndexPath) : UICollectionViewDropProposal(operation: .copy)
    }

    func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {
        let target = folderAt(coordinator.destinationIndexPath)
        if coordinator.session.localDragSession != nil {
            guard let f = target else { return }
            for item in coordinator.items {
                guard let key = item.dragItem.localObject as? String else { continue }
                move(key, to: f.id, name: f.name)
            }
            return
        }
        importDropped(coordinator.items.map { $0.dragItem.itemProvider }, into: target?.id)
    }

    /// a notebook or folder dropped on a folder (here, in the sidebar, or on the path at the top)
    func move(_ key: String, to folderId: String, name: String) {
        if key.hasPrefix("doc:") {
            OrbitShell.command("moveDoc", ["id": String(key.dropFirst(4)), "folderId": folderId])
        } else if key.hasPrefix("folder:") {
            let id = String(key.dropFirst(7))
            guard id != folderId else { return }
            OrbitShell.command("moveFolder", ["id": id, "parentId": folderId])
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        OrbitShell.root?.toast("Moved to \(name.isEmpty ? "Notebooks" : name)")
    }

    /// "Where should this go?": every folder, inside one another
    func askWhere(title: String, subtitle: String, button: String, start: String, excluding: String? = nil, importing: Bool = false, extra: (([String: Any]) -> Void)? = nil, _ done: @escaping (String) -> Void) {
        let vc = ShellFolderPicker(title: title, subtitle: subtitle, button: button, selected: start, excluding: excluding, done: done)
        vc.importing = importing
        vc.onExtra = extra
        if importing, let ed = ShellNotebooks.openEditor(), ed.config.pages.indices.contains(ed.currentPage) {
            vc.intoDoc = (ed.config.docId, ed.config.title, ed.config.pages[ed.currentPage].id)
            vc.importAs = "into"
        }
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }

    func menu(for d: ShellDoc) -> UIMenu {
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Open", image: UIImage(systemName: "book")) { _ in OrbitShell.command("openDoc", ["id": d.id]) },
                UIAction(title: "Open in new window", image: UIImage(systemName: "rectangle.split.2x1"), attributes: UIApplication.shared.supportsMultipleScenes ? [] : .hidden) { _ in OrbitShell.command("newWindow", ["id": d.id]) },
            ]),
            UIAction(title: "Select", image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in self?.setSelecting(true, with: d.id) },
            UIAction(title: "Rename…", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.rename(d) },
            UIAction(title: d.favorite ? "Remove from favourites" : "Add to favourites", image: UIImage(systemName: d.favorite ? "star.slash" : "star")) { _ in OrbitShell.command("favoriteDoc", ["id": d.id, "on": !d.favorite]) },
            UIAction(title: "Move to…", image: UIImage(systemName: "folder")) { [weak self] _ in
                self?.askWhere(title: "Move to", subtitle: d.title, button: "Move here", start: d.folderId) { id in OrbitShell.command("moveDoc", ["id": d.id, "folderId": id]) }
            },
            UIAction(title: "Duplicate", image: UIImage(systemName: "plus.square.on.square")) { _ in OrbitShell.command("duplicateDoc", ["id": d.id]) },
            UIAction(title: d.locked ? "Remove lock…" : "Lock…", image: UIImage(systemName: d.locked ? "lock.open" : "lock")) { [weak self] _ in self?.toggleLock(d) },
            UIAction(title: "Version history…", image: UIImage(systemName: "clock.arrow.circlepath")) { [weak self] _ in self?.showVersions(d) },
            UIAction(title: "Move to Recycle Bin", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in OrbitShell.command("deleteDoc", ["id": d.id]) },
        ])
    }

    /// Version history… (a locked notebook: Face ID or the password first, as a copy shows what's in it)
    private func showVersions(_ d: ShellDoc) {
        guard d.locked, !NotebookLock.unlocked.contains(d.id) else { OrbitShell.command("showVersions", ["id": d.id]); return }
        guard let vc = root?.host else { return }
        NotebookLock.unlock(id: d.id, title: d.title, from: vc) { ok in if ok { OrbitShell.command("showVersions", ["id": d.id]) } }
    }

    /// Lock… (choosing the lock password the first time) / Remove lock… (after Face ID or the password)
    private func toggleLock(_ d: ShellDoc) {
        guard let vc = root?.host else { return }
        if d.locked {
            NotebookLock.unlock(id: d.id, title: d.title, from: vc) { ok in if ok { OrbitShell.command("lockDoc", ["id": d.id, "on": false]) } }
        } else if NotebookLock.hasPassword {
            OrbitShell.command("lockDoc", ["id": d.id, "on": true])
            root?.toast("“\(d.title)” locked")
        } else {
            NotebookLock.choosePassword(from: vc) { [weak self] ok in
                guard ok else { return }
                OrbitShell.command("lockDoc", ["id": d.id, "on": true])
                self?.root?.toast("“\(d.title)” locked")
            }
        }
    }

    private func rename(_ d: ShellDoc) {
        let a = UIAlertController(title: "Rename notebook", message: nil, preferredStyle: .alert)
        a.addTextField { f in f.text = d.title; f.clearButtonMode = .whileEditing; DispatchQueue.main.async { f.selectAll(nil) } }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Rename", style: .default) { [weak a] _ in
            let t = (a?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { OrbitShell.command("renameDoc", ["id": d.id, "title": t]) }
        })
        root?.present(a)
    }

    // MARK: header actions

    /// New notebook: title, page style, paper, size, pages and where it goes (starting in the folder you're in)
    func newNotebook() {
        let vc = ShellNewNotebook(folder: folder)
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }

    func importFiles() {
        let folder = filter == "★" ? "" : filter
        let a = UIAlertController(title: "Import", message: "PDF, Word, PowerPoint, pictures, Goodnotes and .note files", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "From Files…", style: .default) { [weak self] _ in self?.pickFiles(folder) })
        a.addAction(UIAlertAction(title: "From a link…", style: .default) { [weak self] _ in
            let l = UIAlertController(title: "Import from a link", message: "A PDF or document address", preferredStyle: .alert)
            l.addTextField { f in f.placeholder = "https://…"; f.keyboardType = .URL; f.autocapitalizationType = .none }
            l.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            l.addAction(UIAlertAction(title: "Import", style: .default) { [weak l] _ in
                let u = l?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
                guard !u.isEmpty else { return }
                var opts: [String: Any] = [:]
                self?.askWhere(title: "Where should this go?", subtitle: u, button: "Import here", start: folder, importing: true, extra: { opts = $0 }) { id in
                    OrbitShell.command("importLink", ["url": u, "folderId": id].merging(opts) { a, _ in a })
                }
            })
            self?.root?.present(l)
        })
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        root?.present(a)
    }

    private var picker: ShellImportPicker?
    private func pickFiles(_ folder: String) {
        var types: [UTType] = [.pdf, .image, .jpeg, .png, .heic, .plainText, .zip]
        // only kinds iPadOS knows: a made-up (dynamic) type left the Files sheet empty — no places, no files.
        // Orbit's own .orbit, Notability and GoodNotes kinds are declared in the app, so they're real types now.
        for ext in ["doc", "docx", "ppt", "pptx", "note", "goodnotes", "orbit"] {
            if let t = UTType(filenameExtension: ext), !t.isDynamic { types.append(t) }
        }
        for id in ["com.ponpaul.orbit.file", "com.ponpaul.orbit.goodnotes", "com.ponpaul.orbit.notability-note", "com.ponpaul.orbit.anki-apkg", "com.ponpaul.orbit.anki-colpkg"] {
            if let t = UTType(id), !types.contains(t) { types.append(t) }
        }
        // a copy made by iPadOS (it downloads a cloud file first, with its own progress); Orbit then copies that in
        let p = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        p.allowsMultipleSelection = true
        let d = ShellImportPicker { [weak self] urls in
            guard !urls.isEmpty else { return }
            let names = urls.map { $0.lastPathComponent }
            // the iPad's picker is still closing: ask once it has gone
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                var opts: [String: Any] = [:]
                self?.askWhere(title: "Where should \(urls.count == 1 ? "this" : "these") go?", subtitle: names.joined(separator: ", "), button: "Import here", start: folder, importing: true, extra: { opts = $0 }) { id in
                    OrbitShell.command("importPaths", ["paths": urls.map { $0.path }, "names": names, "folderId": id].merging(opts) { a, _ in a })
                    OrbitShell.root?.toast("Importing \(urls.count) file\(urls.count == 1 ? "" : "s")…")
                }
            }
        }
        picker = d
        p.delegate = d
        // iPadOS 27: opened while the Import menu was still closing, the Files sheet sometimes came up empty —
        // wait for the menu to go, then open it from whatever is on top
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.root?.present(p) }
    }

    func newFolder() {
        let a = UIAlertController(title: "New folder", message: folder.isEmpty ? nil : "Inside “\(st.folders.first { $0.id == folder }?.name ?? "")”", preferredStyle: .alert)
        a.addTextField { f in f.placeholder = "Folder name"; f.autocapitalizationType = .sentences }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Create", style: .default) { [weak a, unowned self] _ in
            OrbitShell.command("newFolder", ["name": a?.textFields?.first?.text ?? "", "parentId": self.folder])
        })
        root?.present(a)
    }

    func folderMenu(_ f: ShellFolder) -> UIMenu {
        let current = f.color.isEmpty ? ShellFolderShape.defaultColour : f.color.lowercased()
        return UIMenu(title: f.name, children: [
            UIAction(title: "Rename…", image: UIImage(systemName: "pencil")) { [weak self] _ in
                let a = UIAlertController(title: "Rename folder", message: nil, preferredStyle: .alert)
                a.addTextField { t in t.text = f.name }
                a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                a.addAction(UIAlertAction(title: "Rename", style: .default) { [weak a] _ in OrbitShell.command("renameFolder", ["id": f.id, "name": a?.textFields?.first?.text ?? ""]) })
                self?.root?.present(a)
            },
            UIAction(title: "Open", image: UIImage(systemName: "folder")) { [weak self] _ in self?.open(folder: f.id) },
            UIAction(title: "New folder inside", image: UIImage(systemName: "folder.badge.plus")) { [weak self] _ in
                self?.open(folder: f.id)
                self?.newFolder()
            },
            UIAction(title: "Move to…", image: UIImage(systemName: "arrow.right.square")) { [weak self] _ in
                self?.askWhere(title: "Move folder to", subtitle: f.name, button: "Move here", start: f.parentId, excluding: f.id) { id in OrbitShell.command("moveFolder", ["id": f.id, "parentId": id]) }
            },
            UIAction(title: "Export all notebooks", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
                self?.root?.toast("Getting “\(f.name)” ready…")
                OrbitShell.command("exportFolder", ["id": f.id])
            },
            UIAction(title: "Select", image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in self?.setSelecting(true, with: f.id) },
            ShellFolderShape.colourMenu(current: current) { c in OrbitShell.command("folderColor", ["id": f.id, "color": c]) },
            UIAction(title: "Delete folder", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                let a = UIAlertController(title: "Delete “\(f.name)”?", message: "Its notebooks stay in your library.", preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                a.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in
                    OrbitShell.command("deleteFolder", ["id": f.id])
                    if let me = self, me.path(me.folder).contains(where: { $0.id == f.id }) { me.open(folder: f.parentId) }
                })
                self?.root?.present(a)
            },
        ])
    }

    // MARK: covers

    /// covers at the size the grid shows (a full 700 px preview is ~2.7 MB decoded; a library of lecture PDFs
    /// kept hundreds of them before) — and at most 200 at a time
    private static var covers: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 200; c.totalCostLimit = 64 << 20; return c }()
    /// PDF covers being made (main thread only)
    private static var coversPending = Set<NSString>()

    /// the first page: the PDF's own page (a saved picture) or the paper with its lines
    /// the first page as it looks now, your writing included (drawn by the app, kept per change)
    static let inkCovers: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 200; c.totalCostLimit = 64 << 20; return c }()
    /// covers on their way ("<id>|<updatedAt>")
    private var coverAsked = Set<String>()
    private var coversSoon = false

    func coverReady(_ id: String) {
        // here now: asked again only if memory ran short and it was let go
        coverAsked = coverAsked.filter { !$0.hasPrefix(id + "|") }
        showCovers()
    }

    /// the covers that have come, all at once (each one drew the whole grid and the strip on top again)
    private func showCovers() {
        guard !isHidden, !coversSoon else { return }
        coversSoon = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self = self else { return }
            self.coversSoon = false
            guard !self.isHidden else { return }
            UIView.performWithoutAnimation { self.grid.reloadData() }
        }
    }

    func cover(_ d: ShellDoc) -> UIImage? {
        // locked: a padlock, not the page
        if d.locked { SavedCovers.forget(d.id) }
        if d.locked && !NotebookLock.unlocked.contains(d.id) { return NotebookLock.cover(aspect: CGFloat(d.h / max(1, d.w))) }
        let ink = "\(d.id)|\(d.updatedAt)"
        if let c = ShellNotebooks.inkCovers.object(forKey: ink as NSString) { return c }
        if !coverAsked.contains(ink) {
            coverAsked.insert(ink)
            let id = d.id
            // the one kept from last time, else (or when it may have been drawn a moment too early) a new one
            SavedCovers.load(id, key: ink) { [weak self] (img: UIImage?, settled: Bool) in
                if let i = img {
                    ShellNotebooks.inkCovers.setObject(i, forKey: ink as NSString, cost: i.memoryCost)
                    if settled { self?.coverReady(id) } else { self?.showCovers() }
                }
                if img == nil || !settled { OrbitShell.command("cover", ["id": id, "key": ink]) }
            }
        }
        return plainCover(d)
    }

    private func plainCover(_ d: ShellDoc) -> UIImage? {
        if d.firstKind == "pdf", !d.fileId.isEmpty {
            let key = "\(d.fileId)-\(d.index)" as NSString
            if let c = ShellNotebooks.covers.object(forKey: key) { return c }
            let url = OrbitPdf.pdfURL(d.fileId)
            if FileManager.default.fileExists(atPath: url.path) {
                // asked once per cover; the PDF is opened off the main thread, and only if no saved picture exists
                if ShellNotebooks.coversPending.contains(key) { return nil }
                ShellNotebooks.coversPending.insert(key)
                PagePreviews.image(fileId: d.fileId, index: d.index, url: url, aspect: d.h / max(1, d.w)) { [weak self] img in
                    ShellNotebooks.coversPending.remove(key)
                    guard let img = img else { return }
                    let w: CGFloat = 360
                    img.prepareThumbnail(of: CGSize(width: w, height: (w * img.size.height / max(1, img.size.width)).rounded())) { small in
                        let made: UIImage = small ?? img
                        ShellNotebooks.covers.setObject(made, forKey: key, cost: made.memoryCost)
                        // (may arrive straight away, while the grid is asking for cells)
                        DispatchQueue.main.async { self?.showCovers() }
                    }
                }
                return nil
            }
            if !asked.contains(d.fileId) {
                asked.insert(d.fileId)
                OrbitShell.command("ensureFile", ["fileId": d.fileId])
            }
            return nil
        }
        let key = "t-\(d.template)-\(d.paper)" as NSString
        if let c = ShellNotebooks.covers.object(forKey: key) { return c }
        let w: CGFloat = 300, h: CGFloat = 400
        let paper: UIColor = ["cream": UIColor(red: 0.99, green: 0.97, blue: 0.91, alpha: 1), "yellow": UIColor(red: 1, green: 0.97, blue: 0.8, alpha: 1), "dark": UIColor(white: 0.16, alpha: 1), "black": UIColor(white: 0.08, alpha: 1)][d.paper] ?? .white
        let img = UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { r in
            let g = r.cgContext
            paper.setFill()
            g.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let ink = (d.paper == "dark" || d.paper == "black") ? UIColor(white: 1, alpha: 0.18) : UIColor(red: 0.12, green: 0.24, blue: 0.47, alpha: 0.18)
            g.setStrokeColor(ink.cgColor)
            g.setFillColor(ink.withAlphaComponent(0.5).cgColor)
            g.setLineWidth(1)
            let step: CGFloat = 14
            switch d.template {
            case "lined":
                var y: CGFloat = 40
                while y < h - 10 { g.move(to: CGPoint(x: 18, y: y)); g.addLine(to: CGPoint(x: w - 18, y: y)); y += step }
                g.strokePath()
            case "grid":
                var y = step
                while y < h { g.move(to: CGPoint(x: 0, y: y)); g.addLine(to: CGPoint(x: w, y: y)); y += step }
                var x = step
                while x < w { g.move(to: CGPoint(x: x, y: 0)); g.addLine(to: CGPoint(x: x, y: h)); x += step }
                g.strokePath()
            case "dotted":
                var x = step
                while x < w {
                    var y = step
                    while y < h { g.fillEllipse(in: CGRect(x: x - 1.2, y: y - 1.2, width: 2.4, height: 2.4)); y += step }
                    x += step
                }
            case "cornell":
                // the cover is the page at 300 × 400: the A4 numbers scaled down
                let k = w / 595
                let cl = Cornell.lines(w: 595, h: h / k)
                for s in cl.rules where s.0.y.truncatingRemainder(dividingBy: 48) == 0 { g.move(to: CGPoint(x: s.0.x * k, y: s.0.y * k)); g.addLine(to: CGPoint(x: s.1.x * k, y: s.1.y * k)) }
                g.strokePath()
                g.setLineWidth(1.6)
                for s in cl.frame { g.move(to: CGPoint(x: s.0.x * k, y: s.0.y * k)); g.addLine(to: CGPoint(x: s.1.x * k, y: s.1.y * k)) }
                g.strokePath()
            default: break
            }
        }
        ShellNotebooks.covers.setObject(img, forKey: key, cost: img.memoryCost)
        return img
    }
}

/// Covers with your writing on them, kept in the app's Caches folder. The web app draws each one from the notebook's
/// first page; all of them were drawn again at every start, one after another. One small file per notebook: its key
/// (the notebook and when it last changed), then the JPEG. Locked notebooks are never kept here.
enum SavedCovers {
    private static let queue = DispatchQueue(label: "orbit.covers", qos: .userInitiated)
    private static let folder: URL = {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("OrbitCovers", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    /// (main thread) notebooks whose file was already taken away
    private static var forgotten = Set<String>()

    private static func name(_ id: String) -> String { id.replacingOccurrences(of: "/", with: "_") + ".cover" }

    /// `done` (main thread): the picture, and whether it can be trusted. It can't when it was drawn within two minutes
    /// of the last change (the last strokes may not have been in yet), or more than a week ago: it shows, and is
    /// drawn once more.
    static func load(_ id: String, key: String, done: @escaping (UIImage?, Bool) -> Void) {
        queue.async {
            let url = folder.appendingPathComponent(name(id))
            var img: UIImage?
            var settled = false
            if let d = try? Data(contentsOf: url), let cut = d.firstIndex(of: 10), String(data: d.prefix(upTo: cut), encoding: .utf8) == key {
                let jpeg = Data(d.suffix(from: d.index(after: cut)))
                if let i = UIImage(data: jpeg) { img = i.preparingForDisplay() ?? i }
                let stamp = String(key.dropFirst(id.count + 1))
                let info = try? FileManager.default.attributesOfItem(atPath: url.path)
                if let made = info?[.modificationDate] as? Date, let changed = isoParser.date(from: stamp) ?? isoParserPlain.date(from: stamp) {
                    settled = made.timeIntervalSince(changed) > 120 && Date().timeIntervalSince(made) < 7 * 86400
                }
            }
            let out = img
            let sure = settled
            DispatchQueue.main.async { done(out, sure) }
        }
    }

    /// a cover from the web app: decoded and saved off the main thread, then `done` on it
    static func take(_ id: String, key: String, base64: String, save: Bool, done: @escaping () -> Void) {
        if save { forgotten.remove(id) }
        queue.async {
            guard let jpeg = Data(base64Encoded: base64), let raw = UIImage(data: jpeg) else { return }
            let img = raw.preparingForDisplay() ?? raw
            if save {
                var d = Data(key.utf8)
                d.append(10)
                d.append(jpeg)
                try? d.write(to: folder.appendingPathComponent(name(id)), options: .atomic)
            }
            DispatchQueue.main.async {
                ShellNotebooks.inkCovers.setObject(img, forKey: key as NSString, cost: img.memoryCost)
                done()
            }
        }
    }

    /// a notebook that is locked now: its picture goes from the disk
    static func forget(_ id: String) {
        guard !forgotten.contains(id) else { return }
        forgotten.insert(id)
        queue.async { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name(id))) }
    }

    private static var tidied = false
    /// once a start: covers of notebooks that are gone, or locked now (main thread)
    static func tidy(_ ids: [String], any: Bool) {
        guard !tidied, any else { return }
        tidied = true
        let keep = Set(ids.map { name($0) })
        queue.async {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for f in files where !keep.contains(f) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(f)) }
        }
    }
}

/// the top of Notebooks, fixed above the grid (so typing in search never loses the keyboard): back · title ·
/// Import · New notebook, the search field, then the path (Notebooks › School › Year 2), Favourites and + Folder
final class ShellNotebooksTop: UIView, UITextFieldDelegate {
    weak var owner: ShellNotebooks?
    private let back = ShellHitButton(frame: .zero)
    private let title = UILabel()
    private let buttons = UIStackView()
    private let field = ShellSearchField()
    private let chips = UIScrollView()
    private let chipRow = UIStackView()
    private let rule = UIView()
    /// room on the right for the floating focus pill
    private var pillRoom: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        [back, title, buttons, field, chips, rule].forEach { addSubview($0) }
        buttons.spacing = 8
        chips.showsHorizontalScrollIndicator = false
        chips.addSubview(chipRow)
        chipRow.spacing = 6
        chipRow.alignment = .center
        back.setImage(UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)), for: .normal)
        back.accessibilityLabel = "Back"
        back.accessibilityIdentifier = "shell-folder-back"
        back.addAction(UIAction { [weak self] _ in
            guard let o = self?.owner else { return }
            o.open(folder: o.path(o.folder).dropLast().last?.id ?? "")
        }, for: .touchUpInside)
        field.accessibilityIdentifier = "shell-search"
        field.addAction(UIAction { [weak self] _ in self?.owner?.search(self?.field.text ?? "") }, for: .editingChanged)
        field.delegate = self
    }
    required init?(coder: NSCoder) { fatalError() }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool { textField.resignFirstResponder(); return true }
    func focusSearch() { field.becomeFirstResponder() }
    func clearSearch() { field.text = "" }

    func set(_ s: ShellState, folder: String, favourites: Bool, query: String) {
        guard let owner = owner else { return }
        let t = s.theme
        let path = owner.path(folder)
        pillRoom = s.focusStatus == "idle" || t.paper || UIDevice.current.userInterfaceIdiom == .phone ? 0 : 175
        back.isHidden = path.isEmpty
        back.tintColor = t.text
        title.text = favourites ? "Favourites" : path.last?.name ?? "Notebooks"
        title.font = t.paper ? t.paperTitle(44) : t.title(34)
        title.textColor = t.paper ? t.pInk : t.text
        rule.isHidden = !t.paper
        rule.backgroundColor = t.pInk
        buttons.arrangedSubviews.forEach { $0.removeFromSuperview() }
        // labels only when the title still has room (else the title shrinks to “N…”)
        let narrow = bounds.width < 1000
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.6
        if bounds.width > 0, bounds.width < 520 {
            // Split View: the title and two buttons; the rest is in ⋯
            compact(owner, t)
        } else if owner.selecting {
            // picking notebooks: what to do with them
            let n = owner.picked.count + owner.pickedFolders.count
            title.text = n == 0 ? "Select" : owner.pickedSummary
            let all = shellButton(narrow ? "" : "All", symbol: "checklist", theme: t) { [weak owner] in owner?.selectAll() }
            all.accessibilityLabel = "Select all"
            let mv = shellButton(narrow ? "" : "Move", symbol: "folder", theme: t) { [weak owner] in owner?.movePicked() }
            mv.accessibilityLabel = "Move"
            mv.accessibilityIdentifier = "shell-select-move"
            let fv = shellButton("", symbol: "star", theme: t) { [weak owner] in owner?.favouritePicked() }
            fv.accessibilityLabel = "Favourite"
            let dl = shellButton("", symbol: "trash", theme: t) { [weak owner] in owner?.deletePicked() }
            dl.accessibilityLabel = "Move to Recycle Bin"
            dl.tintColor = .systemRed
            for b in [mv, dl] { b.isEnabled = n > 0 }
            fv.isEnabled = !owner.picked.isEmpty
            let co = shellButton(narrow ? "" : "Colour", symbol: "paintpalette", theme: t) { }
            co.accessibilityLabel = "Folder colour"
            co.menu = ShellFolderShape.colourMenu(current: nil) { [weak owner] c in owner?.colourPicked(c) }
            co.showsMenuAsPrimaryAction = true
            co.isHidden = owner.pickedFolders.isEmpty
            let done = shellButton("Done", theme: t, primary: true) { [weak owner] in owner?.setSelecting(false) }
            done.accessibilityIdentifier = "shell-select-done"
            [all, mv, co, fv, dl, done].forEach { buttons.addArrangedSubview($0) }
        } else {
        let sel = shellButton(narrow ? "" : "Select", symbol: "checkmark.circle", theme: t) { [weak owner] in owner?.setSelecting(true) }
        sel.accessibilityLabel = "Select"
        sel.accessibilityIdentifier = "shell-select"
        buttons.addArrangedSubview(sel)
        let nf = shellButton(narrow ? "" : "New folder", symbol: "folder.badge.plus", theme: t) { [weak owner] in owner?.newFolder() }
        nf.accessibilityLabel = "New folder"
        nf.accessibilityIdentifier = "shell-new-folder"
        buttons.addArrangedSubview(nf)
        let im = shellButton(narrow ? "" : "Import", symbol: "square.and.arrow.down", theme: t) { [weak owner] in owner?.importFiles() }
        im.accessibilityLabel = "Import"
        buttons.addArrangedSubview(im)
        let nb = shellButton(narrow ? "" : "New notebook", symbol: "plus", theme: t, primary: true) { [weak owner] in owner?.newNotebook() }
        nb.accessibilityLabel = "New notebook"
        nb.accessibilityIdentifier = "shell-new-notebook"
        buttons.addArrangedSubview(nb)
        }
        // each button as wide as its own words, like on the other pages (they were all as wide as the longest)
        for v in buttons.arrangedSubviews {
            guard let b = v as? UIButton else { continue }
            b.configuration?.titleLineBreakMode = .byTruncatingTail
            let snug = b.widthAnchor.constraint(equalToConstant: ceil(b.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width))
            snug.priority = UILayoutPriority(999)
            snug.isActive = true
        }
        // never touch the text while you're typing
        if !field.isFirstResponder && field.text != query { field.text = query }
        field.style("Search notebooks and folders", theme: t)
        chipRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        func chip(_ text: String, symbol: String?, on: Bool, tint: UIColor? = nil, action: @escaping () -> Void) -> UIButton {
            var c = UIButton.Configuration.filled()
            c.title = text
            c.cornerStyle = .capsule
            c.baseBackgroundColor = on ? t.accent : t.hover
            c.baseForegroundColor = on ? t.onAccent : t.text
            if let sym = symbol {
                c.image = UIImage(systemName: sym, withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))?.withTintColor(on ? t.onAccent : (tint ?? t.text2), renderingMode: .alwaysOriginal)
                c.imagePadding = 6
            }
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = t.font(13, .medium); return a }
            c.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12)
            let b = ShellHitButton(configuration: c)
            b.addAction(UIAction { _ in action() }, for: .touchUpInside)
            return b
        }
        func sep() -> UIView {
            let i = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)))
            i.tintColor = t.text3
            i.contentMode = .center
            i.setContentHuggingPriority(.required, for: .horizontal)
            i.widthAnchor.constraint(equalToConstant: 12).isActive = true
            return i
        }
        let home = chip("Notebooks", symbol: "books.vertical", on: path.isEmpty && !favourites) { [weak owner] in owner?.open(folder: "") }
        home.addInteraction(ShellFolderDrop(folderId: "", name: "Notebooks"))
        chipRow.addArrangedSubview(home)
        for f in path {
            chipRow.addArrangedSubview(sep())
            let b = chip(f.name, symbol: "folder.fill", on: f.id == folder, tint: shellColor(f.color, t.text2)) { [weak owner] in owner?.open(folder: f.id) }
            b.addInteraction(ShellFolderDrop(folderId: f.id, name: f.name))
            b.accessibilityLabel = "Folder \(f.name)"
            chipRow.addArrangedSubview(b)
        }
        let gap = UIView()
        gap.widthAnchor.constraint(equalToConstant: 10).isActive = true
        chipRow.addArrangedSubview(gap)
        let fav = chip("Favourites", symbol: "star.fill", on: favourites, tint: .systemYellow) { [weak owner] in owner?.pick("★") }
        chipRow.addArrangedSubview(fav)
        setNeedsLayout()
    }

    private func compact(_ owner: ShellNotebooks, _ t: ShellTheme) {
        func item(_ name: String, _ symbol: String, off: Bool = false, _ run: @escaping () -> Void) -> UIAction {
            UIAction(title: name, image: UIImage(systemName: symbol), attributes: off ? .disabled : []) { _ in run() }
        }
        let more = shellButton("", symbol: "ellipsis", theme: t) {}
        more.accessibilityLabel = "More"
        more.accessibilityIdentifier = "shell-more"
        more.showsMenuAsPrimaryAction = true
        let main: UIButton
        if owner.selecting {
            let n = owner.picked.count + owner.pickedFolders.count
            title.text = n == 0 ? "Select" : "\(n) selected"
            var all: [UIMenuElement] = [
                item("Select all", "checklist") { [weak owner] in owner?.selectAll() },
                item("Move", "folder", off: n == 0) { [weak owner] in owner?.movePicked() },
                item("Favourite", "star", off: owner.picked.isEmpty) { [weak owner] in owner?.favouritePicked() },
            ]
            if !owner.pickedFolders.isEmpty { all.append(ShellFolderShape.colourMenu(current: nil) { [weak owner] c in owner?.colourPicked(c) }) }
            all.append(UIAction(title: "Move to Recycle Bin", image: UIImage(systemName: "trash"), attributes: n == 0 ? [.destructive, .disabled] : .destructive) { [weak owner] _ in owner?.deletePicked() })
            more.menu = UIMenu(children: all)
            main = shellButton("Done", theme: t, primary: true) { [weak owner] in owner?.setSelecting(false) }
            main.accessibilityIdentifier = "shell-select-done"
        } else {
            more.menu = UIMenu(children: [
                item("Select", "checkmark.circle") { [weak owner] in owner?.setSelecting(true) },
                item("New folder", "folder.badge.plus") { [weak owner] in owner?.newFolder() },
                item("Import", "square.and.arrow.down") { [weak owner] in owner?.importFiles() },
            ])
            main = shellButton("", symbol: "plus", theme: t, primary: true) { [weak owner] in owner?.newNotebook() }
            main.accessibilityLabel = "New notebook"
            main.accessibilityIdentifier = "shell-new-notebook"
        }
        buttons.addArrangedSubview(more)
        buttons.addArrangedSubview(main)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let x: CGFloat = ShellNotebooks.margin(bounds.width)
        let w: CGFloat = bounds.width - x * 2
        let bs = buttons.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let bw: CGFloat = back.isHidden ? 0 : 36
        back.frame = CGRect(x: x - 8, y: 10, width: 36, height: 40)
        title.frame = CGRect(x: x + bw, y: 6, width: w - bs.width - 12 - bw - pillRoom, height: 48)
        buttons.frame = CGRect(x: x + w - bs.width - pillRoom, y: 10, width: bs.width, height: bs.height)
        rule.frame = CGRect(x: x, y: 57, width: w, height: 1)
        field.frame = CGRect(x: x, y: 70, width: min(w, 460), height: 40)
        chips.frame = CGRect(x: 0, y: 118, width: bounds.width, height: 40)
        let cs = chipRow.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        chipRow.frame = CGRect(x: x, y: 2, width: cs.width, height: 34)
        chips.contentSize = CGSize(width: cs.width + x * 2, height: 38)
    }
}

/// a section title in the grid
final class ShellLabelHeader: UICollectionReusableView {
    private let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ text: String, theme t: ShellTheme) {
        if t.paper {
            // Paper's section titles, as on every other page (and as FOLDERS beside it)
            label.attributedText = NSAttributedString(string: text.uppercased(), attributes: [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .kern: 1.6, .foregroundColor: t.pInk])
            return
        }
        label.attributedText = nil
        label.text = text
        label.font = t.font(15, .semibold)
        label.textColor = t.text2
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let x: CGFloat = ShellNotebooks.margin(bounds.width)
        label.frame = CGRect(x: x, y: bounds.height - 32, width: bounds.width - x * 2, height: 26)
    }
}

/// a folder you tap into: a big folder in its colour (like Goodnotes), its name, and what's inside
final class ShellFolderCell: UICollectionViewCell {
    override var isHighlighted: Bool { didSet { OrbitMotion.highlight(contentView, isHighlighted) } }
    private let shape = ShellFolderShape()
    private let name = UILabel()
    private let sub = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        [shape, name, sub].forEach { contentView.addSubview($0) }
        name.textAlignment = .center
        sub.textAlignment = .center
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    /// the ⌄ by the name: the folder's menu, straight away (like Goodnotes)
    private let chev = ShellHitButton(frame: .zero)
    private let check = UIImageView()

    func set(_ title: String, sub s: String, color: UIColor, theme t: ShellTheme, menu: UIMenu? = nil) {
        if chev.superview == nil { contentView.addSubview(chev); contentView.addSubview(check) }
        chev.setImage(UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))?.withTintColor(t.accent, renderingMode: .alwaysOriginal), for: .normal)
        chev.menu = menu
        chev.showsMenuAsPrimaryAction = true
        chev.isHidden = menu == nil
        chev.accessibilityLabel = "\(title) options"
        shape.color = color
        shape.dashed = false
        shape.plus = false
        name.text = title
        name.font = t.font(14, .semibold)
        name.textColor = t.text
        sub.text = s
        sub.font = t.font(12)
        sub.textColor = t.text2
        sub.isHidden = false
        accessibilityLabel = "Folder \(title), \(s)"
        accessibilityIdentifier = "shell-folder"
    }

    /// Select mode: an empty circle, or a filled tick when picked (nil: not selecting)
    func mark(_ on: Bool?, theme t: ShellTheme) {
        check.isHidden = on == nil
        let cfg = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        check.image = UIImage(systemName: on == true ? "checkmark.circle.fill" : "circle", withConfiguration: cfg)
        check.tintColor = on == true ? t.accent : .white
        check.layer.shadowColor = UIColor.black.cgColor
        check.layer.shadowOpacity = 0.35
        check.layer.shadowRadius = 2
        check.layer.shadowOffset = .zero
        shape.alpha = on == false ? 0.75 : 1
        if on == true { accessibilityTraits.insert(.selected) } else { accessibilityTraits.remove(.selected) }
        setNeedsLayout()
    }

    func setNew(_ t: ShellTheme) {
        shape.color = t.text3
        shape.dashed = true
        shape.plus = true
        chev.isHidden = true
        check.isHidden = true
        name.text = "New folder"
        name.font = t.font(14, .medium)
        name.textColor = t.text2
        sub.isHidden = true
        accessibilityLabel = "New folder"
        accessibilityIdentifier = "shell-folder-new"
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = contentView.bounds.width
        shape.frame = CGRect(x: 0, y: 0, width: w, height: w * 0.78)
        name.frame = CGRect(x: 0, y: shape.frame.maxY + 8, width: w, height: 18)
        if !chev.isHidden {
            // the name and its ⌄ centred together
            let tw = min(w - 30, name.sizeThatFits(CGSize(width: w, height: 18)).width)
            name.frame = CGRect(x: (w - tw - 26) / 2, y: name.frame.minY, width: tw, height: 18)
            chev.frame = CGRect(x: name.frame.maxX + 2, y: name.frame.midY - 14, width: 28, height: 28)
        }
        check.frame = CGRect(x: w - 38, y: 10, width: 26, height: 26)
        sub.frame = CGRect(x: 0, y: name.frame.maxY + 2, width: w, height: 16)
    }
}

/// a drawn folder: a back with a tab, and a front panel a little lighter
final class ShellFolderShape: UIView {
    /// a new folder's colour: Goodnotes' soft blue-grey
    static let defaultColour = "#5b7fae"
    static let colours = ["#5b7fae", "#ff6b6b", "#ff9f0a", "#ffd60a", "#34c759", "#30b0c7", "#0a84ff", "#5e5ce6", "#af52de", "#8e8e93"]
    static let colourNames = ["Blue-grey", "Red", "Orange", "Yellow", "Green", "Teal", "Blue", "Indigo", "Purple", "Grey"]

    /// the back and front of a soft folder in this colour
    static func soft(_ color: UIColor) -> (UIColor, UIColor) {
        var h: CGFloat = 0, sat: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &sat, brightness: &br, alpha: &a)
        return (UIColor(hue: h, saturation: sat * 0.48, brightness: min(1, br * 0.35 + 0.56), alpha: 1),
                UIColor(hue: h, saturation: sat * 0.38, brightness: min(1, br * 0.35 + 0.66), alpha: 1))
    }

    /// a little folder exactly as it will look, for the colour choices (a tick on the current one)
    static func swatch(_ hex: String, ticked: Bool) -> UIImage {
        let v = ShellFolderShape(frame: CGRect(x: 0, y: 0, width: 34, height: 27))
        v.color = shellColor(hex)
        return UIGraphicsImageRenderer(size: v.bounds.size).image { c in
            v.draw(v.bounds)
            if ticked, let tick = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))?.withTintColor(UIColor(white: 0.15, alpha: 1), renderingMode: .alwaysOriginal) {
                tick.draw(at: CGPoint(x: 17 - tick.size.width / 2, y: 16 - tick.size.height / 2))
            }
        }.withRenderingMode(.alwaysOriginal)
    }

    /// Colour ›: each choice drawn as the soft folder it makes
    static func colourMenu(current: String?, _ set: @escaping (String) -> Void) -> UIMenu {
        let items: [UIMenuElement] = colours.enumerated().map { i, c in
            UIAction(title: colourNames[i], image: swatch(c, ticked: current == c), state: current == c ? .on : .off) { _ in set(c) }
        }
        return UIMenu(title: "Colour", image: UIImage(systemName: "paintpalette"), children: items)
    }
    var color = UIColor.systemBlue { didSet { setNeedsDisplay() } }
    var dashed = false { didSet { setNeedsDisplay() } }
    var plus = false { didSet { setNeedsDisplay() } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        let b = bounds.insetBy(dx: 4, dy: 4)
        let r: CGFloat = 10
        let tabW = b.width * 0.38, tabH = b.height * 0.12
        // back with its tab
        let back = UIBezierPath()
        back.move(to: CGPoint(x: b.minX, y: b.minY + r))
        back.addQuadCurve(to: CGPoint(x: b.minX + r, y: b.minY), controlPoint: CGPoint(x: b.minX, y: b.minY))
        back.addLine(to: CGPoint(x: b.minX + tabW - 8, y: b.minY))
        back.addQuadCurve(to: CGPoint(x: b.minX + tabW + 10, y: b.minY + tabH), controlPoint: CGPoint(x: b.minX + tabW + 2, y: b.minY))
        back.addLine(to: CGPoint(x: b.maxX - r, y: b.minY + tabH))
        back.addQuadCurve(to: CGPoint(x: b.maxX, y: b.minY + tabH + r), controlPoint: CGPoint(x: b.maxX, y: b.minY + tabH))
        back.addLine(to: CGPoint(x: b.maxX, y: b.maxY - r))
        back.addQuadCurve(to: CGPoint(x: b.maxX - r, y: b.maxY), controlPoint: CGPoint(x: b.maxX, y: b.maxY))
        back.addLine(to: CGPoint(x: b.minX + r, y: b.maxY))
        back.addQuadCurve(to: CGPoint(x: b.minX, y: b.maxY - r), controlPoint: CGPoint(x: b.minX, y: b.maxY))
        back.close()
        let front = UIBezierPath(roundedRect: CGRect(x: b.minX, y: b.minY + tabH + b.height * 0.1, width: b.width, height: b.height - tabH - b.height * 0.1), cornerRadius: r)
        if dashed {
            color.setStroke()
            back.lineWidth = 1.5
            back.setLineDash([6, 4], count: 2, phase: 0)
            back.stroke()
            if plus {
                let c = CGPoint(x: b.midX, y: b.midY + tabH / 2)
                let p = UIBezierPath()
                p.move(to: CGPoint(x: c.x - 12, y: c.y)); p.addLine(to: CGPoint(x: c.x + 12, y: c.y))
                p.move(to: CGPoint(x: c.x, y: c.y - 12)); p.addLine(to: CGPoint(x: c.x, y: c.y + 12))
                p.lineWidth = 2.5
                p.lineCapStyle = .round
                p.stroke()
            }
            return
        }
        // light, soft folders (like Goodnotes): the folder's colour mixed well into white
        let (backC, light) = ShellFolderShape.soft(color)
        backC.setFill()
        back.fill()
        // a sheet of paper peeking out
        UIColor(white: 1, alpha: 0.92).setFill()
        UIBezierPath(roundedRect: CGRect(x: b.minX + 10, y: b.minY + tabH + 4, width: b.width - 20, height: b.height * 0.4), cornerRadius: 4).fill()
        light.setFill()
        front.fill()
        UIColor(white: 1, alpha: 0.35).setFill()
        UIBezierPath(roundedRect: CGRect(x: front.bounds.minX, y: front.bounds.minY, width: front.bounds.width, height: 2), cornerRadius: 1).fill()
    }
}

/// "Where should this go?": the folders as a tree (folders inside folders), New folder, and the button
final class ShellFolderPicker: UITableViewController {
    private let subtitle: String
    private let button: String
    private var selected: String
    private let excluding: String?
    private let done: (String) -> Void
    private var rows: [(f: ShellFolder?, depth: Int)] = []
    private var open = Set<String>()
    private var openedOnce = false
    /// importing: how (a notebook, a planner notebook, or every page on a board) and which project
    var importing = false
    /// a notebook is open: its pages can take the file too (before / after the page you're on, or at the end)
    var intoDoc: (id: String, title: String, pageId: String)?
    private var where_ = "after"
    /// shown inside another sheet (New notebook): goes back instead of closing
    var pushed = false
    var onExtra: (([String: Any]) -> Void)?
    var importAs = "notebook"
    private var projectId = ""
    private var folderSection: Int { importing ? 1 : 0 }

    init(title: String, subtitle: String, button: String, selected: String, excluding: String?, done: @escaping (String) -> Void) {
        self.subtitle = subtitle
        self.button = button
        self.selected = selected
        self.excluding = excluding
        self.done = done
        super.init(style: .insetGrouped)
        self.title = title
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "shell-folder-picker"
        if !pushed { navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) }) }
        let go = UIBarButtonItem(title: button, primaryAction: UIAction { [weak self] _ in
            guard let self = self else { return }
            let id = self.selected
            if self.importing {
                var x: [String: Any] = ["as": self.importAs, "projectId": self.projectId]
                if self.importAs == "into", let d = self.intoDoc { x["docId"] = d.id; x["pageId"] = d.pageId; x["where"] = self.where_ }
                self.onExtra?(x)
            }
            if self.pushed {
                self.done(id)
                self.navigationController?.popViewController(animated: true)
            } else {
                self.dismiss(animated: true) { self.done(id) }
            }
        })
        go.style = .done
        navigationItem.rightBarButtonItem = go
        navigationItem.prompt = subtitle.count > 70 ? String(subtitle.prefix(70)) + "…" : subtitle
        toolbarItems = [UIBarButtonItem(title: "New folder", image: UIImage(systemName: "folder.badge.plus"), primaryAction: UIAction { [weak self] _ in self?.newFolder() }), .flexibleSpace()]
        navigationController?.isToolbarHidden = false
        build()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if pushed { navigationController?.isToolbarHidden = true }
    }

    private func build() {
        let all = OrbitShell.state.folders
        let ids = Set(all.map { $0.id })
        rows = [(nil, 0)]
        // folders fold: those above the chosen one start open; the arrow on the right opens or closes one
        if !openedOnce {
            openedOnce = true
            var f = all.first { $0.id == selected }
            while let x = f { open.insert(x.id); f = all.first { $0.id == x.parentId } }
        }
        func walk(_ parent: String, _ depth: Int) {
            let kids = all.filter { parent.isEmpty ? ($0.parentId.isEmpty || !ids.contains($0.parentId)) : $0.parentId == parent }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            for f in kids where f.id != excluding {
                rows.append((f, depth))
                if depth < 12 && open.contains(f.id) { walk(f.id, depth + 1) }
            }
        }
        walk("", 1)
        tableView.reloadData()
    }

    private func newFolder() {
        let parent = OrbitShell.state.folders.first { $0.id == selected }
        let a = UIAlertController(title: "New folder", message: parent.map { "Inside “\($0.name)”" }, preferredStyle: .alert)
        a.addTextField { f in f.placeholder = "Folder name"; f.autocapitalizationType = .sentences }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Create", style: .default) { [weak self, weak a] _ in
            guard let self = self else { return }
            let name = (a?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespaces)
            let before = Set(OrbitShell.state.folders.map { $0.id })
            OrbitShell.command("newFolder", ["name": name.isEmpty ? "New folder" : name, "parentId": self.selected])
            // the new folder arrives with the next state from the app: select it
            for delay in [0.4, 0.9, 1.6] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self = self else { return }
                    if let f = OrbitShell.state.folders.first(where: { !before.contains($0.id) }) { self.selected = f.id }
                    self.build()
                }
            }
        })
        present(a, animated: true)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { importing ? 2 : 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section < folderSection ? (importAs == "into" ? 3 : 2) : (importAs == "into" ? 0 : rows.count) }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        importing ? (section == 0 ? "Import as" : importAs == "into" ? nil : "Location") : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        if ip.section < folderSection {
            let c = UITableViewCell(style: .value1, reuseIdentifier: nil)
            c.selectionStyle = .none
            if ip.row == 0 {
                let modes = intoDoc == nil ? ["notebook", "planner", "board"] : ["into", "notebook", "planner", "board"]
                let names = modes.map { ["into": "Into this notebook", "notebook": "Notebook", "planner": "Planner", "board": "On a board"][$0]! }
                let seg = UISegmentedControl(items: names)
                seg.selectedSegmentIndex = modes.firstIndex(of: importAs) ?? 0
                seg.accessibilityIdentifier = "import-as"
                seg.addAction(UIAction { [weak self, weak seg] _ in
                    self?.importAs = modes[seg?.selectedSegmentIndex ?? 0]
                    self?.tableView.reloadData()
                }, for: .valueChanged)
                seg.translatesAutoresizingMaskIntoConstraints = false
                c.contentView.addSubview(seg)
                NSLayoutConstraint.activate([seg.leadingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.leadingAnchor), seg.trailingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.trailingAnchor), seg.topAnchor.constraint(equalTo: c.contentView.topAnchor, constant: 8), seg.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor, constant: -8)])
            } else if ip.row == 1 && importAs == "into" {
                var cfg = UIListContentConfiguration.valueCell()
                cfg.text = "Into “\(intoDoc?.title ?? "")”"
                c.contentConfiguration = cfg
                let seg = UISegmentedControl(items: ["Before this page", "After this page", "At the end"])
                seg.selectedSegmentIndex = ["before", "after", "end"].firstIndex(of: where_) ?? 1
                seg.accessibilityIdentifier = "import-where"
                seg.addAction(UIAction { [weak self, weak seg] _ in self?.where_ = ["before", "after", "end"][seg?.selectedSegmentIndex ?? 1] }, for: .valueChanged)
                c.accessoryView = seg
                seg.sizeToFit()
            } else {
                var cfg = UIListContentConfiguration.valueCell()
                cfg.text = "Project"
                let projects = OrbitShell.state.projects
                cfg.secondaryText = projects.first { $0.str("id") == projectId }?.str("name") ?? "None"
                c.contentConfiguration = cfg
                let b = UIButton(type: .system)
                b.menu = UIMenu(children: [UIAction(title: "None", state: projectId.isEmpty ? .on : .off) { [weak self] _ in self?.projectId = ""; self?.tableView.reloadData() }] + projects.map { p in
                    UIAction(title: p.str("name"), state: p.str("id") == projectId ? .on : .off) { [weak self] _ in self?.projectId = p.str("id"); self?.tableView.reloadData() }
                })
                b.showsMenuAsPrimaryAction = true
                b.translatesAutoresizingMaskIntoConstraints = false
                c.contentView.addSubview(b)
                NSLayoutConstraint.activate([b.leadingAnchor.constraint(equalTo: c.contentView.leadingAnchor), b.trailingAnchor.constraint(equalTo: c.contentView.trailingAnchor), b.topAnchor.constraint(equalTo: c.contentView.topAnchor), b.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor)])
                b.accessibilityLabel = "Project"
            }
            return c
        }
        let c = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        let r = rows[ip.row]
        var cfg = c.defaultContentConfiguration()
        if let f = r.f {
            cfg.text = f.name
            cfg.image = UIImage(systemName: "folder.fill")
            cfg.imageProperties.tintColor = shellColor(f.color, .systemBlue)
        } else {
            cfg.text = "Notebooks"
            cfg.secondaryText = "Not in a folder"
            cfg.image = UIImage(systemName: "books.vertical")
        }
        c.contentConfiguration = cfg
        c.indentationLevel = r.depth
        c.indentationWidth = 18
        if let f = r.f, OrbitShell.state.folders.contains(where: { $0.parentId == f.id && $0.id != excluding }) {
            let b = UIButton(type: .system)
            b.setImage(UIImage(systemName: open.contains(f.id) ? "chevron.down" : "chevron.right"), for: .normal)
            b.frame = CGRect(x: 0, y: 0, width: 36, height: 36)
            b.accessibilityLabel = open.contains(f.id) ? "Close \(f.name)" : "Open \(f.name)"
            b.addAction(UIAction { [weak self] _ in
                guard let self = self else { return }
                if self.open.contains(f.id) { self.open.remove(f.id) } else { self.open.insert(f.id) }
                self.build()
            }, for: .touchUpInside)
            c.editingAccessoryView = nil
            c.accessoryView = (f.id == selected) ? nil : b
            if f.id == selected {
                let row = UIStackView(arrangedSubviews: [UIImageView(image: UIImage(systemName: "checkmark")), b])
                row.spacing = 4
                row.frame = CGRect(x: 0, y: 0, width: 64, height: 36)
                c.accessoryView = row
            }
        }
        c.accessoryType = (r.f?.id ?? "") == selected ? .checkmark : .none
        c.accessibilityIdentifier = "picker-" + (r.f?.name ?? "top")
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        guard ip.section == folderSection else { return }
        selected = rows[ip.row].f?.id ?? ""
        tableView.reloadData()
    }
}

/// a notebook in the grid: its first page, title, folder and date
final class ShellDocCell: UICollectionViewCell {
    private let img = UIImageView()
    var coverView: UIView { img }
    override var isHighlighted: Bool { didSet { OrbitMotion.highlight(contentView, isHighlighted) } }
    private let title = UILabel()
    private let meta = UILabel()
    private let star = UIImageView(image: UIImage(systemName: "star.fill"))
    /// the first page's width ÷ height: the cover takes the page's own shape (slides stay wide)
    private var aspect: CGFloat = 0.75

    override init(frame: CGRect) {
        super.init(frame: frame)
        img.contentMode = .scaleAspectFill
        img.clipsToBounds = true
        img.layer.cornerRadius = 8
        img.layer.borderWidth = 0.5
        [img, title, meta, star].forEach { contentView.addSubview($0) }
        contentView.layer.shadowColor = UIColor.black.cgColor
        star.tintColor = .systemYellow
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    private let chev = ShellHitButton(frame: .zero)

    func set(_ d: ShellDoc, theme t: ShellTheme, folder: ShellFolder?, cover: UIImage?, menu: UIMenu? = nil) {
        if chev.superview == nil { contentView.addSubview(chev) }
        chev.setImage(UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))?.withTintColor(t.accent, renderingMode: .alwaysOriginal), for: .normal)
        chev.menu = menu
        chev.showsMenuAsPrimaryAction = true
        chev.isHidden = menu == nil
        chev.accessibilityLabel = "\(d.title) options"
        img.image = cover
        img.backgroundColor = t.panel
        img.layer.borderColor = t.separator.cgColor
        aspect = CGFloat(d.w / max(1, d.h))
        if let c = cover, c.size.height > 0 { aspect = c.size.width / c.size.height }
        aspect = min(max(aspect, 0.5), 1.8)
        setNeedsLayout()
        title.text = d.title
        title.font = t.font(14, .semibold)
        title.textColor = t.text
        meta.font = t.font(12)
        meta.textColor = t.text2
        meta.text = (folder.map { "\($0.name) · " } ?? "") + ShellDocCell.when(d.updatedAt)
        star.isHidden = !d.favorite
        accessibilityLabel = d.title
        accessibilityIdentifier = "shell-doc"
    }

    private let check = UIImageView()
    /// Select mode: an empty circle, or a filled tick when picked (nil: not selecting)
    func mark(_ on: Bool?, theme t: ShellTheme) {
        if check.superview == nil { contentView.addSubview(check) }
        check.isHidden = on == nil
        let cfg = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        check.image = UIImage(systemName: on == true ? "checkmark.circle.fill" : "circle", withConfiguration: cfg)
        check.tintColor = on == true ? t.accent : .white
        check.layer.shadowColor = UIColor.black.cgColor
        check.layer.shadowOpacity = 0.35
        check.layer.shadowRadius = 2
        check.layer.shadowOffset = .zero
        img.alpha = on == false ? 0.75 : 1
        if on == true { accessibilityTraits.insert(.selected) } else { accessibilityTraits.remove(.selected) }
        setNeedsLayout()
    }

    static func when(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "" }
        if Calendar.current.isDateInToday(d) { return "Today" }
        if Calendar.current.isDateInYesterday(d) { return "Yesterday" }
        let o = DateFormatter()
        o.dateFormat = Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) ? "d MMM" : "d MMM yyyy"
        return o.string(from: d)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = contentView.bounds.width
        // the page's shape inside the tile, sitting on the title line
        let box = w * 4 / 3
        var iw = w, ih = w / aspect
        if ih > box { ih = box; iw = box * aspect }
        img.frame = CGRect(x: (w - iw) / 2, y: box - ih, width: iw, height: ih)
        star.frame = CGRect(x: img.frame.maxX - 24, y: img.frame.minY + 6, width: 18, height: 18)
        title.frame = CGRect(x: 2, y: box + 8, width: w - 4, height: 18)
        if !chev.isHidden {
            let tw = min(w - 32, title.sizeThatFits(CGSize(width: w, height: 18)).width)
            let x0: CGFloat = title.textAlignment == .center ? (w - tw - 26) / 2 : 2
            title.frame = CGRect(x: x0, y: box + 8, width: tw, height: 18)
            chev.frame = CGRect(x: title.frame.maxX + 2, y: title.frame.midY - 14, width: 28, height: 28)
        }
        meta.frame = CGRect(x: 2, y: title.frame.maxY + 2, width: w - 4, height: 16)
        check.frame = CGRect(x: img.frame.minX + 6, y: img.frame.maxY - 32, width: 26, height: 26)
    }
}

/// Today canvas, and the notebooks to continue (page you were on)
final class ShellRecentCell: UICollectionViewCell {
    private let img = UIImageView()
    private let title = UILabel()
    private let meta = UILabel()
    private let bar = UIView()
    private let fill = UIView()
    private var progress: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        img.contentMode = .scaleAspectFill
        img.clipsToBounds = true
        img.layer.cornerRadius = 6
        [img, title, meta, bar].forEach { contentView.addSubview($0) }
        bar.addSubview(fill)
        bar.layer.cornerRadius = 2
        fill.layer.cornerRadius = 2
        contentView.layer.cornerRadius = 14
        contentView.layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    func setToday(_ t: ShellTheme) {
        contentView.backgroundColor = t.panel
        contentView.layer.borderWidth = 1.5
        contentView.layer.borderColor = t.accent.withAlphaComponent(0.6).cgColor
        img.image = UIImage(systemName: "scribble.variable", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .medium))
        img.contentMode = .center
        img.tintColor = t.accentText
        img.backgroundColor = t.accentSoft
        title.text = "Today canvas"
        title.font = t.title(15)
        title.textColor = t.text
        let f = DateFormatter()
        f.dateFormat = "EEE d MMM"
        meta.text = "Infinite notes · \(f.string(from: Date()))"
        meta.font = t.font(12)
        meta.textColor = t.text2
        bar.isHidden = true
        accessibilityLabel = "Today canvas"
        accessibilityIdentifier = "shell-today-canvas"
    }

    func set(_ d: ShellDoc, theme t: ShellTheme, cover: UIImage?) {
        contentView.backgroundColor = t.panel
        contentView.layer.borderWidth = 0
        img.image = cover
        img.contentMode = .scaleAspectFill
        img.backgroundColor = t.hover
        title.text = d.title
        title.font = t.font(14, .semibold)
        title.textColor = t.text
        meta.text = d.pages > 0 ? "Page \(d.page) of \(d.pages)" : ""
        meta.font = t.font(12)
        meta.textColor = t.text2
        bar.isHidden = d.pages <= 1
        bar.backgroundColor = t.hover
        fill.backgroundColor = t.accent
        progress = d.pages > 0 ? CGFloat(d.page) / CGFloat(d.pages) : 0
        accessibilityLabel = "Continue \(d.title)"
        accessibilityIdentifier = "shell-continue"
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = contentView.bounds.height
        img.frame = CGRect(x: 10, y: 10, width: (h - 20) * 0.78, height: h - 20)
        let x = img.frame.maxX + 12, w = contentView.bounds.width - x - 10
        title.frame = CGRect(x: x, y: 14, width: w, height: 20)
        meta.frame = CGRect(x: x, y: 36, width: w, height: 16)
        bar.frame = CGRect(x: x, y: h - 22, width: w, height: 4)
        fill.frame = CGRect(x: 0, y: 0, width: w * progress, height: 4)
    }
}


/// receives the files the iPad's document picker hands back
final class ShellImportPicker: NSObject, UIDocumentPickerDelegate {
    let done: ([URL]) -> Void
    init(_ done: @escaping ([URL]) -> Void) { self.done = done }

    /// Orbit's own copy of each picked file, made straight away: the picker's copies can be gone by the time
    /// "Where should this go?" is answered, and a Google Drive / OneDrive / Dropbox file may not be downloaded
    /// yet — a coordinated read makes the provider fetch it first. Google Docs, Sheets and Slides aren't files
    /// on the iPad (only links), so they get a message instead.
    static func stage(_ urls: [URL]) -> (staged: [URL], skipped: [String], failed: [String]) {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OrbitImport", isDirectory: true)
        // leftovers from earlier imports (over a day old)
        if let old = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: [.creationDateKey]) {
            for u in old where ((try? u.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()) < Date().addingTimeInterval(-86_400) { try? fm.removeItem(at: u) }
        }
        let dir = base.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var staged: [URL] = [], skipped: [String] = [], failed: [String] = []
        for (i, u) in urls.enumerated() {
            let name = u.lastPathComponent
            // a folder each: two files with the same name (from two folders) both come in
            let own = dir.appendingPathComponent("\(i)", isDirectory: true)
            try? fm.createDirectory(at: own, withIntermediateDirectories: true)
            if ["gdoc", "gsheet", "gslides", "gdraw", "gform", "gmap", "gsite", "gjam"].contains(u.pathExtension.lowercased()) { skipped.append(name); continue }
            let scoped = u.startAccessingSecurityScopedResource()
            defer { if scoped { u.stopAccessingSecurityScopedResource() } }
            var err: NSError?
            var copied: URL?
            NSFileCoordinator().coordinate(readingItemAt: u, options: [.forUploading], error: &err) { readable in
                let to = own.appendingPathComponent(name)
                try? fm.removeItem(at: to)
                if (try? fm.copyItem(at: readable, to: to)) != nil { copied = to }
            }
            // .forUploading zips folders; a plain read for anything that didn't copy
            if copied == nil {
                NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &err) { readable in
                    let to = own.appendingPathComponent(name)
                    try? fm.removeItem(at: to)
                    if (try? fm.copyItem(at: readable, to: to)) != nil { copied = to }
                }
            }
            if let c = copied, ((try? c.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0 { staged.append(c) } else { failed.append(name) }
        }
        return (staged, skipped, failed)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        // copied off the main thread: a big or still-downloading file used to freeze Orbit (and iPadOS could close it),
        // and an empty copy is tried once more after a moment
        OrbitShell.root?.toast("Getting \(urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files")…")
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var r = ShellImportPicker.stage(urls)
            if !r.failed.isEmpty {
                Thread.sleep(forTimeInterval: 1.5)
                let again = ShellImportPicker.stage(urls.filter { r.failed.contains($0.lastPathComponent) })
                r = (r.staged + again.staged, r.skipped, again.failed)
            }
            DispatchQueue.main.async { self.finish(r) }
        }
    }

    private func finish(_ r: (staged: [URL], skipped: [String], failed: [String])) {
        var notes: [String] = []
        if !r.skipped.isEmpty { notes.append("\(r.skipped.joined(separator: ", ")): Google Docs, Sheets and Slides are links, not files. In Google Drive, use ⋯ › Share & export › Save as Word / PDF, then import that.") }
        if !r.failed.isEmpty { notes.append("\(r.failed.joined(separator: ", ")) couldn't be read. Check you're online, or open the file once in its app so it downloads, then try again.") }
        if !notes.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + (r.staged.isEmpty ? 0.5 : 1.2)) {
                let a = UIAlertController(title: r.staged.isEmpty ? "Nothing imported" : "Some files weren’t imported", message: notes.joined(separator: "\n\n"), preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "OK", style: .default))
                OrbitShell.root?.present(a)
            }
        }
        done(r.staged)
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done([]) }
}


/// Paper's left column on Notebooks: FOLDERS (a coloured square, the name, how many) and A NOTE TO MYSELF
final class ShellPaperFolders: UIView, UITextViewDelegate {
    weak var owner: ShellNotebooks?
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let note = UITextView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(scroll)
        scroll.addSubview(stack)
        stack.axis = .vertical
        stack.spacing = 0
        note.text = UserDefaults.standard.string(forKey: "orbit-paper-note") ?? "one page at a time"
        note.delegate = self
        note.isScrollEnabled = false
        note.layer.cornerRadius = 8
        note.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        note.accessibilityLabel = "A note to myself"
    }
    required init?(coder: NSCoder) { fatalError() }

    func textViewDidChange(_ textView: UITextView) {
        UserDefaults.standard.set(textView.text, forKey: "orbit-paper-note")
    }

    func set(_ s: ShellState, folder: String) {
        guard let owner = owner else { return }
        let t = s.theme
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        func caps(_ text: String, top: CGFloat = 0) -> UIView {
            let l = UILabel()
            l.attributedText = NSAttributedString(string: text.uppercased(), attributes: [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .kern: 1.6, .foregroundColor: t.pInk])
            let w = UIView()
            l.translatesAutoresizingMaskIntoConstraints = false
            w.addSubview(l)
            NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: w.leadingAnchor), l.topAnchor.constraint(equalTo: w.topAnchor, constant: top), l.bottomAnchor.constraint(equalTo: w.bottomAnchor, constant: -8)])
            return w
        }
        stack.addArrangedSubview(caps("Folders"))
        let ids = Set(s.folders.map { $0.id })
        let tops = s.folders.filter { $0.parentId.isEmpty || !ids.contains($0.parentId) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let inPath = Set(owner.path(folder).map { $0.id })
        let swatches = [t.pMid, t.pLight, t.pSand, t.pDark]
        for (i, f) in tops.enumerated() {
            let b = UIControl()
            let sq = UIView()
            sq.backgroundColor = f.color.isEmpty ? swatches[i % swatches.count] : shellColor(f.color, t.pMid)
            sq.layer.cornerRadius = 3
            let name = UILabel()
            name.text = f.name
            name.font = t.font(14, inPath.contains(f.id) ? .semibold : .regular)
            name.textColor = t.pInk
            let n = UILabel()
            n.text = "\(s.docs.filter { $0.folderId == f.id }.count + s.folders.filter { $0.parentId == f.id }.count)"
            n.font = t.font(12)
            n.textColor = t.text3
            let dots = ShellDottedLine(color: t.text3.withAlphaComponent(0.5))
            [sq, name, n, dots].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; $0.isUserInteractionEnabled = false; b.addSubview($0) }
            NSLayoutConstraint.activate([
                b.heightAnchor.constraint(equalToConstant: 36),
                sq.leadingAnchor.constraint(equalTo: b.leadingAnchor), sq.centerYAnchor.constraint(equalTo: b.centerYAnchor),
                sq.widthAnchor.constraint(equalToConstant: 14), sq.heightAnchor.constraint(equalToConstant: 14),
                name.leadingAnchor.constraint(equalTo: sq.trailingAnchor, constant: 10), name.centerYAnchor.constraint(equalTo: b.centerYAnchor),
                name.trailingAnchor.constraint(lessThanOrEqualTo: n.leadingAnchor, constant: -8),
                n.trailingAnchor.constraint(equalTo: b.trailingAnchor), n.centerYAnchor.constraint(equalTo: b.centerYAnchor),
                dots.leadingAnchor.constraint(equalTo: b.leadingAnchor), dots.trailingAnchor.constraint(equalTo: b.trailingAnchor),
                dots.bottomAnchor.constraint(equalTo: b.bottomAnchor), dots.heightAnchor.constraint(equalToConstant: 1),
            ])
            b.isAccessibilityElement = true
            b.accessibilityLabel = "Folder \(f.name)"
            b.accessibilityTraits = .button
            b.addInteraction(ShellFolderDrop(folderId: f.id, name: f.name))
            b.addAction(UIAction { [weak owner] _ in owner?.open(folder: f.id) }, for: .touchUpInside)
            stack.addArrangedSubview(b)
        }
        if tops.isEmpty {
            let l = UILabel()
            l.text = "No folders yet"
            l.font = t.font(13)
            l.textColor = t.text3
            stack.addArrangedSubview(l)
        }
        stack.addArrangedSubview(caps("A note to myself", top: 22))
        note.backgroundColor = t.dark ? UIColor(white: 0.2, alpha: 1) : UIColor(red: 0.94, green: 0.925, blue: 0.894, alpha: 1)
        note.font = t.paperTitle(20)
        note.textColor = t.pInk.withAlphaComponent(0.85)
        stack.addArrangedSubview(note)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
        let h = stack.systemLayoutSizeFitting(CGSize(width: bounds.width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        stack.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(h, 90))
        scroll.contentSize = CGSize(width: bounds.width, height: h + 40)
    }
}

/// a dotted rule, like a planner's lines
final class ShellDottedLine: UIView {
    private let color: UIColor
    init(color: UIColor) {
        self.color = color
        super.init(frame: .zero)
        backgroundColor = .clear
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ rect: CGRect) {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: 0, y: bounds.midY))
        p.addLine(to: CGPoint(x: bounds.width, y: bounds.midY))
        p.setLineDash([1, 3], count: 2, phase: 0)
        p.lineWidth = 1
        color.setStroke()
        p.stroke()
    }
}


/// a match inside a notebook: the notebook, the page, and the words around the match (highlighted)
final class ShellHitCell: UICollectionViewCell {
    private let icon = UIImageView()
    private let title = UILabel()
    private let snippet = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        [icon, title, snippet].forEach { contentView.addSubview($0) }
        icon.contentMode = .scaleAspectFit
        contentView.layer.cornerRadius = 12
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(title t: String, page: String, snippet s: String, kind: String, query: String, theme: ShellTheme) {
        let sym = ["ink": "pencil.and.scribble", "pic": "photo", "scan": "doc.viewfinder", "text": "character.textbox", "pdf": "doc.text"][kind] ?? "magnifyingglass"
        icon.image = UIImage(systemName: sym)
        icon.tintColor = theme.accentText
        let a = NSMutableAttributedString(string: t, attributes: [.font: theme.font(14, .semibold), .foregroundColor: theme.text])
        if !page.isEmpty { a.append(NSAttributedString(string: "  ·  " + page + (kind == "ink" ? " · handwriting" : kind == "pic" ? " · picture" : ""), attributes: [.font: theme.font(12), .foregroundColor: theme.text3])) }
        title.attributedText = a
        let sn = NSMutableAttributedString(string: s.replacingOccurrences(of: "\n", with: " "), attributes: [.font: theme.font(13), .foregroundColor: theme.text2])
        if !query.isEmpty, let r = sn.string.range(of: query.trimmingCharacters(in: .whitespaces), options: [.caseInsensitive, .diacriticInsensitive]) {
            sn.addAttributes([.backgroundColor: UIColor.systemYellow.withAlphaComponent(0.45), .foregroundColor: theme.text], range: NSRange(r, in: sn.string))
        }
        snippet.attributedText = sn
        snippet.isHidden = s.isEmpty
        contentView.backgroundColor = theme.hover
        accessibilityLabel = "\(t) \(page) \(s)"
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = contentView.bounds.width
        icon.frame = CGRect(x: 14, y: 20, width: 24, height: 24)
        if snippet.isHidden {
            title.frame = CGRect(x: 50, y: 0, width: w - 62, height: contentView.bounds.height)
        } else {
            title.frame = CGRect(x: 50, y: 10, width: w - 62, height: 20)
            snippet.frame = CGRect(x: 50, y: 32, width: w - 62, height: 20)
        }
    }
}


/// the New notebook sheet (as in the web app): title, page style, paper colour, page size, landscape, how many
/// pages, and the location (the folder you're in, or any other)
final class ShellNewNotebook: UITableViewController {
    private var folder: String
    private var template = "lined", paper = "white", size = "a4"
    private var landscape = false
    private var count = 10
    private let titleField = UITextField()

    init(folder: String) {
        self.folder = folder
        super.init(style: .insetGrouped)
        title = "New notebook"
    }
    required init?(coder: NSCoder) { fatalError() }

    private static let sizes: [(String, String)] = [("a4", "A4"), ("a5", "A5"), ("b5", "B5"), ("letter", "US Letter"), ("legal", "US Legal"), ("tablet", "Tablet 4:3"), ("slide", "Slide 16:9"), ("square", "Square")]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "new-notebook-sheet"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let create = UIBarButtonItem(title: "Create", primaryAction: UIAction { [weak self] _ in self?.create() })
        create.style = .done
        create.accessibilityIdentifier = "new-notebook-create"
        navigationItem.rightBarButtonItem = create
        titleField.placeholder = "e.g. Physics notes"
        titleField.autocapitalizationType = .sentences
        titleField.clearButtonMode = .whileEditing
        titleField.returnKeyType = .done
        titleField.accessibilityIdentifier = "new-notebook-title"
        titleField.addAction(UIAction { [weak self] _ in self?.create() }, for: .editingDidEndOnExit)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        titleField.becomeFirstResponder()
    }

    func create() {
        OrbitShell.command("newNotebook", ["title": titleField.text ?? "", "template": template, "paper": paper, "size": size, "landscape": landscape, "count": count, "folderId": folder])
        dismiss(animated: true)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 4 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { ["Title", "Page", "Size", "Location"][section] }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { [1, 2, 3, 1][section] }

    private func embed(_ v: UIView, in c: UITableViewCell) {
        v.translatesAutoresizingMaskIntoConstraints = false
        c.contentView.addSubview(v)
        NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.leadingAnchor), v.trailingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.trailingAnchor), v.topAnchor.constraint(equalTo: c.contentView.topAnchor, constant: 8), v.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor, constant: -8)])
    }

    private func segmented(_ items: [(String, String)], _ cur: String, id: String, _ set: @escaping (String) -> Void) -> UIView {
        let label = UILabel()
        label.text = id
        label.font = .systemFont(ofSize: 15)
        let seg = UISegmentedControl(items: items.map { $0.1 })
        seg.selectedSegmentIndex = items.firstIndex { $0.0 == cur } ?? 0
        seg.accessibilityLabel = id
        seg.addAction(UIAction { [weak seg] _ in set(items[seg?.selectedSegmentIndex ?? 0].0) }, for: .valueChanged)
        let r = UIStackView(arrangedSubviews: [label, seg])
        r.spacing = 12
        r.alignment = .center
        label.setContentHuggingPriority(.required, for: .horizontal)
        return r
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .value1, reuseIdentifier: nil)
        c.selectionStyle = .none
        switch (ip.section, ip.row) {
        case (0, _):
            embed(titleField, in: c)
        case (1, 0):
            embed(segmented([("blank", "Blank"), ("lined", "Lined"), ("dotted", "Dotted"), ("grid", "Grid"), ("cornell", "Cornell")], template, id: "Page style") { [weak self] v in self?.template = v }, in: c)
        case (1, _):
            embed(segmented([("white", "White"), ("cream", "Cream"), ("dark", "Dark")], paper, id: "Paper") { [weak self] v in self?.paper = v }, in: c)
        case (2, 0):
            var cfg = UIListContentConfiguration.valueCell()
            cfg.text = "Page size"
            cfg.secondaryText = ShellNewNotebook.sizes.first { $0.0 == size }?.1
            c.contentConfiguration = cfg
            let b = UIButton(type: .system)
            b.menu = UIMenu(children: ShellNewNotebook.sizes.map { k, l in UIAction(title: l, state: k == size ? .on : .off) { [weak self] _ in self?.size = k; self?.tableView.reloadData() } })
            b.showsMenuAsPrimaryAction = true
            b.accessibilityLabel = "Page size"
            b.translatesAutoresizingMaskIntoConstraints = false
            c.contentView.addSubview(b)
            NSLayoutConstraint.activate([b.leadingAnchor.constraint(equalTo: c.contentView.leadingAnchor), b.trailingAnchor.constraint(equalTo: c.contentView.trailingAnchor), b.topAnchor.constraint(equalTo: c.contentView.topAnchor), b.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor)])
        case (2, 1):
            var cfg = UIListContentConfiguration.valueCell()
            cfg.text = "Landscape"
            c.contentConfiguration = cfg
            let sw = UISwitch()
            sw.isOn = landscape
            sw.addAction(UIAction { [weak self, weak sw] _ in self?.landscape = sw?.isOn ?? false }, for: .valueChanged)
            c.accessoryView = sw
        case (2, _):
            var cfg = UIListContentConfiguration.valueCell()
            cfg.text = "Pages"
            cfg.secondaryText = "\(count)"
            c.contentConfiguration = cfg
            let st = UIStepper()
            st.minimumValue = 1
            st.maximumValue = 200
            st.value = Double(count)
            st.addAction(UIAction { [weak self, weak st] _ in self?.count = Int(st?.value ?? 10); self?.tableView.reloadRows(at: [IndexPath(row: 2, section: 2)], with: .none) }, for: .valueChanged)
            c.accessoryView = st
        default:
            var cfg = UIListContentConfiguration.valueCell()
            cfg.image = UIImage(systemName: folder.isEmpty ? "books.vertical" : "folder.fill")
            cfg.text = folder.isEmpty ? "Notebooks" : pathName()
            cfg.secondaryText = "Change"
            c.contentConfiguration = cfg
            c.accessoryType = .disclosureIndicator
            c.selectionStyle = .default
        }
        return c
    }

    private func pathName() -> String {
        var names: [String] = []
        var cur = OrbitShell.state.folders.first { $0.id == folder }
        while let f = cur, names.count < 10 {
            names.insert(f.name, at: 0)
            cur = OrbitShell.state.folders.first { $0.id == f.parentId }
        }
        return names.joined(separator: " › ")
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        guard ip.section == 3 else { return }
        let vc = ShellFolderPicker(title: "Location", subtitle: titleField.text?.isEmpty == false ? titleField.text! : "New notebook", button: "Choose", selected: folder, excluding: nil) { [weak self] id in
            self?.folder = id
            self?.tableView.reloadData()
        }
        vc.pushed = true
        navigationController?.pushViewController(vc, animated: true)
    }
}


/// drop a notebook or folder (dragged from Notebooks) onto this: it moves into that folder
final class ShellFolderDrop: UIDropInteraction {
    private let handler: Handler
    init(folderId: String, name: String) {
        handler = Handler(folderId: folderId, name: name)
        super.init(delegate: handler)
    }
    final class Handler: NSObject, UIDropInteractionDelegate {
        let folderId: String, name: String
        init(folderId: String, name: String) { self.folderId = folderId; self.name = name }
        func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
            session.localDragSession?.items.contains { ($0.localObject as? String)?.contains(":") == true } ?? false
        }
        func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
            interaction.view?.alpha = 0.6
            return UIDropProposal(operation: .move)
        }
        func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) { interaction.view?.alpha = 1 }
        func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) { interaction.view?.alpha = 1 }
        func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
            interaction.view?.alpha = 1
            for item in session.localDragSession?.items ?? [] {
                if let key = item.localObject as? String { OrbitShell.root?.notebooks.move(key, to: folderId, name: name) }
            }
        }
    }
}


/// "Continue where you left off": the Today canvas, then up to 15 recent notebooks, scrolling sideways
final class ShellRecentStrip: UICollectionViewCell, UIContextMenuInteractionDelegate {
    private let scroll = UIScrollView()
    private let row = UIStackView()
    private weak var owner: ShellNotebooks?
    private var docs: [ShellDoc] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.contentInset = UIEdgeInsets(top: 0, left: 28, bottom: 0, right: 28)
        contentView.addSubview(scroll)
        scroll.addSubview(row)
        row.spacing = 16
        scroll.accessibilityIdentifier = "shell-recent-strip"
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ recent: [ShellDoc], theme t: ShellTheme, owner: ShellNotebooks) {
        self.owner = owner
        docs = recent
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let today = ShellRecentCell(frame: .zero)
        today.setToday(t)
        add(today, index: -1)
        for (i, d) in recent.enumerated() {
            let c = ShellRecentCell(frame: .zero)
            c.set(d, theme: t, cover: owner.cover(d))
            c.addInteraction(UIContextMenuInteraction(delegate: self))
            add(c, index: i)
        }
        setNeedsLayout()
    }

    private func add(_ c: ShellRecentCell, index: Int) {
        c.tag = index
        c.widthAnchor.constraint(equalToConstant: 260).isActive = true
        c.heightAnchor.constraint(equalToConstant: 92).isActive = true
        c.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        row.addArrangedSubview(c)
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let i = g.view?.tag else { return }
        if i < 0 { OrbitShell.command("todayCanvas") } else if i < docs.count {
            if let v = g.view { OrbitZoom.tapped(docs[i].id, cover: v) }
            OrbitShell.command("openDoc", ["id": docs[i].id])
        }
    }

    /// the tile itself lifts (rounded, no stray background)
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration, highlightPreviewForItemWithIdentifier identifier: NSCopying) -> UITargetedPreview? {
        guard let v = interaction.view else { return nil }
        let p = UIPreviewParameters()
        p.visiblePath = UIBezierPath(roundedRect: v.bounds, cornerRadius: 14)
        p.backgroundColor = .clear
        return UITargetedPreview(view: v, parameters: p)
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let i = interaction.view?.tag, i >= 0, i < docs.count, let owner = owner else { return nil }
        let d = docs[i]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in owner.menu(for: d) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = contentView.bounds
        let side: CGFloat = ShellNotebooks.margin(bounds.width)
        if scroll.contentInset.left != side {
            scroll.contentInset = UIEdgeInsets(top: 0, left: side, bottom: 0, right: side)
            scroll.contentOffset.x = -side
        }
        let n = CGFloat(row.arrangedSubviews.count)
        let w = n * 260 + max(0, n - 1) * 16
        row.frame = CGRect(x: 0, y: 2, width: w, height: 92)
        scroll.contentSize = CGSize(width: w, height: 96)
    }
}
