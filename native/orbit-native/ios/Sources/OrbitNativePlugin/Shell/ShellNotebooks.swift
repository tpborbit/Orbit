import UIKit
import UniformTypeIdentifiers

/// Native Notebooks (the home of Orbit): Continue where you left off, Today canvas, folders, search and every notebook.
final class ShellNotebooks: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    weak var root: ShellRootView?
    private var st = ShellState()
    private var filter = ""          // "" all, "★" favourites, or a folder id
    private var query = ""
    private var shown: [ShellDoc] = []
    private var recent: [ShellDoc] = []
    private var asked = Set<String>()
    private lazy var grid: UICollectionView = {
        let l = UICollectionViewFlowLayout()
        l.sectionHeadersPinToVisibleBounds = false
        let c = UICollectionView(frame: .zero, collectionViewLayout: l)
        c.backgroundColor = .clear
        c.alwaysBounceVertical = true
        c.dataSource = self
        c.delegate = self
        c.register(ShellDocCell.self, forCellWithReuseIdentifier: "doc")
        c.register(ShellRecentCell.self, forCellWithReuseIdentifier: "recent")
        c.register(ShellHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "head")
        c.keyboardDismissMode = .onDrag
        c.accessibilityIdentifier = "shell-notebooks"
        return c
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(grid)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        grid.frame = bounds
        grid.contentInset = UIEdgeInsets(top: safeAreaInsets.top + 8, left: 0, bottom: 40, right: 0)
        grid.collectionViewLayout.invalidateLayout()
    }

    func apply(_ s: ShellState) {
        st = s
        recompute()
        grid.reloadData()
    }

    private func recompute() {
        let docs = st.docs.filter { !$0.planner }
        recent = Array(docs.sorted { $0.updatedAt > $1.updatedAt }.prefix(3))
        var list = docs
        if filter == "★" { list = list.filter { $0.favorite } } else if !filter.isEmpty { list = list.filter { $0.folderId == filter } }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty { list = st.docs.filter { $0.title.lowercased().contains(q) } }
        shown = list.sorted { $0.updatedAt > $1.updatedAt }
    }

    func fileReady(_ id: String) {
        guard !isHidden else { return }
        grid.reloadData()
    }

    // MARK: sections: 0 = Today canvas + continue, 1 = all notebooks

    func numberOfSections(in collectionView: UICollectionView) -> Int { 2 }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        section == 0 ? 1 + recent.count : shown.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let t = st.theme
        if ip.section == 0 {
            let c = collectionView.dequeueReusableCell(withReuseIdentifier: "recent", for: ip) as! ShellRecentCell
            if ip.item == 0 {
                c.setToday(t)
            } else {
                let d = recent[ip.item - 1]
                c.set(d, theme: t, cover: cover(d))
            }
            return c
        }
        let c = collectionView.dequeueReusableCell(withReuseIdentifier: "doc", for: ip) as! ShellDocCell
        let d = shown[ip.item]
        c.set(d, theme: t, folder: st.folders.first { $0.id == d.folderId }, cover: cover(d))
        return c
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at ip: IndexPath) -> UICollectionReusableView {
        let h = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "head", for: ip) as! ShellHeader
        if ip.section == 0 {
            h.setTop(st, filter: filter, query: query, owner: self)
        } else {
            let name = filter == "★" ? "Favourites" : st.folders.first { $0.id == filter }?.name ?? "All notebooks"
            h.setLabel(query.isEmpty ? name : "Results", theme: st.theme)
        }
        return h
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, referenceSizeForHeaderInSection section: Int) -> CGSize {
        CGSize(width: collectionView.bounds.width, height: section == 0 ? 206 : 44)
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
        UIEdgeInsets(top: 4, left: 28, bottom: section == 0 ? 8 : 20, right: 28)
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, minimumInteritemSpacingForSectionAt section: Int) -> CGFloat { 16 }
    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, minimumLineSpacingForSectionAt section: Int) -> CGFloat { 18 }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        let w = collectionView.bounds.width - 56
        if ip.section == 0 {
            let n: CGFloat = 4
            return CGSize(width: floor((w - 16 * (n - 1)) / n), height: 92)
        }
        let n = max(3, floor((w + 16) / 150))
        let cw = floor((w - 16 * (n - 1)) / n)
        return CGSize(width: cw, height: cw * 4 / 3 + 46)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt ip: IndexPath) {
        if ip.section == 0 && ip.item == 0 { OrbitShell.command("todayCanvas"); return }
        let d = ip.section == 0 ? recent[ip.item - 1] : shown[ip.item]
        OrbitShell.command("openDoc", ["id": d.id])
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemAt ip: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        if ip.section == 0 && ip.item == 0 { return nil }
        let d = ip.section == 0 ? recent[ip.item - 1] : shown[ip.item]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in self?.menu(for: d) }
    }

    private func menu(for d: ShellDoc) -> UIMenu {
        let move = UIMenu(title: "Move to folder", image: UIImage(systemName: "folder"), children:
            [UIAction(title: "No folder", state: d.folderId.isEmpty ? .on : .off) { _ in OrbitShell.command("moveDoc", ["id": d.id, "folderId": ""]) }] +
            st.folders.sorted { $0.name < $1.name }.map { f in
                UIAction(title: f.name, image: UIImage(systemName: "circle.fill")?.withTintColor(shellColor(f.color, .gray), renderingMode: .alwaysOriginal), state: d.folderId == f.id ? .on : .off) { _ in OrbitShell.command("moveDoc", ["id": d.id, "folderId": f.id]) }
            })
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Open", image: UIImage(systemName: "book")) { _ in OrbitShell.command("openDoc", ["id": d.id]) },
                UIAction(title: "Open in new window", image: UIImage(systemName: "rectangle.split.2x1")) { _ in OrbitShell.command("newWindow", ["id": d.id]) },
            ]),
            UIAction(title: "Rename…", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.rename(d) },
            UIAction(title: d.favorite ? "Remove from favourites" : "Add to favourites", image: UIImage(systemName: d.favorite ? "star.slash" : "star")) { _ in OrbitShell.command("favoriteDoc", ["id": d.id, "on": !d.favorite]) },
            move,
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

    func pick(_ f: String) {
        filter = filter == f ? "" : f
        recompute()
        grid.reloadData()
    }

    func search(_ q: String) {
        query = q
        recompute()
        // only the notebooks below change (the search field keeps the keyboard)
        UIView.performWithoutAnimation {
            grid.reloadSections(IndexSet(integer: 1))
        }
    }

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
                if !u.isEmpty { OrbitShell.command("importLink", ["url": u, "folderId": folder]) }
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
        let d = ShellImportPicker { urls in
            guard !urls.isEmpty else { return }
            OrbitShell.command("importPaths", ["paths": urls.map { $0.path }, "names": urls.map { $0.lastPathComponent }, "folderId": folder])
            OrbitShell.root?.toast("Importing \(urls.count) file\(urls.count == 1 ? "" : "s")…")
        }
        picker = d
        p.delegate = d
        root?.present(p)
    }

    func newFolder() {
        let a = UIAlertController(title: "New folder", message: nil, preferredStyle: .alert)
        a.addTextField { f in f.placeholder = "Folder name"; f.autocapitalizationType = .sentences }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Create", style: .default) { [weak a] _ in
            OrbitShell.command("newFolder", ["name": a?.textFields?.first?.text ?? ""])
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
            UIMenu(title: "Colour", image: UIImage(systemName: "paintpalette"), children: colours.map { c in
                UIAction(title: c, image: UIImage(systemName: "circle.fill")?.withTintColor(shellColor(c), renderingMode: .alwaysOriginal), state: f.color.lowercased() == c ? .on : .off) { _ in OrbitShell.command("folderColor", ["id": f.id, "color": c]) }
            }),
            UIAction(title: "Delete folder", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                let a = UIAlertController(title: "Delete “\(f.name)”?", message: "Its notebooks stay in your library.", preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                a.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in
                    OrbitShell.command("deleteFolder", ["id": f.id])
                    if self?.filter == f.id { self?.pick(f.id) }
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

/// the top of Notebooks: title, buttons, search and folder chips
final class ShellHeader: UICollectionReusableView, UITextFieldDelegate {
    private var built = false
    private let title = UILabel()
    private let buttons = UIStackView()
    private let field = UISearchTextField()
    private let chips = UIScrollView()
    private let chipRow = UIStackView()
    private let label = UILabel()
    private let cont = UILabel()
    private weak var owner: ShellNotebooks?

    private func build() {
        guard !built else { return }
        built = true
        [title, buttons, field, chips, label, cont].forEach { addSubview($0) }
        buttons.spacing = 8
        chips.showsHorizontalScrollIndicator = false
        chips.addSubview(chipRow)
        chipRow.spacing = 8
        field.placeholder = "Search notebooks"
        field.accessibilityIdentifier = "shell-search"
        field.addAction(UIAction { [weak self] _ in self?.owner?.search(self?.field.text ?? "") }, for: .editingChanged)
        field.returnKeyType = .search
        field.delegate = self
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool { textField.resignFirstResponder(); return true }

    func setLabel(_ text: String, theme t: ShellTheme) {
        build()
        [title, buttons, field, chips, cont].forEach { $0.isHidden = true }
        label.isHidden = false
        label.text = text
        label.font = t.font(15, .semibold)
        label.textColor = t.text2
        setNeedsLayout()
    }

    func setTop(_ s: ShellState, filter: String, query: String, owner: ShellNotebooks) {
        build()
        self.owner = owner
        let t = s.theme
        [title, buttons, field, chips, cont].forEach { $0.isHidden = false }
        label.isHidden = true
        title.text = "Notebooks"
        title.font = t.title(34)
        title.textColor = t.text
        buttons.arrangedSubviews.forEach { $0.removeFromSuperview() }
        buttons.addArrangedSubview(shellButton("Import", symbol: "square.and.arrow.down", theme: t) { [weak owner] in owner?.importFiles() })
        let nb = shellButton("New notebook", symbol: "plus", theme: t, primary: true) { [weak owner] in owner?.newNotebook() }
        nb.accessibilityIdentifier = "shell-new-notebook"
        buttons.addArrangedSubview(nb)
        if field.text != query { field.text = query }
        field.textColor = t.text
        field.backgroundColor = t.hover
        field.font = t.font(15)
        chipRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        func chip(_ text: String, dot: UIColor?, on: Bool, action: @escaping () -> Void) -> UIButton {
            var c = UIButton.Configuration.filled()
            c.title = text
            c.cornerStyle = .capsule
            c.baseBackgroundColor = on ? t.accent : t.hover
            c.baseForegroundColor = on ? t.onAccent : t.text
            if let d = dot {
                c.image = UIImage(systemName: "circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 8))?.withTintColor(d, renderingMode: .alwaysOriginal)
                c.imagePadding = 6
            }
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = t.font(13, .medium); return a }
            c.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12)
            let b = UIButton(configuration: c)
            b.addAction(UIAction { _ in action() }, for: .touchUpInside)
            return b
        }
        chipRow.addArrangedSubview(chip("All", dot: nil, on: filter.isEmpty) { [weak owner] in owner?.pick("") })
        chipRow.addArrangedSubview(chip("Favourites", dot: .systemYellow, on: filter == "★") { [weak owner] in owner?.pick("★") })
        for f in s.folders.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            let b = chip(f.name, dot: shellColor(f.color, .gray), on: filter == f.id) { [weak owner] in owner?.pick(f.id) }
            b.menu = owner.folderMenu(f)
            b.accessibilityLabel = "Folder \(f.name)"
            chipRow.addArrangedSubview(b)
        }
        chipRow.addArrangedSubview(chip("+ Folder", dot: nil, on: false) { [weak owner] in owner?.newFolder() })
        cont.text = "Today canvas & continue where you left off"
        cont.font = t.font(15, .semibold)
        cont.textColor = t.text2
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let x: CGFloat = 28, w = bounds.width - 56
        let bs = buttons.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        title.frame = CGRect(x: x, y: 6, width: w - bs.width - 12, height: 44)
        buttons.frame = CGRect(x: x + w - bs.width, y: 10, width: bs.width, height: bs.height)
        field.frame = CGRect(x: x, y: 62, width: min(w, 420), height: 38)
        chips.frame = CGRect(x: 0, y: 112, width: bounds.width, height: 36)
        let cs = chipRow.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        chipRow.frame = CGRect(x: x, y: 0, width: cs.width, height: 34)
        chips.contentSize = CGSize(width: cs.width + 56, height: 34)
        cont.frame = CGRect(x: x, y: 166, width: w, height: 30)
        label.frame = CGRect(x: x, y: 12, width: w, height: 28)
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
