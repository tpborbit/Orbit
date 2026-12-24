import UIKit

/// The redesigned Flashcards area on Today (a "Study now" line, decks as card stacks, ＋ New deck, a first-time
/// state with a card that flips) and the next-exam pill beside Today's title. Design: Orbit-today-tasks-flashcards-design.pdf.
extension ShellPage {
    // MARK: next exam

    /// "Pharmacology in 12 days · 3 of 7 studied ›" beside the title; nil when no exam is coming
    func nextExamPill() -> UIView? {
        guard let e = upcomingExams().first else { return nil }
        let n = ShellPage.examDays(e.str("dueDate"))
        var text = e.str("title") + " " + (n == 0 ? "today" : n == 1 ? "tomorrow" : "in \(n) days")
        let study = st.tasks.filter { $0.str("forExam") == e.str("id") }
        if !study.isEmpty { text += " · \(study.filter { $0.str("status") == "done" }.count) of \(study.count) studied" }
        var c = UIButton.Configuration.filled()
        c.image = UIImage(systemName: "graduationcap.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        c.imagePadding = 6
        var a = AttributedString(text + "  ›")
        a.font = t.font(13, .semibold)
        c.attributedTitle = a
        c.cornerStyle = .capsule
        let near = n <= 7
        let warm = t.dark ? UIColor(red: 1, green: 0.6, blue: 0.52, alpha: 1) : UIColor(red: 0.64, green: 0.27, blue: 0.18, alpha: 1)
        c.baseBackgroundColor = near ? UIColor.systemRed.withAlphaComponent(t.dark ? 0.22 : 0.12) : t.accentSoft
        c.baseForegroundColor = near ? warm : t.accentText
        c.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        c.titleLineBreakMode = .byTruncatingMiddle
        let b = ShellHitButton(configuration: c)
        b.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        b.accessibilityIdentifier = "shell-next-exam"
        b.accessibilityLabel = text
        let id = e.str("id")
        b.addAction(UIAction { [weak self] _ in self?.openExamInTasks(id) }, for: .touchUpInside)
        return b
    }

    /// Tasks, with that exam open
    func openExamInTasks(_ id: String?) {
        guard let r = root, let tasks = r.pages["/tasks"] as? ShellTasks else { return }
        tasks.project = ""
        r.go("/tasks")
        guard let id = id, let e = OrbitShell.state.tasks.first(where: { $0.str("id") == id }) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { tasks.openExam(e) }
    }

    // MARK: flashcards on Today

    func flashcardsSection() -> UIView {
        let decks = ShellPage.cardDecks(st.cards)
        var body: [UIView] = []
        if decks.isEmpty {
            body.append(firstDeck())
        } else {
            body.append(studyNowRow(decks))
            body.append(deckShelf(decks))
            body.append(reminderLine())
        }
        return card("Flashcards", action: ("Import", { [weak self] in self?.openCardsImport() }), body)
    }

    /// "24 cards to review today · about 6 min · from 3 decks" with a ring and Study now
    private func studyNowRow(_ decks: [CardDeck]) -> UIView {
        let today = ShellDates.key()
        let due = decks.reduce(0) { $0 + $1.due }
        let done = st.cards.filter { $0.str("reviewedOn") == today }.count
        let learnt = decks.reduce(0) { $0 + $1.learnt }
        let ring = ShellRing()
        ring.line = 5
        ring.color = t.paper ? t.pDark : t.accent
        ring.track = t.hover
        ring.backgroundColor = .clear
        ring.progress = due + done == 0 ? 1 : CGFloat(done) / CGFloat(due + done)
        let pct = label("\(Int((ring.progress * 100).rounded()))%", t.font(11, .bold), t.text)
        pct.textAlignment = .center
        let rb = UIView()
        rb.addSubview(ring)
        rb.addSubview(pct)
        ring.frame = CGRect(x: 0, y: 0, width: 46, height: 46)
        pct.frame = ring.frame
        let ringBox = sized(rb, w: 46, h: 46)
        let from = decks.filter { $0.due > 0 }.count
        let head = due == 0 ? "All caught up for today" : "\(due) card\(due == 1 ? "" : "s") to review today"
        var sub: [String] = []
        if due > 0 { sub.append("About \(max(1, Int((Double(due) * 12 / 60).rounded()))) min"); sub.append("from \(from) deck\(from == 1 ? "" : "s")") }
        if done > 0 { sub.append("\(done) studied today") }
        if learnt > 0 { sub.append("\(learnt) learnt") }
        if sub.isEmpty { sub.append("New cards come back when it’s time") }
        let texts = column([label(head, t.font(16, .bold), t.text), label(sub.joined(separator: " · "), t.font(12), t.text2, lines: 2)], spacing: 2)
        let go = button("Study now", symbol: "play.fill", primary: true) { [weak self] in self?.openCardStudyAll() }
        go.isEnabled = due > 0
        go.accessibilityIdentifier = "shell-cards-study-now"
        if room < 480 { return boxed(column([row([ringBox, texts, spacer()], spacing: 14), go], spacing: 12)) }
        return boxed(row([ringBox, texts, spacer(), go], spacing: 14))
    }

    /// a light box inside the section (a panel in Paper, a soft fill elsewhere)
    func boxed(_ content: UIView, padding: CGFloat = 12) -> UIView {
        let v = UIView()
        v.backgroundColor = t.paper ? t.panel : t.hover
        v.layer.cornerRadius = t.paper ? 6 : 14
        v.layer.cornerCurve = .continuous
        if t.paper { v.layer.borderWidth = 0.75; v.layer.borderColor = t.pInk.withAlphaComponent(0.25).cgColor }
        content.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: padding + 2),
            content.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -padding),
            content.topAnchor.constraint(equalTo: v.topAnchor, constant: padding),
            content.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -padding),
        ])
        return v
    }

    /// the decks as small card stacks in a row (scrolls sideways), ＋ New deck last
    private func deckShelf(_ decks: [CardDeck]) -> UIView {
        var stacks: [UIView] = decks.map { d in
            let s = ShellDeckStack(theme: t, name: d.name, count: d.total, due: d.due, learnt: d.total == 0 ? 0 : Double(d.learnt) / Double(d.total))
            s.menu = deckMenu(d)
            let name = d.name, due = d.due
            s.addAction(UIAction { [weak self] _ in if due > 0 { self?.openCardStudy(deck: name) } else { self?.openDeckCards(deck: name) } }, for: .touchUpInside)
            return s
        }
        let add = ShellDeckStack(theme: t, adding: true)
        add.addAction(UIAction { [weak self] _ in self?.openCardsAdd(deck: nil) }, for: .touchUpInside)
        stacks.append(add)
        let s = UIScrollView()
        s.showsHorizontalScrollIndicator = false
        s.clipsToBounds = false
        let r = row(stacks, spacing: 18, align: .top)
        r.translatesAutoresizingMaskIntoConstraints = false
        s.addSubview(r)
        NSLayoutConstraint.activate([
            s.heightAnchor.constraint(equalToConstant: ShellDeckStack.size.height + 12),
            r.leadingAnchor.constraint(equalTo: s.contentLayoutGuide.leadingAnchor, constant: 6),
            r.trailingAnchor.constraint(equalTo: s.contentLayoutGuide.trailingAnchor, constant: -6),
            r.topAnchor.constraint(equalTo: s.contentLayoutGuide.topAnchor, constant: 6),
            r.bottomAnchor.constraint(equalTo: s.contentLayoutGuide.bottomAnchor, constant: -6),
        ])
        s.accessibilityIdentifier = "shell-deck-shelf"
        return s
    }

    /// hold a deck: Quiz, Edit, Share, Export as Anki, Export as text, Delete (and the rest)
    private func deckMenu(_ d: CardDeck) -> UIMenu {
        let name = d.name
        return UIMenu(title: name, children: [
            UIAction(title: "Study", image: UIImage(systemName: "play.fill"), attributes: d.due > 0 ? [] : .disabled) { [weak self] _ in self?.openCardStudy(deck: name) },
            UIAction(title: "Study all now", image: UIImage(systemName: "rectangle.stack")) { [weak self] _ in self?.openCardStudy(deck: name, all: true) },
            UIAction(title: "Quiz (multiple choice)", image: UIImage(systemName: "list.bullet.circle"), attributes: d.total < 4 ? .disabled : []) { [weak self] _ in self?.openCardQuiz(deck: name) },
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Edit cards", image: UIImage(systemName: "list.bullet")) { [weak self] _ in self?.openDeckCards(deck: name) },
                UIAction(title: "Add cards…", image: UIImage(systemName: "plus")) { [weak self] _ in self?.openCardsAdd(deck: name) },
                UIAction(title: "Rename…", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.renameDeck(name) },
            ]),
            UIMenu(title: "Share", image: UIImage(systemName: "square.and.arrow.up"), children: [
                UIAction(title: "Export as Anki (.apkg)", image: UIImage(systemName: "shippingbox")) { _ in OrbitShell.command("deckExport", ["deck": name, "format": "apkg"]) },
                UIAction(title: "Export as text", image: UIImage(systemName: "doc.plaintext")) { [weak self] _ in if let v = self?.root { self?.shareDeck(name, from: v) } },
            ]),
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Start over", image: UIImage(systemName: "arrow.counterclockwise")) { _ in OrbitShell.command("deckReset", ["deck": name]) },
                UIAction(title: "Delete deck", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.confirmDeleteDeck(name, count: d.total) },
            ]),
        ])
    }

    /// first time: a sample card that flips, a line to type cards into, Make deck and Import Anki…
    private func firstDeck() -> UIView {
        let sample = ShellDeckStack(theme: t, name: "Atropine", count: 0, due: 0, learnt: 0, sample: "muscarinic antagonist")
        let field = entry("Atropine :: muscarinic antagonist", id: "shell-cards-first") { [weak self] v in self?.makeFirstDeck(v) }
        let make = button("Make deck", primary: true) { [weak self, weak field] in
            let v = field?.text ?? ""
            if v.contains("::") || v.contains(" - ") || v.contains("–") { self?.makeFirstDeck(v) } else { self?.openCardsAdd(deck: nil) }
        }
        make.accessibilityIdentifier = "shell-cards-make"
        let anki = button("Import Anki…", symbol: "square.and.arrow.down") { [weak self] in self?.openCardsImport() }
        let right = column([label("Make your first deck", t.font(16, .bold), t.text), field, row([make, anki, spacer()], spacing: 8)], spacing: 8)
        let card = sized(sample, w: ShellDeckStack.size.width, h: ShellDeckStack.size.height)
        let r: UIStackView = room < 480 ? column([centred(card), right], spacing: 18) : row([card, right], spacing: 22, align: .center)
        r.accessibilityIdentifier = "shell-cards-empty"
        return r
    }

    /// "Atropine :: muscarinic antagonist" → a deck named after the first card's front
    private func makeFirstDeck(_ text: String) {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        var name = first
        for s in ["::", "\t", " = ", " – ", " — ", " - ", ": "] { if let r = first.range(of: s) { name = String(first[..<r.lowerBound]); break } }
        name = name.trimmingCharacters(in: .whitespaces)
        if name.count > 40 { name = String(name.prefix(40)) + "…" }
        OrbitShell.command("cardsAdd", ["deck": name.isEmpty ? "My deck" : name, "text": text])
        root?.toast("Deck “\(name)” made. Rename it any time.")
    }

    /// the daily reminder, small, under the decks
    private func reminderLine() -> UIView {
        let at = ShellStudyReminder.minute
        var cfg = UIButton.Configuration.plain()
        cfg.image = UIImage(systemName: at == nil ? "bell" : "bell.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        cfg.imagePadding = 6
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0)
        var title = AttributedString(at.map { "Daily reminder · " + ShellStudyReminder.text($0) } ?? "Remind me to study each day")
        title.font = t.font(12, .semibold)
        cfg.attributedTitle = title
        cfg.baseForegroundColor = at == nil ? t.text2 : t.accentText
        let b = ShellHitButton(configuration: cfg)
        b.accessibilityIdentifier = "shell-cards-remind"
        var items: [UIMenuElement] = [8 * 60, 12 * 60, 17 * 60, 19 * 60, 20 * 60, 21 * 60].map { m in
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
        return row([b, spacer()])
    }

    /// everything due today, all decks, in one go
    func openCardStudyAll() {
        let decks = ShellPage.cardDecks(st.cards).filter { $0.due > 0 }
        let list = decks.flatMap { ShellPage.dueCards(st.cards, deck: $0.name) }
        guard !list.isEmpty else { return }
        let vc = ShellCardStudy(deck: decks.count == 1 ? decks[0].name : "Today’s review", cards: list, theme: t)
        vc.modalPresentationStyle = .formSheet
        root?.present(vc)
    }
}

/// a deck drawn as a small stack of cards: its name, how many cards, how much is learnt, and a red badge with
/// how many are due. Also the dashed "＋ New deck" stack, and the first-time sample card that flips.
final class ShellDeckStack: UIControl {
    static let size = CGSize(width: 156, height: 116)
    /// long press: Quiz, Edit, Share, Export, Delete (UIControl's own context menu)
    var menu: UIMenu? { didSet { isContextMenuInteractionEnabled = menu != nil } }
    private let t: ShellTheme
    private let front = UIView()
    private let nameLabel = UILabel()
    private let subLabel = UILabel()
    private var sampleBack: String?
    private var sampleFront = ""
    private var flipped = false
    private let dash = CAShapeLayer()
    private let adding: Bool

    init(theme: ShellTheme, name: String = "", count: Int = 0, due: Int = 0, learnt: Double = 0, adding: Bool = false, sample: String? = nil) {
        t = theme
        self.adding = adding
        sampleBack = sample
        sampleFront = name
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: ShellDeckStack.size.width).isActive = true
        heightAnchor.constraint(equalToConstant: ShellDeckStack.size.height).isActive = true
        let r: CGFloat = t.paper ? 8 : 14
        if adding {
            dash.fillColor = UIColor.clear.cgColor
            dash.strokeColor = t.text3.cgColor
            dash.lineWidth = 1.5
            dash.lineDashPattern = [6, 4]
            layer.addSublayer(dash)
            let plus = UIImageView(image: UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .regular)))
            plus.tintColor = t.text2
            let l = UILabel()
            l.text = "New deck"
            l.font = t.font(13, .medium)
            l.textColor = t.text2
            let c = UIStackView(arrangedSubviews: [plus, l])
            c.axis = .vertical
            c.alignment = .center
            c.spacing = 4
            c.isUserInteractionEnabled = false
            c.translatesAutoresizingMaskIntoConstraints = false
            addSubview(c)
            NSLayoutConstraint.activate([c.centerXAnchor.constraint(equalTo: centerXAnchor), c.centerYAnchor.constraint(equalTo: centerYAnchor)])
            accessibilityLabel = "New deck"
            accessibilityIdentifier = "shell-deck-new"
            isAccessibilityElement = true
            accessibilityTraits = .button
            return
        }
        // the two cards behind, a little turned
        let backColor = t.paper ? t.pSand.withAlphaComponent(0.28) : t.hover
        for (angle, dx, dy) in [(-4.0, -4.0, 4.0), (3.0, 4.0, 2.0)] {
            let b = UIView(frame: CGRect(origin: .zero, size: ShellDeckStack.size))
            b.backgroundColor = t.paper ? backColor : (t.dark ? UIColor(white: 1, alpha: 0.06) : UIColor(white: 0, alpha: 0.04))
            b.layer.cornerRadius = r
            b.layer.borderWidth = 0.75
            b.layer.borderColor = (t.paper ? t.pInk.withAlphaComponent(0.2) : t.separator).cgColor
            b.transform = CGAffineTransform(translationX: dx, y: dy).rotated(by: angle * .pi / 180)
            b.isUserInteractionEnabled = false
            addSubview(b)
        }
        front.frame = CGRect(origin: .zero, size: ShellDeckStack.size)
        front.backgroundColor = t.paper ? (t.dark ? t.panel : UIColor(red: 1, green: 0.995, blue: 0.975, alpha: 1)) : (t.dark ? UIColor(white: 0.17, alpha: 1) : .white)
        front.layer.cornerRadius = r
        front.layer.cornerCurve = .continuous
        front.layer.borderWidth = 0.75
        front.layer.borderColor = (t.paper ? t.pInk.withAlphaComponent(0.25) : t.separator).cgColor
        front.layer.shadowColor = UIColor.black.cgColor
        front.layer.shadowOpacity = t.dark ? 0.3 : 0.07
        front.layer.shadowRadius = 6
        front.layer.shadowOffset = CGSize(width: 0, height: 2)
        front.isUserInteractionEnabled = false
        addSubview(front)
        nameLabel.text = name
        nameLabel.font = t.font(14, .semibold)
        nameLabel.textColor = t.text
        nameLabel.numberOfLines = 2
        nameLabel.lineBreakMode = .byTruncatingTail
        subLabel.font = t.font(11)
        subLabel.textColor = t.text2
        let fp = UIEdgeInsets(top: 12, left: 12, bottom: 10, right: 10)
        nameLabel.frame = CGRect(x: fp.left, y: fp.top, width: ShellDeckStack.size.width - fp.left - fp.right, height: 40)
        nameLabel.sizeToFit()
        nameLabel.frame.size.width = ShellDeckStack.size.width - fp.left - fp.right
        front.addSubview(nameLabel)
        if sample != nil {
            subLabel.text = "tap to flip"
            subLabel.frame = CGRect(x: fp.left, y: ShellDeckStack.size.height - 26, width: 120, height: 16)
            front.addSubview(subLabel)
            addAction(UIAction { [weak self] _ in self?.flip() }, for: .touchUpInside)
            accessibilityLabel = "Sample card: \(name). Tap to flip."
            accessibilityIdentifier = "shell-deck-sample"
        } else {
            let bar = ShellProgress(learnt, color: t.paper ? t.pDark : t.accent, track: t.paper ? t.pInk.withAlphaComponent(0.12) : t.separator)
            bar.frame = CGRect(x: fp.left, y: ShellDeckStack.size.height - 40, width: ShellDeckStack.size.width - fp.left - fp.right, height: 5)
            bar.translatesAutoresizingMaskIntoConstraints = true
            front.addSubview(bar)
            subLabel.text = "\(count) card\(count == 1 ? "" : "s")"
            subLabel.frame = CGRect(x: fp.left, y: ShellDeckStack.size.height - 26, width: 90, height: 16)
            front.addSubview(subLabel)
            let badge = UILabel()
            badge.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
            badge.textAlignment = .center
            if due > 0 {
                badge.text = due > 999 ? "999+" : "\(due)"
                badge.textColor = .white
                badge.backgroundColor = UIColor(red: 0.75, green: 0.33, blue: 0.24, alpha: 1)
            } else {
                badge.text = "✓"
                badge.textColor = t.paper ? t.pDark : t.accentText
                badge.backgroundColor = .clear
            }
            let bw = max(24, (badge.text! as NSString).size(withAttributes: [.font: badge.font!]).width + 14)
            badge.frame = CGRect(x: ShellDeckStack.size.width - fp.right - bw, y: ShellDeckStack.size.height - 29, width: bw, height: 20)
            badge.layer.cornerRadius = 10
            badge.clipsToBounds = true
            front.addSubview(badge)
            accessibilityLabel = "\(name), \(count) cards" + (due > 0 ? ", \(due) to review" : ", nothing due")
            accessibilityHint = "Hold for Quiz, Edit, Share and more"
            accessibilityIdentifier = "shell-deck-stack"
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if adding { dash.path = UIBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerRadius: t.paper ? 8 : 14).cgPath; dash.frame = bounds }
    }

    override var isHighlighted: Bool { didSet { OrbitMotion.highlight(self, isHighlighted) } }

    /// the sample card: front ↔ back
    func flip() {
        guard let back = sampleBack else { return }
        flipped.toggle()
        UIView.transition(with: front, duration: t.reduceMotion ? 0 : 0.35, options: flipped ? .transitionFlipFromRight : .transitionFlipFromLeft) {
            self.nameLabel.text = self.flipped ? back : self.sampleFront
            self.nameLabel.textColor = self.flipped ? self.t.accentText : self.t.text
            self.subLabel.text = self.flipped ? "the answer" : "tap to flip"
        }
    }

    var isFlipped: Bool { flipped }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let m = menu else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in m }
    }
}
