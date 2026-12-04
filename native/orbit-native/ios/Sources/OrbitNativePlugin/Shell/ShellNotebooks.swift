import UIKit
import UniformTypeIdentifiers

/// Native Notebooks (the home of Orbit): Today canvas and continue, then real folders you tap into (folders inside
/// folders, a path at the top), then the notebooks in the folder you're in. Favourites and search look everywhere.
final class ShellNotebooks: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    weak var root: ShellRootView?
    private var st = ShellState()
    /// the folder you're in ("" = the top)
    private(set) var folder = ""
    private var favourites = false
    private var query = ""
    private var shown: [ShellDoc] = []
    private var subfolders: [ShellFolder] = []
    private var recent: [ShellDoc] = []
    private var asked = Set<String>()
    /// where a new notebook or import goes by default
    var filter: String { folder }
    private let top = ShellNotebooksTop()
    /// Paper: the folders listed down the left, and a note to yourself
    private let paperSide = ShellPaperFolders()
    private lazy var grid: UICollectionView = {
        let l = UICollectionViewFlowLayout()
        let c = UICollectionView(frame: .zero, collectionViewLayout: l)
        c.backgroundColor = .clear
        c.alwaysBounceVertical = true
        c.dataSource = self
        c.delegate = self
        c.register(ShellDocCell.self, forCellWithReuseIdentifier: "doc")
        c.register(ShellRecentCell.self, forCellWithReuseIdentifier: "recent")
        c.register(ShellFolderCell.self, forCellWithReuseIdentifier: "folder")
        c.register(ShellLabelHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "head")
        c.keyboardDismissMode = .onDrag
        c.accessibilityIdentifier = "shell-notebooks"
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

    override func layoutSubviews() {
        super.layoutSubviews()
        let th: CGFloat = 158
        let paper = st.theme.paper
        top.frame = CGRect(x: 0, y: safeAreaInsets.top + 8, width: bounds.width, height: th)
        let y = top.frame.maxY
        let side: CGFloat = paper ? 250 : 0
        paperSide.isHidden = !paper
        paperSide.frame = CGRect(x: 28, y: y + 4, width: 220, height: bounds.height - y - 10)
        grid.frame = CGRect(x: side, y: y, width: bounds.width - side, height: bounds.height - y)
        grid.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 40, right: 0)
        grid.collectionViewLayout.invalidateLayout()
    }

    func apply(_ s: ShellState) {
        st = s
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
    }

    func focusSearch() { top.focusSearch() }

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
        let n = st.docs.filter { !$0.planner && $0.folderId == f.id }.count
        var parts: [String] = []
        if sub > 0 { parts.append("\(sub) folder\(sub == 1 ? "" : "s")") }
        parts.append("\(n) notebook\(n == 1 ? "" : "s")")
        return parts.joined(separator: " · ")
    }

    private var atHome: Bool { folder.isEmpty && !favourites && query.trimmingCharacters(in: .whitespaces).isEmpty }

    private func recompute() {
        let docs = st.docs.filter { !$0.planner }
        recent = Array(docs.sorted { $0.updatedAt > $1.updatedAt }.prefix(3))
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
        // only the grid changes: the search field above keeps the keyboard
        UIView.performWithoutAnimation { grid.reloadData() }
    }

    // MARK: sections: 0 = Today canvas + continue (at the top only), 1 = folders, 2 = notebooks

    func numberOfSections(in collectionView: UICollectionView) -> Int { 3 }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        switch section {
        case 0: return atHome ? 1 + recent.count : 0
        case 1: return subfolders.count + (query.isEmpty && !favourites ? 1 : 0)
        default: return shown.count
        }
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let t = st.theme
        switch ip.section {
        case 0:
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "recent", for: ip) as! ShellRecentCell
            if ip.item == 0 { c.setToday(t) } else {
                let d = recent[ip.item - 1]
                c.set(d, theme: t, cover: cover(d))
            }
            return c
        case 1:
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "folder", for: ip) as! ShellFolderCell
            if ip.item < subfolders.count {
                let f = subfolders[ip.item]
                c.set(f.name, sub: counts(f), color: shellColor(f.color, t.accent), theme: t)
            } else {
                c.setNew(t)
            }
            return c
        default:
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "doc", for: ip) as! ShellDocCell
            let d = shown[ip.item]
            c.set(d, theme: t, folder: (favourites || !query.isEmpty) ? st.folders.first { $0.id == d.folderId } : nil, cover: cover(d))
            return c
        }
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at ip: IndexPath) -> UICollectionReusableView {
        let h = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "head", for: ip) as! ShellLabelHeader
        let text: String
        switch ip.section {
        case 0: text = "Today canvas & continue where you left off"
        case 1: text = query.isEmpty ? "Folders" : "Folders found"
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
        return n == 0 ? .zero : UIEdgeInsets(top: 4, left: 28, bottom: 18, right: 28)
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, minimumInteritemSpacingForSectionAt section: Int) -> CGFloat { 16 }
    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, minimumLineSpacingForSectionAt section: Int) -> CGFloat { section == 1 ? 12 : 18 }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        let w = collectionView.bounds.width - 56
        if ip.section == 0 {
            let n: CGFloat = 4
            return CGSize(width: floor((w - 16 * (n - 1)) / n), height: 92)
        }
        if ip.section == 1 {
            let n = max(2, floor((w + 16) / 220))
            return CGSize(width: floor((w - 16 * (n - 1)) / n), height: 64)
        }
        let n = max(3, floor((w + 16) / 150))
        let cw = floor((w - 16 * (n - 1)) / n)
        return CGSize(width: cw, height: cw * 4 / 3 + 46)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt ip: IndexPath) {
        switch ip.section {
        case 0:
            if ip.item == 0 { OrbitShell.command("todayCanvas") } else { OrbitShell.command("openDoc", ["id": recent[ip.item - 1].id]) }
        case 1:
            if ip.item < subfolders.count { open(folder: subfolders[ip.item].id) } else { newFolder() }
        default:
            OrbitShell.command("openDoc", ["id": shown[ip.item].id])
        }
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemAt ip: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        if ip.section == 0 && ip.item == 0 { return nil }
        if ip.section == 1 {
            guard ip.item < subfolders.count else { return nil }
            let f = subfolders[ip.item]
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in self?.folderMenu(f) }
        }
        let d = ip.section == 0 ? recent[ip.item - 1] : shown[ip.item]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in self?.menu(for: d) }
    }

    /// "Where should this go?": every folder, inside one another
    func askWhere(title: String, subtitle: String, button: String, start: String, excluding: String? = nil, _ done: @escaping (String) -> Void) {
        let vc = ShellFolderPicker(title: title, subtitle: subtitle, button: button, selected: start, excluding: excluding, done: done)
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }

    private func menu(for d: ShellDoc) -> UIMenu {
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Open", image: UIImage(systemName: "book")) { _ in OrbitShell.command("openDoc", ["id": d.id]) },
                UIAction(title: "Open in new window", image: UIImage(systemName: "rectangle.split.2x1")) { _ in OrbitShell.command("newWindow", ["id": d.id]) },
            ]),
            UIAction(title: "Rename…", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.rename(d) },
            UIAction(title: d.favorite ? "Remove from favourites" : "Add to favourites", image: UIImage(systemName: d.favorite ? "star.slash" : "star")) { _ in OrbitShell.command("favoriteDoc", ["id": d.id, "on": !d.favorite]) },
            UIAction(title: "Move to…", image: UIImage(systemName: "folder")) { [weak self] _ in
                self?.askWhere(title: "Move to", subtitle: d.title, button: "Move here", start: d.folderId) { id in OrbitShell.command("moveDoc", ["id": d.id, "folderId": id]) }
            },
            UIAction(title: "Duplicate", image: UIImage(systemName: "plus.square.on.square")) { _ in OrbitShell.command("duplicateDoc", ["id": d.id]) },
            UIAction(title: "Move to Recycle Bin", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in OrbitShell.command("deleteDoc", ["id": d.id]) },
        ])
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

    func newNotebook() {
        let a = UIAlertController(title: "New notebook", message: "Choose the paper", preferredStyle: .alert)
        a.addTextField { f in f.placeholder = "Untitled notebook"; f.autocapitalizationType = .sentences; f.accessibilityIdentifier = "new-notebook-title" }
        for (k, label) in [("lined", "Lined"), ("grid", "Grid"), ("dotted", "Dotted"), ("blank", "Blank")] {
            a.addAction(UIAlertAction(title: label, style: .default) { [weak self, weak a] _ in
                let folder = (self?.filter == "★" ? "" : self?.filter) ?? ""
                OrbitShell.command("newNotebook", ["title": a?.textFields?.first?.text ?? "", "template": k, "folderId": folder])
            })
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        root?.present(a)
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
                self?.askWhere(title: "Where should this go?", subtitle: u, button: "Import here", start: folder) { id in OrbitShell.command("importLink", ["url": u, "folderId": id]) }
            })
            self?.root?.present(l)
        })
        a.addAction(UIAlertAction(title: "More options (planner, pages)…", style: .default) { [weak self] _ in
            OrbitShell.command("import")
            self?.root?.showWeb()
        })
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        root?.present(a)
    }

    private var picker: ShellImportPicker?
    private func pickFiles(_ folder: String) {
        var types: [UTType] = [.pdf, .image, .jpeg, .png, .heic]
        for ext in ["doc", "docx", "ppt", "pptx", "note", "goodnotes", "orbit"] {
            if let t = UTType(filenameExtension: ext) { types.append(t) }
        }
        let p = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        p.allowsMultipleSelection = true
        let d = ShellImportPicker { [weak self] urls in
            guard !urls.isEmpty else { return }
            let names = urls.map { $0.lastPathComponent }
            // the iPad's picker is still closing: ask once it has gone
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self?.askWhere(title: "Where should \(urls.count == 1 ? "this" : "these") go?", subtitle: names.joined(separator: ", "), button: "Import here", start: folder) { id in
                    OrbitShell.command("importPaths", ["paths": urls.map { $0.path }, "names": names, "folderId": id])
                    OrbitShell.root?.toast("Importing \(urls.count) file\(urls.count == 1 ? "" : "s")…")
                }
            }
        }
        picker = d
        p.delegate = d
        root?.present(p)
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
        let colours = ["#ff6b6b", "#ff9f0a", "#ffd60a", "#34c759", "#30b0c7", "#0a84ff", "#5e5ce6", "#af52de", "#ff2d55", "#8e8e93"]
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
            UIMenu(title: "Colour", image: UIImage(systemName: "paintpalette"), children: colours.map { c in
                UIAction(title: c, image: UIImage(systemName: "circle.fill")?.withTintColor(shellColor(c), renderingMode: .alwaysOriginal), state: f.color.lowercased() == c ? .on : .off) { _ in OrbitShell.command("folderColor", ["id": f.id, "color": c]) }
            }),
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

    private static var covers = NSCache<NSString, UIImage>()

    /// the first page: the PDF's own page (a saved picture) or the paper with its lines
    func cover(_ d: ShellDoc) -> UIImage? {
        if d.firstKind == "pdf", !d.fileId.isEmpty {
            let key = "\(d.fileId)-\(d.index)" as NSString
            if let c = ShellNotebooks.covers.object(forKey: key) { return c }
            let url = OrbitPdf.pdfURL(d.fileId)
            if FileManager.default.fileExists(atPath: url.path), let doc = CGPDFDocument(url as CFURL), let page = doc.page(at: d.index + 1) {
                PagePreviews.image(fileId: d.fileId, index: d.index, page: page, aspect: d.h / max(1, d.w)) { [weak self] img in
                    ShellNotebooks.covers.setObject(img, forKey: key)
                    // (may arrive straight away, while the grid is asking for cells)
                    DispatchQueue.main.async { self?.grid.reloadData() }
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
            default: break
            }
        }
        ShellNotebooks.covers.setObject(img, forKey: key)
        return img
    }
}

/// the top of Notebooks, fixed above the grid (so typing in search never loses the keyboard): back · title ·
/// Import · New notebook, the search field, then the path (Notebooks › School › Year 2), Favourites and + Folder
final class ShellNotebooksTop: UIView, UITextFieldDelegate {
    weak var owner: ShellNotebooks?
    private let back = UIButton(type: .system)
    private let title = UILabel()
    private let buttons = UIStackView()
    private let field = UISearchTextField()
    private let chips = UIScrollView()
    private let chipRow = UIStackView()
    private let rule = UIView()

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
        field.placeholder = "Search notebooks and folders"
        field.accessibilityIdentifier = "shell-search"
        field.addAction(UIAction { [weak self] _ in self?.owner?.search(self?.field.text ?? "") }, for: .editingChanged)
        field.returnKeyType = .search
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
        back.isHidden = path.isEmpty
        back.tintColor = t.text
        title.text = favourites ? "Favourites" : path.last?.name ?? "Notebooks"
        title.font = t.paper ? t.paperTitle(44) : t.title(34)
        title.textColor = t.paper ? t.pInk : t.text
        rule.isHidden = !t.paper
        rule.backgroundColor = t.pInk
        buttons.arrangedSubviews.forEach { $0.removeFromSuperview() }
        buttons.addArrangedSubview(shellButton("Import", symbol: "square.and.arrow.down", theme: t) { [weak owner] in owner?.importFiles() })
        let nb = shellButton("New notebook", symbol: "plus", theme: t, primary: true) { [weak owner] in owner?.newNotebook() }
        nb.accessibilityIdentifier = "shell-new-notebook"
        buttons.addArrangedSubview(nb)
        // never touch the text while you're typing
        if !field.isFirstResponder && field.text != query { field.text = query }
        field.textColor = t.text
        field.backgroundColor = t.hover
        field.font = t.font(15)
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
            let b = UIButton(configuration: c)
            b.addAction(UIAction { _ in action() }, for: .touchUpInside)
            return b
        }
        func sep() -> UIView {
            let i = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
            i.tintColor = t.text3
            return i
        }
        chipRow.addArrangedSubview(chip("Notebooks", symbol: "books.vertical", on: path.isEmpty && !favourites) { [weak owner] in owner?.open(folder: "") })
        for f in path {
            chipRow.addArrangedSubview(sep())
            let b = chip(f.name, symbol: "folder.fill", on: f.id == folder, tint: shellColor(f.color, t.text2)) { [weak owner] in owner?.open(folder: f.id) }
            b.accessibilityLabel = "Folder \(f.name)"
            chipRow.addArrangedSubview(b)
        }
        let gap = UIView()
        gap.widthAnchor.constraint(equalToConstant: 10).isActive = true
        chipRow.addArrangedSubview(gap)
        let fav = chip("Favourites", symbol: "star.fill", on: favourites, tint: .systemYellow) { [weak owner] in owner?.pick("★") }
        chipRow.addArrangedSubview(fav)
        chipRow.addArrangedSubview(chip("Folder", symbol: "plus", on: false) { [weak owner] in owner?.newFolder() })
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let x: CGFloat = 28, w = bounds.width - 56
        let bs = buttons.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let bw: CGFloat = back.isHidden ? 0 : 36
        back.frame = CGRect(x: x - 8, y: 10, width: 36, height: 40)
        title.frame = CGRect(x: x + bw, y: 6, width: w - bs.width - 12 - bw, height: 48)
        buttons.frame = CGRect(x: x + w - bs.width, y: 10, width: bs.width, height: bs.height)
        rule.frame = CGRect(x: x, y: 57, width: w, height: 1)
        field.frame = CGRect(x: x, y: 66, width: min(w, 460), height: 36)
        chips.frame = CGRect(x: 0, y: 112, width: bounds.width, height: 40)
        let cs = chipRow.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        chipRow.frame = CGRect(x: x, y: 2, width: cs.width, height: 34)
        chips.contentSize = CGSize(width: cs.width + 56, height: 38)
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
        label.text = text
        label.font = t.font(15, .semibold)
        label.textColor = t.text2
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = CGRect(x: 28, y: bounds.height - 32, width: bounds.width - 56, height: 26)
    }
}

/// a folder you tap into
final class ShellFolderCell: UICollectionViewCell {
    private let icon = UIImageView()
    private let name = UILabel()
    private let sub = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        [icon, name, sub].forEach { contentView.addSubview($0) }
        icon.contentMode = .scaleAspectFit
        contentView.layer.cornerRadius = 14
        contentView.layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ title: String, sub s: String, color: UIColor, theme t: ShellTheme) {
        icon.image = UIImage(systemName: "folder.fill")
        icon.tintColor = color
        name.text = title
        name.font = t.font(15, .semibold)
        name.textColor = t.text
        sub.text = s
        sub.font = t.font(12)
        sub.textColor = t.text2
        sub.isHidden = false
        contentView.backgroundColor = t.hover
        contentView.layer.borderWidth = 0
        accessibilityLabel = "Folder \(title), \(s)"
        accessibilityIdentifier = "shell-folder"
    }

    func setNew(_ t: ShellTheme) {
        icon.image = UIImage(systemName: "folder.badge.plus")
        icon.tintColor = t.text2
        name.text = "New folder"
        name.font = t.font(15, .medium)
        name.textColor = t.text2
        sub.isHidden = true
        contentView.backgroundColor = .clear
        contentView.layer.borderWidth = 1
        contentView.layer.borderColor = t.separator.cgColor
        accessibilityLabel = "New folder"
        accessibilityIdentifier = "shell-folder-new"
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = contentView.bounds.height
        icon.frame = CGRect(x: 14, y: (h - 30) / 2, width: 34, height: 30)
        let x: CGFloat = 60, w = contentView.bounds.width - x - 12
        if sub.isHidden {
            name.frame = CGRect(x: x, y: (h - 22) / 2, width: w, height: 22)
        } else {
            name.frame = CGRect(x: x, y: h / 2 - 21, width: w, height: 22)
            sub.frame = CGRect(x: x, y: h / 2 + 1, width: w, height: 18)
        }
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
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let go = UIBarButtonItem(title: button, primaryAction: UIAction { [weak self] _ in
            guard let self = self else { return }
            let id = self.selected
            self.dismiss(animated: true) { self.done(id) }
        })
        go.style = .done
        navigationItem.rightBarButtonItem = go
        navigationItem.prompt = subtitle.count > 70 ? String(subtitle.prefix(70)) + "…" : subtitle
        toolbarItems = [UIBarButtonItem(title: "New folder", image: UIImage(systemName: "folder.badge.plus"), primaryAction: UIAction { [weak self] _ in self?.newFolder() }), .flexibleSpace()]
        navigationController?.isToolbarHidden = false
        build()
    }

    private func build() {
        let all = OrbitShell.state.folders
        let ids = Set(all.map { $0.id })
        rows = [(nil, 0)]
        func walk(_ parent: String, _ depth: Int) {
            let kids = all.filter { parent.isEmpty ? ($0.parentId.isEmpty || !ids.contains($0.parentId)) : $0.parentId == parent }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            for f in kids where f.id != excluding {
                rows.append((f, depth))
                if depth < 12 { walk(f.id, depth + 1) }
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

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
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
        c.accessoryType = (r.f?.id ?? "") == selected ? .checkmark : .none
        c.accessibilityIdentifier = "picker-" + (r.f?.name ?? "top")
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        selected = rows[ip.row].f?.id ?? ""
        tableView.reloadData()
    }
}

/// a notebook in the grid: its first page, title, folder and date
final class ShellDocCell: UICollectionViewCell {
    private let img = UIImageView()
    private let title = UILabel()
    private let meta = UILabel()
    private let star = UIImageView(image: UIImage(systemName: "star.fill"))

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

    func set(_ d: ShellDoc, theme t: ShellTheme, folder: ShellFolder?, cover: UIImage?) {
        img.image = cover
        img.backgroundColor = t.panel
        img.layer.borderColor = t.separator.cgColor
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
        img.frame = CGRect(x: 0, y: 0, width: w, height: w * 4 / 3)
        star.frame = CGRect(x: w - 24, y: 6, width: 18, height: 18)
        title.frame = CGRect(x: 2, y: img.frame.maxY + 8, width: w - 4, height: 18)
        meta.frame = CGRect(x: 2, y: title.frame.maxY + 2, width: w - 4, height: 16)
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
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls) }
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
            n.text = "\(s.docs.filter { !$0.planner && $0.folderId == f.id }.count + s.folders.filter { $0.parentId == f.id }.count)"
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
