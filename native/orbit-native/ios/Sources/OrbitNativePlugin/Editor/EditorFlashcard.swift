import UIKit
import Vision

/// Flash cards from the page: circle a diagram (or select a picture, or writing) › Flash card. Cover its labels and
/// each one becomes a card, or use the picture as one card's question or answer. The cards go to the deck named
/// after the notebook (cards.ts addPictureCards) and come back like any other.
extension EditorViewController {
    /// `path`: the circled part of the page, when nothing of yours is in it (a picture inside the PDF)
    func makeFlashcard(from path: CGPath? = nil, on target: PageView? = nil) {
        if let p = target {
            lassoPage = p
            selectionOwner = p.page.ownerId
        }
        var area = CGRect.null
        if let p = path {
            area = p.boundingBoxOfPath
        } else if !selection.isEmpty {
            area = selectionBounds()
            // writing circled on a diagram: the whole loop, so the diagram comes along; a picture is taken as it is
            let onlyPictures = selected().allSatisfy { $0.type == "image" }
            if !onlyPictures, let c = captureArea { area = area.union(c.boundingBoxOfPath) }
        }
        guard !area.isNull else { return }
        let keep = captureArea
        captureArea = CGPath(rect: area.insetBy(dx: -6, dy: -6), transform: nil)
        let shot = screenshot()
        captureArea = keep
        let from = selPage?.page.id ?? ""
        guard let img = shot else { showToast("Couldn’t take that part of the page"); return }
        openFlashcardMaker(img, pageId: from)
    }

    /// `pageId`: the page the picture is from ("Where is this from?" while studying)
    func openFlashcardMaker(_ img: UIImage, pageId: String = "") {
        let vc = FlashcardMaker(image: FlashcardMaker.fitted(img), deck: config.title, accent: accent)
        vc.onMake = { [weak self] d in
            var cmd = d
            cmd["cmd"] = "card-picture"
            cmd["pageId"] = pageId
            self?.onCommand?(cmd)
        }
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 640, height: 720)
        nav.overrideUserInterfaceStyle = config.darkUI ? .dark : .light
        present(nav, animated: true)
    }
}

/// the sheet: the picture, what to do with it, and the words
final class FlashcardMaker: UIViewController, UITextFieldDelegate {
    var onMake: (([String: Any]) -> Void)?
    let board: FlashcardBoard
    let mode = UISegmentedControl(items: ["Cover labels", "Picture is the question", "Picture is the answer"])
    /// words read in the picture (0…1, from the top left): what a covered label says
    private(set) var words: [(String, CGRect)] = []
    private let image: UIImage
    private let deck: String
    private let accent: UIColor
    private let question = UITextField()
    private let answer = UITextField()
    private let hint = UILabel()
    private let coverAll = UIButton(type: .system)

    init(image: UIImage, deck: String, accent: UIColor) {
        self.image = image
        self.deck = deck
        self.accent = accent
        board = FlashcardBoard(image: image, accent: accent)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "New flash card"
        view.backgroundColor = .systemGroupedBackground
        view.tintColor = accent
        view.accessibilityIdentifier = "flashcard-maker"
        // boxes are drawn with a drag: a drag mustn't close the sheet and lose them
        isModalInPresentation = true
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let add = UIBarButtonItem(title: "Add", primaryAction: UIAction { [weak self] _ in self?.make() })
        add.style = .done
        navigationItem.rightBarButtonItem = add

        mode.selectedSegmentIndex = 0
        mode.addAction(UIAction { [weak self] _ in self?.update() }, for: .valueChanged)
        board.changed = { [weak self] in self?.update() }
        for f in [question, answer] {
            f.borderStyle = .roundedRect
            f.font = .systemFont(ofSize: 16)
            f.autocapitalizationType = .sentences
            f.clearButtonMode = .whileEditing
            f.returnKeyType = .done
            f.delegate = self
            f.heightAnchor.constraint(equalToConstant: 42).isActive = true
            f.addAction(UIAction { [weak self] _ in self?.update() }, for: .editingChanged)
        }
        question.accessibilityIdentifier = "flashcard-question"
        answer.accessibilityIdentifier = "flashcard-answer"
        hint.font = .systemFont(ofSize: 13)
        hint.textColor = .secondaryLabel
        hint.numberOfLines = 2
        hint.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        coverAll.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        coverAll.setContentCompressionResistancePriority(.required, for: .horizontal)
        coverAll.accessibilityIdentifier = "flashcard-cover-all"
        coverAll.addAction(UIAction { [weak self] _ in self?.coverLabels() }, for: .touchUpInside)
        let help = UIStackView(arrangedSubviews: [hint, coverAll])
        help.spacing = 12
        help.alignment = .center

        let main = UIStackView(arrangedSubviews: [mode, board, help, question, answer])
        main.axis = .vertical
        main.spacing = 12
        main.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(main)
        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            main.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            main.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            main.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -16),
        ])
        update()
        FlashcardMaker.read(image) { [weak self] found in
            self?.words = found
            self?.update()
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    private func typed(_ f: UITextField) -> String { (f.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

    private func update() {
        let m = mode.selectedSegmentIndex
        board.covering = m == 0
        answer.isHidden = m == 0
        let n = board.boxes.count
        var ready = false
        var add = "Add"
        switch m {
        case 0:
            ready = n > 0
            if n > 0 { add = n == 1 ? "Add 1 card" : "Add \(n) cards" }
            hint.text = n == 0 ? "Drag over each label to cover it. Every box becomes a card." : "Tap a box to take it off. The cards go in “\(deck)”."
            question.placeholder = "Question (optional): What’s covered here?"
        case 1:
            ready = !typed(answer).isEmpty
            hint.text = "The card goes in “\(deck)”."
            question.placeholder = "Question (optional): What is this?"
            answer.placeholder = "Answer"
        default:
            ready = !typed(question).isEmpty
            hint.text = "The card goes in “\(deck)”."
            question.placeholder = "Question"
            answer.placeholder = "Words with the picture (optional)"
        }
        let free = uncovered().count
        coverAll.isHidden = m != 0 || (free == 0 && n == 0)
        coverAll.setTitle(free > 0 ? "Cover all \(free) labels" : "Clear", for: .normal)
        if free == 1 { coverAll.setTitle("Cover the label", for: .normal) }
        navigationItem.rightBarButtonItem?.title = add
        navigationItem.rightBarButtonItem?.isEnabled = ready
    }

    /// labels found in the picture with no box on them yet
    private func uncovered() -> [CGRect] {
        words.map { $0.1 }.filter { w in !board.boxes.contains { $0.contains(CGPoint(x: w.midX, y: w.midY)) } }
    }

    /// a box on every label found; when all are covered, all boxes off
    func coverLabels() {
        let free = uncovered()
        if free.isEmpty {
            board.boxes = []
        } else {
            let room = CGRect(x: 0, y: 0, width: 1, height: 1)
            board.boxes += free.map { $0.insetBy(dx: -0.006, dy: -0.006).intersection(room) }
        }
        update()
    }

    /// what a box covers, read from the picture (empty when nothing could be read)
    func text(under box: CGRect) -> String {
        words.filter { box.contains(CGPoint(x: $0.1.midX, y: $0.1.midY)) }.map { $0.0 }.joined(separator: " ")
    }

    func make() {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return }
        let q = typed(question), a = typed(answer)
        var cards: [[String: Any]] = []
        var boxes: [[Double]] = []
        switch mode.selectedSegmentIndex {
        case 0:
            for (i, b) in board.boxes.enumerated() {
                boxes.append([Double(b.minX), Double(b.minY), Double(b.width), Double(b.height)])
                cards.append(["front": q, "back": text(under: b), "box": i])
            }
        case 1: cards.append(["front": q, "back": a, "side": "front"])
        default: cards.append(["front": q, "back": a, "side": "back"])
        }
        guard !cards.isEmpty else { return }
        onMake?(["data": data.base64EncodedString(), "cards": cards, "boxes": boxes])
        dismiss(animated: true)
    }

    /// at most 1600 points on its long side, with no see-through parts (it's kept as a JPEG)
    static func fitted(_ img: UIImage) -> UIImage {
        let w = img.size.width * img.scale, h = img.size.height * img.scale
        let k = min(1, 1600 / max(1, max(w, h)))
        let size = CGSize(width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded()))
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            img.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// the lines of text in a picture and where they are, read on the iPad (Thai and English)
    static func read(_ img: UIImage, done: @escaping ([(String, CGRect)]) -> Void) {
        guard let cg = img.cgImage else { done([]); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            let langs = EditorViewController.ocrLanguages(req).filter { $0.hasPrefix("th") || $0.hasPrefix("en") }
            if !langs.isEmpty { req.recognitionLanguages = langs }
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
            var out: [(String, CGRect)] = []
            for o in req.results ?? [] {
                guard let c = o.topCandidates(1).first else { continue }
                let b = o.boundingBox
                out.append((c.string, CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)))
            }
            // (a page of text isn't a diagram: the first 60 are plenty)
            let list = Array(out.prefix(60))
            DispatchQueue.main.async { done(list) }
        }
    }
}

/// the picture with boxes on it: drag to cover, tap a box to take it off
final class FlashcardBoard: UIView {
    var boxes: [CGRect] = [] { didSet { art.setNeedsDisplay() } }
    var covering = true { didSet { art.isHidden = !covering } }
    var changed: () -> Void = {}
    private let picture = UIImageView()
    private let art = FlashcardArt()
    private var start = CGPoint.zero

    init(image: UIImage, accent: UIColor) {
        super.init(frame: .zero)
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = 12
        clipsToBounds = true
        picture.image = image
        picture.contentMode = .scaleAspectFit
        addSubview(picture)
        art.backgroundColor = .clear
        art.isOpaque = false
        art.isUserInteractionEnabled = false
        art.accent = accent
        art.board = self
        addSubview(art)
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            setContentHuggingPriority(UILayoutPriority(1), for: axis)
            setContentCompressionResistancePriority(UILayoutPriority(1), for: axis)
        }
        // from the first touch, so the sheet doesn't take the drag for itself
        let g = UILongPressGestureRecognizer(target: self, action: #selector(drawn(_:)))
        g.minimumPressDuration = 0
        g.allowableMovement = .greatestFiniteMagnitude
        addGestureRecognizer(g)
        isAccessibilityElement = true
        accessibilityLabel = "The picture. Drag over a label to cover it."
        accessibilityIdentifier = "flashcard-board"
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.frame = bounds.insetBy(dx: 8, dy: 8)
        art.frame = shown
        art.setNeedsDisplay()
    }

    /// where the picture is on the board
    private var shown: CGRect {
        let room = bounds.insetBy(dx: 8, dy: 8)
        guard let s = picture.image?.size, s.width > 0, s.height > 0, room.width > 0, room.height > 0 else { return .zero }
        let k = min(room.width / s.width, room.height / s.height)
        let w = s.width * k, h = s.height * k
        return CGRect(x: room.midX - w / 2, y: room.midY - h / 2, width: w, height: h)
    }

    @objc private func drawn(_ g: UILongPressGestureRecognizer) {
        let r = shown
        guard covering, r.width > 0, r.height > 0 else { return }
        let at = g.location(in: self)
        let p = CGPoint(x: min(1, max(0, (at.x - r.minX) / r.width)), y: min(1, max(0, (at.y - r.minY) / r.height)))
        if g.state == .began {
            window?.endEditing(true)
            start = p
        }
        let box = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
        switch g.state {
        case .began, .changed:
            art.drawing = box
        case .ended:
            art.drawing = nil
            if box.width * r.width > 8, box.height * r.height > 6 {
                boxes.append(box)
                UISelectionFeedbackGenerator().selectionChanged()
                changed()
            } else if let i = boxes.lastIndex(where: { $0.contains(p) }) {
                boxes.remove(at: i)
                changed()
            }
        default:
            art.drawing = nil
        }
    }
}

/// the boxes, over the picture
final class FlashcardArt: UIView {
    weak var board: FlashcardBoard?
    var accent = UIColor.systemBlue
    var drawing: CGRect? { didSet { setNeedsDisplay() } }

    override func draw(_ rect: CGRect) {
        var all = board?.boxes ?? []
        if let d = drawing { all.append(d) }
        for b in all {
            let r = CGRect(x: b.minX * bounds.width, y: b.minY * bounds.height, width: b.width * bounds.width, height: b.height * bounds.height)
            let p = UIBezierPath(roundedRect: r, cornerRadius: 3)
            accent.withAlphaComponent(0.72).setFill()
            p.fill()
            accent.setStroke()
            p.lineWidth = 1.5
            p.stroke()
        }
    }
}
