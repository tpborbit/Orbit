import UIKit
import UserNotifications

/// Flashcards: Today's "Flashcards" card (decks, how many are due, Study), adding cards by typing or pasting
/// "question :: answer" lines, studying them one at a time (Show answer → Again / Hard / Good / Easy, which
/// sets when each comes back: features/cards/cards.ts), and a deck's list of cards to change or remove.
extension ShellPage {
    /// `due`: what Study offers now (every review that's due, and today's share of new cards); `more`: the new cards
    /// waiting behind "Study more"
    struct CardDeck {
        var name: String
        var total = 0, due = 0, fresh = 0, learnt = 0
        var more = 0
        /// new cards: a day, how many of them are offered now, and what sets the pace ("set", "exam" or "usual")
        var perDay = 20, newToday = 0
        var pace = "usual", examTitle = ""
        init(name: String) { self.name = name }
    }

    /// never answered yet; a forgotten card is a review, not a new card (features/cards/pace.ts neverStudied)
    static func neverStudied(_ c: [String: Any]) -> Bool {
        guard c.num("reps") == 0, c.num("interval") == 0, c.num("lapses") == 0 else { return false }
        return c.str("reviewedOn").isEmpty && c.str("started").isEmpty
    }

    /// each deck's counts today: the same rules as pace.ts, counted here so they're right the moment the day changes
    static func cardDecks(_ cards: [[String: Any]]) -> [CardDeck] {
        let today = ShellDates.key()
        var by: [String: CardDeck] = [:]
        var waiting: [String: Int] = [:]
        var started: [String: Int] = [:]
        for c in cards {
            let name = c.str("deck")
            var d = by[name] ?? CardDeck(name: name)
            d.total += 1
            let isNew = neverStudied(c)
            if c.str("due") <= today {
                if isNew { waiting[name, default: 0] += 1 } else { d.due += 1 }
            }
            if c.str("started") == today { started[name, default: 0] += 1 }
            if isNew { d.fresh += 1 }
            if c.num("interval") >= 21 { d.learnt += 1 }
            by[name] = d
        }
        let info = OrbitShell.state.raw["cardsInfo"] as? [String: Any]
        for x in info?["decks"] as? [[String: Any]] ?? [] {
            let name = x.str("deck")
            guard var d = by[name], x["perDay"] != nil else { continue }
            d.perDay = Int(x.num("perDay"))
            d.pace = x.str("pace")
            d.examTitle = x.str("examTitle")
            by[name] = d
        }
        for (name, n) in waiting {
            guard var d = by[name] else { continue }
            d.newToday = max(0, min(n, d.perDay - (started[name] ?? 0)))
            d.due += d.newToday
            d.more = n - d.newToday
            by[name] = d
        }
        return by.values.sorted { ($0.due, $1.name) > ($1.due, $0.name) }
    }

    /// the cards to study in a deck: reviews first (the longest waiting first), then today's share of new ones in the
    /// order they were added; `more`: every new card that's waiting
    static func dueCards(_ cards: [[String: Any]], deck: String, more: Bool = false) -> [[String: Any]] {
        let today = ShellDates.key()
        let mine = cards.filter { $0.str("deck") == deck }
        let due = mine.filter { $0.str("due") <= today }
        let reviews = due.filter { !neverStudied($0) }.sorted { $0.str("due") < $1.str("due") }
        let fresh = due.filter { neverStudied($0) }.sorted { $0.str("created") < $1.str("created") }
        if more { return reviews + fresh }
        let share = cardDecks(mine).first?.newToday ?? 0
        return reviews + Array(fresh.prefix(share))
    }

    func flashcardsCard() -> UIView {
        let decks = ShellPage.cardDecks(st.cards)
        var body: [UIView] = []
        if decks.isEmpty {
            body.append(empty("Learn terms, drugs and definitions with flashcards that come back just before you’d forget them. Type or paste one card per line: “Atropine :: muscarinic antagonist”."))
            body.append(row([button("New deck", symbol: "plus.rectangle.on.rectangle", primary: true) { [weak self] in self?.openCardsAdd(deck: nil) }, spacer()]))
        } else {
            let due = decks.reduce(0) { $0 + $1.due }
            let today = ShellDates.key()
            let done = st.cards.filter { $0.str("reviewedOn") == today }.count
            var head = due == 0 ? "All caught up — nothing to review today" : "\(due) card\(due == 1 ? "" : "s") to review today"
            if done > 0 { head += " · \(done) studied" }
            body.append(label(head, t.font(14, .medium), due == 0 ? t.text2 : t.text))
            for d in decks.prefix(5) { body.append(deckRow(d)) }
            if decks.count > 5 { body.append(label("+ \(decks.count - 5) more decks", t.font(13), t.text2)) }
            body.append(reminderRow())
        }
        var action: (String, () -> Void)?
        if !decks.isEmpty { action = ("New deck", { [weak self] in self?.openCardsAdd(deck: nil) }) }
        return card("Flashcards", action: action, body)
    }

    private func deckRow(_ d: CardDeck) -> UIView {
        let iv = UIImageView(image: UIImage(systemName: "rectangle.on.rectangle.angled"))
        iv.tintColor = t.accentText
        iv.contentMode = .scaleAspectFit
        let icon = sized(iv, w: 28, h: 28)
        var info = "\(d.total) card\(d.total == 1 ? "" : "s")"
        if d.due > 0 { info = "\(d.due) due · " + info }
        if d.learnt > 0 { info += " · \(d.learnt) learnt" }
        let text = column([label(d.name, t.font(15, .semibold), t.text), label(info, t.font(12), d.due > 0 ? t.accentText : t.text2)], spacing: 2)
        let study = button(d.due > 0 ? "Study" : "Done", symbol: d.due > 0 ? "play.fill" : "checkmark", primary: d.due > 0) { [weak self] in self?.openCardStudy(deck: d.name) }
        study.isEnabled = d.due > 0
        study.accessibilityIdentifier = "shell-cards-study"
        let more = UIButton(type: .system)
        more.setImage(UIImage(systemName: "ellipsis.circle"), for: .normal)
        more.tintColor = t.text2
        more.accessibilityLabel = "\(d.name) options"
        let name = d.name
        more.menu = UIMenu(children: [
            UIAction(title: "Add cards…", image: UIImage(systemName: "plus")) { [weak self] _ in self?.openCardsAdd(deck: name) },
            UIAction(title: "See all cards", image: UIImage(systemName: "list.bullet")) { [weak self] _ in self?.openDeckCards(deck: name) },
            UIAction(title: "Study all now", image: UIImage(systemName: "rectangle.stack")) { [weak self] _ in self?.openCardStudy(deck: name, all: true) },
            UIAction(title: "Study options…", image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in self?.openCardOptions(deck: name) },
            UIAction(title: "Quiz (multiple choice)", image: UIImage(systemName: "list.bullet.circle"), attributes: d.total < 4 ? .disabled : []) { [weak self] _ in self?.openCardQuiz(deck: name) },
            UIAction(title: "Share deck…", image: UIImage(systemName: "square.and.arrow.up")) { [weak self, weak more] _ in if let more = more { self?.shareDeck(name, from: more) } },
            UIAction(title: "Rename…", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.renameDeck(name) },
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Start over", image: UIImage(systemName: "arrow.counterclockwise")) { _ in OrbitShell.command("deckReset", ["deck": name]) },
                UIAction(title: "Delete deck", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.confirmDeleteDeck(name, count: d.total) },
            ]),
        ])
        more.showsMenuAsPrimaryAction = true
        return row([ShellTap(row([icon, text])) { [weak self] in self?.openDeckCards(deck: name) }, spacer(), study, sized(more, w: 34, h: 34)], spacing: 10)
    }

    /// "Daily reminder: 20:00" — a notification each day with what's due (ShellStudyReminder)
    private func reminderRow() -> UIView {
        let at = ShellStudyReminder.minute
        let b = UIButton(type: .system)
        var cfg = UIButton.Configuration.plain()
        cfg.image = UIImage(systemName: at == nil ? "bell" : "bell.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        cfg.imagePadding = 6
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
        var title = AttributedString(at.map { "Daily reminder · " + ShellStudyReminder.text($0) } ?? "Remind me to study each day")
        title.font = t.font(13, .semibold)
        cfg.attributedTitle = title
        cfg.baseForegroundColor = at == nil ? t.text2 : t.accentText
        b.configuration = cfg
        b.accessibilityIdentifier = "shell-cards-remind"
        let times = [8 * 60, 12 * 60, 17 * 60, 19 * 60, 20 * 60, 21 * 60]
        var items: [UIMenuElement] = times.map { m in
            UIAction(title: ShellStudyReminder.text(m), state: at == m ? .on : .off) { [weak self] _ in
                ShellStudyReminder.minute = m
                ShellStudyReminder.schedule(OrbitShell.state)
                self?.root?.toast("Each day at \(ShellStudyReminder.text(m)): what’s due to study")
                self?.root?.refreshPage()
            }
        }
        if at != nil {
            items.append(UIMenu(options: .displayInline, children: [UIAction(title: "Turn off", image: UIImage(systemName: "bell.slash"), attributes: .destructive) { [weak self] _ in
                ShellStudyReminder.minute = nil
                ShellStudyReminder.schedule(OrbitShell.state)
                self?.root?.refreshPage()
            }]))
        }
        b.menu = UIMenu(title: "A notification with the flashcards and page reviews due that day", children: items)
        b.showsMenuAsPrimaryAction = true
        b.contentHorizontalAlignment = .leading
        return b
    }

    func openCardsAdd(deck: String?) {
        let nav = UINavigationController(rootViewController: ShellCardsAdd(deck: deck, decks: ShellPage.cardDecks(st.cards).map { $0.name }))
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }

    /// `more`: today's cards and every new card still waiting; `answerFirst`: the answer is shown and you say the question
    func openCardStudy(deck: String, all: Bool = false, more: Bool = false, answerFirst: Bool = false) {
        var choice: ShellCardChoice = ShellCardChoice.saved(deck)
        // (asked for from the menu: this time only)
        if all { choice.which = "all"; choice.count = 0 }
        if more { choice.which = "due" }
        if answerFirst { choice.show = "back" }
        presentCardStudy(title: deck, key: deck, choice: choice, more: more, scope: deck)
    }

    /// `key`: whose options these are (a deck, or "*" for every deck)
    func presentCardStudy(title: String, key: String, choice: ShellCardChoice, more: Bool, scope: String?) {
        let seed = UInt64.random(in: UInt64.min ... UInt64.max)
        let list: [[String: Any]] = ShellPage.cardSession(st.cards, key: key, choice: choice, more: more, seed: seed)
        // (no hard cards, say: the sheet says so and offers the options)
        guard !list.isEmpty || (choice.which != "due" && st.cards.contains { key == "*" || $0.str("deck") == key }) else { return }
        let vc = ShellCardStudy(deck: title, cards: list, theme: t, scope: scope, key: key, choice: choice, more: more, seed: seed)
        root?.present(vc)
    }

    func openCardOptions(deck: String) {
        let nav = UINavigationController(rootViewController: ShellCardOptions(key: deck, choice: ShellCardChoice.saved(deck)))
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }

    func openDeckCards(deck: String) {
        let nav = UINavigationController(rootViewController: ShellDeckCards(deck: deck))
        nav.modalPresentationStyle = .formSheet
        root?.present(nav)
    }

    /// the deck as text, one "front :: back" per line: a classmate pastes it into New deck
    func shareDeck(_ name: String, from: UIView) {
        let lines = st.cards.filter { $0.str("deck") == name }.sorted { $0.str("created") < $1.str("created") }
            .map { $0.str("front").replacingOccurrences(of: "\n", with: " ") + " :: " + $0.str("back").replacingOccurrences(of: "\n", with: " ") }
        guard !lines.isEmpty else { return }
        let text = lines.joined(separator: "\n")
        let vc = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = from
        vc.popoverPresentationController?.sourceRect = from.bounds
        root?.present(vc)
    }

    func renameDeck(_ name: String) {
        let a = UIAlertController(title: "Rename deck", message: nil, preferredStyle: .alert)
        a.addTextField { $0.text = name; $0.clearButtonMode = .whileEditing; $0.autocapitalizationType = .sentences }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Rename", style: .default) { _ in
            let to = a.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            if !to.isEmpty && to != name { OrbitShell.command("deckRename", ["from": name, "to": to]) }
        })
        root?.present(a)
    }

    func confirmDeleteDeck(_ name: String, count: Int) {
        let a = UIAlertController(title: "Delete “\(name)”?", message: "Its \(count) card\(count == 1 ? "" : "s") will be deleted.", preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in OrbitShell.command("deckDelete", ["deck": name]) })
        root?.present(a)
    }

    /// "3d", "2w", "4mo": how long until a card comes back
    static func cardGap(_ days: Int) -> String {
        if days <= 0 { return "now" }
        if days < 14 { return "\(days)d" }
        if days < 60 { return "\(Int((Double(days) / 7).rounded()))w" }
        if days < 365 { return "\(Int((Double(days) / 30).rounded()))mo" }
        return "1y"
    }
}

extension ShellState {
    var cards: [[String: Any]] { raw["cards"] as? [[String: Any]] ?? [] }
}

/// New deck / add cards: the deck's name and a box to type or paste cards in, one per line
final class ShellCardsAdd: UIViewController, UITextViewDelegate {
    private let deck: String?
    private let decks: [String]
    private let name = UITextField()
    private let box = UITextView()
    private let hint = UILabel()

    init(deck: String?, decks: [String]) {
        self.deck = deck
        self.decks = decks
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        title = deck == nil ? "New deck" : "Add cards"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let add = UIBarButtonItem(title: "Add", primaryAction: UIAction { [weak self] _ in self?.save() })
        add.style = .done
        add.isEnabled = false
        navigationItem.rightBarButtonItem = add
        preferredContentSize = CGSize(width: 540, height: 620)

        name.placeholder = "Deck name, like “Pharmacology L14”"
        name.text = deck
        name.font = .systemFont(ofSize: 17, weight: .semibold)
        name.borderStyle = .roundedRect
        name.clearButtonMode = .whileEditing
        name.autocapitalizationType = .sentences
        name.isEnabled = deck == nil
        name.accessibilityIdentifier = "shell-cards-deck"
        name.addAction(UIAction { [weak self] _ in self?.update() }, for: .editingChanged)

        box.font = .systemFont(ofSize: 16)
        box.backgroundColor = .secondarySystemGroupedBackground
        box.layer.cornerRadius = 10
        box.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 8)
        box.delegate = self
        box.autocapitalizationType = .sentences
        box.accessibilityIdentifier = "shell-cards-text"
        box.accessibilityLabel = "Cards, one per line: question :: answer"

        hint.font = .systemFont(ofSize: 13)
        hint.textColor = .secondaryLabel
        hint.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [name, box, hint])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -12),
            name.heightAnchor.constraint(equalToConstant: 44),
        ])
        update()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if deck == nil { name.becomeFirstResponder() } else { box.becomeFirstResponder() }
    }

    func textViewDidChange(_ textView: UITextView) { update() }

    /// cards in the box, read the same way as features/cards/cards.ts parseCards (a count for the hint)
    private var count: Int {
        let seps = ["::", "\t", " = ", " – ", " — ", " - ", ": ", "=", "—", "–"]
        return box.text.split(whereSeparator: \.isNewline).filter { line in
            guard let s = seps.first(where: { line.contains($0) }), let r = line.range(of: s) else { return false }
            return !line[..<r.lowerBound].trimmingCharacters(in: .whitespaces).isEmpty && !line[r.upperBound...].trimmingCharacters(in: .whitespaces).isEmpty
        }.count
    }

    private func update() {
        let n = count
        hint.text = n == 0
            ? "One card per line: the question, “::” (or a dash or “=”), then the answer.\nAtropine :: muscarinic antagonist\nยาลดไข้ – พาราเซตามอล\nYou can paste a list from your notes."
            : "\(n) card\(n == 1 ? "" : "s") ready. New cards come back today; each answer then sets when you see the card again."
        let named = !(name.text ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        navigationItem.rightBarButtonItem?.isEnabled = n > 0 && named
        navigationItem.rightBarButtonItem?.title = n > 0 ? "Add \(n)" : "Add"
    }

    private func save() {
        let deck = (name.text ?? "").trimmingCharacters(in: .whitespaces)
        OrbitShell.command("cardsAdd", ["deck": deck, "text": box.text ?? ""])
        dismiss(animated: true)
    }
}

extension ShellTheme {
    /// a system colour as words on its own pale tint: orange or green alone is too faint to read there
    func cardInk(_ c: UIColor) -> UIColor {
        let k: UIColor = c.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard !dark, k.getRed(&r, green: &g, blue: &b, alpha: &a) else { return k }
        return UIColor(red: r * 0.58, green: g * 0.58, blue: b * 0.58, alpha: a)
    }
}

/// studying a deck: the question; Show answer (or space); then Again / Hard / Good / Easy (or 1–4). Undo takes back
/// the last answer, Skip puts a card at the end without answering it. At the end: how it went, and the forgotten
/// ones to practise (practice changes no card's schedule).
final class ShellCardStudy: UIViewController {
    /// where things stood before an answer or a skip
    private struct Step {
        let queue: [[String: Any]]
        let reviewed: Int
        let forgot: [String]
        let revealed: Bool
        /// the card whose answer Orbit was told
        let rated: String?
        let total: Int
        let answered: Set<String>
        /// how many times the options had changed
        let generation: Int
    }

    private(set) var queue: [[String: Any]]
    private let deck: String
    /// the deck "Study more" looks in (nil: all of them)
    private let scope: String?
    /// whose options these are (a deck, or "*"), and what they are now
    private let optionsKey: String
    private(set) var choice: ShellCardChoice
    private var generation = 0
    /// with every new card that's waiting
    private let studyMore: Bool
    /// one shuffle for this sitting
    private let seed: UInt64
    /// answered and not coming back
    private var answered: Set<String> = []
    /// new cards a day was changed: the cards are picked again when the new count arrives
    private var watchingPace = false
    private var undone = ""
    /// fills the whole iPad (remembered)
    private(set) var full: Bool
    private var switching = false
    static var wantsFull: Bool {
        get { UserDefaults.standard.bool(forKey: "orbit-card-full") }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-card-full") }
    }
    private let theme: ShellTheme
    private var total: Int
    /// all of this session's cards, for practising some of them again
    private var cards: [[String: Any]]
    private var reviewed = 0
    private(set) var forgot: [String] = []
    private(set) var practice = false
    private var revealed = false
    private var history: [Step] = []
    /// time spent on the cards (a card left open for a phone call counts a minute at most)
    private var spent: TimeInterval = 0
    private var shownAt = Date()
    private let progress = UIProgressView(progressViewStyle: .default)
    private let counter = UILabel()
    private let headingLabel = UILabel()
    private let fullButton = ShellHitButton(frame: .zero)
    private let optionsButton = ShellHitButton(frame: .zero)
    private var showHeight: NSLayoutConstraint?
    private var gradesHeight: NSLayoutConstraint?
    private let panel = UIView()
    private let inner = UIStackView()
    private let front = UILabel()
    private let line = UIView()
    private let back = UILabel()
    /// pictures on the card (Anki decks often have them), under each side's text
    private let frontPics = UIStackView()
    private let backPics = UIStackView()
    /// the notebook page it was made from, on the answer side
    private let sourceButton = ShellHitButton(frame: .zero)
    private let show = UIButton(type: .system)
    private let grades = UIStackView()
    private let undoButton = ShellHitButton(frame: .zero)
    private let skipButton = ShellHitButton(frame: .zero)
    private let doneBox = UIStackView()
    /// while studying, the card takes all the room there is
    private var fills: NSLayoutConstraint?

    init(deck: String, cards: [[String: Any]], theme: ShellTheme, scope: String? = nil, key: String? = nil, choice: ShellCardChoice = ShellCardChoice(), more: Bool = false, seed: UInt64 = 0) {
        self.deck = deck
        self.queue = cards
        self.cards = cards
        self.total = cards.count
        self.theme = theme
        self.scope = scope
        self.optionsKey = key ?? scope ?? cards.first?.str("deck") ?? "*"
        self.choice = choice
        self.studyMore = more
        self.seed = seed
        self.full = ShellCardStudy.wantsFull
        super.init(nibName: nil, bundle: nil)
        applyStyle()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func applyStyle() {
        // (over, not instead of, what's under it: the web app keeps running to save the answers)
        modalPresentationStyle = full ? .overFullScreen : .formSheet
        modalPresentationCapturesStatusBarAppearance = full
    }

    // (the clock stays: hidden, the top row slid up under it on some iPads)
    override var prefersStatusBarHidden: Bool { false }
    override var prefersHomeIndicatorAutoHidden: Bool { full }

    override var canBecomeFirstResponder: Bool { true }
    override var keyCommands: [UIKeyCommand]? {
        var keys: [UIKeyCommand] = [UIKeyCommand(input: " ", modifierFlags: [], action: #selector(key(_:)))]
        for i in 1...4 { keys.append(UIKeyCommand(input: "\(i)", modifierFlags: [], action: #selector(key(_:)))) }
        let undoKey = UIKeyCommand(input: "z", modifierFlags: .command, action: #selector(undoPressed))
        undoKey.discoverabilityTitle = "Undo the last answer"
        let skipKey = UIKeyCommand(input: "s", modifierFlags: [], action: #selector(skipPressed))
        skipKey.discoverabilityTitle = "Skip for now"
        keys.append(undoKey)
        keys.append(skipKey)
        let esc = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escPressed))
        esc.discoverabilityTitle = full ? "Leave full screen" : "Close"
        keys.append(esc)
        return keys
    }

    @objc private func undoPressed() { undo() }
    @objc private func skipPressed() { skip() }
    @objc private func escPressed() { if full { toggleFull() } else { dismiss(animated: true) } }
    @objc private func key(_ k: UIKeyCommand) {
        if k.input == " " {
            if revealed { grade(2) } else { reveal() }
        } else if revealed, let n = Int(k.input ?? "") {
            if let c = queue.first, isPractice(c) {
                if n <= 2 { grade(n == 1 ? 0 : 2) }
            } else {
                grade(n - 1)
            }
        }
    }

    /// Undo and Skip: words with a small symbol, quiet beside the answers
    private func quiet(_ b: UIButton, _ title: String, _ symbol: String, _ id: String, _ run: @escaping () -> Void) {
        var c = UIButton.Configuration.plain()
        var words = AttributedString(title)
        words.font = theme.font(14, .medium)
        c.attributedTitle = words
        c.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        c.imagePadding = 6
        c.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4)
        c.baseForegroundColor = theme.text2
        b.configuration = c
        b.accessibilityIdentifier = id
        b.addAction(UIAction { _ in run() }, for: .touchUpInside)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // (taller when there are pictures to look at)
        let pictures = queue.contains { $0.num("img") > 0 }
        preferredContentSize = CGSize(width: 620, height: pictures ? 760 : 640)
        view.backgroundColor = theme.bg
        view.accessibilityIdentifier = "shell-card-study"
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        close.tintColor = theme.text3
        close.accessibilityLabel = "Close"
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        close.setContentCompressionResistancePriority(.required, for: .horizontal)
        headingLabel.font = theme.font(17, .semibold)
        headingLabel.textColor = theme.text
        headingLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        fillHeading()
        topButton(optionsButton, "slider.horizontal.3", "Study options", "shell-card-options") { [weak self] in self?.openOptions() }
        topButton(fullButton, "arrow.up.left.and.arrow.down.right", "Full screen", "shell-card-full") { [weak self] in self?.toggleFull() }
        counter.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        counter.textColor = theme.text2
        counter.accessibilityIdentifier = "shell-card-counter"
        progress.progressTintColor = theme.accent
        progress.trackTintColor = theme.separator

        panel.backgroundColor = theme.panel
        panel.layer.cornerRadius = theme.paper ? 6 : 22
        panel.layer.cornerCurve = .continuous
        if theme.paper { panel.layer.borderWidth = 1; panel.layer.borderColor = theme.pInk.cgColor } else {
            panel.layer.shadowColor = UIColor.black.cgColor
            panel.layer.shadowOpacity = theme.dark ? 0.35 : 0.08
            panel.layer.shadowRadius = 18
            panel.layer.shadowOffset = CGSize(width: 0, height: 6)
        }
        for (l, size, color) in [(front, CGFloat(26), theme.text), (back, CGFloat(21), theme.accentText)] {
            l.font = theme.font(size, l === front ? .semibold : .regular)
            l.textColor = color
            l.numberOfLines = 0
            l.textAlignment = .center
            l.adjustsFontSizeToFitWidth = true
            l.minimumScaleFactor = 0.5
        }
        front.accessibilityIdentifier = "shell-card-front"
        back.accessibilityIdentifier = "shell-card-back"
        line.backgroundColor = theme.separator
        for p in [frontPics, backPics] {
            p.axis = .horizontal
            p.spacing = 10
            p.alignment = .center
            p.distribution = .fillProportionally
        }
        [front, frontPics, line, back, backPics].forEach { inner.addArrangedSubview($0) }
        inner.axis = .vertical
        inner.spacing = 22
        inner.alignment = .fill
        inner.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(inner)
        sourceButton.accessibilityIdentifier = "shell-card-source"
        sourceButton.isHidden = true
        sourceButton.translatesAutoresizingMaskIntoConstraints = false
        sourceButton.addAction(UIAction { [weak self] _ in self?.openSource() }, for: .touchUpInside)
        panel.addSubview(sourceButton)
        panel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapPanel)))

        var cfg = UIButton.Configuration.filled()
        cfg.title = "Show answer"
        cfg.baseBackgroundColor = theme.accent
        cfg.baseForegroundColor = theme.onAccent
        cfg.cornerStyle = .large
        cfg.buttonSize = .large
        show.configuration = cfg
        show.accessibilityIdentifier = "shell-card-show"
        show.addAction(UIAction { [weak self] _ in self?.reveal() }, for: .touchUpInside)

        grades.axis = .horizontal
        grades.spacing = 10
        grades.distribution = .fillEqually

        quiet(undoButton, "Undo", "arrow.uturn.backward", "shell-card-undo") { [weak self] in self?.undo() }
        undoButton.accessibilityLabel = "Undo the last answer"
        quiet(skipButton, "Skip for now", "arrow.right.to.line", "shell-card-skip") { [weak self] in self?.skip() }
        let bar = UIStackView(arrangedSubviews: [undoButton, UIView(), skipButton])
        bar.alignment = .center
        bar.translatesAutoresizingMaskIntoConstraints = false

        doneBox.axis = .vertical
        doneBox.spacing = 10
        doneBox.alignment = .center
        doneBox.isHidden = true
        doneBox.accessibilityIdentifier = "shell-card-done"
        doneBox.translatesAutoresizingMaskIntoConstraints = false

        let top = UIStackView(arrangedSubviews: [headingLabel, UIView(), counter, optionsButton, fullButton, close])
        top.spacing = 10
        top.alignment = .center
        let main = UIStackView(arrangedSubviews: [top, progress, panel, show, grades])
        main.axis = .vertical
        main.spacing = 16
        main.setCustomSpacing(22, after: progress)
        main.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(main)
        view.addSubview(bar)
        view.addSubview(doneBox)
        // the finish sits in the middle of what the card leaves free
        let free = UILayoutGuide()
        view.addLayoutGuide(free)
        let tall = panel.heightAnchor.constraint(greaterThanOrEqualToConstant: 260)
        tall.priority = UILayoutPriority(900)
        let fills = main.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -8)
        self.fills = fills
        let safe = view.safeAreaLayoutGuide
        // as wide as there is, up to a comfortable measure
        let wide = main.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -48)
        wide.priority = UILayoutPriority(999)
        let showHeight = show.heightAnchor.constraint(equalToConstant: 60)
        let gradesHeight = grades.heightAnchor.constraint(equalToConstant: 60)
        self.showHeight = showHeight
        self.gradesHeight = gradesHeight
        NSLayoutConstraint.activate([
            main.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            main.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -48),
            main.widthAnchor.constraint(lessThanOrEqualToConstant: 780),
            wide,
            main.topAnchor.constraint(equalTo: safe.topAnchor, constant: 18),
            top.heightAnchor.constraint(equalToConstant: 34),
            fills,
            bar.leadingAnchor.constraint(equalTo: main.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: main.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12),
            bar.heightAnchor.constraint(equalToConstant: 36),
            tall,
            showHeight,
            gradesHeight,
        ])
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 28),
            inner.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -28),
            inner.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
            inner.bottomAnchor.constraint(lessThanOrEqualTo: panel.bottomAnchor, constant: -48),
            line.heightAnchor.constraint(equalToConstant: 1),
            sourceButton.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
            sourceButton.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -10),
            sourceButton.leadingAnchor.constraint(greaterThanOrEqualTo: panel.leadingAnchor, constant: 20),
            free.topAnchor.constraint(equalTo: progress.bottomAnchor, constant: 12),
            free.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -8),
            doneBox.leadingAnchor.constraint(equalTo: main.leadingAnchor),
            doneBox.trailingAnchor.constraint(equalTo: main.trailingAnchor),
            doneBox.centerYAnchor.constraint(equalTo: free.centerYAnchor),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged), name: OrbitShell.changed, object: nil)
        applyFull()
        showCard()
    }

    private func topButton(_ b: UIButton, _ symbol: String, _ label: String, _ id: String, _ run: @escaping () -> Void) {
        b.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
        b.tintColor = theme.text2
        b.accessibilityLabel = label
        b.accessibilityIdentifier = id
        b.widthAnchor.constraint(equalToConstant: 34).isActive = true
        b.addAction(UIAction { _ in run() }, for: .touchUpInside)
    }

    private func fillHeading() {
        let side: String = choice.show == "back" ? " · answer first" : choice.show == "mixed" ? " · mixed" : ""
        headingLabel.text = deck + side
    }

    // MARK: full screen

    private func applyFull() {
        let symbol = full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
        fullButton.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
        fullButton.accessibilityLabel = full ? "Leave full screen" : "Full screen"
        showHeight?.constant = full ? 72 : 60
        gradesHeight?.constant = full ? 72 : 60
    }

    /// a presented screen can't change its kind: it closes and opens again, the same one, so nothing is lost
    func toggleFull() {
        guard !switching, let host = presentingViewController else { return }
        switching = true
        full.toggle()
        ShellCardStudy.wantsFull = full
        dismiss(animated: false) { [self] in
            applyStyle()
            applyFull()
            restyle()
            host.present(self, animated: false) { [self] in
                switching = false
                setNeedsStatusBarAppearanceUpdate()
                setNeedsUpdateOfHomeIndicatorAutoHidden()
                becomeFirstResponder()
            }
        }
    }

    /// the card on screen again at the new size; answered or not stays as it is
    private func restyle() {
        guard let c = queue.first else { return }
        paintCard(c)
        if revealed, c["cover"] is [String: Any] { fillPictures(c, shown: true) }
        backPics.isHidden = !revealed || backPics.arrangedSubviews.isEmpty
    }

    // MARK: study options

    func openOptions() {
        let options = ShellCardOptions(key: optionsKey, choice: choice)
        options.onChange = { [weak self] (c: ShellCardChoice, what: String) in self?.apply(c, what) }
        options.onClose = { [weak self] in _ = self?.becomeFirstResponder() }
        let nav = UINavigationController(rootViewController: options)
        nav.modalPresentationStyle = .formSheet
        nav.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        nav.view.tintColor = view.tintColor
        nav.navigationBar.tintColor = view.tintColor
        present(nav, animated: true)
    }

    /// a change applies at once; what has been answered stays answered
    func apply(_ new: ShellCardChoice, _ what: String) {
        choice = new
        fillHeading()
        if what == "show" {
            let was = revealed
            showCard()
            if was { reveal() }
            return
        }
        generation += 1
        if what == "new" { watchingPace = true }
        repick(fromState: false)
    }

    @objc private func stateChanged() {
        guard watchingPace, isViewLoaded else { return }
        repick(fromState: true)
    }

    private func repick(fromState: Bool) {
        let was = revealed
        let current: String = queue.first?.str("id") ?? ""
        let before: [String] = queue.map { $0.str("id") }
        pickAgain(keep: queue.first, always: !current.isEmpty && current == undone)
        // (news from the web app that moves nothing leaves the screen alone)
        let after: [String] = queue.map { $0.str("id") }
        if fromState && before == after { return }
        showCard()
        if was && queue.first?.str("id") == current { reveal() }
    }

    /// this round's cards picked again with the options as they are now; `keep` stays on top if it still belongs
    private func pickAgain(keep: [String: Any]?, always: Bool) {
        // (practising the forgotten ones is its own list)
        guard !practice else { return }
        let pool: [[String: Any]] = ShellPage.cardPool(OrbitShell.state.cards, key: optionsKey, which: choice.which, more: studyMore)
        var head: [[String: Any]] = []
        if let k = keep, always || pool.contains(where: { $0.str("id") == k.str("id") }) { head = [k] }
        let top: String = head.first?.str("id") ?? ""
        // forgotten ones still come round again at the end
        let back: [[String: Any]] = queue.filter { forgot.contains($0.str("id")) && !answered.contains($0.str("id")) && $0.str("id") != top }
        let rest: [[String: Any]] = pool.filter { c in
            let id: String = c.str("id")
            return id != top && !answered.contains(id) && !forgot.contains(id)
        }
        var fresh: [[String: Any]] = ShellPage.cardOrdered(rest, order: choice.order, seed: seed)
        if choice.count > 0 { fresh = Array(fresh.prefix(max(0, choice.count - reviewed - back.count - head.count))) }
        queue = head + fresh + back
        total = reviewed + queue.count
        let known = Set(cards.map { $0.str("id") })
        cards += queue.filter { !known.contains($0.str("id")) }
    }

    /// not due yet (All cards, Only hard ones) or a second look: answering changes no dates
    private func isPractice(_ c: [String: Any]) -> Bool { practice || c.str("due") > ShellDates.key() }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    @objc private func tapPanel() { if !revealed { reveal() } }

    /// answer first: words on both sides, and no blank to fill in (those only make sense from the front)
    static func canTurn(_ c: [String: Any]) -> Bool {
        if c["cover"] is [String: Any] || c.num("img") > 0 { return false }
        if c.str("back").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        let blank = "_{3,}|\\[(…|\\.\\.\\.|[^\\]]{0,40}\\?)\\]"
        return c.str("front").range(of: blank, options: .regularExpression) == nil
    }

    private func sides(_ c: [String: Any]) -> (ask: String, answer: String) {
        let turned: Bool = choice.show == "back" || (choice.show == "mixed" && ShellPage.cardMix(seed ^ 0x5A5A, c.str("id")) & 1 == 1)
        if turned, ShellCardStudy.canTurn(c) { return (c.str("back"), c.str("front")) }
        return (c.str("front"), c.str("back"))
    }

    /// `from`: the side the next card comes in from (0: it's just there)
    private func showCard(from dx: CGFloat = 0) {
        undoButton.isEnabled = !history.isEmpty
        guard let c = queue.first else { return finish() }
        revealed = false
        shownAt = Date()
        doneBox.isHidden = true
        panel.isHidden = false
        fills?.isActive = true
        paintCard(c)
        line.isHidden = true
        back.isHidden = true
        backPics.isHidden = true
        sourceButton.isHidden = true
        show.isHidden = false
        grades.isHidden = true
        skipButton.isHidden = false
        skipButton.isEnabled = queue.count > 1
        counter.text = "\(min(reviewed + 1, total)) of \(total)"
        progress.setProgress(Float(reviewed) / Float(max(1, total)), animated: true)
        if dx != 0 { OrbitMotion.arrive(inner, dx: dx, dy: 0) }
        UIAccessibility.post(notification: .layoutChanged, argument: front)
    }

    /// the card's words and pictures, larger in full screen (long text a little less so)
    private func paintCard(_ c: [String: Any]) {
        let s = sides(c)
        let ask: CGFloat = !full ? 26 : s.ask.count < 120 ? 40 : s.ask.count < 300 ? 30 : 24
        let answer: CGFloat = !full ? 21 : s.answer.count < 160 ? 32 : s.answer.count < 400 ? 26 : 21
        front.font = theme.font(ask, .semibold)
        back.font = theme.font(answer, .regular)
        front.attributedText = ShellCardPictures.clozed(s.ask, font: front.font, color: theme.text, blank: theme.accentText)
        back.text = s.answer
        fillPictures(c, shown: false)
    }

    /// the card's pictures; one picture alone gets more room, and covered labels show once the answer is asked for
    private func fillPictures(_ c: [String: Any], shown: Bool) {
        let f = c["fi"] as? [String] ?? [], b = c["bi"] as? [String] ?? []
        let tall = f.count + b.count == 1
        ShellCardPictures.fill(frontPics, ids: f, cover: c["cover"] as? [String: Any], shown: shown, tall: tall, big: full)
        ShellCardPictures.fill(backPics, ids: b, tall: tall, big: full)
    }

    func reveal() {
        guard let c = queue.first, !revealed else { return }
        revealed = true
        if c["cover"] is [String: Any] { fillPictures(c, shown: true) }
        // (a covered label whose word couldn't be read: the picture is the answer)
        back.isHidden = (back.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        backPics.isHidden = backPics.arrangedSubviews.isEmpty
        line.isHidden = back.isHidden && backPics.isHidden
        show.isHidden = true
        fillGrades(c)
        grades.isHidden = false
        showSource(c)
        if !back.isHidden { OrbitMotion.arrive(back, dy: 6) }
        UIAccessibility.post(notification: .layoutChanged, argument: back)
    }

    /// Again / Hard / Good / Easy with when the card comes back; practising: Not yet / Got it
    private func fillGrades(_ c: [String: Any]) {
        grades.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let next: [Int] = (c["next"] as? [NSNumber])?.map { $0.intValue } ?? [0, 1, 1, 3]
        let practice: Bool = isPractice(c)
        let names: [String] = practice ? ["Not yet", "Got it"] : ["Again", "Hard", "Good", "Easy"]
        let tints: [UIColor] = practice ? [.systemRed, .systemGreen] : [.systemRed, .systemOrange, .systemGreen, .systemBlue]
        for (i, name) in names.enumerated() {
            let gap: String = ShellPage.cardGap(i < next.count ? next[i] : 1)
            var cfg = UIButton.Configuration.tinted()
            cfg.title = name
            if !practice { cfg.subtitle = gap }
            cfg.titleAlignment = .center
            cfg.baseBackgroundColor = tints[i]
            cfg.baseForegroundColor = theme.cardInk(tints[i])
            cfg.cornerStyle = .large
            let g: Int = practice && i == 1 ? 2 : i
            let b = UIButton(configuration: cfg, primaryAction: UIAction { [weak self] _ in self?.grade(g) })
            b.accessibilityIdentifier = "shell-card-grade-\(g)"
            b.accessibilityLabel = practice ? name : "\(name), back in \(gap)"
            grades.addArrangedSubview(b)
        }
    }

    // MARK: answering

    private func remember(rated: String?) {
        history.append(Step(queue: queue, reviewed: reviewed, forgot: forgot, revealed: revealed, rated: rated, total: total, answered: answered, generation: generation))
        if history.count > 50 { history.removeFirst() }
        spent += min(60, Date().timeIntervalSince(shownAt))
    }

    func grade(_ g: Int) {
        guard revealed, var c = queue.first else { return }
        let id = c.str("id")
        let justPractice: Bool = isPractice(c)
        remember(rated: justPractice ? nil : id)
        if !justPractice { OrbitShell.command("cardRate", ["id": id, "grade": g]) }
        undone = ""
        queue.removeFirst()
        if g == 0 {
            if !forgot.contains(id) { forgot.append(id) }
            // forgotten: again at the end of this session, as a new card
            c["next"] = [0, 1, 1, 3].map { NSNumber(value: $0) }
            c["reps"] = NSNumber(value: 0)
            queue.append(c)
        } else {
            reviewed += 1
            answered.insert(id)
        }
        UISelectionFeedbackGenerator().selectionChanged()
        showCard(from: 16)
    }

    /// to the end of this session; nothing about the card changes
    func skip() {
        guard queue.count > 1 else { return }
        remember(rated: nil)
        let c = queue.removeFirst()
        queue.append(c)
        showCard(from: 16)
    }

    /// back to how it was before the last answer (its schedule too) or skip
    func undo() {
        guard let s = history.popLast() else { return }
        if let id = s.rated { OrbitShell.command("cardUnrate", ["id": id]) }
        queue = s.queue
        reviewed = s.reviewed
        forgot = s.forgot
        total = s.total
        answered = s.answered
        undone = queue.first?.str("id") ?? ""
        // (the options changed since: the rest is picked again, with this card on top)
        if s.generation != generation { pickAgain(keep: queue.first, always: true) }
        showCard(from: -16)
        // you had seen the answer: straight back to the four buttons
        if s.revealed { reveal() }
    }

    // MARK: where is this from?

    /// the page a card was made from, wherever it is now
    static func source(of c: [String: Any]) -> (doc: ShellDoc, page: Int)? {
        let id = c.str("page")
        guard !id.isEmpty else { return nil }
        let st = OrbitShell.state
        var doc: ShellDoc?
        if let d = st.doc(c.str("doc")), d.pageIds.contains(id) { doc = d }
        // (moved to another notebook)
        if doc == nil { doc = st.docs.first { $0.pageIds.contains(id) } }
        guard let d = doc, let i = d.pageIds.firstIndex(of: id) else { return nil }
        return (d, i + 1)
    }

    private func sourceTitle(_ text: String, _ symbol: String?) {
        var c = UIButton.Configuration.plain()
        var words = AttributedString(text)
        words.font = theme.font(13, .medium)
        c.attributedTitle = words
        if let s = symbol { c.image = UIImage(systemName: s, withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)) }
        c.imagePadding = 6
        c.titleLineBreakMode = .byTruncatingMiddle
        c.baseForegroundColor = symbol == nil ? theme.text2 : theme.accentText
        c.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
        sourceButton.configuration = c
    }

    private func showSource(_ c: [String: Any]) {
        // (cards made before Orbit kept the page: nothing to show)
        guard !c.str("page").isEmpty else { return }
        if let s = ShellCardStudy.source(of: c) {
            sourceTitle("Page \(s.page) · \(s.doc.title)", "book")
            sourceButton.accessibilityLabel = "Where is this from? Page \(s.page) of \(s.doc.title)"
        } else {
            sourceTitle("Where is this from?", "book")
            sourceButton.accessibilityLabel = "Where is this from?"
        }
        sourceButton.isHidden = false
    }

    func openSource() {
        guard let c = queue.first else { return }
        guard let s = ShellCardStudy.source(of: c) else {
            sourceTitle("Its page isn’t in your notebooks any more", nil)
            sourceButton.accessibilityLabel = "Its page isn’t in your notebooks any more"
            OrbitMotion.arrive(sourceButton, dy: 4)
            return
        }
        // every answer so far is saved; the cards left are still there on Today
        let to: [String: Any] = ["id": s.doc.id, "pageId": c.str("page")]
        dismiss(animated: true) { OrbitShell.command("openDoc", to) }
    }

    // MARK: the finish

    /// new cards still waiting beyond today's share
    private func moreCards() -> [[String: Any]] {
        let today = ShellDates.key()
        var out: [[String: Any]] = []
        for c in OrbitShell.state.cards {
            if let d = scope, c.str("deck") != d { continue }
            guard ShellPage.neverStudied(c), c.str("due") <= today, !answered.contains(c.str("id")) else { continue }
            out.append(c)
        }
        return out.sorted { $0.str("created") < $1.str("created") }
    }

    /// another round in the same sheet: the forgotten ones to practise, or more new cards
    private func again(_ list: [[String: Any]], practice: Bool) {
        guard !list.isEmpty else { return }
        self.practice = practice
        queue = list
        cards = list
        total = list.count
        reviewed = 0
        forgot = []
        history = []
        spent = 0
        progress.setProgress(0, animated: false)
        showCard(from: 16)
    }

    func practiseForgotten() {
        let ids = Set(forgot)
        again(cards.filter { ids.contains($0.str("id")) }, practice: true)
    }

    private func finish() {
        revealed = false
        progress.setProgress(1, animated: true)
        counter.text = total == 0 ? "" : "\(total) of \(total)"
        fills?.isActive = false
        panel.isHidden = true
        show.isHidden = true
        grades.isHidden = true
        skipButton.isHidden = true
        fillDone()
        doneBox.isHidden = false
        OrbitMotion.arrive(doneBox, dy: 14)
        if let ring = doneBox.arrangedSubviews.first { OrbitMotion.pop(ring, from: 0.7) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        UIAccessibility.post(notification: .screenChanged, argument: doneBox)
    }

    private func words(_ text: String, _ font: UIFont, _ color: UIColor, _ id: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = font
        l.textColor = color
        l.textAlignment = .center
        l.numberOfLines = 0
        l.accessibilityIdentifier = id
        return l
    }

    /// filled: the one thing to do next
    private func doneButton(_ title: String, filled: Bool, _ id: String, _ run: @escaping () -> Void) -> UIButton {
        var c = filled ? UIButton.Configuration.filled() : UIButton.Configuration.plain()
        c.title = title
        c.cornerStyle = .large
        c.titleLineBreakMode = .byTruncatingTail
        c.baseForegroundColor = filled ? theme.onAccent : theme.accentText
        if filled { c.baseBackgroundColor = theme.accent }
        let b = UIButton(configuration: c, primaryAction: UIAction { _ in run() })
        b.accessibilityIdentifier = id
        b.heightAnchor.constraint(equalToConstant: 48).isActive = true
        b.widthAnchor.constraint(greaterThanOrEqualToConstant: 280).isActive = true
        return b
    }

    /// what this round's limit left for another time
    private func leftOver() -> [[String: Any]] {
        guard !practice, choice.count > 0 else { return [] }
        let pool: [[String: Any]] = ShellPage.cardPool(OrbitShell.state.cards, key: optionsKey, which: choice.which, more: studyMore)
        return ShellPage.cardOrdered(pool.filter { !answered.contains($0.str("id")) }, order: choice.order, seed: seed)
    }

    private func fillDone() {
        doneBox.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if total == 0 {
            let head: String = choice.which == "hard" ? "No hard cards yet" : "No cards to study"
            let none: UILabel = words(head, theme.title(24), theme.text, "shell-card-headline")
            doneBox.addArrangedSubview(none)
            doneBox.setCustomSpacing(24, after: none)
            doneBox.addArrangedSubview(doneButton("Study options", filled: true, "shell-card-change") { [weak self] in self?.openOptions() })
            doneBox.addArrangedSubview(doneButton("Done", filled: false, "shell-card-finished") { [weak self] in self?.dismiss(animated: true) })
            return
        }
        let lost = forgot.count
        let kept = max(0, total - lost)
        let share = CGFloat(kept) / CGFloat(max(1, total))
        // how much was remembered
        let ring = ShellRing()
        ring.line = 11
        ring.color = theme.paper ? theme.pDark : theme.accent
        ring.track = theme.hover
        ring.backgroundColor = .clear
        ring.progress = share
        ring.frame = CGRect(x: 0, y: 0, width: 124, height: 124)
        let pct = words("\(Int((share * 100).rounded()))%", theme.font(27, .bold), theme.text, "shell-card-percent")
        pct.frame = ring.frame
        let box = UIView()
        box.addSubview(ring)
        box.addSubview(pct)
        let ringBox = sized(box, w: 124, h: 124)
        doneBox.addArrangedSubview(ringBox)
        doneBox.setCustomSpacing(18, after: ringBox)

        var head = lost == 0 ? "You remembered every card" : "Well done"
        if practice { head = lost == 0 ? "You’ve got them now" : "Good practice" }
        doneBox.addArrangedSubview(words(head, theme.title(24), theme.text, "shell-card-headline"))
        let tally = lost == 0 ? "\(kept) remembered" : "\(kept) remembered · \(lost) forgotten"
        doneBox.addArrangedSubview(words(tally, theme.font(16, .medium), theme.text, "shell-card-tally"))
        var small: [String] = [spent < 60 ? "Under a minute" : "\(Int((spent / 60).rounded())) min"]
        // (the same streak as on Today)
        let days = OrbitShell.root?.pages["/"]?.streak() ?? 0
        if days > 1 { small.append("\(days)-day streak") }
        if practice { small = ["Just practice: when they come back hasn’t changed"] }
        let today = ShellDates.key()
        if !practice && cards.contains(where: { $0.str("due") > today }) { small.append("Cards not due were just practice") }
        let last = words(small.joined(separator: " · "), theme.font(14), theme.text2, "shell-card-time")
        doneBox.addArrangedSubview(last)
        doneBox.setCustomSpacing(24, after: last)
        let waiting: [[String: Any]] = leftOver()
        if !waiting.isEmpty {
            let rest: String = choice.which == "due" ? "\(waiting.count) more \(waiting.count == 1 ? "is" : "are") due" : "\(waiting.count) more to go"
            let left = words("\(reviewed) done. \(rest).", theme.font(16, .semibold), theme.text, "shell-card-left")
            doneBox.addArrangedSubview(left)
            let next: [[String: Any]] = Array(waiting.prefix(choice.count))
            doneBox.addArrangedSubview(doneButton("Another \(next.count)", filled: lost == 0, "shell-card-another") { [weak self] in self?.again(next, practice: false) })
        }

        if lost > 0 {
            let title = lost == 1 ? "Practise the one you forgot" : "Practise the \(lost) you forgot"
            doneBox.addArrangedSubview(doneButton(title, filled: true, "shell-card-practise") { [weak self] in self?.practiseForgotten() })
        }
        let more: [[String: Any]] = practice || !waiting.isEmpty || choice.which != "due" ? [] : moreCards()
        doneBox.addArrangedSubview(doneButton("Done", filled: lost == 0 && waiting.isEmpty, "shell-card-finished") { [weak self] in self?.dismiss(animated: true) })
        if !more.isEmpty {
            let title = more.count == 1 ? "Study 1 more new card" : "Study \(more.count) more new cards"
            doneBox.addArrangedSubview(doneButton(title, filled: false, "shell-card-more") { [weak self] in self?.again(more, practice: false) })
        }
    }
}

/// a deck's cards: tap to change one, swipe to delete, + to add more
final class ShellDeckCards: UITableViewController {
    private let deck: String
    private var cards: [[String: Any]] = []

    init(deck: String) {
        self.deck = deck
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = deck
        preferredContentSize = CGSize(width: 540, height: 680)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let add = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in
            guard let self = self else { return }
            self.navigationController?.pushViewController(ShellCardsAdd(deck: self.deck, decks: []), animated: true)
        })
        let options = UIBarButtonItem(image: UIImage(systemName: "slider.horizontal.3"), primaryAction: UIAction { [weak self] _ in
            guard let self = self else { return }
            self.navigationController?.pushViewController(ShellCardOptions(key: self.deck, choice: ShellCardChoice.saved(self.deck), pushed: true), animated: true)
        })
        options.accessibilityLabel = "Study options"
        options.accessibilityIdentifier = "shell-card-options"
        navigationItem.rightBarButtonItems = [add, options]
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: OrbitShell.changed, object: nil)
        reload()
    }

    @objc private func reload() {
        cards = OrbitShell.state.cards.filter { $0.str("deck") == deck }.sorted { $0.str("front").localizedCaseInsensitiveCompare($1.str("front")) == .orderedAscending }
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { cards.count }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        cards.isEmpty ? "No cards in this deck." : "\(cards.count) card\(cards.count == 1 ? "" : "s"). Tap one to change it; swipe to delete."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "c", for: ip)
        let card = cards[ip.row]
        var conf = c.defaultContentConfiguration()
        conf.text = card.str("front")
        conf.secondaryText = card.str("back")
        conf.secondaryTextProperties.numberOfLines = 2
        let today = ShellDates.key()
        let when: String
        if ShellPage.neverStudied(card) { when = "New" } else if card.str("due") <= today { when = "Due" } else {
            let d = ShellPage.examDays(card.str("due"))
            when = "in " + ShellPage.cardGap(d)
        }
        let tag = UILabel()
        tag.text = when
        tag.font = .systemFont(ofSize: 12, weight: .medium)
        tag.textColor = when == "Due" ? .systemOrange : .secondaryLabel
        tag.sizeToFit()
        c.accessoryView = tag
        c.contentConfiguration = conf
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        let card = cards[ip.row]
        let a = UIAlertController(title: "Change card", message: nil, preferredStyle: .alert)
        a.addTextField { $0.text = card.str("front"); $0.placeholder = "Question" }
        a.addTextField { $0.text = card.str("back"); $0.placeholder = "Answer" }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Save", style: .default) { _ in
            let f = a.textFields?[0].text ?? "", b = a.textFields?[1].text ?? ""
            // (a picture card's answer can be the picture alone)
            let answered = !b.trimmingCharacters(in: .whitespaces).isEmpty || card.str("src") == "picture"
            if !f.trimmingCharacters(in: .whitespaces).isEmpty && answered {
                OrbitShell.command("cardSave", ["id": card.str("id"), "front": f, "back": b])
            }
        })
        present(a, animated: true)
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt ip: IndexPath) -> UISwipeActionsConfiguration? {
        let id = cards[ip.row].str("id")
        let del = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            OrbitShell.command("cardDelete", ["id": id])
            self?.cards.remove(at: ip.row)
            self?.tableView.deleteRows(at: [ip], with: .automatic)
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [del])
    }
}

/// the daily study reminder: at the chosen time, "12 flashcards and 2 page reviews to study today" (only on days
/// with something due), scheduled for the week ahead whenever the cards or tasks change
enum ShellStudyReminder {
    private static let key = "orbit-study-reminder"
    static var minute: Int? {
        get { UserDefaults.standard.object(forKey: key) as? Int }
        set { if let v = newValue { UserDefaults.standard.set(v, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
    }

    static func text(_ m: Int) -> String {
        var c = DateComponents()
        c.hour = m / 60
        c.minute = m % 60
        guard let d = Calendar.current.date(from: c) else { return "\(m / 60):\(String(format: "%02d", m % 60))" }
        return DateFormatter.localizedString(from: d, dateStyle: .none, timeStyle: .short)
    }

    private static var last = ""
    static func schedule(_ st: ShellState) {
        let c = UNUserNotificationCenter.current()
        guard let m = minute else {
            last = ""
            c.removePendingNotificationRequests(withIdentifiers: (0..<7).map { "orbit-study-\($0)" })
            return
        }
        let cal = Calendar.current
        var plan: [(Date, String)] = []
        let reviews: [String] = st.cards.filter { !ShellPage.neverStudied($0) }.map { $0.str("due") }
        let decks = ShellPage.cardDecks(st.cards)
        let newNow: Int = decks.reduce(0) { $0 + $1.newToday }
        let newLater: Int = decks.reduce(0) { $0 + min($1.perDay, $1.newToday + $1.more) }
        for i in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: i, to: cal.startOfDay(for: Date())),
                  let at = cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: day), at > Date() else { continue }
            let key = ShellDates.key(day)
            // every review due by then, and that day's share of new cards
            let cards = reviews.filter { $0 <= key }.count + (i == 0 ? newNow : newLater)
            let pages = st.tasks.filter { ($0["tags"] as? [String] ?? []).contains("review") && $0.str("status") != "done" && !$0.str("dueDate").isEmpty && $0.str("dueDate") <= key }.count
            var parts: [String] = []
            if cards > 0 { parts.append("\(cards) flashcard\(cards == 1 ? "" : "s")") }
            if pages > 0 { parts.append("\(pages) page review\(pages == 1 ? "" : "s")") }
            if !parts.isEmpty { plan.append((at, parts.joined(separator: " and ") + " to study today")) }
        }
        let sig = "\(m)|" + plan.map { "\($0.0.timeIntervalSince1970)\($0.1)" }.joined()
        guard sig != last else { return }
        last = sig
        c.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            guard ok else { return }
            c.removePendingNotificationRequests(withIdentifiers: (0..<7).map { "orbit-study-\($0)" })
            for (i, p) in plan.enumerated() {
                let n = UNMutableNotificationContent()
                n.title = "Time to study"
                n.body = p.1
                n.sound = .default
                let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: p.0)
                c.add(UNNotificationRequest(identifier: "orbit-study-\(i)", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }
    }
}


/// card pictures: the web app copies each one (a db file) to a path the app can read; kept here once loaded
enum ShellCardPictures {
    /// (up to 64 MB: every picture of every deck studied used to stay at its full size until Orbit was closed)
    private static let cache: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 64 << 20; return c }()
    private static var waiting: [String: [(UIImage) -> Void]] = [:]

    static func image(_ id: String, _ done: @escaping (UIImage) -> Void) {
        if let i = cache.object(forKey: id as NSString) { return done(i) }
        let first = waiting[id] == nil
        waiting[id, default: []].append(done)
        if first { OrbitShell.command("cardFile", ["id": id]) }
    }

    /// the web app's answer: { kind: 'cardFile', id, path }
    static func loaded(_ id: String, path: String) { read(id) { try? Data(contentsOf: URL(fileURLWithPath: path)) } }
    static func loaded(_ id: String, data: Data) { read(id) { data } }

    /// decoded off the main thread, at most 2048 px like the pictures on a page (a card shows it far smaller)
    private static func read(_ id: String, _ bytes: @escaping () -> Data?) {
        DispatchQueue.global(qos: .userInitiated).async {
            var img: UIImage?
            if let d = bytes() {
                if let cg = Gif.still(d) { img = UIImage(cgImage: cg) } else { img = UIImage(data: d) }
            }
            DispatchQueue.main.async { loaded(id, image: img) }
        }
    }

    private static func loaded(_ id: String, image img: UIImage?) {
        let calls = waiting.removeValue(forKey: id) ?? []
        guard let i = img else { return }
        cache.setObject(i, forKey: id as NSString, cost: i.memoryCost)
        calls.forEach { $0(i) }
    }

    /// `cover`: labels hidden on the picture (cards.ts CardCover); `shown`: the one asked for is uncovered
    static func fill(_ box: UIStackView, ids: [String], cover: [String: Any]? = nil, shown: Bool = false, tall: Bool = false, big: Bool = false) {
        box.arrangedSubviews.forEach { $0.removeFromSuperview() }
        box.isHidden = ids.isEmpty
        for id in ids.prefix(3) {
            let v = UIImageView()
            v.contentMode = .scaleAspectFit
            v.layer.cornerRadius = 8
            v.clipsToBounds = true
            // its usual height, less when the words need the room
            let usual: CGFloat = tall ? (big ? 460 : 260) : (big ? 260 : 150)
            let h = v.heightAnchor.constraint(equalToConstant: usual)
            h.priority = UILayoutPriority(700)
            h.isActive = true
            v.heightAnchor.constraint(greaterThanOrEqualToConstant: 80).isActive = true
            v.setContentCompressionResistancePriority(UILayoutPriority(200), for: .vertical)
            v.setContentHuggingPriority(UILayoutPriority(100), for: .vertical)
            v.accessibilityIdentifier = "shell-card-picture"
            box.addArrangedSubview(v)
            image(id) { [weak v] (i: UIImage) in
                if let c = cover { v?.image = covered(i, c, shown: shown) } else { v?.image = i }
            }
        }
    }

    /// the picture with its boxes: the asked one in colour (only its outline once shown), the others grey
    static func covered(_ img: UIImage, _ cover: [String: Any], shown: Bool) -> UIImage {
        guard let boxes = cover["boxes"] as? [[NSNumber]] else { return img }
        let at = Int(cover.num("at"))
        let size = img.size
        let f = UIGraphicsImageRendererFormat()
        f.scale = img.scale
        let ask = UIColor(red: 0.04, green: 0.52, blue: 1, alpha: 1)
        let other = UIColor(red: 0.79, green: 0.8, blue: 0.82, alpha: 1)
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
            for (i, b) in boxes.enumerated() where b.count == 4 {
                let v: [CGFloat] = b.map { CGFloat($0.doubleValue) }
                let r = CGRect(x: v[0] * size.width, y: v[1] * size.height, width: v[2] * size.width, height: v[3] * size.height)
                let p = UIBezierPath(rect: r)
                p.lineWidth = max(2, size.width / 300)
                if i != at || !shown {
                    (i == at ? ask : other).setFill()
                    p.fill()
                }
                (i == at ? ask : UIColor(white: 0.55, alpha: 1)).setStroke()
                p.stroke()
            }
        }
    }

    /// cloze cards: the blank ("[…]" or "_____") stands out in the theme colour
    static func clozed(_ text: String, font: UIFont, color: UIColor, blank: UIColor) -> NSAttributedString {
        let out = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let ns = text as NSString
        for pattern in ["\\[(…|\\.\\.\\.|[^\\]]{0,40}\\?)\\]", "_{3,}"] {
            guard let re = try? NSRegularExpression(pattern: pattern) else { continue }
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                out.addAttributes([.foregroundColor: blank, .font: UIFont.systemFont(ofSize: font.pointSize, weight: .bold)], range: m.range)
            }
        }
        let p = NSMutableParagraphStyle()
        p.alignment = .center
        out.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: out.length))
        return out
    }
}
