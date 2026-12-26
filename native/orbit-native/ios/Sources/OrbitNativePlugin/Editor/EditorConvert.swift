import UIKit
import Vision

/// Handwriting → text and text in pictures (OCR), in every language the iPad reads: Apple's on-device recognition.
extension EditorViewController {
    /// the selected ink as a black-on-white picture (just the writing, nothing of the page under it)
    func inkImage(_ items: [EdObject], on page: PageView) -> (UIImage, CGRect)? {
        let strokes = items.filter { $0.isStroke && $0.tool != .highlighter }
        guard !strokes.isEmpty else { return nil }
        var b = CGRect.null
        for o in strokes { b = b.union(o.pageBounds) }
        b = b.insetBy(dx: -12, dy: -12)
        let scale: CGFloat = max(1, min(4, 1600 / max(b.width, b.height)))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = scale
        let img = UIGraphicsImageRenderer(size: b.size, format: fmt).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(origin: .zero, size: b.size))
            let ctx = c.cgContext
            ctx.translateBy(x: -b.minX, y: -b.minY)
            for o in strokes {
                // (an inverted page draws white as black)
                let dark = o.recoloured(page.invert ? "#ffffff" : "#000000")
                guard let l = page.makeLayer(dark) else { continue }
                ctx.saveGState()
                ctx.translateBy(x: l.frame.minX, y: l.frame.minY)
                l.render(in: ctx)
                ctx.restoreGState()
            }
        }
        return (img, b)
    }

    /// every language the iPad can read (Thai, English, Chinese, Japanese, Korean, Vietnamese, French, German,
    /// Spanish, Russian, Arabic…), the iPad's own languages first, then Thai and English, then the rest
    static func ocrLanguages(_ req: VNRecognizeTextRequest) -> [String] {
        let have = (try? req.supportedRecognitionLanguages()) ?? ["en-US"]
        var order: [String] = []
        func add(_ code: String) {
            // "th" / "th-TH" / "zh-Hans": the closest one the iPad has
            let base = code.split(separator: "-").first.map(String.init) ?? code
            if let m = have.first(where: { $0 == code }) ?? have.first(where: { $0.hasPrefix(base + "-") || $0 == base }), !order.contains(m) { order.append(m) }
        }
        Locale.preferredLanguages.forEach(add)
        ["th-TH", "en-US"].forEach(add)
        have.forEach(add)
        return order.isEmpty ? ["en-US"] : order
    }

    /// recognised lines (any language the iPad reads) in a picture, in reading order. Two readings: one with the
    /// language detected by itself, one with Thai + English (and your iPad's languages) together — mixed Thai and
    /// English on one line reads better that way; the reading the recogniser is surer of is kept.
    static func recognize(_ image: UIImage, done: @escaping ([(String, CGRect)]) -> Void) {
        guard let cg = image.cgImage else { return done([]) }
        DispatchQueue.global(qos: .userInitiated).async {
            func run(auto: Bool) -> (lines: [(String, CGRect)], score: Double) {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.usesLanguageCorrection = true
                let langs = EditorViewController.ocrLanguages(req)
                if auto {
                    req.recognitionLanguages = langs
                    if #available(iOS 16.0, *) { req.automaticallyDetectsLanguage = true }
                } else {
                    // mixed: Thai and English (and the iPad's first language) at once
                    req.recognitionLanguages = Array(langs.filter { $0.hasPrefix("th") || $0.hasPrefix("en") || $0 == langs.first }.prefix(3))
                    if #available(iOS 16.0, *) { req.automaticallyDetectsLanguage = false }
                }
                try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
                let obs = req.results ?? []
                var score = 0.0
                let lines = obs.compactMap { o -> (String, CGRect)? in
                    guard let c = o.topCandidates(1).first else { return nil }
                    score += Double(c.confidence) * Double(c.string.count)
                    return (c.string, o.boundingBox)
                }
                return (lines, score)
            }
            let a = run(auto: true), b = run(auto: false)
            let best = b.score > a.score ? b.lines : a.lines
            let ordered = EditorViewController.readingOrder(best)
            DispatchQueue.main.async { done(ordered) }
        }
    }

    /// pieces on the same row joined left to right (a label or a diagram word stays on its line); rows top to bottom
    static func readingOrder(_ items: [(String, CGRect)]) -> [(String, CGRect)] {
        let sorted = items.sorted { $0.1.midY > $1.1.midY }
        var rows: [[(String, CGRect)]] = []
        for it in sorted {
            if let last = rows.last, let ref = last.first, abs(ref.1.midY - it.1.midY) < max(ref.1.height, it.1.height) * 0.5 {
                rows[rows.count - 1].append(it)
            } else { rows.append([it]) }
        }
        return rows.map { row in
            let r = row.sorted { $0.1.minX < $1.1.minX }
            var box = CGRect.null
            for x in r { box = box.union(x.1) }
            return (r.map { $0.0 }.joined(separator: "  "), box)
        }
    }

    /// the lasso's handwriting converted to text: shown in a sheet to check and edit, then Copy (the writing stays)
    func convertInkToText() {
        guard let page = selPage else { return }
        let items = selection.compactMap { model.objects[$0] }
        guard let (img, b) = inkImage(items, on: page) else { showToast("Select handwriting first"); return }
        showToast("Reading your handwriting…")
        // the page under it too (printed PDF text, pictures): what you circled, all of it
        lassoPage = page
        selectionOwner = page.page.ownerId
        let shot = screenshot()
        EditorViewController.recognize(img) { [weak self] lines in
            guard let self = self else { return }
            let ink = lines.map { $0.0 }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let finish = { (printed: String) in
                let parts = [ink, printed].filter { !$0.isEmpty }
                guard !parts.isEmpty else { self.showToast("No writing recognised"); return }
                self.showTextResult(title: "Text here", text: parts.joined(separator: "\n\n"), page: page, place: CGPoint(x: b.minX, y: b.maxY + 8))
            }
            guard let shot = shot else { finish(""); return }
            EditorViewController.recognize(shot) { more in
                // only lines the handwriting reading didn't already give
                let have = Set(lines.map { $0.0.lowercased().filter { !$0.isWhitespace } })
                let extra = more.map { $0.0 }.filter { !have.contains($0.lowercased().filter { !$0.isWhitespace }) }
                finish(ink.isEmpty || extra.count > 2 ? extra.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) : "")
            }
        }
    }

    /// the text Orbit read, in a sheet you can edit: Copy · Add as text box · Look Up
    func showTextResult(title: String, text: String, page: PageView, place: CGPoint) {
        let vc = TextResultSheet(title: title, text: text)
        vc.onCopy = { [weak self] t in UIPasteboard.general.string = t; self?.showToast("Text copied") }
        vc.onLookUp = { [weak self] t in self?.lookUp(String(t.prefix(400))) }
        vc.onAdd = { [weak self] t in
            guard let self = self else { return }
            let now = isoNow(), id = newId()
            guard var o = EdObject(["id": id, "ownerId": page.page.ownerId, "type": "text", "x": Double(place.x), "y": Double(place.y), "width": 280.0, "height": 40.0,
                                    "rotation": 0, "z": self.model.nextZ(page.page.ownerId), "locked": false,
                                    "data": ["variant": "text", "text": t, "fontSize": 14.0, "color": "#1d1d1f", "fill": "", "align": "left", "bold": false, "font": "sans"],
                                    "createdAt": now, "updatedAt": now]) else { return }
            o.height = TextDraw.fitHeight(o)
            self.model.commit([(id, o)])
        }
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 520, height: 520)
        nav.overrideUserInterfaceStyle = config.darkUI ? .dark : .unspecified
        present(nav, animated: true)
    }

    /// text in a picture (OCR): copy it, or put it on the page as a text box
    func readTextInPicture(_ o: EdObject, on page: PageView) {
        guard let l = page.layer(for: o.id) else { return }
        let r = l.frame
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = max(1, min(4, 2000 / max(r.width, r.height)))
        let img = UIGraphicsImageRenderer(size: r.size, format: fmt).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(origin: .zero, size: r.size))
            l.render(in: c.cgContext)
        }
        showToast("Reading the text in the picture…")
        EditorViewController.recognize(img) { [weak self] lines in
            guard let self = self else { return }
            let text = lines.map { $0.0 }.joined(separator: "\n")
            guard !text.isEmpty else { self.showToast("No text found in this picture"); return }
            self.showTextResult(title: "Text in the picture", text: text, page: page, place: CGPoint(x: r.maxX + 12, y: r.minY))
        }
    }
}

/// the text Orbit read (handwriting or a picture), editable before you copy it
final class TextResultSheet: UIViewController {
    private let tv = UITextView()
    private let initial: String
    var onCopy: ((String) -> Void)?
    var onAdd: ((String) -> Void)?
    var onLookUp: ((String) -> Void)?

    init(title: String, text: String) {
        initial = text
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Copy", primaryAction: UIAction { [weak self] _ in
            guard let self = self else { return }
            self.onCopy?(self.tv.text)
            self.dismiss(animated: true)
        })
        tv.text = initial
        tv.font = .systemFont(ofSize: 17)
        tv.backgroundColor = .secondarySystemGroupedBackground
        tv.layer.cornerRadius = 12
        tv.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 12, right: 10)
        tv.accessibilityIdentifier = "text-result"
        let hint = UILabel()
        hint.text = "Fix anything Samut read wrong, then Copy."
        hint.font = .systemFont(ofSize: 13)
        hint.textColor = .secondaryLabel
        func btn(_ t: String, _ img: String, _ act: @escaping () -> Void) -> UIButton {
            var c = UIButton.Configuration.gray()
            c.title = t
            c.image = UIImage(systemName: img)
            c.imagePadding = 6
            c.cornerStyle = .large
            let b = UIButton(configuration: c, primaryAction: UIAction { _ in act() })
            return b
        }
        let add = btn("Add as text box", "textbox") { [weak self] in guard let self = self else { return }; self.onAdd?(self.tv.text); self.dismiss(animated: true) }
        let look = btn("Look Up", "character.book.closed") { [weak self] in guard let self = self else { return }; let t = self.tv.text ?? ""; self.dismiss(animated: true) { self.onLookUp?(t) } }
        var cc = UIButton.Configuration.filled()
        cc.title = "Copy"
        cc.image = UIImage(systemName: "doc.on.doc")
        cc.imagePadding = 6
        cc.cornerStyle = .large
        let copy = UIButton(configuration: cc, primaryAction: UIAction { [weak self] _ in guard let self = self else { return }; self.onCopy?(self.tv.text); self.dismiss(animated: true) })
        let row = UIStackView(arrangedSubviews: [add, look, copy])
        row.spacing = 8
        row.distribution = .fillEqually
        let stack = UIStackView(arrangedSubviews: [hint, tv, row])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -12),
            row.heightAnchor.constraint(equalToConstant: 46),
        ])
    }
}
