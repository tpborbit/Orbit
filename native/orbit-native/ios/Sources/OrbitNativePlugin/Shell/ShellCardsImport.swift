import UIKit
import UniformTypeIdentifiers

/// Flashcards › Import: Anki deck (.apkg / .colpkg), Text or spreadsheet (.txt / .csv / .tsv), PDF or zip, From a notebook's
/// highlights, Paste. A chosen file is copied in and read by the web app (cardsImportFile), which answers with a
/// preview; Import then brings the cards in with progress. Design: Orbit-today-tasks-flashcards-design.pdf, page 3.
extension ShellPage {
    func openCardsImport() {
        let vc = ShellCardsImport(theme: t)
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }
}

/// a file of flashcards opened from another app (Files, AirDrop, LINE): straight to its preview
enum ShellCardsFiles {
    static let extensions = ["apkg", "colpkg", "txt", "csv", "tsv"]
    static var types: [UTType] {
        var out: [UTType] = [.plainText, .commaSeparatedText, .tabSeparatedText, .pdf, .zip]
        for id in ["com.ponpaul.orbit.anki-apkg", "com.ponpaul.orbit.anki-colpkg"] { if let t = UTType(id) { out.append(t) } }
        for ext in ["apkg", "colpkg"] { if let t = UTType(filenameExtension: ext), !t.isDynamic, !out.contains(t) { out.append(t) } }
        // and any other file: a deck that came through LINE, Drive or another app often has lost its kind, and was grey
        // in the list. What isn't a deck says so after it's read
        out.append(.data)
        return out
    }
}

final class ShellCardsImport: UITableViewController, UIDocumentPickerDelegate {
    /// the sheet on screen (the web app's answers come here)
    static weak var shown: ShellCardsImport?
    private let theme: ShellTheme
    private let rows: [(String, String, String)] = [
        ("Anki deck", ".apkg or .colpkg: AnkiWeb shared decks, Anki on a computer, AnkiMobile", "shippingbox"),
        ("Text or spreadsheet", ".txt / .csv / .tsv: front and back separated by a tab, a comma or “::” (Quizlet too)", "doc.plaintext"),
        ("PDF or zip", "A PDF with a table of words and meanings, or a zip of decks and PDFs", "doc.zipper"),
        ("From a notebook’s highlights", "Highlighted words become fill-in-the-blank cards", "highlighter"),
        ("Paste", "One card per line: “Atropine :: muscarinic antagonist”", "doc.on.clipboard"),
    ]
    private var reading = 0
    private let spinner = UIActivityIndicatorView(style: .medium)

    init(theme: ShellTheme) {
        self.theme = theme
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Import flashcards"
        ShellCardsImport.shown = self
        preferredContentSize = CGSize(width: 480, height: 490)
        view.tintColor = theme.accentText
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        tableView.accessibilityIdentifier = "shell-cards-import"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: spinner)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: ip)
        var conf = c.defaultContentConfiguration()
        let r = rows[ip.row]
        conf.text = r.0
        conf.secondaryText = r.1
        conf.secondaryTextProperties.color = .secondaryLabel
        conf.image = UIImage(systemName: r.2)
        conf.imageProperties.tintColor = theme.accentText
        c.contentConfiguration = conf
        c.accessoryType = .disclosureIndicator
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        switch ip.row {
        case 0, 1, 2:
            let p = UIDocumentPickerViewController(forOpeningContentTypes: ShellCardsFiles.types, asCopy: true)
            p.delegate = self
            p.allowsMultipleSelection = false
            present(p, animated: true)
        case 3:
            pickNotebook()
        default:
            let page = OrbitShell.root?.pages["/"]
            dismiss(animated: true) { page?.openCardsAdd(deck: nil) }
        }
    }

    /// a notebook with highlights → its highlighted words as cards
    private func pickNotebook() {
        let docs = OrbitShell.state.docs.filter { !$0.planner }.sorted { $0.updatedAt > $1.updatedAt }
        guard !docs.isEmpty else { OrbitShell.root?.toast("No notebooks yet"); return }
        let a = UIAlertController(title: "Which notebook?", message: "Words you highlighted become fill-in-the-blank cards.", preferredStyle: .actionSheet)
        for d in docs.prefix(12) {
            a.addAction(UIAlertAction(title: d.title, style: .default) { [weak self] _ in
                OrbitShell.command("cardsFromHighlights", ["doc": d.id])
                self?.dismiss(animated: true)
            })
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.popoverPresentationController?.sourceView = tableView.cellForRow(at: IndexPath(row: 3, section: 0)) ?? view
        present(a, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let u = urls.first else { return }
        picked(u)
    }

    func picked(_ u: URL) {
        let name = u.lastPathComponent
        busy(true)
        title = "Reading…"
        reading += 1
        let turn = reading
        // copied the way Notebooks does it (waits for a cloud file, and tries an empty copy again)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var r = ShellImportPicker.stage([u])
            if r.staged.isEmpty, r.skipped.isEmpty {
                Thread.sleep(forTimeInterval: 1.5)
                r = ShellImportPicker.stage([u])
            }
            let staged: URL? = r.staged.first
            DispatchQueue.main.async {
                guard let file = staged else {
                    self?.busy(false)
                    ShellCardsImport.sorry("“\(name)” couldn’t be read. Check you’re online, or open it once in Files so it downloads, then try again.")
                    return
                }
                OrbitShell.command("cardsImportFile", ["path": file.path, "name": name])
            }
        }
        // no answer at all: said, instead of waiting for ever
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
            guard let self = self, self.reading == turn, !self.tableView.isUserInteractionEnabled else { return }
            self.busy(false)
            ShellCardsImport.sorry("Reading “\(name)” takes too long. Close Samut and try once more.")
        }
    }

    /// what went wrong, on top of whatever is open
    static func sorry(_ why: String) {
        calm {
            let a = UIAlertController(title: "Couldn’t import", message: why, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default))
            OrbitShell.root?.present(a)
        }
    }

    /// once nothing is opening or closing (the Files window after a choice): iPadOS drops, without a word, whatever is
    /// shown in between
    static func calm(_ tries: Int = 0, _ run: @escaping () -> Void) {
        var top: UIViewController? = OrbitShell.root?.window?.rootViewController
        var moving = false
        var files: UIViewController?
        while let next = top?.presentedViewController {
            if next.isBeingPresented || next.isBeingDismissed { moving = true }
            if next is UIDocumentPickerViewController { files = next }
            top = next
        }
        if !moving, files == nil { run(); return }
        if tries < 30 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { calm(tries + 1, run) }
        } else if let f = files {
            f.dismiss(animated: false) { run() }
        } else {
            run()
        }
    }

    private func busy(_ on: Bool) {
        if on { spinner.startAnimating() } else { spinner.stopAnimating() }
        tableView.isUserInteractionEnabled = !on
        tableView.alpha = on ? 0.6 : 1
        if !on { title = "Import flashcards" }
    }

    /// the web app's answers: a preview to show (or an error)
    static func reply(_ d: [String: Any]) {
        switch d["kind"] as? String {
        case "cardsPreview":
            shown?.busy(false)
            if let err = d["error"] as? String, !err.isEmpty { sorry(err); return }
            calm {
                let vc = ShellCardsPreview(d)
                if let nav = shown?.navigationController, nav.viewIfLoaded?.window != nil { nav.pushViewController(vc, animated: true) } else {
                    let nav = UINavigationController(rootViewController: vc)
                    nav.modalPresentationStyle = .formSheet
                    OrbitShell.root?.present(nav)
                }
            }
        case "cardsImportProgress", "cardsImported":
            ShellCardsPreview.shown?.progress(d)
        default:
            break
        }
    }
}

/// what's in the file: counts, the first cards, Keep Anki's review progress, Into deck, Import N cards
final class ShellCardsPreview: UITableViewController {
    static weak var shown: ShellCardsPreview?
    private let d: [String: Any]
    private let importId: String
    private let total: Int
    private let rowsIn: [[String]]
    private var keep = true
    private var into = ""
    private let bar = UIProgressView(progressViewStyle: .default)
    let go = UIButton(configuration: .filled())
    private let later = UIButton(configuration: .plain())
    private var running = false
    /// the decks the cards went into, once they're in
    private(set) var ready: [String]?
    private var added = 0

    init(_ d: [String: Any]) {
        self.d = d
        importId = d["importId"] as? String ?? ""
        total = (d["total"] as? NSNumber)?.intValue ?? 0
        rowsIn = (d["rows"] as? [[Any]] ?? []).map { $0.map { "\($0)" } }
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var isAnki: Bool { if d["fileKind"] as? String == "anki" { return true }; let n = (d["name"] as? String ?? "").lowercased(); return n.hasSuffix(".apkg") || n.hasSuffix(".colpkg") }
    private var decksIn: [(String, Int)] { (d["decks"] as? [[String: Any]] ?? []).map { ($0["name"] as? String ?? "", ($0["count"] as? NSNumber)?.intValue ?? 0) } }

    override func viewDidLoad() {
        super.viewDidLoad()
        ShellCardsPreview.shown = self
        title = d["name"] as? String ?? "Flashcards"
        preferredContentSize = CGSize(width: 520, height: 640)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        tableView.accessibilityIdentifier = "shell-cards-preview"
        if navigationController?.viewControllers.first === self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.cancel() })
        }
        // footer: the progress bar and Import N cards
        var c = UIButton.Configuration.filled()
        c.title = "Import \(total) card\(total == 1 ? "" : "s")"
        c.cornerStyle = .large
        c.baseBackgroundColor = OrbitShell.state.theme.paper ? OrbitShell.state.theme.pDark : OrbitShell.state.theme.accent
        c.baseForegroundColor = OrbitShell.state.theme.paper ? .white : OrbitShell.state.theme.onAccent
        go.configuration = c
        go.accessibilityIdentifier = "shell-cards-import-go"
        go.isEnabled = total > 0
        go.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            if self.ready == nil { self.start() } else { self.learn() }
        }, for: .touchUpInside)
        later.configuration?.title = "Later"
        later.isHidden = true
        later.accessibilityIdentifier = "shell-cards-later"
        later.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        bar.isHidden = true
        bar.progressTintColor = OrbitShell.state.theme.accent
        let foot = UIStackView(arrangedSubviews: [bar, go, later])
        foot.axis = .vertical
        foot.spacing = 10
        foot.frame = CGRect(x: 0, y: 0, width: 400, height: 126)
        foot.isLayoutMarginsRelativeArrangement = true
        foot.layoutMargins = UIEdgeInsets(top: 10, left: 20, bottom: 10, right: 20)
        go.heightAnchor.constraint(equalToConstant: 48).isActive = true
        tableView.tableFooterView = foot
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || isBeingDismissed || navigationController?.isBeingDismissed == true { if !running { OrbitShell.command("cardsImportCancel", ["importId": importId]) } }
    }

    private func cancel() {
        OrbitShell.command("cardsImportCancel", ["importId": importId])
        dismiss(animated: true)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { ready == nil ? 2 : 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { ready != nil ? 1 : s == 0 ? max(1, rowsIn.count) : (isAnki ? 2 : 1) }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? {
        guard s == 0, ready == nil else { return nil }
        var parts = ["\(total) card\(total == 1 ? "" : "s")"]
        if decksIn.count > 1 { parts.append("\(decksIn.count) decks inside") }
        if let p = (d["pictures"] as? NSNumber)?.intValue, p > 0 { parts.append("\(p) picture\(p == 1 ? "" : "s")") }
        if let a = (d["sounds"] as? NSNumber)?.intValue, a > 0 { parts.append("\(a) sound\(a == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? {
        guard s == 1 else { return nil }
        if decksIn.count > 1 && into.isEmpty { return "Each deck inside becomes its own deck (“Biochem::Glycolysis” → “Biochem · Glycolysis”)." }
        return isAnki && keep ? "Cards you already learnt in Anki aren’t shown again today." : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: ip)
        c.accessoryView = nil
        c.accessoryType = .none
        c.selectionStyle = .none
        var conf = UIListContentConfiguration.valueCell()
        if let decks = ready {
            conf = UIListContentConfiguration.sidebarSubtitleCell()
            conf.image = UIImage(systemName: "checkmark.circle.fill")
            conf.imageProperties.tintColor = .systemGreen
            conf.text = "\(added) card\(added == 1 ? " is" : "s are") ready"
            conf.secondaryText = decks.count == 1 ? "In the deck “\(decks[0])”, on Today › Flashcards" : "In \(decks.count) decks, on Today › Flashcards"
            conf.textProperties.font = .systemFont(ofSize: 18, weight: .semibold)
            conf.secondaryTextProperties.font = .systemFont(ofSize: 14)
            conf.secondaryTextProperties.numberOfLines = 3
        } else if ip.section == 0 {
            if rowsIn.isEmpty {
                conf = c.defaultContentConfiguration()
                conf.text = "No cards found in this file"
                conf.textProperties.color = .secondaryLabel
            } else {
                let r = rowsIn[ip.row]
                conf = UIListContentConfiguration.sidebarSubtitleCell()
                conf.text = r.first ?? ""
                conf.secondaryText = r.count > 1 ? r[1] : ""
                conf.textProperties.font = .systemFont(ofSize: 14, weight: .semibold)
                conf.textProperties.numberOfLines = 3
                conf.secondaryTextProperties.font = .systemFont(ofSize: 14)
                conf.secondaryTextProperties.color = .secondaryLabel
                conf.secondaryTextProperties.numberOfLines = 3
            }
        } else if isAnki && ip.row == 0 {
            conf.text = "Keep Anki’s review progress"
            let s = UISwitch()
            s.isOn = keep
            s.accessibilityIdentifier = "shell-cards-keep"
            s.addAction(UIAction { [weak self, weak s] _ in self?.keep = s?.isOn ?? true; self?.tableView.reloadSections([1], with: .none) }, for: .valueChanged)
            c.accessoryView = s
        } else {
            conf.text = "Into deck"
            let fileName = ((d["name"] as? String ?? "") as NSString).deletingPathExtension
            conf.secondaryText = into.isEmpty ? (decksIn.count > 1 ? "One per deck inside" : "New “\(decksIn.first?.0 ?? fileName)”") : into
            let b = UIButton(type: .system)
            b.setImage(UIImage(systemName: "chevron.up.chevron.down"), for: .normal)
            b.accessibilityLabel = "Choose the deck"
            b.frame = CGRect(x: 0, y: 0, width: 30, height: 30)
            let existing = ShellPage.cardDecks(OrbitShell.state.cards).map { $0.name }
            var items: [UIMenuElement] = [UIAction(title: decksIn.count > 1 ? "One deck per deck inside" : "A new deck", state: into.isEmpty ? .on : .off) { [weak self] _ in self?.into = ""; self?.tableView.reloadSections([1], with: .none) }]
            if !existing.isEmpty {
                items.append(UIMenu(title: "Add to a deck", options: .displayInline, children: existing.map { n in
                    UIAction(title: n, state: into == n ? .on : .off) { [weak self] _ in self?.into = n; self?.tableView.reloadSections([1], with: .none) }
                }))
            }
            b.menu = UIMenu(children: items)
            b.showsMenuAsPrimaryAction = true
            c.accessoryView = b
        }
        c.contentConfiguration = conf
        return c
    }

    private func start() {
        guard !running else { return }
        let had = UserDefaults.standard.integer(forKey: "samut-anki-decks")
        if isAnki, had > 0, !SamutPlan.ask(.anki) { return }
        if isAnki { UserDefaults.standard.set(had + 1, forKey: "samut-anki-decks") }
        running = true
        go.isEnabled = false
        go.configuration?.showsActivityIndicator = true
        bar.isHidden = false
        bar.setProgress(0.02, animated: false)
        isModalInPresentation = true
        OrbitShell.command("cardsImportConfirm", ["importId": importId, "keepProgress": isAnki && keep, "into": into])
    }

    func progress(_ r: [String: Any]) {
        if r["kind"] as? String == "cardsImported" {
            isModalInPresentation = false
            go.isEnabled = true
            go.configuration?.showsActivityIndicator = false
            bar.isHidden = true
            if let why = r["error"] as? String, !why.isEmpty {
                // nothing is kept back: what went wrong, and Import can be pressed again after choosing the file again
                running = false
                go.isEnabled = false
                go.configuration?.title = "Not imported"
                ShellCardsImport.sorry(why)
                return
            }
            added = (r["added"] as? NSNumber)?.intValue ?? total
            ready = r["decks"] as? [String] ?? []
            title = "Ready"
            navigationItem.hidesBackButton = true
            navigationItem.leftBarButtonItem = nil
            go.configuration?.title = "Start learning"
            go.configuration?.image = UIImage(systemName: "play.fill")
            go.configuration?.imagePadding = 8
            later.isHidden = false
            tableView.reloadData()
            return
        }
        let done = (r["done"] as? NSNumber)?.doubleValue ?? 0
        let all = max(1, (r["total"] as? NSNumber)?.doubleValue ?? Double(total))
        bar.setProgress(Float(min(1, done / all)), animated: true)
        go.configuration?.title = "Importing \(Int(done)) of \(Int(all))…"
    }

    /// from the import straight to the first card
    func learn() {
        let decks: [String] = ready ?? []
        let nav: UIViewController = navigationController ?? self
        nav.dismiss(animated: true) { ShellCardsPreview.study(decks) }
    }

    private static func study(_ decks: [String], _ tries: Int = 0) {
        guard let r = OrbitShell.root, let page = r.pages["/"] else { return }
        let cards = OrbitShell.state.cards.filter { decks.contains($0.str("deck")) }
        // (Today hears of the new cards a moment later)
        if cards.isEmpty, tries < 20 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { study(decks, tries + 1) }
            return
        }
        r.go("/")
        let due = decks.filter { !ShellPage.dueCards(OrbitShell.state.cards, deck: $0, more: false).isEmpty }
        if due.count > 1 { page.openCardStudyAll() } else if let one = due.first { page.openCardStudy(deck: one) } else if let d = decks.first { page.openDeckCards(deck: d) }
    }
}
