import UIKit

/// "Edit words" for writing that has no words with it (written with the Pencil, or typed before Orbit kept them):
/// Orbit reads it on the iPad, you check the words, and they're written in My handwriting in the same place and size.
/// Nothing on the page changes before the new ink is there; both happen in one undo step.
extension TypedInk {
    /// one line of writing on the page: its words and where its ink is (page points)
    struct InkLine {
        var text: String
        var area: CGRect
    }

    /// how far these letters reach above and below the line they stand on, in letter sizes (the engine's measures)
    static func reach(_ text: String) -> (up: Double, down: Double) {
        var up = 0.0, down = 0.0
        // the top of the letter under the marks, and of the vowel above it
        var letter = 0.54, vowel = 0.0
        for u in text.unicodeScalars {
            let key = String(Character(u))
            guard let p = HandwritingBox.properSize(key) else { continue }
            let height = Double(-p.0)
            switch u.value {
            case 0x0E38, 0x0E39:
                down = max(down, 0.07 + height)
            case 0x0E31, 0x0E34...0x0E37, 0x0E47, 0x0E4D:
                vowel = letter + 0.07 + height
                up = max(up, vowel)
            case 0x0E48...0x0E4C:
                let under = vowel > 0 ? vowel + 0.05 : letter + 0.07
                up = max(up, under + height)
            default:
                letter = height
                vowel = 0
                up = max(up, height)
                down = max(down, Double(p.1))
            }
        }
        return up > 0 ? (up, down) : (0.72, down)
    }

    /// the letter size this writing is in: what each line's height says, the middle one of them
    static func fontSize(_ lines: [InkLine]) -> Double {
        var all: [Double] = []
        for l in lines where l.area.height > 1 {
            let r = reach(l.text)
            all.append(Double(l.area.height) / (r.up + r.down))
        }
        guard !all.isEmpty else { return 20 }
        all.sort()
        let mid = all.count % 2 == 1 ? all[all.count / 2] : (all[all.count / 2 - 1] + all[all.count / 2]) / 2
        return min(200, max(6, (mid * 2).rounded() / 2))
    }

    /// where a line's letters stand, for writing of this size
    static func baseline(_ l: InkLine, size: Double) -> Double {
        let r = reach(l.text)
        let fromTop = Double(l.area.minY) + r.up * size, fromBottom = Double(l.area.maxY) - r.down * size
        return (fromTop + fromBottom) / 2
    }

    /// the lines that were read (boxes 0…1 from the picture's bottom left) with the ink that belongs to each
    static func lines(read: [(String, CGRect)], in area: CGRect, ink: [CGRect]) -> [InkLine] {
        var found = read.filter { !$0.0.trimmingCharacters(in: .whitespaces).isEmpty }.map { (x: (String, CGRect)) -> InkLine in
            let b = x.1
            let r = CGRect(x: area.minX + b.minX * area.width, y: area.minY + (1 - b.maxY) * area.height, width: b.width * area.width, height: b.height * area.height)
            return InkLine(text: x.0.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces), area: r)
        }
        guard !found.isEmpty else { return [] }
        var own = [CGRect](repeating: .null, count: found.count)
        for r in ink {
            var best = 0
            var far = CGFloat.greatestFiniteMagnitude
            for (i, l) in found.enumerated() {
                let d = r.midY < l.area.minY ? l.area.minY - r.midY : max(0, r.midY - l.area.maxY)
                // (between two lines that overlap: the nearer middle)
                let score = d * 1000 + abs(r.midY - l.area.midY)
                if score < far { far = score; best = i }
            }
            own[best] = own[best].union(r)
        }
        for i in found.indices where !own[i].isNull && own[i].height > 1 { found[i].area = own[i] }
        return found
    }

    /// where a stroke's ink is, without the room its item keeps around it
    static func inkArea(_ o: EdObject) -> CGRect {
        var r = CGRect.null
        let t = o.transform
        var i = 0
        while i + 1 < o.points.count {
            let p = CGPoint(x: o.points[i], y: o.points[i + 1]).applying(t)
            r = r.union(CGRect(x: p.x, y: p.y, width: 0, height: 0))
            i += 3
        }
        return r
    }

    /// the text box for these words over the writing (same first line, same left edge, same letter size), and where
    /// its words sit
    static func over(_ lines: [InkLine], text: String, ownerId: String, color: String, pageWidth: Double) -> (box: EdObject, place: [String: Any])? {
        guard let first = lines.first, let last = lines.last else { return nil }
        let size = fontSize(lines)
        var area = CGRect.null
        for l in lines { area = area.union(l.area) }
        let x = Double(area.minX) - 4
        guard var box = TypedInk.box(text: text, ownerId: ownerId, x: x, y: Double(area.minY), width: 100, size: size, color: color) else { return nil }
        // as wide as its longest line, so the lines break where they broke
        let font = TextDraw.style(box.data).font
        var widest = Double(area.width)
        for t in text.components(separatedBy: "\n") {
            widest = max(widest, Double((t as NSString).size(withAttributes: [.font: font]).width))
        }
        box.width = max(40, min(widest + 12, pageWidth - x - 4))
        var place = TextDraw.place(box)
        box.y = baseline(first, size: size) - num(place["firstBaseline"])
        box.height = TextDraw.fitHeight(box)
        // lines as far apart as they were
        if lines.count > 1 {
            let step = (baseline(last, size: size) - baseline(first, size: size)) / Double(lines.count - 1)
            if step > size * 0.9, step < size * 4 { place["lineHeight"] = step }
        }
        return (box, place)
    }
}

extension EditorViewController {
    func readInkWords(_ ids: [String]) {
        endTextEditing()
        guard !EditorViewController.handwritings.isEmpty else { showToast("Make your handwriting first: Settings › My handwriting"); return }
        let all = ids.compactMap { model.objects[$0] }.filter { $0.isStroke && !$0.locked && $0.tool != .highlighter }
        guard let owner = all.first?.ownerId, let page = pageViews.first(where: { $0.page.ownerId == owner }) else { showToast("Select handwriting first"); return }
        let items = all.filter { $0.ownerId == owner }
        guard let (img, area) = inkImage(items, on: page) else { showToast("Select handwriting first"); return }
        showToast("Reading your handwriting…")
        EditorViewController.recognize(img) { [weak self] read in
            guard let self = self, self.view.window != nil, self.presentedViewController == nil else { return }
            let lines = TypedInk.lines(read: read, in: area, ink: items.map { TypedInk.inkArea($0) })
            self.showInkWords(items, picture: img, lines: lines)
        }
    }

    /// the words found, to check; Write replaces the ink
    @discardableResult
    func showInkWords(_ items: [EdObject], picture: UIImage, lines: [TypedInk.InkLine]) -> InkWordsSheet {
        let words = lines.map { $0.text }.joined(separator: "\n")
        let sheet = InkWordsSheet(picture: picture, words: words, hand: handFor(handwritingId ?? ""), tint: accent)
        sheet.onWrite = { [weak self] text, hand, done in
            guard let self = self else { return }
            self.writeOver(items, lines: lines, text: text, hand: hand, done: done)
        }
        let nav = UINavigationController(rootViewController: sheet)
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 540, height: 520)
        nav.overrideUserInterfaceStyle = config.darkUI ? .dark : .light
        present(nav, animated: true)
        return sheet
    }

    /// `done`: nil when it's written, else why not (the ink is as it was)
    func writeOver(_ items: [EdObject], lines: [TypedInk.InkLine], text: String, hand: String, done: @escaping (String?) -> Void) {
        let now = items.compactMap { model.objects[$0.id] }
        guard now.count == items.count, let first = now.first else { done("That writing has changed. Close this and select it again."); return }
        var spots = lines
        if spots.isEmpty {
            // nothing was read: the whole writing, shared by the lines you typed
            var area = CGRect.null
            for o in now { area = area.union(TypedInk.inkArea(o)) }
            let typed = text.components(separatedBy: "\n")
            let h = area.height / CGFloat(typed.count)
            spots = typed.enumerated().map { (i: Int, t: String) -> TypedInk.InkLine in
                TypedInk.InkLine(text: t, area: CGRect(x: area.minX, y: area.minY + CGFloat(i) * h, width: area.width, height: h))
            }
        }
        // the colour most of it is in
        var counts: [String: Int] = [:]
        for o in now { counts[o.color, default: 0] += 1 }
        let color = counts.max { $0.value < $1.value }?.key ?? "#1d1d1f"
        let wide = config.pages.first { $0.ownerId == first.ownerId }?.width ?? 595
        guard let (box, place) = TypedInk.over(spots, text: text, ownerId: first.ownerId, color: color, pageWidth: wide) else { done("Couldn't write that. Your writing is unchanged."); return }
        handwrite(text: text, ownerId: box.ownerId, x: box.x, y: box.y, width: box.width, size: num(box.data["fontSize"], 20), color: color,
                  handwritingId: hand, replaceId: nil, replacing: now, seed: box.id, box: place, source: box, done: { (ok: Bool) in
            done(ok ? nil : "Couldn't write that. Your writing is unchanged.")
        })
    }
}

/// the picture of the writing, the words found (to fix), the handwriting to write in
final class InkWordsSheet: UIViewController, UITextViewDelegate {
    private let picture: UIImage
    private let words: String
    private(set) var hand: String?
    private let tint: UIColor
    let field = UITextView()
    private let note = UILabel()
    private let which = UIButton(type: .system)
    private var writing = false
    /// the words, the handwriting's id, and what to call when it's done (why not, or nil)
    var onWrite: ((String, String, @escaping (String?) -> Void) -> Void)?

    init(picture: UIImage, words: String, hand: String?, tint: UIColor) {
        self.picture = picture
        self.words = words
        self.hand = hand
        self.tint = tint
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        view.tintColor = tint
        view.accessibilityIdentifier = "ink-words"
        navigationItem.title = "Edit words"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Write", primaryAction: UIAction { [weak self] _ in self?.write() })
        navigationItem.rightBarButtonItem?.style = .done
        navigationController?.navigationBar.tintColor = tint
        let image = UIImageView(image: picture)
        image.contentMode = .scaleAspectFit
        image.backgroundColor = .white
        image.layer.cornerRadius = 12
        image.clipsToBounds = true
        image.isAccessibilityElement = true
        image.accessibilityLabel = "Your writing"
        image.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        image.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        image.heightAnchor.constraint(equalToConstant: 130).isActive = true
        let head = UILabel()
        head.text = "Check the words"
        head.font = .systemFont(ofSize: 15, weight: .semibold)
        field.text = words
        field.font = .systemFont(ofSize: 18)
        field.backgroundColor = .secondarySystemGroupedBackground
        field.layer.cornerRadius = 12
        field.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 12, right: 10)
        field.smartQuotesType = .no
        field.delegate = self
        field.accessibilityIdentifier = "ink-words-field"
        let label = UILabel()
        label.text = "Handwriting"
        label.font = .systemFont(ofSize: 15)
        which.contentHorizontalAlignment = .trailing
        which.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        which.accessibilityIdentifier = "ink-words-hand"
        let row = UIStackView(arrangedSubviews: [label, which])
        row.spacing = 10
        note.font = .systemFont(ofSize: 13)
        note.textColor = .secondaryLabel
        note.numberOfLines = 0
        note.text = words.isEmpty ? "Orbit couldn't read this. Type the words, and they're written in its place."
            : "Write puts these words in your handwriting in the same place. Undo brings your writing back."
        let stack = UIStackView(arrangedSubviews: [image, head, field, row, note])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -12),
        ])
        showHand()
        showReady()
    }

    private func showHand() {
        let list = EditorViewController.handwritings
        let name = list.first { $0.str("id") == hand }?.str("name") ?? ""
        which.setTitle(name + (list.count > 1 ? " ▾" : ""), for: .normal)
        which.isEnabled = list.count > 1
        which.showsMenuAsPrimaryAction = true
        which.menu = UIMenu(children: list.map { (x: [String: Any]) -> UIAction in
            let id = x.str("id")
            return UIAction(title: x.str("name"), state: id == hand ? .on : .off) { [weak self] _ in
                self?.hand = id
                self?.showHand()
            }
        })
    }

    private func showReady() {
        let empty = field.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        navigationItem.rightBarButtonItem?.isEnabled = !empty && !writing && hand != nil
    }

    func textViewDidChange(_ tv: UITextView) { showReady() }

    func write() {
        let text = field.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !writing, let h = hand, let go = onWrite else { return }
        writing = true
        showReady()
        go(text, h) { [weak self] (why: String?) in
            guard let self = self else { return }
            self.writing = false
            self.showReady()
            if let w = why { self.note.text = w; return }
            if self.presentingViewController != nil { self.dismiss(animated: true) }
        }
    }
}
