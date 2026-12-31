import UIKit

/// Layers (⋯ › Layers…): the notebook's layers, top first. Tap one to write on it; the eye hides it, the lock
/// keeps it from changing; drag to reorder; swipe to rename or delete (its items move to the first layer).
final class LayersPanel: UITableViewController {
    weak var host: EditorViewController?
    /// shown top first (the first layer, id "", is always at the bottom)
    var rows: [[String: Any]] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Layers"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "l")
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in self?.addLayer() })
        navigationItem.rightBarButtonItem = editButtonItem
        load()
    }

    func load() {
        guard let h = host else { return }
        rows = Array(h.config.layers.reversed()) + [["id": "", "name": "Layer 1"]]
        tableView.reloadData()
    }

    /// back to the editor and the web app (bottom to top, without the first layer)
    func save() {
        guard let h = host else { return }
        h.config.layers = Array(rows.dropLast().reversed())
        h.model.applyLayers(h.config.layers)
        h.onCommand?(["cmd": "layers", "layers": h.config.layers])
        for v in h.pageViews where v.loaded { v.render(h.model.on(v.page.ownerId), snaps: h.model.snaps) }
        h.clearSelection()
    }

    func addLayer() {
        let id = newId()
        rows.insert(["id": id, "name": "Layer \(rows.count + 1)"], at: 0)
        host?.model.currentLayer = id
        save()
        tableView.reloadData()
    }

    override func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int { rows.count }
    override func tableView(_ t: UITableView, titleForFooterInSection s: Int) -> String? { "New writing goes on the ticked layer. Hidden layers aren't shown or exported." }

    override func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = t.dequeueReusableCell(withIdentifier: "l", for: ip)
        let l = rows[ip.row]
        let id = l["id"] as? String ?? ""
        let hidden = l["hidden"] as? Bool ?? false, locked = l["locked"] as? Bool ?? false
        var conf = c.defaultContentConfiguration()
        conf.text = l["name"] as? String ?? "Layer"
        conf.textProperties.color = hidden ? .secondaryLabel : .label
        conf.secondaryText = [hidden ? "hidden" : nil, locked ? "locked" : nil].compactMap { $0 }.joined(separator: " · ")
        c.contentConfiguration = conf
        c.accessoryType = host?.model.currentLayer == id ? .checkmark : .none
        // eye and lock
        let eye = UIButton(type: .system)
        eye.setImage(UIImage(systemName: hidden ? "eye.slash" : "eye"), for: .normal)
        eye.accessibilityLabel = hidden ? "Show layer" : "Hide layer"
        eye.addAction(UIAction { [weak self] _ in self?.toggle(ip.row, "hidden") }, for: .touchUpInside)
        let lock = UIButton(type: .system)
        lock.setImage(UIImage(systemName: locked ? "lock.fill" : "lock.open"), for: .normal)
        lock.accessibilityLabel = locked ? "Unlock layer" : "Lock layer"
        lock.addAction(UIAction { [weak self] _ in self?.toggle(ip.row, "locked") }, for: .touchUpInside)
        let s = UIStackView(arrangedSubviews: [lock, eye])
        s.spacing = 14
        s.frame = CGRect(x: 0, y: 0, width: 70, height: 32)
        c.editingAccessoryView = nil
        if host?.model.currentLayer != id { c.accessoryView = s } else {
            let w = UIStackView(arrangedSubviews: [lock, eye, UIImageView(image: UIImage(systemName: "checkmark"))])
            w.spacing = 14
            w.frame = CGRect(x: 0, y: 0, width: 100, height: 32)
            c.accessoryView = w
        }
        return c
    }

    func toggle(_ row: Int, _ key: String) {
        guard rows.indices.contains(row) else { return }
        if row == rows.count - 1 {
            // the first layer's own switches are kept under the id ""
            rows[row][key] = !(rows[row][key] as? Bool ?? false)
            applyFirst()
        } else {
            rows[row][key] = !(rows[row][key] as? Bool ?? false)
            save()
        }
        tableView.reloadData()
    }

    /// the first layer (id ""): hidden / locked kept in the editor only for this visit
    func applyFirst() {
        guard let h = host, let first = rows.last else { return }
        save()
        if first["hidden"] as? Bool == true { h.model.hiddenLayers.insert("") } else { h.model.hiddenLayers.remove("") }
        if first["locked"] as? Bool == true { EdObject.lockedLayers[h.config.docId, default: []].insert("") } else { EdObject.lockedLayers[h.config.docId]?.remove("") }
        for v in h.pageViews where v.loaded { v.render(h.model.on(v.page.ownerId), snaps: h.model.snaps) }
    }

    override func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {
        t.deselectRow(at: ip, animated: true)
        host?.model.currentLayer = rows[ip.row]["id"] as? String ?? ""
        t.reloadData()
    }

    override func tableView(_ t: UITableView, canMoveRowAt ip: IndexPath) -> Bool { ip.row < rows.count - 1 }
    override func tableView(_ t: UITableView, targetIndexPathForMoveFromRowAt s: IndexPath, toProposedIndexPath p: IndexPath) -> IndexPath {
        p.row >= rows.count - 1 ? IndexPath(row: rows.count - 2, section: 0) : p
    }
    override func tableView(_ t: UITableView, moveRowAt s: IndexPath, to d: IndexPath) {
        let r = rows.remove(at: s.row)
        rows.insert(r, at: d.row)
        save()
    }
    override func tableView(_ t: UITableView, editingStyleForRowAt ip: IndexPath) -> UITableViewCell.EditingStyle { .none }
    override func tableView(_ t: UITableView, shouldIndentWhileEditingRowAt ip: IndexPath) -> Bool { false }

    override func tableView(_ t: UITableView, trailingSwipeActionsConfigurationForRowAt ip: IndexPath) -> UISwipeActionsConfiguration? {
        let rename = UIContextualAction(style: .normal, title: "Rename") { [weak self] _, _, done in
            guard let s = self else { done(false); return }
            let a = UIAlertController(title: "Rename layer", message: nil, preferredStyle: .alert)
            a.addTextField { $0.text = s.rows[ip.row]["name"] as? String }
            a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            a.addAction(UIAlertAction(title: "Rename", style: .default) { [weak a] _ in
                let n = (a?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespaces)
                guard !n.isEmpty, ip.row < s.rows.count - 1 else { return }
                s.rows[ip.row]["name"] = n
                s.save()
                s.tableView.reloadData()
            })
            s.present(a, animated: true)
            done(true)
        }
        guard ip.row < rows.count - 1 else { return nil }
        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            guard let s = self, let h = s.host else { done(false); return }
            let id = s.rows[ip.row]["id"] as? String ?? ""
            // its items move to the first layer (one undoable step)
            var changes: [(String, EdObject?)] = []
            for o in h.model.objects.values where o.layer == id {
                var n = o
                n.setData("layer", nil)
                n.touch()
                changes.append((o.id, n))
            }
            s.rows.remove(at: ip.row)
            if h.model.currentLayer == id { h.model.currentLayer = "" }
            s.save()
            if !changes.isEmpty { h.model.commit(changes) }
            s.tableView.reloadData()
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [delete, rename])
    }
}

extension EditorViewController {
    func openLayers() {
        if readingOnly { return }
        let p = LayersPanel(style: .insetGrouped)
        p.host = self
        let nav = UINavigationController(rootViewController: p)
        nav.modalPresentationStyle = .popover
        nav.preferredContentSize = CGSize(width: 360, height: min(440, 170 + CGFloat(max(1, config.layers.count)) * 52))
        nav.popoverPresentationController?.sourceView = pageMenuButton
        nav.popoverPresentationController?.sourceRect = pageMenuButton.bounds
        present(nav, animated: true)
    }
}
