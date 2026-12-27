import UIKit

/// How a deck is studied: the order, how many cards each time, which side first and which cards. Kept per deck in
/// Settings.cardStudy (synced and backed up with the settings); normal is what studying did before there were options.
struct ShellCardChoice: Equatable {
    /// "due" (due first), "random", "deck" (the order the cards were added)
    var order: String = "due"
    /// cards each time; 0: all
    var count: Int = 0
    /// "front" (question first), "back", "mixed"
    var show: String = "front"
    /// "due" (due now), "all", "hard"
    var which: String = "due"

    /// `key`: the deck's name, or "*" for Today's cards of several decks
    static func saved(_ key: String) -> ShellCardChoice {
        let all = OrbitShell.state.raw["cardStudy"] as? [String: Any]
        let o: [String: Any] = all?[key] as? [String: Any] ?? [:]
        var c = ShellCardChoice()
        if !o.str("order").isEmpty { c.order = o.str("order") }
        c.count = Int(o.num("count"))
        if !o.str("show").isEmpty { c.show = o.str("show") }
        if !o.str("which").isEmpty { c.which = o.str("which") }
        return c
    }
}

/// which cards a sitting gets, and in what order (nothing here changes a card)
extension ShellPage {
    /// the same number for a card all through one sitting, another the next time
    static func cardMix(_ seed: UInt64, _ id: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325 ^ seed
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        h = (h ^ (h >> 30)) &* 0xbf58476d1ce4e5b9
        h = (h ^ (h >> 27)) &* 0x94d049bb133111eb
        return h ^ (h >> 31)
    }

    /// forgotten at least once, or answered Hard enough to have become harder
    static func cardHard(_ c: [String: Any]) -> Bool {
        if neverStudied(c) { return false }
        return c.num("lapses") > 0 || (c["ease"] != nil && c.num("ease") < 2.5)
    }

    /// due reviews (longest waiting first), due new ones (as added), then the rest by when they're due
    static func cardDueFirst(_ list: [[String: Any]]) -> [[String: Any]] {
        let today = ShellDates.key()
        let due: [[String: Any]] = list.filter { $0.str("due") <= today }
        let reviews: [[String: Any]] = due.filter { !neverStudied($0) }.sorted { $0.str("due") < $1.str("due") }
        let fresh: [[String: Any]] = due.filter { neverStudied($0) }.sorted { $0.str("created") < $1.str("created") }
        let later: [[String: Any]] = list.filter { $0.str("due") > today }.sorted { $0.str("due") < $1.str("due") }
        return reviews + fresh + later
    }

    /// every card that can be studied with "which cards", due first. Due now keeps to the new cards a day
    /// (`more`: every new card that's waiting); reviews are never held back.
    static func cardPool(_ cards: [[String: Any]], key: String, which: String, more: Bool) -> [[String: Any]] {
        if which == "due" {
            let names: [String] = key == "*" ? cardDecks(cards).map { $0.name } : [key]
            return names.flatMap { (name: String) -> [[String: Any]] in dueCards(cards, deck: name, more: more) }
        }
        let mine: [[String: Any]] = cards.filter { key == "*" || $0.str("deck") == key }
        return cardDueFirst(which == "hard" ? mine.filter { cardHard($0) } : mine)
    }

    static func cardOrdered(_ pool: [[String: Any]], order: String, seed: UInt64) -> [[String: Any]] {
        if order == "random" { return pool.sorted { cardMix(seed, $0.str("id")) < cardMix(seed, $1.str("id")) } }
        if order == "deck" { return pool.sorted { ($0.str("deck"), $0.str("created"), $0.str("id")) < ($1.str("deck"), $1.str("created"), $1.str("id")) } }
        return pool
    }

    static func cardSession(_ cards: [[String: Any]], key: String, choice: ShellCardChoice, more: Bool, seed: UInt64) -> [[String: Any]] {
        let all: [[String: Any]] = cardOrdered(cardPool(cards, key: key, which: choice.which, more: more), order: choice.order, seed: seed)
        return choice.count > 0 ? Array(all.prefix(choice.count)) : all
    }
}

/// Study options: one small page; each line is a menu, and a choice is saved and used at once
final class ShellCardOptions: UITableViewController {
    private let key: String
    private(set) var choice: ShellCardChoice
    /// new cards a day: nil = Samut's pace, 0 = no limit (the same setting as the deck's menu)
    private var newADay: Int?
    private var autoNumber = 0
    private let pushed: Bool
    /// `what`: "order", "count", "new", "show", "which"
    var onChange: ((ShellCardChoice, String) -> Void)?
    var onClose: (() -> Void)?

    private var rows: [String] { key == "*" ? ["order", "count", "show", "which"] : ["order", "count", "new", "show", "which"] }

    init(key: String, choice: ShellCardChoice, pushed: Bool = false) {
        self.key = key
        self.choice = choice
        self.pushed = pushed
        super.init(style: .insetGrouped)
        if let d = ShellPage.cardDecks(OrbitShell.state.cards).first(where: { $0.name == key }) {
            if d.pace == "set" { newADay = d.perDay > 999 ? 0 : d.perDay } else { autoNumber = d.perDay }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Study options"
        preferredContentSize = CGSize(width: 440, height: 500)
        view.accessibilityIdentifier = "shell-card-options-sheet"
        if !pushed {
            navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        onClose?()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? rows.count : 1 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? (key == "*" ? "Today’s cards" : key) : nil
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? "Fill-in-the-blank and picture cards stay question first.\nCards that aren’t due are practice: their dates don’t change." : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var conf = cell.defaultContentConfiguration()
        if ip.section == 1 {
            conf.text = "Reset to normal"
            conf.textProperties.color = view.tintColor
            cell.contentConfiguration = conf
            cell.accessibilityIdentifier = "shell-card-options-reset"
            cell.accessibilityTraits = .button
            return cell
        }
        let row: String = rows[ip.row]
        let names: [String: String] = ["order": "Order", "count": "Cards each time", "new": "New cards a day", "show": "Show first", "which": "Which cards"]
        conf.text = names[row]
        cell.contentConfiguration = conf
        cell.selectionStyle = .none
        var c = UIButton.Configuration.plain()
        c.title = shown(row)
        c.image = UIImage(systemName: "chevron.up.chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        c.imagePlacement = .trailing
        c.imagePadding = 6
        c.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 0)
        let b = UIButton(configuration: c)
        b.menu = UIMenu(children: actions(row))
        b.showsMenuAsPrimaryAction = true
        b.accessibilityIdentifier = "shell-card-option-\(row)"
        b.accessibilityLabel = "\(names[row] ?? row): \(shown(row))"
        b.sizeToFit()
        cell.accessoryView = b
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        if ip.section == 1 { reset() }
    }

    private func shown(_ row: String) -> String {
        switch row {
        case "order": return choice.order == "random" ? "Random" : choice.order == "deck" ? "Deck order" : "Due first"
        case "count": return choice.count == 0 ? "All" : "\(choice.count)"
        case "new":
            guard let n = newADay else { return autoNumber > 0 ? "Auto (\(autoNumber))" : "Auto" }
            return n == 0 ? "No limit" : "\(n)"
        case "show": return choice.show == "back" ? "Answer" : choice.show == "mixed" ? "Mixed" : "Question"
        default: return choice.which == "all" ? "All cards" : choice.which == "hard" ? "Only hard ones" : "Due now"
        }
    }

    private func actions(_ row: String) -> [UIMenuElement] {
        func pick(_ title: String, _ on: Bool, _ run: @escaping () -> Void) -> UIAction {
            UIAction(title: title, state: on ? .on : .off) { _ in run() }
        }
        switch row {
        case "order":
            let list: [(String, String)] = [("Due first", "due"), ("Random", "random"), ("Deck order", "deck")]
            return list.map { (p: (String, String)) -> UIAction in
                let v: String = p.1
                return pick(p.0, choice.order == v) { [weak self] in self?.set("order", v) }
            }
        case "count":
            let usual: [Int] = [0, 10, 20, 50, 100]
            var list: [UIMenuElement] = usual.map { (n: Int) -> UIAction in
                pick(n == 0 ? "All" : "\(n)", choice.count == n) { [weak self] in self?.setCount(n) }
            }
            list.append(pick(usual.contains(choice.count) ? "Other…" : "Other… (\(choice.count))", !usual.contains(choice.count)) { [weak self] in self?.askCount() })
            return list
        case "new":
            var list: [UIMenuElement] = [pick("Auto", newADay == nil) { [weak self] in self?.setNew(nil) },
                                         pick("No limit", newADay == 0) { [weak self] in self?.setNew(0) }]
            var numbers: [Int] = [5, 10, 20, 50]
            // (one chosen from the deck's menu)
            if let n = newADay, n > 0, !numbers.contains(n) { numbers = (numbers + [n]).sorted() }
            for n in numbers { list.append(pick("\(n)", newADay == n) { [weak self] in self?.setNew(n) }) }
            return list
        case "show":
            let list: [(String, String)] = [("Question", "front"), ("Answer", "back"), ("Mixed", "mixed")]
            return list.map { (p: (String, String)) -> UIAction in
                let v: String = p.1
                return pick(p.0, choice.show == v) { [weak self] in self?.set("show", v) }
            }
        default:
            let list: [(String, String)] = [("Due now", "due"), ("All cards", "all"), ("Only hard ones", "hard")]
            return list.map { (p: (String, String)) -> UIAction in
                let v: String = p.1
                return pick(p.0, choice.which == v) { [weak self] in self?.set("which", v) }
            }
        }
    }

    /// "order", "show" or "which"
    func set(_ what: String, _ v: String) {
        if what == "order" { choice.order = v } else if what == "show" { choice.show = v } else { choice.which = v }
        save([what: v])
        changed(what)
    }

    func setCount(_ n: Int) {
        choice.count = n
        save(["count": n])
        changed("count")
    }

    private func setNew(_ n: Int?) {
        newADay = n
        if let v = n { OrbitShell.command("deckPace", ["deck": key, "n": v]) } else { OrbitShell.command("deckPace", ["deck": key]) }
        changed("new")
    }

    private func save(_ patch: [String: Any]) { OrbitShell.command("deckStudy", ["deck": key, "patch": patch]) }

    private func changed(_ what: String) {
        tableView.reloadData()
        onChange?(choice, what)
    }

    func reset() {
        choice = ShellCardChoice()
        OrbitShell.command("deckStudy", ["deck": key, "reset": true])
        if key != "*" {
            newADay = nil
            OrbitShell.command("deckPace", ["deck": key])
        }
        // ("new": everything is picked again)
        changed("new")
        onChange?(choice, "show")
    }

    private func askCount() {
        let a = UIAlertController(title: "Cards each time", message: nil, preferredStyle: .alert)
        let now = choice.count
        a.addTextField { $0.keyboardType = .numberPad; $0.placeholder = "Like 30"; $0.text = now > 0 ? "\(now)" : "" }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak a] _ in
            guard let n = Int(a?.textFields?.first?.text ?? ""), n > 0 else { return }
            self?.setCount(min(999, n))
        })
        present(a, animated: true)
    }
}
