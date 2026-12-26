import UIKit

/// The full tour (Settings › About & help › Full tour): everything Samut can do, chapter by chapter, each thing with how
/// to do it, a picture where one helps and a way straight there. Read from start to end, or searched.
/// The words are in Guide/guide.json (nothing here needs changing when a feature is added there).
struct GuideItem {
    let id: String, title: String, how: String, more: String, place: String, go: String, picture: String
    init(_ d: [String: Any]) {
        id = d["id"] as? String ?? ""
        title = d["title"] as? String ?? ""
        how = d["how"] as? String ?? ""
        more = d["more"] as? String ?? ""
        place = d["where"] as? String ?? ""
        go = d["go"] as? String ?? ""
        picture = d["picture"] as? String ?? ""
    }
}

struct GuideChapter {
    let id: String, title: String, symbol: String, intro: String
    let items: [GuideItem]
}

enum SamutGuide {
    static let chapters: [GuideChapter] = {
        guard let url = file("guide.json"), let data = try? Data(contentsOf: url),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let list = d["chapters"] as? [[String: Any]] else { return [] }
        return list.map { (c: [String: Any]) -> GuideChapter in
            GuideChapter(id: c["id"] as? String ?? "", title: c["title"] as? String ?? "", symbol: c["symbol"] as? String ?? "sparkles",
                         intro: c["intro"] as? String ?? "", items: (c["items"] as? [[String: Any]] ?? []).map { GuideItem($0) })
        }
    }()

    static func file(_ name: String) -> URL? {
        guard let base = Bundle.module.resourceURL else { return nil }
        let inFolder = base.appendingPathComponent("Guide").appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: inFolder.path) { return inFolder }
        let flat = base.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: flat.path) ? flat : nil
    }

    static func picture(_ name: String) -> UIImage? {
        guard !name.isEmpty, let u = file(name) else { return nil }
        return UIImage(contentsOfFile: u.path)
    }

    /// chapters read to the end
    static var read: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "samut-guide-read") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "samut-guide-read") }
    }

    static func show(from root: ShellRootView) {
        let nav = UINavigationController(rootViewController: ShellGuide(theme: OrbitShell.state.theme))
        nav.modalPresentationStyle = .pageSheet
        root.present(nav)
    }

    /// "Show me": close the tour and open that place
    static func open(_ go: String, from vc: UIViewController) {
        var top: UIViewController = vc.navigationController ?? vc
        while let p = top.presentingViewController, p.presentingViewController != nil { top = p }
        (top.presentingViewController ?? top).dismiss(animated: true) {
            guard let r = OrbitShell.root else { return }
            if go.hasPrefix("settings:") {
                r.go("/settings")
                r.settings.open(String(go.dropFirst("settings:".count)))
            } else {
                r.go(go)
            }
        }
    }
}

/// the contents: every chapter, how far you are, and search through all of it
final class ShellGuide: UITableViewController, UISearchResultsUpdating {
    private let theme: ShellTheme
    private let search = UISearchController(searchResultsController: nil)
    private(set) var found: [(GuideChapter, GuideItem)]?

    init(theme: ShellTheme) {
        self.theme = theme
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var tint: UIColor { theme.paper ? (theme.dark ? theme.pInk : theme.pDark) : theme.accentText }

    /// the one on screen (the self-test walks through it)
    static weak var shown: ShellGuide?

    override func viewDidLoad() {
        super.viewDidLoad()
        ShellGuide.shown = self
        title = "Full tour"
        navigationItem.largeTitleDisplayMode = .always
        navigationController?.navigationBar.prefersLargeTitles = true
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.navigationController?.dismiss(animated: true) })
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = "Search the tour"
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        tableView.accessibilityIdentifier = "samut-guide"
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    func updateSearchResults(for searchController: UISearchController) { find(searchController.searchBar.text ?? "") }

    func find(_ text: String) {
        let words = text.lowercased().split(separator: " ").map { String($0) }
        if words.isEmpty { found = nil } else {
            var hits: [(Int, GuideChapter, GuideItem)] = []
            for c in SamutGuide.chapters {
                for i in c.items {
                    let head = i.title.lowercased()
                    let all = head + " " + i.how.lowercased() + " " + i.more.lowercased() + " " + i.place.lowercased() + " " + c.title.lowercased()
                    guard words.allSatisfy({ all.contains($0) }) else { continue }
                    hits.append((words.allSatisfy { head.contains($0) } ? 0 : 1, c, i))
                }
            }
            // (what is named so comes before what only mentions it; otherwise in the tour's order)
            found = (hits.filter { $0.0 == 0 } + hits.filter { $0.0 == 1 }).map { ($0.1, $0.2) }
        }
        tableView.reloadData()
    }

    /// the first chapter not read yet
    private var unread: Int? { SamutGuide.chapters.firstIndex { !SamutGuide.read.contains($0.id) } }

    override func numberOfSections(in tableView: UITableView) -> Int { found == nil ? 2 : 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if let f = found { return max(1, f.count) }
        return section == 0 ? 1 : SamutGuide.chapters.count
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard found == nil, section == 0 else { return nil }
        let n = SamutGuide.chapters.reduce(0) { $0 + $1.items.count }
        return "\(n) things in \(SamutGuide.chapters.count) short chapters. Read it from the start, open any chapter, or search."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: ip)
        c.accessoryType = .disclosureIndicator
        c.accessoryView = nil
        c.selectionStyle = .default
        var conf = UIListContentConfiguration.subtitleCell()
        conf.secondaryTextProperties.color = .secondaryLabel
        conf.secondaryTextProperties.numberOfLines = 2
        conf.imageProperties.tintColor = tint
        conf.imageToTextPadding = 14
        if let f = found {
            if f.isEmpty {
                conf.text = "Nothing found"
                conf.secondaryText = "Try one word, like “ruler” or “backup”."
                c.accessoryType = .none
                c.selectionStyle = .none
            } else {
                let (chapter, item) = f[ip.row]
                conf.text = item.title
                conf.secondaryText = item.how
                conf.image = UIImage(systemName: chapter.symbol)
            }
        } else if ip.section == 0 {
            let done = SamutGuide.chapters.filter { SamutGuide.read.contains($0.id) }.count
            conf.textProperties.font = .preferredFont(forTextStyle: .headline)
            conf.image = UIImage(systemName: "play.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold))
            if let n = unread {
                conf.text = done == 0 ? "Start the tour" : "Carry on"
                conf.secondaryText = done == 0 ? "Chapter 1: \(SamutGuide.chapters[n].title)" : "\(SamutGuide.chapters[n].title) · \(done) of \(SamutGuide.chapters.count) chapters read"
            } else {
                conf.text = "You’ve seen it all"
                conf.secondaryText = "Start again from the first chapter"
                conf.image = UIImage(systemName: "checkmark.seal.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold))
            }
        } else {
            let ch = SamutGuide.chapters[ip.row]
            conf.text = ch.title
            conf.secondaryText = ch.intro
            conf.image = UIImage(systemName: ch.symbol) ?? UIImage(systemName: "sparkles")
            conf.imageProperties.reservedLayoutSize = CGSize(width: 32, height: 28)
            if SamutGuide.read.contains(ch.id) {
                let tick = UIImageView(image: UIImage(systemName: "checkmark"))
                tick.tintColor = .systemGreen
                tick.accessibilityLabel = "Read"
                c.accessoryView = tick
            }
        }
        c.contentConfiguration = conf
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        if let f = found {
            guard !f.isEmpty, let i = SamutGuide.chapters.firstIndex(where: { $0.id == f[ip.row].0.id }) else { return }
            open(i, at: f[ip.row].1.id)
        } else if ip.section == 0 {
            if unread == nil { SamutGuide.read = [] }
            open(unread ?? 0)
        } else {
            open(ip.row)
        }
    }

    func open(_ i: Int, at item: String? = nil) {
        guard SamutGuide.chapters.indices.contains(i) else { return }
        navigationController?.pushViewController(ShellGuideChapter(i, theme: theme, item: item), animated: true)
    }
}

/// one chapter: each thing with its picture, how to do it, where it is and Show me
final class ShellGuideChapter: UITableViewController {
    private let index: Int
    private let chapter: GuideChapter
    private let theme: ShellTheme
    private var target: String?

    init(_ i: Int, theme: ShellTheme, item: String?) {
        index = i
        chapter = SamutGuide.chapters[i]
        self.theme = theme
        target = item
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var tint: UIColor { theme.paper ? (theme.dark ? theme.pInk : theme.pDark) : theme.accentText }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = chapter.title
        navigationItem.largeTitleDisplayMode = .always
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.navigationController?.dismiss(animated: true) })
        tableView.register(GuideCell.self, forCellReuseIdentifier: "i")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "n")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 120
        tableView.accessibilityIdentifier = "samut-guide-chapter"
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let id = target, let row = chapter.items.firstIndex(where: { $0.id == id }) else { return }
        target = nil
        let ip = IndexPath(row: row, section: 0)
        tableView.scrollToRow(at: ip, at: .middle, animated: false)
        // (rows are as tall as their words: the first guess is off by a little)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self = self else { return }
            self.tableView.scrollToRow(at: ip, at: .middle, animated: false)
            guard let c = self.tableView.cellForRow(at: ip) else { return }
            let was = c.backgroundColor
            UIView.animate(withDuration: 0.25, animations: { c.backgroundColor = self.tint.withAlphaComponent(0.18) }) { _ in
                UIView.animate(withDuration: 0.8, delay: 0.5) { c.backgroundColor = was }
            }
        }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { s == 0 ? chapter.items.count : 1 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? { nil }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        if ip.section == 1 {
            let c = tableView.dequeueReusableCell(withIdentifier: "n", for: ip)
            var conf = UIListContentConfiguration.cell()
            let last = index + 1 >= SamutGuide.chapters.count
            conf.text = last ? "That’s everything. Have fun!" : "Next: \(SamutGuide.chapters[index + 1].title)"
            conf.textProperties.font = .preferredFont(forTextStyle: .headline)
            conf.textProperties.color = tint
            conf.image = UIImage(systemName: last ? "checkmark.seal.fill" : "arrow.right.circle.fill")
            conf.imageProperties.tintColor = tint
            c.contentConfiguration = conf
            return c
        }
        let c = tableView.dequeueReusableCell(withIdentifier: "i", for: ip)
        if let g = c as? GuideCell {
            let item = chapter.items[ip.row]
            g.fill(item, tint: tint) { [weak self] in
                guard let self = self else { return }
                SamutGuide.open(item.go, from: self)
            }
        }
        return c
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt ip: IndexPath) {
        // the end is on screen: read
        if ip.section == 1 { SamutGuide.read.insert(chapter.id) }
    }

    override func tableView(_ tableView: UITableView, shouldHighlightRowAt ip: IndexPath) -> Bool { ip.section == 1 }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        guard ip.section == 1, let nav = navigationController else { return }
        tableView.deselectRow(at: ip, animated: true)
        SamutGuide.read.insert(chapter.id)
        guard index + 1 < SamutGuide.chapters.count else { nav.popToRootViewController(animated: true); return }
        // the next chapter takes this one's place: Back always goes to the contents
        let vc = ShellGuideChapter(index + 1, theme: theme, item: nil)
        var stack = nav.viewControllers
        stack[stack.count - 1] = vc
        nav.setViewControllers(stack, animated: true)
    }
}

final class GuideCell: UITableViewCell {
    private let holder = UIView()
    private let picture = UIImageView()
    private let name = UILabel()
    private let how = UILabel()
    private let more = UILabel()
    private let place = UILabel()
    private let show = UIButton(configuration: .gray())
    private let stack = UIStackView()
    private var tall: NSLayoutConstraint?
    private var run: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        picture.contentMode = .scaleAspectFit
        picture.clipsToBounds = true
        picture.layer.cornerRadius = 10
        picture.layer.cornerCurve = .continuous
        picture.isAccessibilityElement = false
        name.font = .preferredFont(forTextStyle: .headline)
        how.font = .preferredFont(forTextStyle: .body)
        more.font = .preferredFont(forTextStyle: .subheadline)
        more.textColor = .secondaryLabel
        place.font = .preferredFont(forTextStyle: .footnote)
        place.textColor = .tertiaryLabel
        for l in [name, how, more, place] { l.numberOfLines = 0; l.adjustsFontForContentSizeCategory = true }
        show.configuration?.title = "Show me"
        show.configuration?.buttonSize = .small
        show.configuration?.cornerStyle = .capsule
        show.accessibilityIdentifier = "samut-guide-show"
        show.addAction(UIAction { [weak self] _ in self?.run?() }, for: .touchUpInside)
        show.setContentHuggingPriority(.required, for: .horizontal)
        show.setContentCompressionResistancePriority(.required, for: .horizontal)
        let foot = UIStackView(arrangedSubviews: [place, show])
        foot.spacing = 12
        foot.alignment = .center
        for v in [holder, name, how, more, foot] as [UIView] { stack.addArrangedSubview(v) }
        stack.axis = .vertical
        stack.spacing = 6
        stack.setCustomSpacing(12, after: holder)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        // as wide as the page allows, but never so tall that one picture fills the screen
        picture.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(picture)
        let wide = picture.widthAnchor.constraint(equalTo: holder.widthAnchor)
        wide.priority = .defaultHigh
        NSLayoutConstraint.activate([
            picture.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            picture.topAnchor.constraint(equalTo: holder.topAnchor),
            picture.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            picture.widthAnchor.constraint(lessThanOrEqualTo: holder.widthAnchor),
            picture.heightAnchor.constraint(lessThanOrEqualToConstant: 320),
            wide,
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func fill(_ i: GuideItem, tint: UIColor, run: @escaping () -> Void) {
        self.run = run
        let img = SamutGuide.picture(i.picture)
        picture.image = img
        holder.isHidden = img == nil
        tall?.isActive = false
        if let img = img, img.size.width > 0 {
            let h = picture.heightAnchor.constraint(equalTo: picture.widthAnchor, multiplier: img.size.height / img.size.width)
            h.priority = UILayoutPriority(999)
            h.isActive = true
            tall = h
        }
        name.text = i.title
        how.text = i.how
        more.text = i.more
        more.isHidden = i.more.isEmpty
        place.text = i.place
        show.isHidden = i.go.isEmpty
        show.configuration?.baseForegroundColor = tint
        show.accessibilityLabel = "Show me: " + i.title
    }
}
