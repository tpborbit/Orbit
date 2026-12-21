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
    }

    /// up to `n` questions, or none when the deck has fewer than 4 different answers
    static func make(_ cards: [[String: Any]], n: Int = 10) -> [Question] {
        var seen = Set<String>()
        var backs: [String] = []
        for c in cards {
            let b = c.str("back").trimmingCharacters(in: .whitespacesAndNewlines)
            if !b.isEmpty, seen.insert(b.lowercased()).inserted { backs.append(b) }
        }
        guard backs.count >= 4 else { return [] }
        return cards.shuffled().prefix(n).compactMap { c in
            let right = c.str("back").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !right.isEmpty else { return nil }
            let wrong = backs.filter { $0.lowercased() != right.lowercased() }.shuffled().prefix(3)
            let options = ([right] + wrong).shuffled()
            return Question(id: c.str("id"), front: c.str("front"), options: options, answer: options.firstIndex(of: right) ?? 0)
        }
    }

    private let deck: String
    private let theme: ShellTheme
    private let questions: [Question]
    private var at = 0
    private var right = 0
    private var missed: [Question] = []
    private var answered = false
    private let progress = UIProgressView(progressViewStyle: .default)
    private let counter = UILabel()
    private let front = UILabel()
    private let options = UIStackView()
    private let nextButton = UIButton(type: .system)
    private let panel = UIView()
    private let doneBox = UIStackView()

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
        preferredContentSize = CGSize(width: 620, height: 680)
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
        front.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(front)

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
        let buttons = UIStackView(arrangedSubviews: [againButton, doneButton])
        buttons.spacing = 12
        [score, buttons].forEach { doneBox.addArrangedSubview($0) }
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
            panel.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, multiplier: 0.35),
            front.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 24),
            front.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -24),
            front.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
            front.topAnchor.constraint(greaterThanOrEqualTo: panel.topAnchor, constant: 18),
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

    private func choose(_ i: Int) {
        guard !answered, at < questions.count, i >= 0, i < questions[at].options.count else { return }
        answered = true
        let q = questions[at]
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

    private func advance() {
        guard answered else { return }
        at += 1
        show()
    }

    private func again() {
        // the same deck, a new order and new wrong answers
        let fresh = ShellCardQuiz.make(OrbitShell.state.cards.filter { $0.str("deck") == deck }, n: questions.count)
        guard !fresh.isEmpty, let host = presentingViewController else { return }
        dismiss(animated: true) { [theme, deck] in
            let vc = ShellCardQuiz(deck: deck, questions: fresh, theme: theme)
            vc.modalPresentationStyle = .formSheet
            host.present(vc, animated: true)
        }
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
        if !missed.isEmpty { text += "\n\nThe \(missed.count) you missed come back in today’s study." }
        (doneBox.viewWithTag(9) as? UILabel)?.text = text
        doneBox.isHidden = false
    }
}

extension ShellPage {
    func openCardQuiz(deck: String) {
        let qs = ShellCardQuiz.make(st.cards.filter { $0.str("deck") == deck })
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
