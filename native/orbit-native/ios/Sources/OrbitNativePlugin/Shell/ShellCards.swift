import UIKit
import UserNotifications

/// Flashcards: Today's "Flashcards" card (decks, how many are due, Study), adding cards by typing or pasting
/// "question :: answer" lines, studying them one at a time (Show answer → Again / Hard / Good / Easy, which
/// sets when each comes back: features/cards/cards.ts), and a deck's list of cards to change or remove.
extension ShellPage {
    struct CardDeck { var name: String; var total = 0; var due = 0; var fresh = 0; var learnt = 0 }

    static func cardDecks(_ cards: [[String: Any]]) -> [CardDeck] {
        let today = ShellDates.key()
        var by: [String: CardDeck] = [:]
        for c in cards {
            var d = by[c.str("deck")] ?? CardDeck(name: c.str("deck"))
            d.total += 1
            if c.str("due") <= today { d.due += 1 }
            if c.num("reps") == 0 && c.num("interval") == 0 { d.fresh += 1 }
            if c.num("interval") >= 21 { d.learnt += 1 }
            by[d.name] = d
        }
        return by.values.sorted { ($0.due, $1.name) > ($1.due, $0.name) }
    }

    static func dueCards(_ cards: [[String: Any]], deck: String) -> [[String: Any]] {
        let today = ShellDates.key()
        // cards to review first (oldest due first), new ones after
        let due = cards.filter { $0.str("deck") == deck && $0.str("due") <= today }
        return due.filter { $0.num("reps") > 0 || $0.num("interval") > 0 }.sorted { $0.str("due") < $1.str("due") } + due.filter { $0.num("reps") == 0 && $0.num("interval") == 0 }.sorted { $0.str("created") < $1.str("created") }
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

    func openCardStudy(deck: String, all: Bool = false) {
        let list = all ? st.cards.filter { $0.str("deck") == deck } : ShellPage.dueCards(st.cards, deck: deck)
        guard !list.isEmpty else { return }
        let vc = ShellCardStudy(deck: deck, cards: list, theme: t)
        vc.modalPresentationStyle = .formSheet
        root?.present(vc)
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

/// studying a deck: the question; Show answer (or space); then Again / Hard / Good / Easy (or 1–4)
final class ShellCardStudy: UIViewController {
    private var queue: [[String: Any]]
    private let deck: String
    private let theme: ShellTheme
    private let total: Int
    private var reviewed = 0
    private var revealed = false
    private let progress = UIProgressView(progressViewStyle: .default)
    private let counter = UILabel()
    private let panel = UIView()
    private let front = UILabel()
    private let line = UIView()
    private let back = UILabel()
    /// pictures on the card (Anki decks often have them), under each side's text
    private let frontPics = UIStackView()
    private let backPics = UIStackView()
    private let show = UIButton(type: .system)
    private let grades = UIStackView()
    private let doneBox = UIStackView()

    init(deck: String, cards: [[String: Any]], theme: ShellTheme) {
        self.deck = deck
        self.queue = cards
        self.total = cards.count
        self.theme = theme
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var canBecomeFirstResponder: Bool { true }
    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: " ", modifierFlags: [], action: #selector(key(_:)))] + (1...4).map { UIKeyCommand(input: "\($0)", modifierFlags: [], action: #selector(key(_:))) }
    }

    @objc private func key(_ k: UIKeyCommand) {
        if k.input == " " {
            if revealed { grade(2) } else { reveal() }
        } else if revealed, let n = Int(k.input ?? "") {
            grade(n - 1)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // (taller when there are pictures to look at)
        let pictures = queue.contains { $0.num("img") > 0 }
        preferredContentSize = CGSize(width: 620, height: pictures ? 760 : 640)
        view.backgroundColor = theme.bg
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        close.tintColor = theme.text3
        close.accessibilityLabel = "Close"
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        let title = UILabel()
        title.text = deck
        title.font = theme.font(17, .semibold)
        title.textColor = theme.text
        counter.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        counter.textColor = theme.text2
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
        let inner = UIStackView(arrangedSubviews: [front, frontPics, line, back, backPics])
        inner.axis = .vertical
        inner.spacing = 22
        inner.alignment = .fill
        inner.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(inner)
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

        let done = UILabel()
        done.text = "🎉"
        done.font = .systemFont(ofSize: 54)
        done.textAlignment = .center
        let doneText = UILabel()
        doneText.font = theme.font(20, .semibold)
        doneText.textColor = theme.text
        doneText.textAlignment = .center
        doneText.numberOfLines = 0
        doneText.tag = 9
        var dc = UIButton.Configuration.filled()
        dc.title = "Done"
        dc.baseBackgroundColor = theme.accent
        dc.baseForegroundColor = theme.onAccent
        dc.cornerStyle = .large
        let doneButton = UIButton(configuration: dc, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        [done, doneText, doneButton].forEach { doneBox.addArrangedSubview($0) }
        doneBox.axis = .vertical
        doneBox.spacing = 14
        doneBox.alignment = .center
        doneBox.isHidden = true

        let top = UIStackView(arrangedSubviews: [title, UIView(), counter, close])
        top.spacing = 10
        top.alignment = .center
        let main = UIStackView(arrangedSubviews: [top, progress, panel, show, grades, doneBox])
        main.axis = .vertical
        main.spacing = 16
        main.setCustomSpacing(22, after: progress)
        main.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(main)
        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            main.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            main.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 18),
            main.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            panel.heightAnchor.constraint(greaterThanOrEqualToConstant: 300),
            panel.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, multiplier: 0.62),
            inner.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 28),
            inner.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -28),
            inner.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
            inner.topAnchor.constraint(greaterThanOrEqualTo: panel.topAnchor, constant: 24),
            line.heightAnchor.constraint(equalToConstant: 1),
            show.heightAnchor.constraint(equalToConstant: 52),
            grades.heightAnchor.constraint(equalToConstant: 60),
        ])
        showCard()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    @objc private func tapPanel() { if !revealed { reveal() } }

    private func showCard() {
        guard let c = queue.first else { return finish() }
        revealed = false
        front.attributedText = ShellCardPictures.clozed(c.str("front"), font: front.font, color: theme.text, blank: theme.accentText)
        back.text = c.str("back")
        fillPictures(c, shown: false)
        line.isHidden = true
        back.isHidden = true
        backPics.isHidden = true
        show.isHidden = false
        grades.isHidden = true
        counter.text = "\(min(reviewed + 1, total)) of \(total)"
        progress.setProgress(Float(reviewed) / Float(max(1, total)), animated: true)
        UIAccessibility.post(notification: .layoutChanged, argument: front)
    }

    /// the card's pictures; one picture alone gets more room, and covered labels show once the answer is asked for
    private func fillPictures(_ c: [String: Any], shown: Bool) {
        let f = c["fi"] as? [String] ?? [], b = c["bi"] as? [String] ?? []
        let tall = f.count + b.count == 1
        ShellCardPictures.fill(frontPics, ids: f, cover: c["cover"] as? [String: Any], shown: shown, tall: tall)
        ShellCardPictures.fill(backPics, ids: b, tall: tall)
    }

    func reveal() {
        guard let c = queue.first, !revealed else { return }
        revealed = true
        if c["cover"] is [String: Any] { fillPictures(c, shown: true) }
        // (a covered label whose word couldn't be read: the picture is the answer)
        back.isHidden = c.str("back").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        backPics.isHidden = backPics.arrangedSubviews.isEmpty
        line.isHidden = back.isHidden && backPics.isHidden
        show.isHidden = true
        grades.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let next = (c["next"] as? [NSNumber])?.map { $0.intValue } ?? [0, 1, 1, 3]
        let tints: [UIColor] = [.systemRed, .systemOrange, .systemGreen, .systemBlue]
        for (i, name) in ["Again", "Hard", "Good", "Easy"].enumerated() {
            var cfg = UIButton.Configuration.tinted()
            cfg.title = name
            cfg.subtitle = ShellPage.cardGap(i < next.count ? next[i] : 1)
            cfg.titleAlignment = .center
            cfg.baseBackgroundColor = tints[i]
            cfg.baseForegroundColor = tints[i]
            cfg.cornerStyle = .large
            let b = UIButton(configuration: cfg, primaryAction: UIAction { [weak self] _ in self?.grade(i) })
            b.accessibilityIdentifier = "shell-card-grade-\(i)"
            b.accessibilityLabel = "\(name), back in \(cfg.subtitle ?? "")"
            grades.addArrangedSubview(b)
        }
        grades.isHidden = false
        if !UIAccessibility.isReduceMotionEnabled {
            back.alpha = 0
            UIView.animate(withDuration: 0.2) { self.back.alpha = 1 }
        }
        UIAccessibility.post(notification: .layoutChanged, argument: back)
    }

    private func grade(_ g: Int) {
        guard revealed, var c = queue.first else { return }
        OrbitShell.command("cardRate", ["id": c.str("id"), "grade": g])
        queue.removeFirst()
        if g == 0 {
            // forgotten: again at the end of this session, as a new card
            c["next"] = [0, 1, 1, 3].map { NSNumber(value: $0) }
            c["reps"] = NSNumber(value: 0)
            queue.append(c)
        } else {
            reviewed += 1
        }
        UISelectionFeedbackGenerator().selectionChanged()
        showCard()
    }

    private func finish() {
        progress.setProgress(1, animated: true)
        counter.text = "\(total) of \(total)"
        panel.isHidden = true
        show.isHidden = true
        grades.isHidden = true
        (doneBox.viewWithTag(9) as? UILabel)?.text = "\(total) card\(total == 1 ? "" : "s") reviewed.\nThey’ll come back when it’s time."
        doneBox.isHidden = false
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
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in
            guard let self = self else { return }
            self.navigationController?.pushViewController(ShellCardsAdd(deck: self.deck, decks: []), animated: true)
        })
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
        if card.num("reps") == 0 && card.num("interval") == 0 { when = "New" } else if card.str("due") <= today { when = "Due" } else {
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
        for i in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: i, to: cal.startOfDay(for: Date())),
                  let at = cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: day), at > Date() else { continue }
            let key = ShellDates.key(day)
            let cards = st.cards.filter { $0.str("due") <= key }.count
            let reviews = st.tasks.filter { ($0["tags"] as? [String] ?? []).contains("review") && $0.str("status") != "done" && !$0.str("dueDate").isEmpty && $0.str("dueDate") <= key }.count
            var parts: [String] = []
            if cards > 0 { parts.append("\(cards) flashcard\(cards == 1 ? "" : "s")") }
            if reviews > 0 { parts.append("\(reviews) page review\(reviews == 1 ? "" : "s")") }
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
    static func fill(_ box: UIStackView, ids: [String], cover: [String: Any]? = nil, shown: Bool = false, tall: Bool = false) {
        box.arrangedSubviews.forEach { $0.removeFromSuperview() }
        box.isHidden = ids.isEmpty
        for id in ids.prefix(3) {
            let v = UIImageView()
            v.contentMode = .scaleAspectFit
            v.layer.cornerRadius = 8
            v.clipsToBounds = true
            // its usual height, less when the words need the room
            let h = v.heightAnchor.constraint(equalToConstant: tall ? 260 : 150)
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
