import UIKit
import OrbitInk

/// The page panel, like the web's (PageSidebar.tsx): Pages | Open tabs; thumbnails with your writing;
/// hold a page and drag to reorder; ••• on the current page; select pages → flag / delete; grid button →
/// all pages full-screen with hold-and-drag multi-select. Swipe in from the left edge to show it.
final class PagePanel: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    weak var host: EditorViewController?
    private let tabs = UISegmentedControl(items: ["Pages", "Open"])
    private let header = UIStackView()
    private var collection: UICollectionView!
    private let openList = UIStackView()
    /// a PDF's own chapters (EditorContents.swift); its tab is there only when a PDF has them
    let contents: ContentsList
    private let openScroll = UIScrollView()
    private let selectBar = UIStackView()
    var selecting = false
    var picked = Set<String>()
    /// the tab you were on stays when you switch documents
    static var lastTab = 0

    init(host: EditorViewController) {
        self.host = host
        contents = ContentsList(editor: host)
        super.init(frame: .zero)
        let blur = host.glass(22)
        blur.frame = bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(blur)
        tabs.selectedSegmentIndex = PagePanel.lastTab == 1 ? 1 : 0
        tabs.selectedSegmentTintColor = host.accentSoft
        tabs.setTitleTextAttributes([.foregroundColor: host.headerInk, .font: UIFont.systemFont(ofSize: 12, weight: .semibold)], for: .normal)
        tabs.addAction(UIAction { [weak self] _ in
            PagePanel.lastTab = self?.tab ?? 0
            self?.showTab()
            self?.host?.view.setNeedsLayout()
            if self?.tab == 2 { self?.host?.view.layoutIfNeeded(); self?.contents.showHere() }
        }, for: .valueChanged)
        addSubview(tabs)
        header.spacing = 0
        header.alignment = .center
        addSubview(header)
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 12
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.dataSource = self
        collection.delegate = self
        collection.register(PageThumbCell.self, forCellWithReuseIdentifier: "p")
        collection.accessibilityIdentifier = "page-sidebar"
        // hold a page, then drag it to a new place
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(reorder(_:)))
        hold.minimumPressDuration = 0.35
        collection.addGestureRecognizer(hold)
        addSubview(collection)
        openList.axis = .vertical
        openList.spacing = 4
        openList.translatesAutoresizingMaskIntoConstraints = false
        openScroll.addSubview(openList)
        NSLayoutConstraint.activate([
            openList.leadingAnchor.constraint(equalTo: openScroll.contentLayoutGuide.leadingAnchor),
            openList.trailingAnchor.constraint(equalTo: openScroll.contentLayoutGuide.trailingAnchor),
            openList.topAnchor.constraint(equalTo: openScroll.contentLayoutGuide.topAnchor),
            openList.bottomAnchor.constraint(equalTo: openScroll.contentLayoutGuide.bottomAnchor),
            openList.widthAnchor.constraint(equalTo: openScroll.frameLayoutGuide.widthAnchor),
        ])
        addSubview(openScroll)
        contents.changed = { [weak self] in self?.contentsChanged() }
        addSubview(contents)
        selectBar.distribution = .fillEqually
        addSubview(selectBar)
        // swipe left on the panel hides it
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(hide))
        swipe.direction = .left
        addGestureRecognizer(swipe)
        layer.cornerRadius = 22
        accessibilityLabel = "Pages"
        showTab()
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc func hide() { host?.togglePageList() }

    override func layoutSubviews() {
        super.layoutSubviews()
        tabs.frame = CGRect(x: 8, y: 8, width: bounds.width - 16, height: 30)
        header.frame = CGRect(x: 8, y: 42, width: bounds.width - 16, height: 36)
        let barH: CGFloat = selecting ? 44 : 0
        selectBar.frame = CGRect(x: 6, y: bounds.height - barH - 4, width: bounds.width - 12, height: barH)
        selectBar.isHidden = !selecting
        collection.frame = CGRect(x: 0, y: 80, width: bounds.width, height: bounds.height - 84 - barH)
        openScroll.frame = CGRect(x: 6, y: 44, width: bounds.width - 12, height: bounds.height - 50)
        contents.frame = CGRect(x: 6, y: 46, width: bounds.width - 12, height: bounds.height - 52)
        (collection.collectionViewLayout as? UICollectionViewFlowLayout)?.itemSize = itemSize()
        (collection.collectionViewLayout as? UICollectionViewFlowLayout)?.sectionInset = UIEdgeInsets(top: 4, left: 12, bottom: 12, right: 12)
    }

    private func itemSize() -> CGSize {
        let w = max(40, bounds.width - 24)
        let p = host?.config.pages.first
        let ratio = p.map { CGFloat($0.height / max(1, $0.width)) } ?? 1.3
        return CGSize(width: w, height: w * ratio + 18)
    }

    /// 0 Pages, 1 Open, 2 Contents (between them, when there is one)
    var tab: Int { tabs.selectedSegmentIndex == 0 ? 0 : tabs.selectedSegmentIndex == tabs.numberOfSegments - 1 ? 1 : 2 }
    /// chapter names need more room than thumbnails
    var wantedWidth: CGFloat { tab == 2 ? 260 : 150 }

    private func contentsChanged() {
        let has = !contents.lines.isEmpty
        guard has != (tabs.numberOfSegments == 3) else { return }
        // (an answer that comes later keeps the tab you're on, or goes back to Contents if you were there last)
        var t = tab
        if has {
            let ink = host?.headerInk ?? .label
            let sym = UIImage(systemName: "list.bullet.indent", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
            let pic = sym?.withTintColor(ink, renderingMode: .alwaysOriginal)
            pic?.accessibilityLabel = "Contents"
            tabs.apportionsSegmentWidthsByContent = true
            tabs.insertSegment(with: pic, at: 1, animated: false)
            if PagePanel.lastTab == 2, t == 0 { t = 2 }
        } else {
            tabs.removeSegment(at: 1, animated: false)
            if t == 2 { t = 0 }
        }
        tabs.selectedSegmentIndex = t == 0 ? 0 : t == 1 ? tabs.numberOfSegments - 1 : 1
        showTab()
        host?.view.setNeedsLayout()
    }

    /// (also for the simulator's checks)
    func showContents() {
        guard tabs.numberOfSegments == 3 else { return }
        tabs.selectedSegmentIndex = 1
        PagePanel.lastTab = 2
        showTab()
        host?.view.setNeedsLayout()
    }

    func showTab() {
        guard let host = host else { return }
        contents.refresh()
        let pages = tab == 0
        collection.isHidden = !pages
        header.isHidden = !pages
        openScroll.isHidden = tab != 1
        contents.isHidden = tab != 2
        let n = host.config.openDocs.count
        tabs.setTitle(n > 1 ? "Open \(n)" : "Open", forSegmentAt: tabs.numberOfSegments - 1)
        header.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let label = UILabel()
        label.text = selecting ? "\(picked.count) selected" : ""
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = host.headerInk.withAlphaComponent(0.7)
        header.addArrangedSubview(label)
        header.addArrangedSubview(UIView())
        header.addArrangedSubview(small(host, "square-check-big", "Select pages", active: selecting) { [weak self] in self?.toggleSelect() })
        if !selecting {
            header.addArrangedSubview(small(host, "layout-grid", "Show all pages") { [weak host] in host?.openGrid() })
            header.addArrangedSubview(small(host, "file-plus-2", "Add pages") { [weak host] in host?.openAddPages() })
        }
        // the multi-select bar
        selectBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if selecting {
            selectBar.addArrangedSubview(small(host, "check", picked.count == host.config.pages.count ? "Select none" : "Select all") { [weak self] in self?.selectAll() })
            selectBar.addArrangedSubview(small(host, "flag", "Flag selected pages") { [weak self] in self?.act("pages-flag") })
            selectBar.addArrangedSubview(small(host, "copy", "Copy selected pages") { [weak self, weak host] in
                guard let self = self, let host = host, !self.picked.isEmpty else { return }
                host.model.flush()
                host.onCommand?(["cmd": "pages-copy", "pageIds": host.config.pages.map { $0.id }.filter { self.picked.contains($0) }])
                self.selecting = false
                self.picked = []
                self.showTab()
            })
            selectBar.addArrangedSubview(small(host, "share", "Export selected pages") { [weak self, weak host] in
                guard let self = self, let host = host, !self.picked.isEmpty else { return }
                host.openExport(selected: host.config.pages.map { $0.id }.filter { self.picked.contains($0) })
            })
            let del = small(host, "trash-2", "Delete selected pages") { [weak self] in self?.act("pages-delete") }
            del.tintColor = UIColor(red: 1, green: 0.42, blue: 0.42, alpha: 1)
            selectBar.addArrangedSubview(del)
        }
        // (the Open list only while it shows: its tab comes through here when it's tapped)
        if !pages { buildOpen() }
        collection.reloadData()
        setNeedsLayout()
    }

    private func small(_ host: EditorViewController, _ ic: String, _ label: String, active: Bool = false, _ act: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .custom)
        b.setImage(host.icon(ic, size: 16), for: .normal)
        b.tintColor = host.headerInk
        b.backgroundColor = active ? host.accentSoft : .clear
        b.layer.cornerRadius = 15
        b.accessibilityLabel = label
        b.widthAnchor.constraint(equalToConstant: 32).isActive = true
        b.heightAnchor.constraint(equalToConstant: 32).isActive = true
        b.addAction(UIAction { _ in act() }, for: .touchUpInside)
        return b
    }

    private func toggleSelect() {
        selecting.toggle()
        picked = []
        showTab()
    }

    private func selectAll() {
        guard let host = host else { return }
        picked = picked.count == host.config.pages.count ? [] : Set(host.config.pages.map { $0.id })
        showTab()
    }

    private func act(_ cmd: String) {
        guard let host = host, !picked.isEmpty else { return }
        let ids = host.config.pages.map { $0.id }.filter { picked.contains($0) }
        let run = { [weak self] in
            host.model.flush()
            host.onCommand?(["cmd": cmd, "pageIds": ids])
            self?.selecting = false
            self?.picked = []
            self?.showTab()
        }
        if cmd == "pages-delete" {
            let a = UIAlertController(title: "Remove \(ids.count) page\(ids.count == 1 ? "" : "s")?", message: "Their annotations are deleted too. The original PDF file is not changed.", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            a.addAction(UIAlertAction(title: "Remove", style: .destructive) { _ in run() })
            host.present(a, animated: true)
        } else { run() }
    }

    func reload() { showTab() }

    /// another page is in front: only the marked thumbnail changes (every page turned made the buttons and a row for
    /// each folder and notebook of the Open list again, in the middle of scrolling)
    func pageTurned() {
        if tabs.selectedSegmentIndex == 0 { collection.reloadData() }
    }

    func scrollToCurrent() {
        guard let host = host, host.config.pages.indices.contains(host.currentPage) else { return }
        collection.scrollToItem(at: IndexPath(item: host.currentPage, section: 0), at: .centeredVertically, animated: false)
    }

    // MARK: Open tab (documents you have open; tap to switch; × to close)

    /// folders opened in the Open list (this iPad)
    static var expanded: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "orbit-editor-open-folders") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "orbit-editor-open-folders") }
    }

    /// Open: your folders (they open out into subfolders and notebooks); the notebooks you have open are marked,
    /// the one you're in is highlighted. Tap a notebook to switch to it.
    /// search at the top of Open (it stays put while the list below changes, so typing keeps the keyboard)
    private lazy var treeSearch: UISearchTextField = {
        let f = UISearchTextField()
        f.placeholder = "Search"
        f.font = .systemFont(ofSize: 13)
        f.accessibilityIdentifier = "editor-open-search"
        f.heightAnchor.constraint(equalToConstant: 34).isActive = true
        f.addAction(UIAction { [weak self] _ in _ = self?.buildTree() }, for: .editingChanged)
        return f
    }()

    private func buildTree() -> Bool {
        guard let host = host else { return false }
        let st = OrbitShell.state
        guard !st.docs.isEmpty else { return false }
        openList.arrangedSubviews.filter { $0 !== treeSearch }.forEach { $0.removeFromSuperview() }
        if treeSearch.superview !== openList { openList.insertArrangedSubview(treeSearch, at: 0) }
        treeSearch.textColor = host.headerInk
        treeSearch.backgroundColor = host.headerInk.withAlphaComponent(0.1)
        openList.setCustomSpacing(10, after: treeSearch)
        let ink = host.headerInk
        let openIds = Set(host.config.openDocs.map { $0.id })
        let ids = Set(st.folders.map { $0.id })
        // the folders above the notebook you're in start open
        var exp = PagePanel.expanded
        if let cur = st.doc(host.config.docId) {
            var f = st.folders.first { $0.id == cur.folderId }
            while let x = f { exp.insert(x.id); f = st.folders.first { $0.id == x.parentId } }
        }
        func docRow(_ d: ShellDoc, depth: Int) -> UIView {
            var c = UIButton.Configuration.plain()
            c.title = d.title
            c.image = UIImage(systemName: openIds.contains(d.id) ? "book.fill" : "book.closed", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11))
            c.imagePadding = 6
            c.baseForegroundColor = ink.withAlphaComponent(openIds.contains(d.id) ? 1 : 0.75)
            c.titleLineBreakMode = .byTruncatingTail
            c.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8 + CGFloat(min(depth, 3)) * 10, bottom: 6, trailing: 4)
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = .systemFont(ofSize: 13, weight: openIds.contains(d.id) ? .semibold : .regular); return a }
            let b = UIButton(configuration: c)
            b.contentHorizontalAlignment = .leading
            b.layer.cornerRadius = 10
            b.backgroundColor = d.id == host.config.docId ? host.accentSoft : .clear
            b.accessibilityLabel = d.title + (openIds.contains(d.id) ? ", open" : "")
            b.addAction(UIAction { [weak host] _ in
                guard let host = host, d.id != host.config.docId else { return }
                host.close("open:" + d.id)
            }, for: .touchUpInside)
            return b
        }
        func folderRow(_ f: ShellFolder, depth: Int) {
            let isOpen = exp.contains(f.id)
            let kids = st.folders.filter { $0.parentId == f.id }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            let docs = st.docs.filter { $0.folderId == f.id }.sorted { $0.updatedAt > $1.updatedAt }
            var c = UIButton.Configuration.filled()
            c.title = f.name
            c.subtitle = nil
            c.image = UIImage(systemName: isOpen ? "chevron.down" : "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold))
            c.imagePadding = 8
            c.baseBackgroundColor = shellColor(f.color, .systemGray).withAlphaComponent(0.28)
            c.baseForegroundColor = ink
            c.background.cornerRadius = 9
            c.titleLineBreakMode = .byTruncatingTail
            c.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 8 + CGFloat(min(depth, 3)) * 10, bottom: 7, trailing: 30)
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = .systemFont(ofSize: 13, weight: .semibold); return a }
            let b = UIButton(configuration: c)
            b.contentHorizontalAlignment = .leading
            let n = UILabel()
            n.text = "\(kids.count + docs.count)"
            n.font = .systemFont(ofSize: 11, weight: .medium)
            n.textColor = ink.withAlphaComponent(0.6)
            n.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(n)
            NSLayoutConstraint.activate([n.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -10), n.centerYAnchor.constraint(equalTo: b.centerYAnchor)])
            b.accessibilityLabel = "Folder \(f.name), \(isOpen ? "open" : "closed")"
            b.addAction(UIAction { [weak self] _ in
                var e = PagePanel.expanded
                if e.contains(f.id) { e.remove(f.id) } else { e.insert(f.id) }
                PagePanel.expanded = e
                _ = self?.buildTree()
            }, for: .touchUpInside)
            openList.addArrangedSubview(b)
            guard isOpen else { return }
            for k in kids { folderRow(k, depth: depth + 1) }
            for d in docs { openList.addArrangedSubview(docRow(d, depth: depth + 1)) }
        }
        // searching: the matching notebooks (and folders' notebooks), as a plain list
        let q = (treeSearch.text ?? "").trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            let hits = st.docs.filter { $0.title.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }.sorted { $0.updatedAt > $1.updatedAt }
            for d in hits.prefix(60) { openList.addArrangedSubview(docRow(d, depth: 0)) }
            if hits.isEmpty {
                let l = UILabel()
                l.text = "  No notebooks match"
                l.font = .systemFont(ofSize: 12)
                l.textColor = ink.withAlphaComponent(0.6)
                openList.addArrangedSubview(l)
            }
            return true
        }
        let tops = st.folders.filter { $0.parentId.isEmpty || !ids.contains($0.parentId) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        for f in tops { folderRow(f, depth: 0) }
        let loose = st.docs.filter { $0.folderId.isEmpty || !ids.contains($0.folderId) }.sorted { $0.updatedAt > $1.updatedAt }
        if !loose.isEmpty {
            let h = UILabel()
            h.text = "  NOT IN A FOLDER"
            h.font = .systemFont(ofSize: 10, weight: .semibold)
            h.textColor = ink.withAlphaComponent(0.5)
            openList.addArrangedSubview(h)
            for d in loose { openList.addArrangedSubview(docRow(d, depth: 0)) }
        }
        return true
    }

    private func buildOpen() {
        guard let host = host else { return }
        if buildTree() { return }
        openList.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if host.config.openDocs.isEmpty {
            let l = UILabel()
            l.text = "Documents you open appear here."
            l.font = .systemFont(ofSize: 12)
            l.textColor = host.headerInk.withAlphaComponent(0.6)
            l.numberOfLines = 0
            openList.addArrangedSubview(l)
        }
        for d in host.config.openDocs {
            let row = UIStackView()
            row.spacing = 2
            row.alignment = .center
            row.layer.cornerRadius = 12
            row.backgroundColor = d.id == host.config.docId ? host.accentSoft : .clear
            var c = UIButton.Configuration.plain()
            c.title = d.title
            c.baseForegroundColor = host.headerInk
            c.titleLineBreakMode = .byTruncatingTail
            c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 4)
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in var a = a; a.font = .systemFont(ofSize: 13, weight: .medium); return a }
            let open = UIButton(configuration: c)
            open.contentHorizontalAlignment = .leading
            open.addAction(UIAction { [weak host] _ in
                guard let host = host, d.id != host.config.docId else { return }
                host.close("open:" + d.id)
            }, for: .touchUpInside)
            let x = UIButton(type: .system)
            x.setImage(host.icon("x", size: 14), for: .normal)
            x.tintColor = host.headerInk.withAlphaComponent(0.6)
            x.widthAnchor.constraint(equalToConstant: 28).isActive = true
            x.accessibilityLabel = "Close \(d.title)"
            x.addAction(UIAction { [weak self, weak host] _ in
                guard let host = host else { return }
                host.onCommand?(["cmd": "close-open-doc", "id": d.id])
                host.config.openDocs.removeAll { $0.id == d.id }
                self?.showTab()
            }, for: .touchUpInside)
            row.addArrangedSubview(open)
            row.addArrangedSubview(x)
            row.accessibilityIdentifier = d.id
            // hold, then drag up or down to put it somewhere else
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(openHold(_:)))
            hold.minimumPressDuration = 0.35
            row.addGestureRecognizer(hold)
            openList.addArrangedSubview(row)
        }
    }

    private var openDrag: (row: UIView, startY: CGFloat, startIndex: Int)?

    @objc private func openHold(_ g: UILongPressGestureRecognizer) {
        guard let row = g.view, let host = host else { return }
        let rows = openList.arrangedSubviews
        switch g.state {
        case .began:
            guard let i = rows.firstIndex(of: row) else { return }
            openDrag = (row, g.location(in: openList).y, i)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            UIView.animate(withDuration: 0.15) {
                row.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
                row.layer.shadowOpacity = 0.25
                row.layer.shadowRadius = 8
                row.layer.shadowOffset = CGSize(width: 0, height: 3)
            }
        case .changed:
            guard openDrag != nil, let cur = rows.firstIndex(of: row) else { return }
            if let win = window { host.showWindowEdgeHint(g.location(in: win).x > win.bounds.width - 80) }
            let y = g.location(in: openList).y
            // the row under the finger: swap with it
            if let target = rows.firstIndex(where: { $0 !== row && $0.frame.minY < y && y < $0.frame.maxY }), target != cur {
                UIView.animate(withDuration: 0.18) {
                    self.openList.removeArrangedSubview(row)
                    self.openList.insertArrangedSubview(row, at: target)
                    self.openList.layoutIfNeeded()
                }
            }
        default:
            UIView.animate(withDuration: 0.15) {
                row.transform = .identity
                row.layer.shadowOpacity = 0
            }
            host.showWindowEdgeHint(nil)
            guard openDrag != nil else { return }
            openDrag = nil
            // let go out at the right side of the screen: that notebook opens in a window of its own, side by side
            if g.state == .ended, let win = window, UIApplication.shared.supportsMultipleScenes {
                let p = g.location(in: win)
                if p.x > win.bounds.width - 80, let id = row.accessibilityIdentifier {
                    host.onCommand?(["cmd": "new-window", "docId": id])
                    return
                }
            }
            let ids = openList.arrangedSubviews.compactMap { $0.accessibilityIdentifier }
            guard ids != host.config.openDocs.map({ $0.id }) else { return }
            var byId: [String: (id: String, title: String)] = [:]
            for d in host.config.openDocs { byId[d.id] = (d.id, d.title) }
            host.config.openDocs = ids.compactMap { id in byId[id].map { (id: $0.id, title: $0.title) } }
            host.onCommand?(["cmd": "order-open-docs", "ids": ids])
        }
    }

    // MARK: thumbnails

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { host?.config.pages.count ?? 0 }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "p", for: ip) as! PageThumbCell
        guard let host = host else { return cell }
        let p = host.config.pages[ip.item]
        cell.configure(host: host, page: p, number: ip.item + 1, current: ip.item == host.currentPage,
                       selecting: selecting, picked: picked.contains(p.id), ink: host.headerInk)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt ip: IndexPath) {
        guard let host = host else { return }
        let id = host.config.pages[ip.item].id
        if selecting {
            if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
            showTab()
        } else {
            host.go(to: ip.item, animated: false)
            collection.reloadData()
        }
    }

    private var dragFrom: Int?
    @objc func reorder(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: collection)
        switch g.state {
        case .began:
            guard let ip = collection.indexPathForItem(at: p) else { return }
            dragFrom = ip.item
            collection.beginInteractiveMovementForItem(at: ip)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .changed: collection.updateInteractiveMovementTargetPosition(CGPoint(x: collection.bounds.midX, y: p.y))
        case .ended: collection.endInteractiveMovement()
        default: collection.cancelInteractiveMovement()
        }
    }

    func collectionView(_ collectionView: UICollectionView, canMoveItemAt indexPath: IndexPath) -> Bool { !selecting && host?.readingOnly != true }

    func collectionView(_ collectionView: UICollectionView, moveItemAt from: IndexPath, to: IndexPath) {
        guard let host = host else { return }
        let id = host.config.pages[from.item].id
        let m = host.config.pages.remove(at: from.item)
        host.config.pages.insert(m, at: to.item)
        host.model.flush()
        host.onCommand?(["cmd": "page-move", "pageId": id, "to": to.item])
    }
}

struct ThumbStore {
    subscript(_ k: String) -> UIImage? {
        get { PageThumbCell.store.object(forKey: k as NSString) }
        nonmutating set { if let v = newValue { PageThumbCell.store.setObject(v, forKey: k as NSString, cost: v.memoryCost) } else { PageThumbCell.store.removeObject(forKey: k as NSString) } }
    }
}

/// a page thumbnail: PDF / template page plus the ink on it, page number, flag and selection tick
final class PageThumbCell: UICollectionViewCell {
    private let img = UIImageView()
    private let num = UILabel()
    private let flag = UIImageView()
    private let tick = UILabel()
    private let more = UIButton(type: .system)
    private var token = 0
    /// thumbnails already made (iOS drops them when memory is short)
    static let store: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 160; c.totalCostLimit = 96 << 20; return c }()
    static var cache: ThumbStore { ThumbStore() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        img.contentMode = .scaleAspectFit
        img.layer.cornerRadius = 4
        img.clipsToBounds = true
        img.layer.borderWidth = 1
        contentView.addSubview(img)
        num.font = .systemFont(ofSize: 11)
        num.textAlignment = .center
        contentView.addSubview(num)
        flag.image = Lucide.image("flag", size: 13)
        flag.tintColor = .white
        flag.backgroundColor = UIColor(red: 1, green: 0.58, blue: 0, alpha: 1)
        flag.contentMode = .center
        flag.layer.cornerRadius = 12
        flag.clipsToBounds = true
        contentView.addSubview(flag)
        tick.textAlignment = .center
        tick.font = .boldSystemFont(ofSize: 12)
        tick.layer.cornerRadius = 12
        tick.layer.borderWidth = 2
        tick.clipsToBounds = true
        contentView.addSubview(tick)
        // ⋯ for this page: copy, duplicate, rotate, background, flag, delete
        more.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)), for: .normal)
        more.backgroundColor = UIColor(white: 0, alpha: 0.45)
        more.tintColor = .white
        more.layer.cornerRadius = 12
        more.showsMenuAsPrimaryAction = true
        more.accessibilityLabel = "Page options"
        contentView.addSubview(more)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        img.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 18)
        num.frame = CGRect(x: 0, y: bounds.height - 16, width: bounds.width, height: 14)
        flag.frame = CGRect(x: 6, y: 6, width: 24, height: 24)
        tick.frame = CGRect(x: bounds.width - 30, y: 6, width: 24, height: 24)
        more.frame = CGRect(x: bounds.width - 30, y: bounds.height - 18 - 30, width: 24, height: 24)
    }

    /// `ink`: the page number's colour, to suit what the tiles lie on
    func configure(host: EditorViewController, page: EdPage, number: Int, current: Bool, selecting: Bool, picked: Bool, ink: UIColor) {
        num.text = "\(number)"
        num.textColor = current ? host.accent : ink.withAlphaComponent(0.7)
        img.layer.borderColor = (current ? host.accent : UIColor(white: 0, alpha: 0.1)).cgColor
        img.layer.borderWidth = current ? 2 : 1
        img.backgroundColor = host.config.paper == "dark" ? UIColor(white: 0.12, alpha: 1) : .white
        flag.isHidden = !page.flagged
        tick.isHidden = !selecting
        more.isHidden = selecting
        more.menu = selecting ? nil : host.pageMenu(for: page.id)
        tick.text = picked ? "✓" : ""
        tick.textColor = .white
        tick.backgroundColor = picked ? host.accent : UIColor(white: 0, alpha: 0.25)
        tick.layer.borderColor = (picked ? host.accent : .white).cgColor
        let objs = host.model.on(page.ownerId)
        // (pictures that have loaded since count too, so a thumbnail made before they arrived is made again)
        let pics = objs.filter { $0.type == "image" }.map { Gif.contentKey($0) }.joined(separator: ",")
        let key = "\(page.ownerId)|\(page.template)|\(page.fileId ?? "")|\(Int(page.width))#\(objs.map { $0.version }.reduce(0, +))#\(objs.count)#\(pics.hashValue)"
        // (a picture still being made for the page this cell showed before doesn't land on this one)
        token += 1
        if let c = PageThumbCell.cache[key] { img.image = c; return }
        img.image = nil
        let t = token
        let pdf = host.pdfPage(page)
        let w: CGFloat = 240, h = w * CGFloat(page.height / max(1, page.width))
        let strokes = objs.filter { $0.isStroke || $0.type == "shape" }
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak host] in
            let image = UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { r in
                let c = r.cgContext
                UIColor.white.setFill()
                c.fill(CGRect(x: 0, y: 0, width: w, height: h))
                if let pg = pdf {
                    c.saveGState()
                    c.translateBy(x: 0, y: h)
                    c.scaleBy(x: 1, y: -1)
                    let box = pg.getBoxRect(.cropBox)
                    let rot = abs(pg.rotationAngle) % 180 == 90
                    let pw = rot ? box.height : box.width, ph = rot ? box.width : box.height
                    c.scaleBy(x: w / max(1, pw), y: h / max(1, ph))
                    c.concatenate(pg.getDrawingTransform(.cropBox, rect: CGRect(x: 0, y: 0, width: pw, height: ph), rotate: 0, preserveAspectRatio: true))
                    c.drawPDFPageSafely(pg)
                    c.restoreGState()
                }
                // your writing on it
                c.scaleBy(x: w / CGFloat(page.width), y: h / CGFloat(page.height))
                // the page's background lines / dots
                if pdf == nil {
                    let pw = page.width, ph = page.height, step = 24.0
                    c.setStrokeColor(UIColor(red: 30 / 255, green: 60 / 255, blue: 120 / 255, alpha: 0.22).cgColor)
                    c.setFillColor(UIColor(red: 30 / 255, green: 40 / 255, blue: 80 / 255, alpha: 0.35).cgColor)
                    c.setLineWidth(1.5)
                    switch page.template {
                    case "lined":
                        var y = 72.0
                        while y < ph - 24 { c.move(to: CGPoint(x: 36, y: y)); c.addLine(to: CGPoint(x: pw - 36, y: y)); y += step }
                        c.strokePath()
                    case "grid":
                        var y = step
                        while y < ph { c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: pw, y: y)); y += step }
                        var x = step
                        while x < pw { c.move(to: CGPoint(x: x, y: 0)); c.addLine(to: CGPoint(x: x, y: ph)); x += step }
                        c.strokePath()
                    case "dotted":
                        var x = step
                        while x < pw {
                            var y = step
                            while y < ph { c.fillEllipse(in: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)); y += step }
                            x += step
                        }
                    case "cornell":
                        let cl = Cornell.lines(w: pw, h: ph)
                        for s in cl.rules { c.move(to: s.0); c.addLine(to: s.1) }
                        c.strokePath()
                        c.setLineWidth(3)
                        for s in cl.frame { c.move(to: s.0); c.addLine(to: s.1) }
                        c.strokePath()
                    default: break
                    }
                }
                for o in strokes where o.isStroke {
                    let p = Ink.strokePath(points: o.points, tool: o.tool, size: o.size, pressure: o.pressure)
                    var tr = o.transform
                    guard let path = p.copy(using: &tr) else { continue }
                    c.setFillColor(parseColor(o.color).withAlphaComponent(CGFloat(o.opacity)).cgColor)
                    c.addPath(path)
                    c.fillPath()
                }
            }
            DispatchQueue.main.async {
                guard let self = self, self.token == t, let host = host else { return }
                // pictures, text boxes, shapes and cards on top, drawn the way the page draws them
                let others = objs.filter { !$0.isStroke && $0.type != "comment" }.sorted { $0.z < $1.z }
                var final = image
                if !others.isEmpty, let pv = host.pageViews.first(where: { $0.page.ownerId == page.ownerId }) {
                    final = UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { r in
                        image.draw(at: .zero)
                        let c = r.cgContext
                        c.scaleBy(x: w / CGFloat(page.width), y: h / CGFloat(page.height))
                        for o in others {
                            guard let l = pv.makeLayer(o) else { continue }
                            c.saveGState()
                            c.translateBy(x: l.frame.minX, y: l.frame.minY)
                            l.layoutIfNeeded()
                            l.displayIfNeeded()
                            l.render(in: c)
                            c.restoreGState()
                        }
                    }
                }
                PageThumbCell.cache[key] = final
                self.img.image = final
            }
        }
    }
}

/// All pages full-screen (the grid button): tap a page to go there; hold one and drag across others to
/// select them; Select all; flag or delete the selection.
final class PageGridController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    weak var host: EditorViewController?
    private var collection: UICollectionView!
    private var picked = Set<String>()
    private var selecting = false
    private var paintFrom: Int?
    private var paintAdd = true
    private var paintBase = Set<String>()

    init(host: EditorViewController) {
        self.host = host
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let host = host else { return }
        view.backgroundColor = UIColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1)
        let layout = UICollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 150, height: 150 * CGFloat((host.config.pages.first?.height ?? 842) / max(1, host.config.pages.first?.width ?? 595)) + 18)
        layout.minimumInteritemSpacing = 16
        layout.minimumLineSpacing = 20
        layout.sectionInset = UIEdgeInsets(top: 16, left: 16, bottom: 90, right: 16)
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collection.backgroundColor = .clear
        collection.dataSource = self
        collection.delegate = self
        collection.register(PageThumbCell.self, forCellWithReuseIdentifier: "p")
        collection.contentInset.top = view.safeAreaInsets.top + 60
        view.addSubview(collection)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(paint(_:)))
        hold.minimumPressDuration = 0.35
        collection.addGestureRecognizer(hold)
        rebuildBar()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        collection.contentInset.top = view.safeAreaInsets.top + 60
        view.viewWithTag(55)?.frame = CGRect(x: 12, y: view.safeAreaInsets.top + 6, width: view.bounds.width - 24, height: 50)
        view.viewWithTag(56)?.frame = CGRect(x: (view.bounds.width - 520) / 2, y: view.bounds.height - view.safeAreaInsets.bottom - 64, width: 520, height: 52)
    }

    private func rebuildBar() {
        guard let host = host else { return }
        view.viewWithTag(55)?.removeFromSuperview()
        view.viewWithTag(56)?.removeFromSuperview()
        let top = host.glass(25)
        top.tag = 55
        let close = UIButton(type: .system)
        close.setImage(host.icon("x", size: 20), for: .normal)
        close.accessibilityLabel = "Close"
        close.tintColor = host.headerInk
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: false) }, for: .touchUpInside)
        let title = UILabel()
        title.text = selecting ? "\(picked.count) selected" : host.config.title
        title.textColor = host.headerInk
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        var sc = UIButton.Configuration.plain()
        sc.title = selecting ? "Done" : "Select"
        sc.baseForegroundColor = host.headerInk
        let sel = UIButton(configuration: sc)
        sel.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.selecting.toggle()
            self.picked = []
            self.rebuildBar()
            self.collection.reloadData()
        }, for: .touchUpInside)
        var row: [UIView] = [close, title, UIView()]
        if selecting {
            var ac = UIButton.Configuration.plain()
            let all = picked.count == host.config.pages.count
            ac.title = all ? "Select none" : "Select all"
            ac.baseForegroundColor = host.headerInk
            let a = UIButton(configuration: ac)
            a.addAction(UIAction { [weak self] _ in
                guard let self = self, let host = self.host else { return }
                self.picked = all ? [] : Set(host.config.pages.map { $0.id })
                self.rebuildBar()
                self.collection.reloadData()
            }, for: .touchUpInside)
            row.append(a)
        }
        row.append(sel)
        let st = UIStackView(arrangedSubviews: row)
        st.spacing = 10
        st.alignment = .center
        st.frame = CGRect(x: 10, y: 0, width: view.bounds.width - 44, height: 50)
        st.autoresizingMask = [.flexibleWidth]
        top.contentView.addSubview(st)
        view.addSubview(top)
        if selecting {
            let bar = host.glass(26)
            bar.tag = 56
            func b(_ t: String, _ ic: String, _ cmd: String, danger: Bool = false) -> UIButton {
                var c = UIButton.Configuration.plain()
                c.title = t
                c.image = host.icon(ic, size: 16)
                c.imagePadding = 6
                c.baseForegroundColor = danger ? UIColor(red: 1, green: 0.42, blue: 0.42, alpha: 1) : host.headerInk
                let x = UIButton(configuration: c)
                x.isEnabled = !picked.isEmpty
                x.addAction(UIAction { [weak self] _ in self?.act(cmd) }, for: .touchUpInside)
                return x
            }
            let st2 = UIStackView(arrangedSubviews: [b("Copy", "copy", "pages-copy"), b("Export", "share", "export"), b("Flag", "flag", "pages-flag"), b("Delete", "trash-2", "pages-delete", danger: true)])
            st2.distribution = .fillEqually
            st2.frame = CGRect(x: 0, y: 0, width: 520, height: 52)
            bar.contentView.addSubview(st2)
            view.addSubview(bar)
        } else {
            let hint = UILabel()
            hint.tag = 56
            hint.text = "Hold a page and drag across others to select several"
            hint.textColor = host.headerInk.withAlphaComponent(0.55)
            hint.font = .systemFont(ofSize: 12)
            hint.textAlignment = .center
            view.addSubview(hint)
        }
        view.setNeedsLayout()
    }

    private func act(_ cmd: String) {
        guard let host = host else { return }
        let ids = host.config.pages.map { $0.id }.filter { picked.contains($0) }
        if cmd == "export" {
            dismiss(animated: false) { host.openExport(selected: ids) }
            return
        }
        let run = { [weak self] in
            host.model.flush()
            host.onCommand?(["cmd": cmd, "pageIds": ids])
            self?.dismiss(animated: false)
        }
        if cmd == "pages-delete" {
            let a = UIAlertController(title: "Remove \(ids.count) page\(ids.count == 1 ? "" : "s")?", message: "Their annotations are deleted too. The original PDF file is not changed.", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            a.addAction(UIAlertAction(title: "Remove", style: .destructive) { _ in run() })
            present(a, animated: true)
        } else { run() }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { host?.config.pages.count ?? 0 }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "p", for: ip) as! PageThumbCell
        guard let host = host else { return cell }
        let p = host.config.pages[ip.item]
        cell.configure(host: host, page: p, number: ip.item + 1, current: ip.item == host.currentPage, selecting: selecting, picked: picked.contains(p.id), ink: EditorViewController.lightInk)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt ip: IndexPath) {
        guard let host = host else { return }
        let id = host.config.pages[ip.item].id
        if selecting {
            if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
            rebuildBar()
            collection.reloadItems(at: [ip])
        } else {
            dismiss(animated: false) { host.go(to: ip.item, animated: false) }
        }
    }

    /// hold a page, then drag across others: they are all selected (or all unselected)
    @objc func paint(_ g: UILongPressGestureRecognizer) {
        guard let host = host else { return }
        let p = g.location(in: collection)
        switch g.state {
        case .began:
            guard let ip = collection.indexPathForItem(at: p) else { return }
            if !selecting { selecting = true; picked = [] }
            paintFrom = ip.item
            paintBase = picked
            paintAdd = !picked.contains(host.config.pages[ip.item].id)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            apply(ip.item)
        case .changed:
            if let ip = collection.indexPathForItem(at: p) { apply(ip.item) }
        default:
            paintFrom = nil
        }
    }

    private func apply(_ to: Int) {
        guard let host = host, let from = paintFrom else { return }
        let range = Set(host.config.pages[min(from, to)...max(from, to)].map { $0.id })
        picked = paintAdd ? paintBase.union(range) : paintBase.subtracting(range)
        rebuildBar()
        collection.reloadData()
    }
}

extension EditorViewController {
    /// the panel stays open across documents until you close it (like the web's sidebar)
    static var pageListOpen: Bool {
        get { UserDefaults.standard.bool(forKey: "orbit-page-panel-open") }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-page-panel-open") }
    }

    @objc func togglePageList() {
        if let s = sidebar { s.removeFromSuperview(); sidebar = nil; EditorViewController.pageListOpen = false; return }
        EditorViewController.pageListOpen = true
        let s = PagePanel(host: self)
        view.addSubview(s)
        sidebar = s
        view.setNeedsLayout()
        view.layoutIfNeeded()
        s.scrollToCurrent()
    }

    /// swipe in from the left edge: show the page panel
    @objc func edgeSwipe(_ g: UIScreenEdgePanGestureRecognizer) {
        if g.state == .recognized || g.state == .ended, sidebar == nil { togglePageList() }
    }

    func openGrid() {
        let g = PageGridController(host: self)
        g.overrideUserInterfaceStyle = .dark
        present(g, animated: false)
    }
}

extension EditorViewController {
    /// while an open notebook is dragged: a strip on the right side "New window" (nil = hide)
    func showWindowEdgeHint(_ hot: Bool?) {
        let tag = 7811
        guard let hot = hot else { view.viewWithTag(tag)?.removeFromSuperview(); return }
        let strip: UIView
        if let v = view.viewWithTag(tag) { strip = v } else {
            strip = UIView(frame: CGRect(x: view.bounds.width - 80, y: 0, width: 80, height: view.bounds.height))
            strip.tag = tag
            strip.autoresizingMask = [.flexibleLeftMargin, .flexibleHeight]
            strip.isUserInteractionEnabled = false
            strip.layer.borderColor = accent.cgColor
            strip.layer.borderWidth = 2
            let l = UILabel()
            l.text = "New window"
            l.font = .systemFont(ofSize: 12, weight: .semibold)
            l.textColor = .white
            l.backgroundColor = accent
            l.textAlignment = .center
            l.layer.cornerRadius = 10
            l.clipsToBounds = true
            l.frame = CGRect(x: 0, y: 0, width: 92, height: 22)
            l.transform = CGAffineTransform(rotationAngle: .pi / 2)
            l.center = CGPoint(x: 40, y: strip.bounds.midY)
            l.autoresizingMask = [.flexibleTopMargin, .flexibleBottomMargin]
            strip.addSubview(l)
            view.addSubview(strip)
        }
        strip.backgroundColor = accent.withAlphaComponent(hot ? 0.3 : 0.08)
    }
}
