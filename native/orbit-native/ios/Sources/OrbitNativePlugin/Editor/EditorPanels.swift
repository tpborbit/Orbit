import UIKit
import OrbitInk

/// The colour panel from the palette's rainbow + (or the selected colour tapped again), like the web's
/// PalettePanel: palette sets (switch, new = copy, rename, delete), 33 presets (✓ = in the palette),
/// ready-made palettes (tap: a new set from it), your custom colours (newest first, all of them) and a custom picker (with the eyedropper).
/// Opened on a colour: those choices change that colour; Save replaces it, Remove deletes it.
final class PalettePanelController: UIViewController, UIColorPickerViewControllerDelegate {
    static let presets = [
        "#1d1d1f", "#48484a", "#8e8e93", "#c7c7cc", "#ffffff", "#7a5230",
        "#ff3b30", "#ff9500", "#ffcc00", "#34c759", "#00c7be", "#0a84ff", "#5e5ce6", "#bf5af2", "#ff2d55",
        "#a3123f", "#b3261e", "#c4651a", "#8a5a00", "#2f8a3a", "#0b6b78", "#1f4fa8", "#3a2d8a", "#6a1b9a",
        "#ffadad", "#ffd6a5", "#fdffb6", "#caffbf", "#9bf6ff", "#a0c4ff", "#bdb2ff", "#ffc6ff", "#e4c1f9",
    ]

    /// ready-made palettes: tap one to make it a palette set of your own (then rename / change it)
    static let readyMade: [(String, [String])] = [
        ("Classic", ["#1d1d1f", "#ff3b30", "#0a84ff", "#34c759", "#ff9500", "#bf5af2"]),
        ("Pastel", ["#ffadad", "#ffd6a5", "#fdffb6", "#caffbf", "#9bf6ff", "#a0c4ff", "#bdb2ff", "#ffc6ff"]),
        ("Vivid", ["#ff2d55", "#ff9500", "#ffcc00", "#34c759", "#00c7be", "#0a84ff", "#5e5ce6", "#bf5af2"]),
        ("Study", ["#1d1d1f", "#1f4fa8", "#b3261e", "#2f8a3a", "#c4651a", "#6a1b9a"]),
        ("Earth", ["#7a5230", "#8a5a00", "#c4651a", "#2f8a3a", "#0b6b78", "#48484a"]),
        ("Ocean", ["#0b6b78", "#00c7be", "#9bf6ff", "#0a84ff", "#1f4fa8", "#3a2d8a"]),
        ("Mono", ["#1d1d1f", "#48484a", "#8e8e93", "#c7c7cc", "#ffffff"]),
    ]
    static let readyMadeHighlight: [(String, [String])] = [
        ("Highlighters", ["#ffe94d", "#7cf5a0", "#7cc8ff", "#ff9ad5", "#ffb347"]),
        ("Soft", ["#fdffb6", "#caffbf", "#9bf6ff", "#ffc6ff", "#ffd6a5"]),
    ]

    weak var host: EditorViewController?
    let tool: InkTool
    let editIndex: Int?
    private var draft: String
    private let stack = UIStackView()

    init(host: EditorViewController, tool: InkTool, editIndex: Int?) {
        self.host = host
        self.tool = tool
        self.editIndex = editIndex
        let pal = host.palette(tool)
        draft = editIndex.flatMap { pal.indices.contains($0) ? pal[$0] : nil } ?? host.config.ink[tool]?.color ?? "#1d1d1f"
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var key: String { tool == .highlighter ? "highlighter" : "ink" }
    private var sets: [[String: Any]] {
        get { (host?.config.options["paletteSets"] as? [String: Any])?[key] as? [[String: Any]] ?? [["id": "default", "name": "My palette", "colors": host?.palette(tool) ?? []]] }
        set {
            var all = host?.config.options["paletteSets"] as? [String: Any] ?? [:]
            all[key] = newValue
            host?.config.options["paletteSets"] = all
        }
    }
    private var activeId: String {
        get { (host?.config.options["activeSet"] as? [String: Any])?[key] as? String ?? (sets.first?["id"] as? String ?? "default") }
        set {
            var a = host?.config.options["activeSet"] as? [String: Any] ?? [:]
            a[key] = newValue
            host?.config.options["activeSet"] = a
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -14),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -28),
        ])
        build()
    }

    private func heading(_ s: String) -> UILabel {
        let l = UILabel()
        l.text = s.uppercased()
        l.font = .systemFont(ofSize: 11, weight: .semibold)
        l.textColor = .tertiaryLabel
        return l
    }

    private func swatchGrid(_ colors: [String], mark: Set<String>, columns: Int = 9, tap: @escaping (String) -> Void) -> UIView {
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 6
        var row: UIStackView?
        for (i, c) in colors.enumerated() {
            if i % columns == 0 {
                row = UIStackView()
                row!.spacing = 6
                grid.addArrangedSubview(row!)
            }
            let b = UIButton(type: .custom)
            b.backgroundColor = parseColor(c)
            b.layer.cornerRadius = 14
            b.layer.borderWidth = c.lowercased() == draft.lowercased() ? 2.5 : 0.5
            b.layer.borderColor = (c.lowercased() == draft.lowercased() ? (host?.accent ?? .systemPink) : UIColor(white: 0.5, alpha: 0.4)).cgColor
            b.widthAnchor.constraint(equalToConstant: 28).isActive = true
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
            if mark.contains(c.lowercased()) {
                let ck = UIImageView(image: Lucide.image("check", size: 14, weight: 3))
                ck.tintColor = parseColor(c).isLight ? .black : .white
                ck.frame = CGRect(x: 7, y: 7, width: 14, height: 14)
                b.addSubview(ck)
            }
            b.accessibilityLabel = c
            b.addAction(UIAction { _ in tap(c) }, for: .touchUpInside)
            row?.addArrangedSubview(b)
        }
        return grid
    }

    private func build() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let host = host else { return }
        let palette = host.palette(tool)
        let inPalette = Set(palette.map { $0.lowercased() })

        if let ei = editIndex {
            // editing one colour of the palette
            let row = UIStackView()
            row.spacing = 10
            row.alignment = .center
            let sw = UIView()
            sw.backgroundColor = parseColor(draft)
            sw.layer.cornerRadius = 16
            sw.widthAnchor.constraint(equalToConstant: 32).isActive = true
            sw.heightAnchor.constraint(equalToConstant: 32).isActive = true
            let l = UILabel()
            l.text = "Edit colour"
            l.font = .systemFont(ofSize: 15, weight: .semibold)
            var sc = UIButton.Configuration.filled()
            sc.title = "Save"
            sc.baseBackgroundColor = host.accent
            let save = UIButton(configuration: sc)
            save.addAction(UIAction { [weak self] _ in self?.replace(ei) }, for: .touchUpInside)
            var rc = UIButton.Configuration.plain()
            rc.title = "Remove"
            rc.baseForegroundColor = .systemRed
            let remove = UIButton(configuration: rc)
            remove.isEnabled = palette.count > 1
            remove.addAction(UIAction { [weak self] _ in self?.remove(ei) }, for: .touchUpInside)
            [sw, l, UIView(), remove, save].forEach { row.addArrangedSubview($0) }
            stack.addArrangedSubview(row)
        } else {
            // palette sets
            stack.addArrangedSubview(heading("Palette sets"))
            let chips = UIStackView()
            chips.spacing = 6
            let chipScroll = UIScrollView()
            chipScroll.showsHorizontalScrollIndicator = false
            chips.translatesAutoresizingMaskIntoConstraints = false
            chipScroll.addSubview(chips)
            NSLayoutConstraint.activate([
                chips.leadingAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.leadingAnchor), chips.trailingAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.trailingAnchor),
                chips.topAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.topAnchor), chips.bottomAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.bottomAnchor),
                chipScroll.heightAnchor.constraint(equalToConstant: 34), chips.heightAnchor.constraint(equalTo: chipScroll.frameLayoutGuide.heightAnchor),
            ])
            for s in sets {
                let id = s["id"] as? String ?? ""
                var c = UIButton.Configuration.gray()
                c.title = s["name"] as? String ?? "Palette"
                c.cornerStyle = .capsule
                if id == activeId { c = .filled(); c.title = s["name"] as? String ?? "Palette"; c.cornerStyle = .capsule; c.baseBackgroundColor = host.accent }
                let b = UIButton(configuration: c)
                b.addAction(UIAction { [weak self] _ in self?.switchSet(id) }, for: .touchUpInside)
                if id == activeId {
                    b.menu = UIMenu(children: [
                        UIAction(title: "Rename…", image: Lucide.image("square-pen")) { [weak self] _ in self?.renameSet(id) },
                        UIAction(title: "Delete set", image: Lucide.image("trash-2"), attributes: sets.count > 1 ? .destructive : [.destructive, .disabled]) { [weak self] _ in self?.deleteSet(id) },
                    ])
                }
                chips.addArrangedSubview(b)
            }
            var nc = UIButton.Configuration.plain()
            nc.title = "New palette"
            nc.image = Lucide.image("plus", size: 14)
            nc.imagePadding = 4
            let new = UIButton(configuration: nc)
            new.addAction(UIAction { [weak self] _ in self?.newSet() }, for: .touchUpInside)
            chips.addArrangedSubview(new)
            stack.addArrangedSubview(chipScroll)
            // ready-made palettes
            stack.addArrangedSubview(heading("Ready-made palettes"))
            let list = UIStackView()
            list.axis = .vertical
            list.spacing = 6
            for (name, colors) in (tool == .highlighter ? PalettePanelController.readyMadeHighlight : []) + PalettePanelController.readyMade {
                let row = UIButton(type: .system)
                row.backgroundColor = .secondarySystemFill
                row.layer.cornerRadius = 12
                row.heightAnchor.constraint(equalToConstant: 40).isActive = true
                let l = UILabel()
                l.text = name
                l.font = .systemFont(ofSize: 14, weight: .medium)
                let dots = UIStackView()
                dots.spacing = -6
                for c in colors {
                    let d = UIView()
                    d.backgroundColor = parseColor(c)
                    d.layer.cornerRadius = 10
                    d.layer.borderWidth = 1.5
                    d.layer.borderColor = UIColor.systemBackground.cgColor
                    d.widthAnchor.constraint(equalToConstant: 20).isActive = true
                    d.heightAnchor.constraint(equalToConstant: 20).isActive = true
                    dots.addArrangedSubview(d)
                }
                let inner = UIStackView(arrangedSubviews: [l, UIView(), dots])
                inner.alignment = .center
                inner.isUserInteractionEnabled = false
                inner.translatesAutoresizingMaskIntoConstraints = false
                row.addSubview(inner)
                NSLayoutConstraint.activate([inner.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12), inner.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12), inner.centerYAnchor.constraint(equalTo: row.centerYAnchor)])
                row.accessibilityLabel = "Use the \(name) palette"
                row.addAction(UIAction { [weak self] _ in self?.useReadyMade(name, colors) }, for: .touchUpInside)
                list.addArrangedSubview(row)
            }
            stack.addArrangedSubview(list)
            // the palette you're building: tap a colour to use or remove it; add more from below
            let name = sets.first { $0["id"] as? String == activeId }?["name"] as? String ?? "My palette"
            stack.addArrangedSubview(heading("\(name) · \(palette.count) colours — tap to use or remove"))
            stack.addArrangedSubview(swatchGrid(palette, mark: [], columns: 9) { [weak self] c in self?.paletteColorTapped(c) })
            let hint = UILabel()
            hint.text = "Add colours to this palette from Presets, your colours or Choose any colour below."
            hint.font = .systemFont(ofSize: 12)
            hint.textColor = .secondaryLabel
            hint.numberOfLines = 0
            stack.addArrangedSubview(hint)
        }

        stack.addArrangedSubview(heading("Presets"))
        stack.addArrangedSubview(swatchGrid(PalettePanelController.presets, mark: inPalette) { [weak self] c in self?.pick(c, custom: false) })
        let recent = host.config.options["recentColors"] as? [String] ?? []
        if !recent.isEmpty {
            stack.addArrangedSubview(heading("Your custom colours"))
            stack.addArrangedSubview(swatchGrid(recent, mark: inPalette) { [weak self] c in self?.pick(c, custom: false) })
        }
        stack.addArrangedSubview(heading("Custom"))
        var cc = UIButton.Configuration.gray()
        cc.title = "Choose any colour…"
        cc.image = Lucide.image("pipette", size: 16)
        cc.imagePadding = 8
        let custom = UIButton(configuration: cc)
        custom.addAction(UIAction { [weak self] _ in self?.openPicker() }, for: .touchUpInside)
        stack.addArrangedSubview(custom)
    }

    /// a swatch: in edit mode it becomes the draft; otherwise it's added to the palette and used
    private func pick(_ c: String, custom: Bool) {
        if editIndex != nil {
            draft = c
            build()
            return
        }
        // stays open so you can add several colours to your palette in a row
        host?.addColor(c, tool, custom: custom)
        host?.rebuildTools()
        build()
    }

    /// a colour of the palette tapped in the panel: use it or take it out
    private func paletteColorTapped(_ c: String) {
        guard let host = host else { return }
        let a = UIAlertController(title: c.uppercased(), message: nil, preferredStyle: .actionSheet)
        a.addAction(UIAlertAction(title: "Use this colour", style: .default) { [weak self] _ in
            guard let self = self else { return }
            host.config.ink[self.tool]?.color = c
            host.rebuildTools()
            self.build()
        })
        a.addAction(UIAlertAction(title: "Remove from palette", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            var p = host.palette(self.tool)
            guard p.count > 1 else { return }
            p.removeAll { $0.lowercased() == c.lowercased() }
            host.setPalette(p, self.tool)
            if host.config.ink[self.tool].map({ i in !p.contains { $0.lowercased() == i.color.lowercased() } }) == true, let f = p.first { host.config.ink[self.tool]?.color = f }
            host.rebuildTools()
            self.build()
        })
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.popoverPresentationController?.sourceView = view
        a.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        present(a, animated: true)
    }

    private func replace(_ i: Int) {
        guard let host = host else { return }
        var p = host.palette(tool)
        if p.indices.contains(i) { p[i] = draft }
        host.setPalette(p, tool)
        if !PalettePanelController.presets.contains(where: { $0.lowercased() == draft.lowercased() }) { host.rememberCustom(draft) }
        host.config.ink[tool]?.color = draft
        dismiss(animated: true) { host.rebuildTools() }
    }

    private func remove(_ i: Int) {
        guard let host = host else { return }
        var p = host.palette(tool)
        guard p.count > 1, p.indices.contains(i) else { return }
        p.remove(at: i)
        host.setPalette(p, tool)
        if let first = p.first, host.config.ink[tool].map({ c in !p.contains { $0.lowercased() == c.color.lowercased() } }) == true { host.config.ink[tool]?.color = first }
        dismiss(animated: true) { host.rebuildTools() }
    }

    private func switchSet(_ id: String) {
        activeId = id
        if let colors = sets.first(where: { $0["id"] as? String == id })?["colors"] as? [String], let host = host {
            var pals = host.config.options["palettes"] as? [String: Any] ?? [:]
            pals[key] = colors
            host.config.options["palettes"] = pals
        }
        build()
        host?.rebuildTools()
    }

    /// a ready-made palette becomes one of your sets (or switches to it if you already have it)
    private func useReadyMade(_ name: String, _ colors: [String]) {
        if let same = sets.first(where: { ($0["colors"] as? [String])?.map { $0.lowercased() } == colors.map { $0.lowercased() } }), let id = same["id"] as? String {
            switchSet(id)
            return
        }
        let id = newId()
        var s = sets
        s.append(["id": id, "name": name, "colors": colors])
        sets = s
        switchSet(id)
        if let first = colors.first, host.map({ h in !colors.contains { $0.lowercased() == (h.config.ink[tool]?.color ?? "").lowercased() } }) == true { host?.config.ink[tool]?.color = first }
    }

    /// your own palette: name it, start from just one colour (then add yours) or from a copy of this one
    private func newSet() {
        let a = UIAlertController(title: "New palette", message: "Name it, then add your colours.", preferredStyle: .alert)
        a.addTextField { $0.placeholder = "Palette \(self.sets.count + 1)"; $0.autocapitalizationType = .words }
        let make: (Bool) -> Void = { [weak self, weak a] copy in
            guard let self = self else { return }
            let typed = a?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            let cur = self.host?.config.ink[self.tool]?.color ?? "#1d1d1f"
            let id = newId()
            var s = self.sets
            s.append(["id": id, "name": typed.isEmpty ? "Palette \(s.count + 1)" : typed, "colors": copy ? (self.host?.palette(self.tool) ?? [cur]) : [cur]])
            self.sets = s
            self.switchSet(id)
        }
        a.addAction(UIAlertAction(title: "Start with 1 colour", style: .default) { _ in make(false) })
        a.addAction(UIAlertAction(title: "Copy this palette", style: .default) { _ in make(true) })
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(a, animated: true)
    }

    private func renameSet(_ id: String) {
        let a = UIAlertController(title: "Rename palette", message: nil, preferredStyle: .alert)
        a.addTextField { $0.text = self.sets.first { $0["id"] as? String == id }?["name"] as? String }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak a] _ in
            guard let self = self, let name = a?.textFields?.first?.text, !name.isEmpty else { return }
            self.sets = self.sets.map { s in var s = s; if s["id"] as? String == id { s["name"] = name }; return s }
            self.build()
        })
        present(a, animated: true)
    }

    private func deleteSet(_ id: String) {
        let a = UIAlertController(title: "Delete this palette set?", message: "Its colours are removed from the set list.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            let rest = self.sets.filter { $0["id"] as? String != id }
            guard let first = rest.first?["id"] as? String else { return }
            self.sets = rest
            self.switchSet(first)
        })
        present(a, animated: true)
    }

    private func openPicker() {
        let p = UIColorPickerViewController()
        p.selectedColor = parseColor(draft)
        p.supportsAlpha = false
        p.delegate = self
        present(p, animated: true)
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        let hex = viewController.selectedColor.hex
        if editIndex != nil {
            draft = hex
            build()
        } else {
            host?.addColor(hex, tool, custom: true)
            host?.rebuildTools()
            build()
        }
    }
}

extension UIColor {
    var hex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
    }
    var isLight: Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.6
    }
}

/// Toolbar settings (the sliders button): show / hide and reorder tools, and how fingers behave —
/// the same choices as the web app's toolbar settings and Settings → Toolbar.
final class ToolbarSettingsController: UITableViewController {
    weak var host: EditorViewController?
    private var items: [(String, String, String)] = []
    private var shown = Set<String>()

    init(host: EditorViewController) {
        self.host = host
        super.init(style: .insetGrouped)
        let order = host.config.toolbar.isEmpty ? EditorViewController.allToolbarItems.map { $0.0 } : host.config.toolbar
        shown = Set(order)
        // your tools in your order, then the hidden ones
        items = order.compactMap { k in EditorViewController.allToolbarItems.first { $0.0 == k } } + EditorViewController.allToolbarItems.filter { !shown.contains($0.0) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.isEditing = true
        tableView.allowsSelectionDuringEditing = true
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { section == 0 ? "Pencil & touch" : "Toolbar — drag to reorder" }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 3 : items.count }

    private let modes = [("pencil-write-finger-nav", "Pencil writes, finger navigates"), ("pencil-only", "Pencil only"), ("finger-draw", "Finger draws too")]

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        if ip.section == 0 {
            cell.textLabel?.text = modes[ip.row].1
            cell.accessoryType = host?.config.inputMode == modes[ip.row].0 ? .checkmark : .none
            return cell
        }
        let it = items[ip.row]
        cell.textLabel?.text = it.1
        cell.imageView?.image = host?.icon(it.2, size: 20)
        cell.imageView?.tintColor = .label
        let sw = UISwitch()
        sw.isOn = shown.contains(it.0)
        sw.onTintColor = host?.accent
        // pen, eraser and select always stay (you'd be stuck without them)
        sw.isEnabled = !["pen", "eraser", "select"].contains(it.0)
        sw.addAction(UIAction { [weak self, weak sw] _ in
            guard let self = self, let sw = sw else { return }
            if sw.isOn { self.shown.insert(it.0) } else { self.shown.remove(it.0) }
            self.save()
        }, for: .valueChanged)
        cell.accessoryView = sw
        cell.editingAccessoryView = sw
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        guard ip.section == 0, let host = host else { return }
        host.config.inputMode = modes[ip.row].0
        host.applyInputMode()
        tableView.reloadSections([0], with: .none)
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle { .none }
    override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool { false }
    override func tableView(_ tableView: UITableView, canMoveRowAt ip: IndexPath) -> Bool { ip.section == 1 }
    override func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath, toProposedIndexPath proposed: IndexPath) -> IndexPath {
        proposed.section == 1 ? proposed : IndexPath(row: 0, section: 1)
    }
    override func tableView(_ tableView: UITableView, moveRowAt from: IndexPath, to: IndexPath) {
        let m = items.remove(at: from.row)
        items.insert(m, at: to.row)
        save()
    }

    private func save() {
        host?.config.toolbar = items.map { $0.0 }.filter { shown.contains($0) }
        host?.rebuildTools()
    }
}

/// Choose a task / project / goal / note for a card (search, or "New") — native, the document stays on screen.
final class RefPickerController: UITableViewController, UISearchResultsUpdating {
    let kind: String
    var items: [(id: String, title: String, subtitle: String)] = []
    private var shown: [(id: String, title: String, subtitle: String)] = []
    var onPick: ((String) -> Void)?
    var onCreate: ((String) -> Void)?
    private let search = UISearchController(searchResultsController: nil)

    init(kind: String) {
        self.kind = kind
        super.init(style: .insetGrouped)
        title = "Choose a \(kind)"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        if ["task", "project", "note"].contains(kind) {
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "New", primaryAction: UIAction { [weak self] _ in
                guard let self = self else { return }
                let q = self.search.searchBar.text ?? ""
                self.dismiss(animated: true) { self.onCreate?(q) }
            })
        }
    }

    func setItems(_ list: [[String: Any]]) {
        items = list.map { ($0["id"] as? String ?? "", $0["title"] as? String ?? "", $0["subtitle"] as? String ?? "") }
        updateSearchResults(for: search)
    }

    func updateSearchResults(for searchController: UISearchController) {
        let q = (searchController.searchBar.text ?? "").lowercased()
        shown = q.isEmpty ? items : items.filter { $0.title.lowercased().contains(q) }
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { max(1, shown.count) }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if shown.isEmpty {
            cell.textLabel?.text = kind == "goal" ? "No goals yet — create them in Projects → Goals." : "Nothing here yet."
            cell.textLabel?.textColor = .secondaryLabel
            cell.selectionStyle = .none
            return cell
        }
        cell.textLabel?.text = shown[ip.row].title
        cell.detailTextLabel?.text = shown[ip.row].subtitle
        cell.detailTextLabel?.textColor = .secondaryLabel
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        guard shown.indices.contains(ip.row) else { return }
        let id = shown[ip.row].id
        dismiss(animated: true) { [weak self] in self?.onPick?(id) }
    }
}
