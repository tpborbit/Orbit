import UIKit
import PhotosUI

/// Settings → Icons: swap any sidebar or toolbar icon for one of Orbit's icons, an emoji, or your own picture
/// (native; the web app keeps the choice and draws the pictures).
final class ShellIconsController: UICollectionViewController, PHPickerViewControllerDelegate {
    static weak var shown: ShellIconsController?
    private var groups: [(title: String, items: [(k: String, label: String)])] = []
    private var current: [String: UIImage] = [:]
    private var builtins: [(id: String, name: String, image: UIImage)] = []
    private var picking: (k: String, label: String)?
    private let spinner = UIActivityIndicatorView(style: .large)

    init() {
        let layout = UICollectionViewCompositionalLayout { _, env in
            let w = env.container.effectiveContentSize.width
            let cols = max(1, Int(w / 210))
            let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1 / CGFloat(cols)), heightDimension: .absolute(54)))
            item.contentInsets = .init(top: 3, leading: 3, bottom: 3, trailing: 3)
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(54)), subitems: Array(repeating: item, count: cols))
            let sec = NSCollectionLayoutSection(group: group)
            sec.contentInsets = .init(top: 4, leading: 14, bottom: 16, trailing: 14)
            let head = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(34)), elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
            sec.boundarySupplementaryItems = [head]
            return sec
        }
        super.init(collectionViewLayout: layout)
        title = "Icons"
        modalPresentationStyle = .formSheet
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        ShellIconsController.shown = self
        collectionView.backgroundColor = .systemGroupedBackground
        collectionView.register(Cell.self, forCellWithReuseIdentifier: "c")
        collectionView.register(Head.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "h")
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Reset all", primaryAction: UIAction { [weak self] _ in self?.resetAll() })
        spinner.startAnimating()
        collectionView.backgroundView = spinner
        OrbitShell.command("iconList")
    }

    /// from the web app: { groups, current: { k: png }, builtins: [{ id, name, png }] }
    func load(_ d: [String: Any]) {
        func img(_ b64: Any?) -> UIImage? { (b64 as? String).flatMap { Data(base64Encoded: $0.components(separatedBy: ",").last ?? $0) }.flatMap { UIImage(data: $0) } }
        groups = (d["groups"] as? [[String: Any]] ?? []).map { g in
            (g["title"] as? String ?? "", (g["items"] as? [[String: Any]] ?? []).map { ($0["k"] as? String ?? "", $0["label"] as? String ?? "") })
        }
        current = (d["current"] as? [String: Any] ?? [:]).compactMapValues { img($0) }
        builtins = (d["builtins"] as? [[String: Any]] ?? []).compactMap { b in img(b["png"]).map { (b["id"] as? String ?? "", b["name"] as? String ?? "", $0) } }
        collectionView.backgroundView = nil
        collectionView.reloadData()
    }

    override func numberOfSections(in cv: UICollectionView) -> Int { groups.count }
    override func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { groups[s].items.count }

    override func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let c = cv.dequeueReusableCell(withReuseIdentifier: "c", for: ip) as! Cell
        let it = groups[ip.section].items[ip.item]
        c.label.text = it.label
        c.icon.image = current[it.k] ?? UIImage(systemName: "square.dashed")
        c.icon.tintColor = .tertiaryLabel
        c.dot.isHidden = current[it.k] == nil
        c.accessibilityLabel = "Change icon for \(it.label)"
        return c
    }

    override func collectionView(_ cv: UICollectionView, viewForSupplementaryElementOfKind kind: String, at ip: IndexPath) -> UICollectionReusableView {
        let h = cv.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "h", for: ip) as! Head
        h.label.text = groups[ip.section].title.uppercased()
        return h
    }

    override func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        let it = groups[ip.section].items[ip.item]
        let a = UIAlertController(title: "Icon for \(it.label)", message: nil, preferredStyle: .actionSheet)
        a.addAction(UIAlertAction(title: "Samut icons & emoji", style: .default) { [weak self] _ in self?.choose(it) })
        a.addAction(UIAlertAction(title: "My picture…", style: .default) { [weak self] _ in self?.pickPhoto(it) })
        if current[it.k] != nil {
            a.addAction(UIAlertAction(title: "Back to the default", style: .destructive) { [weak self] _ in self?.set(it.k, [:]) })
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = a.popoverPresentationController, let cell = cv.cellForItem(at: ip) { pop.sourceView = cell; pop.sourceRect = cell.bounds }
        present(a, animated: true)
    }

    private func set(_ k: String, _ d: [String: Any]) {
        var x = d
        x["k"] = k
        OrbitShell.command("iconSet", x)
        // the list again with the new picture
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { OrbitShell.command("iconList") }
    }

    private func resetAll() {
        let a = UIAlertController(title: "Reset all icons?", message: "Every sidebar and toolbar icon goes back to the default.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in self?.set("", ["reset": "all"]) })
        present(a, animated: true)
    }

    /// Orbit's own icons and emoji, in a grid
    private func choose(_ it: (k: String, label: String)) {
        let grid = ShellIconGrid(builtins) { [weak self] id in self?.set(it.k, ["builtin": id]) }
        grid.title = it.label
        navigationController?.pushViewController(grid, animated: true)
    }

    private func pickPhoto(_ it: (k: String, label: String)) {
        picking = it
        var c = PHPickerConfiguration()
        c.filter = .images
        c.selectionLimit = 1
        let p = PHPickerViewController(configuration: c)
        p.delegate = self
        present(p, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let it = picking, let r = results.first, r.itemProvider.canLoadObject(ofClass: UIImage.self) else { return }
        r.itemProvider.loadObject(ofClass: UIImage.self) { [weak self] obj, _ in
            guard let img = obj as? UIImage else { return }
            // a square icon, 256 px (cropped from the middle)
            let side = min(img.size.width, img.size.height)
            let out = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256)).image { _ in
                let k = 256 / side
                img.draw(in: CGRect(x: -(img.size.width - side) / 2 * k, y: -(img.size.height - side) / 2 * k, width: img.size.width * k, height: img.size.height * k))
            }
            guard let png = out.pngData()?.base64EncodedString() else { return }
            DispatchQueue.main.async { self?.set(it.k, ["image": png]) }
        }
    }

    private final class Cell: UICollectionViewCell {
        let icon = UIImageView()
        let label = UILabel()
        let dot = UIView()
        override init(frame: CGRect) {
            super.init(frame: frame)
            contentView.backgroundColor = .secondarySystemGroupedBackground
            contentView.layer.cornerRadius = 12
            icon.contentMode = .scaleAspectFit
            label.font = .systemFont(ofSize: 14)
            dot.backgroundColor = .tintColor
            dot.layer.cornerRadius = 3
            for v in [icon, label, dot] { v.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview(v) }
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12), icon.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 26), icon.heightAnchor.constraint(equalToConstant: 26),
                label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10), label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
                label.trailingAnchor.constraint(lessThanOrEqualTo: dot.leadingAnchor, constant: -6),
                dot.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12), dot.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
                dot.widthAnchor.constraint(equalToConstant: 6), dot.heightAnchor.constraint(equalToConstant: 6),
            ])
        }
        required init?(coder: NSCoder) { fatalError() }
    }

    private final class Head: UICollectionReusableView {
        let label = UILabel()
        override init(frame: CGRect) {
            super.init(frame: frame)
            label.font = .systemFont(ofSize: 12, weight: .semibold)
            label.textColor = .secondaryLabel
            label.frame = bounds.insetBy(dx: 6, dy: 0)
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(label)
        }
        required init?(coder: NSCoder) { fatalError() }
    }
}

/// Orbit's icons and emoji to choose from
final class ShellIconGrid: UICollectionViewController {
    private let items: [(id: String, name: String, image: UIImage)]
    private let pick: (String) -> Void
    init(_ items: [(id: String, name: String, image: UIImage)], pick: @escaping (String) -> Void) {
        self.items = items
        self.pick = pick
        let l = UICollectionViewFlowLayout()
        l.itemSize = CGSize(width: 56, height: 56)
        l.minimumInteritemSpacing = 6
        l.minimumLineSpacing = 6
        l.sectionInset = UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        super.init(collectionViewLayout: l)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .systemGroupedBackground
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "c")
    }
    override func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { items.count }
    override func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let c = cv.dequeueReusableCell(withReuseIdentifier: "c", for: ip)
        c.contentView.subviews.forEach { $0.removeFromSuperview() }
        c.contentView.backgroundColor = .secondarySystemGroupedBackground
        c.contentView.layer.cornerRadius = 12
        let iv = UIImageView(image: items[ip.item].image)
        iv.contentMode = .scaleAspectFit
        iv.frame = c.contentView.bounds.insetBy(dx: 10, dy: 10)
        iv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        c.contentView.addSubview(iv)
        c.accessibilityLabel = items[ip.item].name
        return c
    }
    override func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        pick(items[ip.item].id)
        navigationController?.popViewController(animated: true)
    }
}

/// Settings → People with access (the admin): approve or decline who may use Orbit (native)
final class ShellAccessController: UITableViewController {
    static weak var shown: ShellAccessController?
    /// opened from a "wants to join" email: that request is marked
    var highlight: String?
    private var rows: [[String: Any]] = []
    private var loaded = false

    init() {
        super.init(style: .insetGrouped)
        title = "People with access"
        modalPresentationStyle = .formSheet
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        ShellAccessController.shown = self
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        refreshControl = UIRefreshControl()
        refreshControl?.addAction(UIAction { _ in OrbitShell.command("accessList") }, for: .valueChanged)
        OrbitShell.command("accessList")
    }

    /// { rows: [{ email, status, token, requested_at }] } or { error }
    func load(_ d: [String: Any]) {
        loaded = true
        refreshControl?.endRefreshing()
        rows = d["rows"] as? [[String: Any]] ?? []
        if let e = d["error"] as? String, !e.isEmpty { ShellToast.show(in: view, e, error: true) }
        tableView.reloadData()
    }

    override func tableView(_ tv: UITableView, numberOfRowsInSection s: Int) -> Int { loaded && rows.isEmpty ? 1 : rows.count }
    override func tableView(_ tv: UITableView, titleForFooterInSection s: Int) -> String? {
        "Samut is invite-only. New accounts wait here (and you get an email) until you approve them."
    }

    override func tableView(_ tv: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if rows.isEmpty {
            c.textLabel?.text = "No one has asked yet."
            c.textLabel?.textColor = .secondaryLabel
            c.selectionStyle = .none
            return c
        }
        let r = rows[ip.row]
        let status = r["status"] as? String ?? "pending"
        c.textLabel?.text = (r["email"] as? String) ?? "(no email)"
        let label = status == "approved" ? "Approved" : status == "denied" ? "Declined" : "Waiting"
        var when = ""
        if let iso = r["requested_at"] as? String, let d = ISO8601DateFormatter().date(from: iso) ?? { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f.date(from: iso) }() {
            when = " · asked " + DateFormatter.localizedString(from: d, dateStyle: .medium, timeStyle: .short)
        }
        c.detailTextLabel?.text = label + when
        c.detailTextLabel?.textColor = status == "approved" ? .systemGreen : status == "denied" ? .systemRed : .tintColor
        if r["token"] as? String == highlight { c.backgroundColor = UIColor.tintColor.withAlphaComponent(0.12) }
        c.accessoryType = .detailButton
        return c
    }

    override func tableView(_ tv: UITableView, didSelectRowAt ip: IndexPath) { ask(ip) }
    override func tableView(_ tv: UITableView, accessoryButtonTappedForRowWith ip: IndexPath) { ask(ip) }

    private func ask(_ ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        guard rows.indices.contains(ip.row), let token = rows[ip.row]["token"] as? String else { return }
        let r = rows[ip.row]
        let status = r["status"] as? String ?? "pending"
        let email = r["email"] as? String ?? "this account"
        let a = UIAlertController(title: email, message: nil, preferredStyle: .actionSheet)
        if status != "approved" { a.addAction(UIAlertAction(title: "Approve", style: .default) { _ in OrbitShell.command("accessReview", ["token": token, "approve": true]) }) }
        if status != "denied" { a.addAction(UIAlertAction(title: status == "approved" ? "Remove access" : "Decline", style: .destructive) { _ in OrbitShell.command("accessReview", ["token": token, "approve": false]) }) }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = a.popoverPresentationController, let cell = tableView.cellForRow(at: ip) { pop.sourceView = cell; pop.sourceRect = cell.bounds }
        present(a, animated: true)
    }
}
