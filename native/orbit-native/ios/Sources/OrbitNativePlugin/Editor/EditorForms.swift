import UIKit
import PDFKit

// MARK: PDF forms: a PDF's form fields are found on its pages and shown with a light tint. Tapping a field types
// into it (an ordinary text box made to the field's size, so it saves, syncs, searches and exports like any text),
// ticks a box, or picks from the field's list. Return or Next goes to the next field on the page.

struct FormField {
    enum Kind { case text, check, choice }
    let name: String
    let kind: Kind
    let rect: CGRect
    let options: [String]
    let multiline: Bool
}

enum FormCache {
    static var fields: [String: [FormField]] = [:]
}

extension EditorViewController {
    func formFields(_ page: PageView) -> [FormField] {
        let pid = page.page.id
        if let f = FormCache.fields[pid] { return f }
        guard let i = config.pages.firstIndex(where: { $0.id == pid }), config.pages[i].fileId != nil,
              let pg = TextSelectionController.pdfPage(self, i), let m = TextSelectionController.mapping(self, i) else { FormCache.fields[pid] = []; return [] }
        var out: [FormField] = []
        for a in pg.annotations where a.type == "Widget" || a.type == PDFAnnotationSubtype.widget.rawValue {
            let rect = a.bounds.applying(m).standardized
            guard rect.width > 4, rect.height > 4 else { continue }
            let name = a.fieldName ?? "field\(out.count)"
            switch a.widgetFieldType {
            case .text: out.append(FormField(name: name, kind: .text, rect: rect, options: [], multiline: a.isMultiline))
            case .button where a.widgetControlType == .checkBoxControl || a.widgetControlType == .radioButtonControl:
                out.append(FormField(name: name + (a.widgetControlType == .radioButtonControl ? "#\(a.buttonWidgetStateString)" : ""), kind: .check, rect: rect, options: [], multiline: false))
            case .choice: out.append(FormField(name: name, kind: .choice, rect: rect, options: a.choices ?? [], multiline: false))
            default: break
            }
        }
        // reading order: top to bottom, then left to right
        out.sort { abs($0.rect.minY - $1.rect.minY) > 4 ? $0.rect.minY < $1.rect.minY : $0.rect.minX < $1.rect.minX }
        FormCache.fields[pid] = out
        return out
    }

    /// the light tint over a page's fields, so they can be found
    func showFormTint(_ page: PageView) {
        page.layer.sublayers?.filter { $0.name == "formTint" }.forEach { $0.removeFromSuperlayer() }
        let fields = formFields(page)
        guard !fields.isEmpty else { return }
        let l = CAShapeLayer()
        l.name = "formTint"
        let path = UIBezierPath()
        for f in fields { path.append(UIBezierPath(roundedRect: f.rect, cornerRadius: 2)) }
        l.path = path.cgPath
        l.fillColor = UIColor.systemBlue.withAlphaComponent(0.08).cgColor
        l.strokeColor = UIColor.systemBlue.withAlphaComponent(0.35).cgColor
        l.lineWidth = 0.75
        l.zPosition = -1
        page.layer.addSublayer(l)
    }

    func formObject(_ page: PageView, _ name: String) -> EdObject? {
        model.on(page.page.ownerId).first { (($0.raw["data"] as? [String: Any])?["formField"] as? String) == name }
    }

    /// a tap on a form field: true when it was one
    func formTap(_ page: PageView, _ p: CGPoint) -> Bool {
        guard let f = formFields(page).first(where: { $0.rect.insetBy(dx: -2, dy: -2).contains(p) }) else { return false }
        clearSelection()
        switch f.kind {
        case .text: fillFormText(page, f)
        case .check:
            if let o = formObject(page, f.name) { model.commit([(o.id, nil)]) }
            else {
                // a radio button: the others in its group are cleared
                let group = f.name.split(separator: "#").first.map(String.init) ?? f.name
                if f.name.contains("#") {
                    let others = formFields(page).filter { $0.name != f.name && $0.name.hasPrefix(group + "#") }.compactMap { formObject(page, $0.name) }
                    if !others.isEmpty { model.commit(others.map { ($0.id, nil) }) }
                }
                putFormValue(page, f, "✓", align: "center")
            }
        case .choice:
            guard !f.options.isEmpty else { fillFormText(page, f); return true }
            let a = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
            for o in f.options { a.addAction(UIAlertAction(title: o, style: .default) { [weak self] _ in self?.putFormValue(page, f, o, align: "left") }) }
            if let o = formObject(page, f.name) { a.addAction(UIAlertAction(title: "Clear", style: .destructive) { [weak self] _ in self?.model.commit([(o.id, nil)]) }) }
            a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            a.popoverPresentationController?.sourceView = page
            a.popoverPresentationController?.sourceRect = f.rect
            present(a, animated: true)
        }
        return true
    }

    @discardableResult
    func putFormValue(_ page: PageView, _ f: FormField, _ text: String, align: String) -> String? {
        if var o = formObject(page, f.name) {
            var d = o.raw["data"] as? [String: Any] ?? [:]
            d["text"] = text
            o.raw["data"] = d
            o.raw["updatedAt"] = isoNow()
            model.commit([(o.id, o)])
            return o.id
        }
        let fs = f.multiline ? 12 : max(8, min(16, Double(f.rect.height) * 0.62))
        let now = isoNow()
        let data: [String: Any] = ["variant": "text", "text": text, "fontSize": fs, "color": "#1d1d1f", "fill": "", "align": align, "bold": false, "formField": f.name]
        let d: [String: Any] = ["id": newId(), "ownerId": page.page.ownerId, "type": "text", "x": Double(f.rect.minX), "y": Double(f.rect.minY) + (f.multiline ? 0 : max(0, Double(f.rect.height) - fs * 1.3 - 4) / 2),
                                "width": Double(f.rect.width), "height": f.multiline ? Double(f.rect.height) : fs * 1.3 + 4, "rotation": 0, "z": model.nextZ(page.page.ownerId),
                                "locked": false, "data": data, "createdAt": now, "updatedAt": now]
        guard let o = EdObject(d) else { return nil }
        model.commit([(o.id, o)])
        return o.id
    }

    func fillFormText(_ page: PageView, _ f: FormField) {
        guard let id = formObject(page, f.name)?.id ?? putFormValue(page, f, "", align: "left") else { return }
        formEditing = (page.page.id, f.name)
        beginTextEditing(id)
    }

    func formReturn() -> Bool {
        guard let (pid, name) = formEditing, let id = editingText, let o = model.objects[id],
              ((o.raw["data"] as? [String: Any])?["formField"] as? String) == name,
              let page = pageViews.first(where: { $0.page.id == pid }),
              let f = formFields(page).first(where: { $0.name == name }), !f.multiline else { return false }
        return nextFormField()
    }

    /// Next field (the keyboard's Return on a one-line field, or the bar's ▶): the following text field on the page
    func nextFormField() -> Bool {
        guard let (pid, name) = formEditing, let page = pageViews.first(where: { $0.page.id == pid }) else { return false }
        let fields = formFields(page)
        guard let i = fields.firstIndex(where: { $0.name == name }) else { return false }
        endTextEditing()
        if let n = fields[(i + 1)...].first(where: { $0.kind == .text }) { fillFormText(page, n); return true }
        formEditing = nil
        return true
    }
}

// MARK: signatures: drawn once (Pencil or finger), saved on this iPad, placed as a picture you can move and size

enum Signatures {
    static var folder: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("signatures", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static func all() -> [(URL, UIImage)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return files.filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { u in UIImage(contentsOfFile: u.path).map { (u, $0) } }
    }
    static func save(_ png: Data, initials: Bool) {
        let name = "\(Int(Date().timeIntervalSince1970 * 1000))-\(initials ? "initials" : "signature").png"
        try? png.write(to: folder.appendingPathComponent(name))
    }
}

/// starts the moment a finger or Pencil touches, so the sheet around it never gets the drag
final class DrawGesture: UIGestureRecognizer {
    var onPoints: (_ began: Bool, _ pts: [CGPoint]) -> Void = { _, _ in }
    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent) {
        guard state == .possible, let touch = t.first else { state = .failed; return }
        onPoints(true, [touch.location(in: view)])
        state = .began
    }
    override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent) {
        guard let touch = t.first else { return }
        onPoints(false, (e.coalescedTouches(for: touch) ?? [touch]).map { $0.location(in: view) })
        state = .changed
    }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent) { state = .ended }
    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent) { state = .cancelled }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { true }
}

final class SignaturePad: UIView {
    private var strokes: [[CGPoint]] = []
    var isEmpty: Bool { strokes.isEmpty }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        isMultipleTouchEnabled = false
        // drawing is a gesture that wins from the first touch: the pen signs, the sheet stays put
        let g = DrawGesture()
        g.onPoints = { [weak self] began, pts in
            guard let self = self else { return }
            if began || self.strokes.isEmpty { self.strokes.append(pts) } else { self.strokes[self.strokes.count - 1] += pts }
            self.setNeedsDisplay()
        }
        addGestureRecognizer(g)
    }
    required init?(coder: NSCoder) { fatalError() }
    func clear() { strokes = []; setNeedsDisplay() }
    private func path() -> UIBezierPath {
        let p = UIBezierPath()
        p.lineWidth = 3; p.lineCapStyle = .round; p.lineJoinStyle = .round
        for s in strokes {
            guard let f = s.first else { continue }
            p.move(to: f)
            if s.count == 1 { p.addLine(to: CGPoint(x: f.x + 0.5, y: f.y)) }
            for q in s.dropFirst() { p.addLine(to: q) }
        }
        return p
    }
    override func draw(_ rect: CGRect) {
        UIColor.systemGray4.setStroke()
        let base = UIBezierPath(); base.move(to: CGPoint(x: 24, y: bounds.height * 0.72)); base.addLine(to: CGPoint(x: bounds.width - 24, y: bounds.height * 0.72))
        base.lineWidth = 1; base.stroke()
        UIColor.black.setStroke()
        path().stroke()
    }
    /// the ink only, cropped, on a clear background, at 3×
    func image() -> Data? {
        let p = path()
        guard !strokes.isEmpty else { return nil }
        let box = p.bounds.insetBy(dx: -4, dy: -4)
        let f = UIGraphicsImageRendererFormat(); f.scale = 3; f.opaque = false
        return UIGraphicsImageRenderer(size: box.size, format: f).pngData { _ in
            UIColor.black.setStroke()
            p.apply(CGAffineTransform(translationX: -box.minX, y: -box.minY))
            p.stroke()
        }
    }
}

final class SignatureController: UIViewController {
    var onSave: (Data, Bool) -> Void = { _, _ in }
    private let pad = SignaturePad()
    private let kind = UISegmentedControl(items: ["Signature", "Initials"])
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // the sheet mustn't move or close while you sign: only Cancel / Save close it
        navigationController?.isModalInPresentation = true
        var v: UIView? = navigationController?.view
        while let x = v {
            x.gestureRecognizers?.filter { $0 is UIPanGestureRecognizer }.forEach { $0.isEnabled = false }
            v = x.superview
            if x === navigationController?.presentationController?.containerView { break }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "New signature"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Save", primaryAction: UIAction { [weak self] _ in
            guard let self = self, let png = self.pad.image() else { return }
            let initials = self.kind.selectedSegmentIndex == 1
            self.dismiss(animated: true) { self.onSave(png, initials) }
        })
        kind.selectedSegmentIndex = 0
        let clear = UIButton(configuration: .gray())
        clear.setTitle("Clear", for: .normal)
        clear.addAction(UIAction { [weak self] _ in self?.pad.clear() }, for: .touchUpInside)
        let hint = UILabel()
        hint.text = OrbitDevice.phone ? "Sign on the line with your finger" : "Sign on the line with Apple Pencil or your finger"
        hint.font = .systemFont(ofSize: 13); hint.textColor = .secondaryLabel
        pad.layer.cornerRadius = 12; pad.layer.borderWidth = 1; pad.layer.borderColor = UIColor.separator.cgColor; pad.clipsToBounds = true
        let stack = UIStackView(arrangedSubviews: [kind, pad, hint, clear])
        stack.axis = .vertical; stack.spacing = 12; stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            pad.heightAnchor.constraint(equalToConstant: 220),
        ])
    }
}

extension EditorViewController {
    /// Insert › Signature: the saved ones to place, New signature…, and remove
    func signatureMenu() -> UIMenu {
        UIMenu(title: "Signature", image: UIImage(systemName: "signature"), children: [UIDeferredMenuElement.uncached { [weak self] done in
            guard let self = self else { done([]); return }
            let saved = Signatures.all()
            var items: [UIMenuElement] = saved.map { u, img in
                UIAction(title: u.lastPathComponent.contains("initials") ? "Initials" : "Signature", image: img.preparingThumbnail(of: CGSize(width: 80, height: 30)) ?? img) { [weak self] _ in
                    self?.placeSignature(img)
                }
            }
            items.append(UIAction(title: "New signature…", image: UIImage(systemName: "plus")) { [weak self] _ in self?.newSignature() })
            if !saved.isEmpty {
                items.append(UIMenu(title: "Remove", image: UIImage(systemName: "trash"), children: saved.map { u, img in
                    UIAction(title: u.lastPathComponent.contains("initials") ? "Initials" : "Signature", image: img.preparingThumbnail(of: CGSize(width: 80, height: 30)) ?? img, attributes: .destructive) { _ in
                        try? FileManager.default.removeItem(at: u)
                    }
                }))
            }
            done(items)
        }])
    }

    func newSignature() {
        let c = SignatureController()
        c.onSave = { [weak self] png, initials in
            Signatures.save(png, initials: initials)
            if let img = UIImage(data: png) { self?.placeSignature(img) }
        }
        let nav = UINavigationController(rootViewController: c)
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 540, height: 440) // the pad, the hint and Clear: no empty half
        present(nav, animated: true)
    }

    /// on the page at the middle of the screen, about 180 wide (or into a field that was tapped last)
    func placeSignature(_ img: UIImage) {
        guard let png = img.pngData() else { return }
        let w = min(180, Double(img.size.width))
        sendImage(img, name: "Signature.png", width: w, png: png)
    }
}
