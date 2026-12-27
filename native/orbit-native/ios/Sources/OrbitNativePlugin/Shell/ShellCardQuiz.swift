import UIKit

/// Quiz: a deck as multiple-choice questions (like a pharmacy MCQ exam): the card's front, its answer and three
/// other answers from the deck. Right or wrong shows at once; a card you got wrong comes back today in the deck's
/// normal study (rated Again). Same rules as makeQuiz in features/cards/cards.ts.
final class ShellCardQuiz: UIViewController {
    struct Question {
        let id: String
        let front: String
        let options: [String]
        let answer: Int
        /// the question's pictures, and the labels covered on them
        let pictures: [String]
        let cover: [String: Any]?
        /// times forgotten before this quiz
        let lapses: Int
    }

    /// up to `n` questions, or none when there are fewer than 4 different answers; `deck`: where the wrong answers
    /// come from (the whole deck, when only a few of its cards are asked)
    static func make(_ all: [[String: Any]], n: Int = 10, deck: [[String: Any]]? = nil) -> [Question] {
        // (a covered label without its word has no answer to choose)
        let cards = all.filter { !$0.str("back").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var seen = Set<String>()
        var backs: [String] = []
        for c in deck ?? cards {
            let b = c.str("back").trimmingCharacters(in: .whitespacesAndNewlines)
            if !b.isEmpty, seen.insert(b.lowercased()).inserted { backs.append(b) }
        }
        guard backs.count >= 4 else { return [] }
        return cards.shuffled().prefix(n).compactMap { c in
            let right = c.str("back").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !right.isEmpty else { return nil }
            let wrong = backs.filter { $0.lowercased() != right.lowercased() }.shuffled().prefix(3)
            let options = ([right] + wrong).shuffled()
            return Question(id: c.str("id"), front: c.str("front"), options: options, answer: options.firstIndex(of: right) ?? 0,
                            pictures: c["fi"] as? [String] ?? [], cover: c["cover"] as? [String: Any], lapses: Int(c.num("lapses")))
        }
    }

    private let deck: String
    private let theme: ShellTheme
    private let questions: [Question]
    private var at = 0
    private var right = 0
    private(set) var missed: [Question] = []
    private var answered = false
    private let progress = UIProgressView(progressViewStyle: .default)
    private let counter = UILabel()
    private let front = UILabel()
    private let pictures = UIStackView()
    private let options = UIStackView()
    private let nextButton = UIButton(type: .system)
    private let panel = UIView()
    private let doneBox = UIStackView()
    /// the score's list of cards to work on, and "Practise these 8 again"
    private let weakList = UIStackView()
    private let weakScroll = UIScrollView()
    private let practiseButton = UIButton(type: .system)
    private weak var doneButton: UIButton?
    private let doneButtons = UIStackView()

    init(deck: String, questions: [Question], theme: ShellTheme) {
        self.deck = deck
        self.questions = questions
        self.theme = theme
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var canBecomeFirstResponder: Bool { true }
    override var keyCommands: [UIKeyCommand]? {
        (1...4).map { UIKeyCommand(input: "\($0)", modifierFlags: [], action: #selector(key(_:))) } + [UIKeyCommand(input: "\r", modifierFlags: [], action: #selector(key(_:))), UIKeyCommand(input: " ", modifierFlags: [], action: #selector(key(_:)))]
    }
    @objc private func key(_ k: UIKeyCommand) {
        if let n = Int(k.input ?? ""), !answered { choose(n - 1) } else if answered { advance() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let withPictures = questions.contains { !$0.pictures.isEmpty }
        preferredContentSize = CGSize(width: 620, height: withPictures ? 800 : 680)
        view.backgroundColor = theme.bg
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        close.tintColor = theme.text3
        close.accessibilityLabel = "Close"
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        let title = UILabel()
        title.text = "Quiz · " + deck
        title.font = theme.font(17, .semibold)
        title.textColor = theme.text
        counter.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        counter.textColor = theme.text2
        progress.progressTintColor = theme.accent
        progress.trackTintColor = theme.separator

        panel.backgroundColor = theme.panel
        panel.layer.cornerRadius = theme.paper ? 6 : 22
        panel.layer.cornerCurve = .continuous
        if theme.paper { panel.layer.borderWidth = 1; panel.layer.borderColor = theme.pInk.cgColor }
        front.font = theme.font(24, .semibold)
        front.textColor = theme.text
        front.numberOfLines = 0
        front.textAlignment = .center
        front.adjustsFontSizeToFitWidth = true
        front.minimumScaleFactor = 0.5
        front.accessibilityIdentifier = "shell-quiz-front"
        pictures.axis = .horizontal
        pictures.spacing = 10
        pictures.alignment = .center
        pictures.distribution = .fillProportionally
        let asked = UIStackView(arrangedSubviews: [front, pictures])
        asked.axis = .vertical
        asked.spacing = 12
        asked.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(asked)

        options.axis = .vertical
        options.spacing = 10

        var cfg = UIButton.Configuration.filled()
        cfg.title = "Next"
        cfg.baseBackgroundColor = theme.accent
        cfg.baseForegroundColor = theme.onAccent
        cfg.cornerStyle = .large
        cfg.buttonSize = .large
        nextButton.configuration = cfg
        nextButton.accessibilityIdentifier = "shell-quiz-next"
        nextButton.addAction(UIAction { [weak self] _ in self?.advance() }, for: .touchUpInside)

        let score = UILabel()
        score.font = theme.font(20, .semibold)
        score.textColor = theme.text
        score.textAlignment = .center
        score.numberOfLines = 0
        score.tag = 9
        score.accessibilityIdentifier = "shell-quiz-score"
        var dc = UIButton.Configuration.filled()
        dc.title = "Done"
        dc.baseBackgroundColor = theme.accent
        dc.baseForegroundColor = theme.onAccent
        dc.cornerStyle = .large
        let doneButton = UIButton(configuration: dc, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        var ac = UIButton.Configuration.tinted()
        ac.title = "Quiz again"
        ac.baseBackgroundColor = theme.accent
        ac.baseForegroundColor = theme.accentText
        ac.cornerStyle = .large
        let againButton = UIButton(configuration: ac, primaryAction: UIAction { [weak self] _ in self?.again() })
        var pc = UIButton.Configuration.filled()
        pc.baseBackgroundColor = theme.accent
        pc.baseForegroundColor = theme.onAccent
        pc.cornerStyle = .large
        practiseButton.configuration = pc
        practiseButton.isHidden = true
        practiseButton.accessibilityIdentifier = "shell-quiz-practise"
        practiseButton.addAction(UIAction { [weak self] _ in self?.practise() }, for: .touchUpInside)
        self.doneButton = doneButton
        [againButton, doneButton, practiseButton].forEach { doneButtons.addArrangedSubview($0) }
        doneButtons.spacing = 12
        weakList.axis = .vertical
        weakList.spacing = 10
        weakList.accessibilityIdentifier = "shell-quiz-weak"
        weakList.translatesAutoresizingMaskIntoConstraints = false
        weakScroll.addSubview(weakList)
        weakScroll.isHidden = true
        let fit = weakScroll.heightAnchor.constraint(equalTo: weakList.heightAnchor)
        fit.priority = UILayoutPriority(600)
        NSLayoutConstraint.activate([
            fit,
            weakScroll.heightAnchor.constraint(lessThanOrEqualToConstant: 380),
            weakList.leadingAnchor.constraint(equalTo: weakScroll.contentLayoutGuide.leadingAnchor),
            weakList.trailingAnchor.constraint(equalTo: weakScroll.contentLayoutGuide.trailingAnchor),
            weakList.topAnchor.constraint(equalTo: weakScroll.contentLayoutGuide.topAnchor),
            weakList.bottomAnchor.constraint(equalTo: weakScroll.contentLayoutGuide.bottomAnchor),
            weakList.widthAnchor.constraint(equalTo: weakScroll.frameLayoutGuide.widthAnchor),
        ])
        [score, weakScroll, doneButtons].forEach { doneBox.addArrangedSubview($0) }
        weakScroll.widthAnchor.constraint(equalTo: doneBox.widthAnchor).isActive = true
        doneBox.axis = .vertical
        doneBox.spacing = 18
        doneBox.alignment = .center
        doneBox.isHidden = true

        let top = UIStackView(arrangedSubviews: [title, UIView(), counter, close])
        top.spacing = 10
        top.alignment = .center
        let main = UIStackView(arrangedSubviews: [top, progress, panel, options, nextButton, doneBox])
        main.axis = .vertical
        main.spacing = 16
        main.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(main)
        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            main.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            main.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 18),
            main.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            panel.heightAnchor.constraint(greaterThanOrEqualToConstant: 150),
            panel.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, multiplier: withPictures ? 0.42 : 0.35),
            asked.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 24),
            asked.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -24),
            asked.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
            asked.topAnchor.constraint(greaterThanOrEqualTo: panel.topAnchor, constant: 18),
            nextButton.heightAnchor.constraint(equalToConstant: 50),
        ])
        show()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    private func show() {
        guard at < questions.count else { return finish() }
        let q = questions[at]
        answered = false
        front.text = q.front
        ShellCardPictures.fill(pictures, ids: q.pictures, cover: q.cover, shown: false, tall: q.pictures.count == 1)
        counter.text = "\(at + 1) of \(questions.count)"
        progress.setProgress(Float(at) / Float(max(1, questions.count)), animated: true)
        options.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (i, o) in q.options.enumerated() {
            var c = UIButton.Configuration.filled()
            c.title = o
            c.titleAlignment = .leading
            c.baseBackgroundColor = theme.panel
            c.baseForegroundColor = theme.text
            c.cornerStyle = .large
            c.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [theme] a in var a = a; a.font = theme.font(16, .medium); return a }
            let b = UIButton(configuration: c, primaryAction: UIAction { [weak self] _ in self?.choose(i) })
            b.contentHorizontalAlignment = .leading
            b.layer.borderWidth = 1
            b.layer.borderColor = theme.separator.cgColor
            b.layer.cornerRadius = 12
            b.accessibilityIdentifier = "shell-quiz-option-\(i)"
            b.accessibilityLabel = "\(i + 1). \(o)"
            options.addArrangedSubview(b)
        }
        nextButton.isHidden = true
        UIAccessibility.post(notification: .layoutChanged, argument: front)
    }

    func choose(_ i: Int) {
        guard !answered, at < questions.count, i >= 0, i < questions[at].options.count else { return }
        answered = true
        let q = questions[at]
        if q.cover != nil { ShellCardPictures.fill(pictures, ids: q.pictures, cover: q.cover, shown: true, tall: q.pictures.count == 1) }
        if i == q.answer {
            right += 1
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            missed.append(q)
            // got it wrong: back in today's study
            OrbitShell.command("cardRate", ["id": q.id, "grade": 0])
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
        for (k, v) in options.arrangedSubviews.enumerated() {
            guard let b = v as? UIButton, var c = b.configuration else { continue }
            if k == q.answer {
                c.baseBackgroundColor = UIColor.systemGreen.withAlphaComponent(0.18)
                c.image = UIImage(systemName: "checkmark.circle.fill")
                c.imagePlacement = .trailing
                c.imagePadding = 8
                c.imageColorTransformer = UIConfigurationColorTransformer { _ in .systemGreen }
                b.layer.borderColor = UIColor.systemGreen.cgColor
            } else if k == i {
                c.baseBackgroundColor = UIColor.systemRed.withAlphaComponent(0.15)
                c.image = UIImage(systemName: "xmark.circle.fill")
                c.imagePlacement = .trailing
                c.imagePadding = 8
                c.imageColorTransformer = UIConfigurationColorTransformer { _ in .systemRed }
                b.layer.borderColor = UIColor.systemRed.cgColor
            } else {
                c.baseForegroundColor = theme.text3
            }
            b.configuration = c
            b.isUserInteractionEnabled = false
        }
        nextButton.configuration?.title = at + 1 < questions.count ? "Next" : "See score"
        nextButton.isHidden = false
    }

    func advance() {
        guard answered else { return }
        at += 1
        show()
    }

    private func again() {
        // the same deck, a new order and new wrong answers
        play(ShellCardQuiz.make(OrbitShell.state.cards.filter { $0.str("deck") == deck }, n: questions.count))
    }

    /// only the cards just missed, with new wrong answers from the whole deck
    private func practise() {
        let ids = Set(missed.map { $0.id })
        let all = OrbitShell.state.cards.filter { $0.str("deck") == deck }
        play(ShellCardQuiz.make(all.filter { ids.contains($0.str("id")) }, n: ids.count, deck: all))
    }

    private func play(_ fresh: [Question]) {
        guard !fresh.isEmpty, let host = presentingViewController else { return }
        let look = overrideUserInterfaceStyle
        dismiss(animated: true) { [theme, deck] in
            let vc = ShellCardQuiz(deck: deck, questions: fresh, theme: theme)
            vc.modalPresentationStyle = .formSheet
            vc.overrideUserInterfaceStyle = look
            host.present(vc, animated: true)
        }
    }

    /// a card to work on: its question, the right answer, and if it was forgotten before
    private func weakRow(_ q: Question) -> UIView {
        let l = UILabel()
        l.text = q.front
        l.font = theme.font(15, .semibold)
        l.textColor = theme.text
        l.numberOfLines = 2
        let a = UILabel()
        a.text = q.options[q.answer]
        a.font = theme.font(14)
        a.textColor = theme.accentText
        a.numberOfLines = 3
        let col = UIStackView(arrangedSubviews: [l, a])
        col.axis = .vertical
        col.spacing = 2
        if q.lapses > 0 {
            let f = UILabel()
            f.text = q.lapses == 1 ? "Forgotten once before" : "Forgotten \(q.lapses) times before"
            f.font = theme.font(12, .medium)
            f.textColor = theme.cardInk(.systemOrange)
            col.addArrangedSubview(f)
        }
        col.isLayoutMarginsRelativeArrangement = true
        col.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
        col.backgroundColor = theme.panel
        col.layer.cornerRadius = theme.paper ? 6 : 12
        col.isAccessibilityElement = true
        col.accessibilityLabel = "\(q.front): \(q.options[q.answer])"
        return col
    }

    private func finish() {
        progress.setProgress(1, animated: true)
        counter.text = "\(questions.count) of \(questions.count)"
        panel.isHidden = true
        options.isHidden = true
        nextButton.isHidden = true
        let pct = Int((Double(right) / Double(max(1, questions.count)) * 100).rounded())
        var text = "\(right) of \(questions.count) right · \(pct)%"
        text = (pct >= 80 ? "🎉 " : pct >= 50 ? "👍 " : "📚 ") + text
        if !missed.isEmpty {
            // the weakest first: those forgotten most often before, then in the order they were asked
            var order: [Question] = []
            for n in Set(missed.map { $0.lapses }).sorted(by: >) { order += missed.filter { $0.lapses == n } }
            text += missed.count == 1 ? "\nThis one comes back in today’s study." : "\nThese \(missed.count) come back in today’s study."
            for m in order { weakList.addArrangedSubview(weakRow(m)) }
            weakScroll.isHidden = false
            practiseButton.configuration?.title = missed.count == 1 ? "Practise it again" : "Practise these \(missed.count) again"
            practiseButton.isHidden = false
            // one filled button at a time
            doneButton?.configuration?.baseBackgroundColor = theme.panel
            doneButton?.configuration?.baseForegroundColor = theme.text
        }
        // each on one line, as wide as its words; under each other in a narrow window
        let narrow = view.bounds.width < 480
        doneButtons.axis = narrow ? .vertical : .horizontal
        for v in doneButtons.arrangedSubviews {
            guard let b = v as? UIButton, !b.isHidden else { continue }
            b.configuration?.titleLineBreakMode = .byTruncatingTail
            b.setContentCompressionResistancePriority(.required, for: .horizontal)
            b.heightAnchor.constraint(greaterThanOrEqualToConstant: 46).isActive = true
        }
        (doneBox.viewWithTag(9) as? UILabel)?.text = text
        doneBox.isHidden = false
    }
}

extension ShellPage {
    func openCardQuiz(deck: String) {
        // the deck's "cards each time", else 10 (always in a new random order)
        let each: Int = ShellCardChoice.saved(deck).count
        let qs = ShellCardQuiz.make(st.cards.filter { $0.str("deck") == deck }, n: each > 0 ? each : 10)
        guard !qs.isEmpty else {
            let a = UIAlertController(title: "Not enough cards for a quiz", message: "A quiz needs at least 4 cards with different answers in “\(deck)”.", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .cancel))
            root?.present(a)
            return
        }
        let vc = ShellCardQuiz(deck: deck, questions: qs, theme: t)
        vc.modalPresentationStyle = .formSheet
        root?.present(vc)
    }
}
