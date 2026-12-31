import CoreText
import UIKit
import OrbitInk

/// "My handwriting" in the notebook: the Text tool's option (what you type is your ink; EditorLiveInk.swift shows it
/// while you type, and it goes on the page when the box closes),
/// and "Convert a block of text…" (Text / Handwriting / Compare). The web app writes the strokes (docs/handwriting.md,
/// editor command `handwrite`); this side commits them as one undo step, the text box replaced in the same step.
enum HandwritingRequests {
    /// reqId → what to do with the answer
    static var waiting: [String: ([String: Any]) -> Void] = [:]
    /// reqId → the strokes, which come just before the answer
    static var arrived: [String: [[String: Any]]] = [:]
    /// given up on (no answer for 20 s): what should have been replaced, and is still on the page
    static var late: [String: [String]] = [:]
    static func wants(_ req: String) -> Bool { waiting[req] != nil || late[req] != nil }
}

extension EditorViewController {
    /// the handwriting the Text tool writes in (nil: ordinary text)
    var handwritingId: String? {
        get { (config.text["handwriting"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        set {
            config.text["handwriting"] = newValue ?? ""
            liveInk?.sync()
        }
    }
    /// extra room between letters, in hundredths of the letter size (0 = natural)
    var handwritingSpace: Double { num(config.text["hwSpace"], 0) }
    static let spaceRange: ClosedRange<Double> = -10...30
    static func spaceName(_ v: Double) -> String { Int(v) == 0 ? "Natural" : Int(v) > 0 ? "+\(Int(v))" : "\(Int(v))" }
    var handwritingMess: Double { num(config.text["hwMess"], 0.35) }
    var handwritingLines: Bool { config.text["hwLines"] as? Bool ?? true }

    static var handwritings: [[String: Any]] { OrbitShell.state.raw["handwritings"] as? [[String: Any]] ?? [] }

    // MARK: text → ink

    /// a text box just closed with My handwriting on: it becomes ink (the box stays if anything goes wrong).
    /// `ink`: what was shown while typing, which stays up until the page has its own
    func handwriteTextBox(_ o: EdObject, ink: LiveInk? = nil) {
        guard let hid = handwritingId, o.type == "text", (o.data["variant"] as? String ?? "text") == "text" else { return }
        let text = o.data["text"] as? String ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let size = num(o.data["fontSize"], 20)
        let letGo = holdInk(ink, for: o)
        handwrite(text: text, ownerId: o.ownerId, x: o.x, y: o.y, width: max(40, o.width), size: size,
                  color: o.data["color"] as? String ?? "#1d1d1f", handwritingId: hid, replaceId: o.id, seed: o.id, box: TextDraw.place(o), source: o,
                  look: liveLook(o.id), done: { (_: Bool) in letGo() })
    }

    /// the selection menu's "Turn into my handwriting": typed boxes written in the default handwriting (the Text tool's
    /// choice if one is set), each box replaced by its ink
    func turnIntoHandwriting(_ boxes: [EdObject]) {
        let all = EditorViewController.handwritings
        let def = all.first { $0["isDefault"] as? Bool == true } ?? all.first
        guard let hid = handwritingId ?? (def?["id"] as? String) else { return }
        clearSelection()
        for o in boxes {
            let text = o.data["text"] as? String ?? ""
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            handwrite(text: text, ownerId: o.ownerId, x: o.x, y: o.y, width: max(40, o.width), size: num(o.data["fontSize"], 20),
                      color: o.data["color"] as? String ?? "#1d1d1f", handwritingId: hid, replaceId: o.id, seed: o.id, box: TextDraw.place(o), source: o)
        }
    }

    /// the page id of an owner ("doc:page")
    func pageIdOf(_ ownerId: String) -> String { config.pages.first { $0.ownerId == ownerId }?.id ?? String(ownerId.split(separator: ":").last ?? "") }

    /// asks the web app for the strokes and commits them (or hands them to `preview`). What they take the place of
    /// (`replaceId`: the text box, `replacing`: ink) goes in the same undo step, and only when they're here
    func handwrite(text: String, ownerId: String, x: Double, y: Double, width: Double, size: Double, color: String, handwritingId hid: String,
                   replaceId: String?, replacing: [EdObject] = [], seed: String, box: [String: Any]? = nil, source: EdObject? = nil, look given: TypedInk.Look? = nil, preview: ((_ items: [EdObject], _ missing: [String]) -> Void)? = nil, done: ((Bool) -> Void)? = nil) {
        let req = newId()
        // the web app puts it on a ruled page's lines itself (fitLines)
        let lineH = size * 1.35
        let top = y
        let look: TypedInk.Look = given ?? currentLook(seed: TypedInk.seed(seed), wrap: false)
        let gone: [String] = (replaceId.map { [$0] } ?? []) + replacing.map { $0.id }
        let turn = source?.rotation ?? 0
        if preview == nil {
            // stored first: what it replaces is on its way out in the right order
            model.flush()
            inkWaiting[req] = gone
        }
        HandwritingRequests.waiting[req] = { [weak self] d in
            guard let self = self else { return }
            defer { self.inkSettled(req) }
            let came = HandwritingRequests.arrived.removeValue(forKey: req) ?? []
            // not written (no handwriting yet…): the web app says why in a toast; the text box stays
            if d["ok"] as? Bool == false { done?(false); return }
            let missing = d["missing"] as? [String] ?? []
            if let pv = preview {
                pv(self.handwrittenItems(d, ownerId: ownerId, x: x, y: top, color: color, size: size), missing)
                done?(true)
                return
            }
            // the web app stored the strokes and sent them just before this answer: they come in as one undo step
            // with what goes away, so Undo brings that back
            var mine: [EdObject] = came.compactMap { (o: [String: Any]) -> EdObject? in EdObject(o) }
            if let g = d["groupId"] as? String {
                // (on the pages it continues on)
                let have = Set(mine.map { $0.id })
                let more: [EdObject] = self.model.objects.values.filter { $0.groupId == g && !have.contains($0.id) }
                if !more.isEmpty { self.model.applyRemote(put: [], del: more.map { $0.id }) }
                mine += more
            }
            guard !mine.isEmpty || num(d["strokes"], 0) > 0 else { done?(false); return }
            // the words stay with the ink, so the Text tool can open them again
            let words = source ?? TypedInk.box(text: text, ownerId: ownerId, x: x, y: y, width: width, size: size, color: color)
            let kept = self.settled(TypedInk.remember(words, hid, look, in: mine, on: ownerId), like: replacing, source: source, turn: turn, about: CGPoint(x: x, y: y))
            var changes: [(String, EdObject?)] = kept.map { (o: EdObject) -> (String, EdObject?) in (o.id, o) }
            if let e = self.typedEdit, e.boxId == replaceId {
                // typed handwriting opened again: the ink is back behind its words, and goes in this step
                self.model.closeWords()
                self.typedEdit = nil
            } else if let r = replaceId { changes.append((r, nil)) }
            for o in replacing { changes.append((o.id, nil)) }
            // selected ink written again stays selected
            let away = Set(gone)
            if self.selection.contains(where: { away.contains($0) }) {
                let now: [String] = self.selection.filter { !away.contains($0) } + kept.filter { $0.ownerId == ownerId }.map { $0.id }
                if let r = self.restyle, Set(r.ids) == Set(self.selection) { self.restyle?.ids = now }
                self.selection = now
            }
            self.model.commit(changes)
            done?(true)
        }
        let lines = look.lines && turn == 0
        var cmd: [String: Any] = ["cmd": "handwrite", "reqId": req, "requestId": req, "replaceId": replaceId ?? "", "preview": preview != nil,
                    "pageId": pageIdOf(ownerId), "ownerId": ownerId, "x": x, "y": top, "width": width, "text": text, "size": size, "color": color,
                    "tool": "ballpoint", "handwritingId": hid, "messiness": look.mess, "spacing": look.space / 100, "fitLines": lines, "lineHeight": lineH, "seed": look.seed]
        if var b = box {
            b["wrap"] = look.wrap
            cmd["box"] = b
        }
        if preview == nil {
            if !gone.isEmpty { cmd["replaceIds"] = gone }
            // stored with the ink over there too: the notebook may close before the answer comes
            if let w = source ?? TypedInk.box(text: text, ownerId: ownerId, x: x, y: y, width: width, size: size, color: color) { cmd["typed"] = TypedInk.record(w, hid, look) }
            if let l = (replacing.first ?? source)?.layer, !l.isEmpty { cmd["layer"] = l }
        }
        onCommand?(cmd)
        // no answer (an older web app): the text box simply stays
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard HandwritingRequests.waiting.removeValue(forKey: req) != nil else { return }
            HandwritingRequests.arrived[req] = nil
            if preview == nil { HandwritingRequests.late[req] = gone }
            done?(false)
            self?.inkSettled(req)
        }
    }

    /// new ink takes over from what it replaces: its layer, its place among the other items, its group and its turn
    private func settled(_ ink: [EdObject], like old: [EdObject], source: EdObject?, turn: Double, about p: CGPoint) -> [EdObject] {
        let from = old.first ?? source
        let bottom = old.map { $0.z }.min()
        let ids = Set(old.map { $0.id })
        var group: String?
        if let g = from?.groupId, model.objects.values.contains(where: { $0.groupId == g && !ids.contains($0.id) }) { group = g }
        var out: [EdObject] = []
        var top: [String: Double] = [:]
        for (i, o) in ink.enumerated() {
            var n = turn == 0 ? o : o.rotated(turn, about: p)
            if let z = bottom, from?.ownerId == o.ownerId { n.z = z + Double(i) * 0.000001 } else {
                let z = top[o.ownerId] ?? model.nextZ(o.ownerId)
                n.z = z
                top[o.ownerId] = z + 1
            }
            if let f = from, !f.layer.isEmpty || !model.currentLayer.isEmpty { n.setData("layer", f.layer) }
            if let g = group { n.raw["groupId"] = g }
            n.touch()
            out.append(n)
        }
        return out
    }

    // MARK: while the web app writes

    /// this one is done (or given up): what waited for it goes on
    func inkSettled(_ req: String) {
        inkWaiting[req] = nil
        guard inkWaiting.isEmpty, !afterInk.isEmpty else { return }
        let run = afterInk
        afterInk = []
        for f in run { f() }
    }

    func whenInkSettled(_ f: @escaping () -> Void) {
        if inkWaiting.isEmpty { f() } else { afterInk.append(f) }
    }

    /// Undo and Redo: open words are closed first (what you changed is written, so Undo takes that back and Redo can
    /// bring it again), and ink on its way comes in first. True: not now, it's done after that
    func holdHistory(_ again: @escaping () -> Void) -> Bool {
        if typedEdit != nil, textView != nil { endTextEditing() }
        restyleInkNow()
        if inkWaiting.isEmpty { return false }
        afterInk.append(again)
        return true
    }

    /// words are being written here right now
    func inkBusy(at p: CGPoint, on page: PageView) -> Bool {
        for ids in inkWaiting.values {
            var area = CGRect.null
            for id in ids {
                if let o = model.objects[id], o.ownerId == page.page.ownerId { area = area.union(o.pageBounds) }
            }
            if !area.isNull, area.contains(p) { return true }
        }
        return false
    }

    /// the notebook closes: the web app finishes on its own (it has everything it needs); here everything is as it was
    /// saved, and what the web app wrote comes in when the notebook opens again
    func letGoOfInk() {
        for req in inkWaiting.keys {
            HandwritingRequests.waiting[req] = nil
            HandwritingRequests.arrived[req] = nil
        }
        inkWaiting = [:]
        afterInk = []
        restyleShown = [:]
        // (what was typed shows as text until then)
        let held = Array(heldInk.values)
        for letGo in held { letGo() }
        if typedEdit != nil { model.closeWords(); typedEdit = nil }
    }

    /// the answer's strokes as editor items, grouped (the lasso moves the words as one) and on top of the page
    func handwrittenItems(_ d: [String: Any], ownerId: String, x: Double, y: Double, color: String, size: Double) -> [EdObject] {
        var z = model.nextZ(ownerId)
        let group = newId()
        var out: [EdObject] = []
        if let items = d["items"] as? [[String: Any]] {
            for var it in items {
                if it["id"] == nil { it["id"] = newId() }
                if it["ownerId"] == nil { it["ownerId"] = ownerId }
                if it["type"] == nil { it["type"] = "stroke" }
                it["groupId"] = it["groupId"] ?? group
                guard var o = EdObject(it) else { continue }
                o.z = z
                z += 1
                out.append(o)
            }
        } else if let strokes = d["strokes"] as? [[String: Any]] {
            // the engine's own format: points in page points from the text's top-left
            for s in strokes {
                let pts = (s["points"] as? [Any] ?? []).map { num($0) }
                guard pts.count >= 3 else { continue }
                var abs: [Double] = []
                var i = 0
                while i + 2 < pts.count { abs += [x + pts[i], y + pts[i + 1], pts[i + 2]]; i += 3 }
                var o = EdObject.newStroke(ownerId: ownerId, z: z, abs: abs, tool: .ballpoint, color: s["color"] as? String ?? color,
                                           size: num(s["size"], max(1.2, size / 11)), pressure: true)
                o.raw["groupId"] = group
                z += 1
                out.append(o)
            }
            // letters not written yet: in the plain font where they belong (the preview shows them too)
            for t in d["texts"] as? [[String: Any]] ?? [] {
                let fs = num(t["size"], size) * 0.92
                let it: [String: Any] = ["id": newId(), "ownerId": ownerId, "type": "text", "x": x + num(t["x"]) - 4, "y": y + num(t["y"]) - fs * 1.005 - 4,
                                         "width": max(fs, num(t["width"]) + fs * 0.3) + 8, "height": fs * 1.3 + 8, "rotation": 0, "z": z, "locked": false, "groupId": group,
                                         "data": ["variant": "text", "text": t["text"] as? String ?? "", "fontSize": fs, "color": t["color"] as? String ?? color]]
                if let o = EdObject(it) { out.append(o); z += 1 }
            }
        }
        return out
    }

    /// answers from the web app (applyExtras)
    func applyHandwriting(_ d: [String: Any]) {
        if let a = d["handwritingLive"] as? [String: Any] { liveInk?.answer(a) }
        guard let h = d["handwritten"] as? [String: Any], let req = (h["requestId"] as? String) ?? (h["reqId"] as? String), HandwritingRequests.wants(req) else { return }
        if let run = HandwritingRequests.waiting.removeValue(forKey: req) { run(h); return }
        // it came after we gave up and put things back: what's on the page here stays, the late ink goes
        let gone = HandwritingRequests.late.removeValue(forKey: req) ?? []
        let came = HandwritingRequests.arrived.removeValue(forKey: req) ?? []
        guard h["ok"] as? Bool != false, num(h["strokes"], 0) > 0 else { return }
        var ids: [String] = came.compactMap { (o: [String: Any]) -> String? in o["id"] as? String }
        if let g = h["groupId"] as? String {
            let more: [String] = model.objects.values.filter { $0.groupId == g }.map { $0.id }
            ids += more
        }
        model.applyRemote(put: [], del: ids)
        model.saveAgain(ids + gone)
    }

    // MARK: convert a block of text

    func openHandwritingConvert(text: String = "") {
        guard let hid = handwritingId ?? EditorViewController.handwritings.first?.str("id") else { return }
        guard SamutPlan.ask(.handwriting) else { return }
        let vc = HandwritingConvertController(host: self, handwritingId: hid, text: text)
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 720, height: 640)
        present(nav, animated: true)
    }
}

/// Text · Handwriting · Compare: paste lecture text, see it in your hand, put it on this page
final class HandwritingConvertController: UIViewController, UITextViewDelegate {
    private weak var host: EditorViewController?
    private let hid: String
    private let seg = UISegmentedControl(items: ["Text", "Handwriting", "Compare"])
    let textView = UITextView()
    private let preview = HandwritingPreview()
    private let note = UILabel()
    /// letter spacing, seen straight away in the preview (the Text tool's setting too)
    private let space = UISlider()
    private let spaceLabel = UILabel()
    private var timer: Timer?
    private var startText: String

    init(host: EditorViewController, handwritingId: String, text: String) {
        self.host = host
        hid = handwritingId
        startText = text
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.accessibilityIdentifier = "hw-convert-sheet"
        navigationItem.title = "Convert to my handwriting"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Put on this page", primaryAction: UIAction { [weak self] _ in self?.put() })
        navigationItem.rightBarButtonItem?.style = .done
        if let h = host { navigationController?.navigationBar.tintColor = h.accent; seg.selectedSegmentTintColor = nil }
        seg.selectedSegmentIndex = 2
        seg.addAction(UIAction { [weak self] _ in self?.view.setNeedsLayout(); self?.ask() }, for: .valueChanged)
        textView.font = .systemFont(ofSize: 17)
        textView.text = startText
        textView.delegate = self
        textView.layer.cornerRadius = 12
        textView.backgroundColor = .secondarySystemBackground
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 12, right: 10)
        textView.accessibilityIdentifier = "hw-convert-text"
        note.font = .systemFont(ofSize: 13)
        note.textColor = .secondaryLabel
        note.numberOfLines = 2
        note.text = "Paste or type text. It's written in your handwriting on the page you're on; long text goes on as many lines as it needs."
        space.minimumValue = Float(EditorViewController.spaceRange.lowerBound)
        space.maximumValue = Float(EditorViewController.spaceRange.upperBound)
        space.value = Float(host?.handwritingSpace ?? 0)
        space.minimumTrackTintColor = host?.accent
        space.accessibilityIdentifier = "hw-space"
        space.accessibilityLabel = "Letter spacing"
        space.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.host?.config.text["hwSpace"] = Double(self.space.value.rounded())
            self.showSpace()
            self.timer?.invalidate()
            self.timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in self?.ask() }
        }, for: .valueChanged)
        spaceLabel.font = .systemFont(ofSize: 14)
        showSpace()
        [seg, textView, preview, note, space, spaceLabel].forEach { view.addSubview($0) }
        if textView.text.isEmpty, let s = UIPasteboard.general.string, s.count < 4000 { textView.text = s }
        ask()
    }

    private func showSpace() { spaceLabel.text = "Letter spacing: \(EditorViewController.spaceName(Double(space.value.rounded())))" }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds, sa = view.safeAreaInsets
        let w = b.width - 40
        seg.frame = CGRect(x: 20, y: sa.top + 12, width: w, height: 32)
        let top = seg.frame.maxY + 12, h = b.height - sa.bottom - 100 - top
        note.frame = CGRect(x: 20, y: b.height - sa.bottom - 50, width: w, height: 40)
        spaceLabel.frame = CGRect(x: 20, y: b.height - sa.bottom - 92, width: 190, height: 34)
        space.frame = CGRect(x: 214, y: b.height - sa.bottom - 92, width: w - 194, height: 34)
        switch seg.selectedSegmentIndex {
        case 0: textView.frame = CGRect(x: 20, y: top, width: w, height: h); preview.isHidden = true; textView.isHidden = false
        case 1: preview.frame = CGRect(x: 20, y: top, width: w, height: h); preview.isHidden = false; textView.isHidden = true
        default:
            textView.frame = CGRect(x: 20, y: top, width: (w - 12) * 0.42, height: h)
            preview.frame = CGRect(x: textView.frame.maxX + 12, y: top, width: w - textView.frame.width - 12, height: h)
            preview.isHidden = false; textView.isHidden = false
        }
    }

    func textViewDidChange(_ tv: UITextView) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in self?.ask() }
    }

    /// the preview: the same strokes the page will get, drawn here
    private func ask() {
        guard let h = host, !preview.isHidden || seg.selectedSegmentIndex != 0 else { return }
        let text = textView.text ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { preview.set([], width: 1); return }
        let pg = h.config.pages[min(max(0, h.currentPage), h.config.pages.count - 1)]
        let width = pg.width - 96
        h.handwrite(text: text, ownerId: pg.ownerId, x: 0, y: 0, width: width, size: num(h.config.text["fontSize"], 20),
                    color: "#1d1d1f", handwritingId: hid, replaceId: nil, seed: "convert", preview: { [weak self] items, missing in
            self?.preview.set(items, width: width)
            self?.note.text = missing.isEmpty ? "Your handwriting, as it will be on the page." : "Not written yet, so in the normal font (grey): \(Array(Set(missing)).sorted().prefix(8).joined(separator: " "))"
        })
    }

    private func put() {
        guard let h = host else { return }
        let text = textView.text ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let pg = h.config.pages[min(max(0, h.currentPage), h.config.pages.count - 1)]
        navigationItem.rightBarButtonItem?.isEnabled = false
        h.handwrite(text: text, ownerId: pg.ownerId, x: 48, y: 72, width: pg.width - 96, size: num(h.config.text["fontSize"], 20),
                    color: h.config.text["color"] as? String ?? "#1d1d1f", handwritingId: hid, replaceId: nil, seed: newId(), preview: nil, done: { [weak self] ok in
            self?.navigationItem.rightBarButtonItem?.isEnabled = true
            if ok { self?.dismiss(animated: true) }
        })
    }
}

/// strokes drawn scaled to fit (the convert sheet's Handwriting / Compare side)
final class HandwritingPreview: UIView {
    private let shape = CAShapeLayer()
    private var items: [EdObject] = []
    private var pageWidth: Double = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        layer.cornerRadius = 12
        layer.borderWidth = 1
        layer.borderColor = UIColor.separator.cgColor
        clipsToBounds = true
        shape.fillColor = UIColor(white: 0.12, alpha: 1).cgColor
        layer.addSublayer(shape)
        accessibilityIdentifier = "hw-preview"
    }
    required init?(coder: NSCoder) { fatalError() }

    private var labels: [CATextLayer] = []
    func set(_ list: [EdObject], width: Double) {
        items = list
        pageWidth = max(1, width)
        setNeedsLayout()
    }
    var strokeCount: Int { items.count }
    var color: UIColor = UIColor(white: 0.12, alpha: 1) { didSet { shape.fillColor = color.cgColor } }

    /// the engine's strokes (points in page points) as items to draw
    static func items(_ strokes: Any?) -> [EdObject] {
        (strokes as? [[String: Any]] ?? []).enumerated().compactMap { i, s in
            let pts = (s["points"] as? [Any] ?? []).map { num($0) }
            guard pts.count >= 3 else { return nil }
            return EdObject.newStroke(ownerId: "preview", z: Double(i), abs: pts, tool: .ballpoint, color: "#1d1d1f", size: num(s["size"], 1.6), pressure: true)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        shape.frame = bounds
        let s = (bounds.width - 24) / CGFloat(pageWidth)
        let p = CGMutablePath()
        for o in items where o.type == "stroke" {
            // the stroke's outline, like on the page (points are relative to the item's x / y)
            var abs: [Double] = []
            var i = 0
            while i + 2 < o.points.count {
                abs.append(o.x + o.points[i])
                abs.append(o.y + o.points[i + 1])
                abs.append(o.points[i + 2])
                i += 3
            }
            guard !abs.isEmpty else { continue }
            var t = CGAffineTransform(translationX: 12, y: 12).scaledBy(x: s, y: s)
            if let q = Ink.strokePath(points: abs, tool: o.tool, size: o.size, pressure: o.pressure).copy(using: &t) { p.addPath(q) }
        }
        shape.path = p
        // the plain-font parts (letters not written yet), grey so it's clear they aren't ink
        labels.forEach { $0.removeFromSuperlayer() }
        labels = items.filter { $0.type == "text" }.map { o in
            let l = CATextLayer()
            let d = o.raw["data"] as? [String: Any] ?? [:]
            let fs = CGFloat(num(d["fontSize"], 16)) * s
            l.string = NSAttributedString(string: d["text"] as? String ?? "", attributes: [.font: UIFont.systemFont(ofSize: fs), .foregroundColor: UIColor(white: 0.45, alpha: 1)])
            l.contentsScale = UIScreen.main.scale
            l.frame = CGRect(x: 12 + CGFloat(o.x + 4) * s, y: 12 + CGFloat(o.y + 4) * s, width: CGFloat(o.width) * s + 4, height: CGFloat(o.height) * s)
            layer.addSublayer(l)
            return l
        }
    }
}

// MARK: the simulator's self-test (the synthetic "Test hand" from src/features/handwriting/testHand.ts)

extension EditorViewController {
    /// in the notebook: a text box becomes ink (English, then Thai), and the convert sheet
    func handwritingSelfTestSteps() -> [(String, () -> Void)] {
        func box(_ text: String, y: Double) -> EdObject? {
            let pg = config.pages[min(max(0, currentPage), config.pages.count - 1)]
            let now = isoNow()
            var o = EdObject(["id": newId(), "ownerId": pg.ownerId, "type": "text", "x": 60.0, "y": y, "width": pg.width - 120, "height": 40.0,
                              "rotation": 0, "z": model.nextZ(pg.ownerId), "locked": false,
                              "data": ["variant": "text", "text": text, "fontSize": 24.0, "color": "#1d1d1f", "fill": "", "align": "left", "bold": false, "font": "sans"],
                              "createdAt": now, "updatedAt": now])
            if o != nil { o!.height = TextDraw.fitHeight(o!); model.commit([(o!.id, o)]) }
            return o
        }
        func strokes(_ owner: String) -> Int { model.on(owner).filter { $0.type == "stroke" }.count }
        func check(_ name: String, _ text: String, y: Double, snap: String?) {
            guard let o = box(text, y: y) else { SelfTest.log("hw \(name) FAIL (no box)"); return }
            let before = strokes(o.ownerId)
            let old = Set(self.model.on(o.ownerId).map { $0.id })
            handwritingId = "test-hand"
            handwriteTextBox(o)
            // (a busy Mac answers late: up to 40 s, and the time is in the log)
            SelfTest.busy += 1
            let began = Date()
            func seen(_ tries: Int) {
                if tries > 0, self.model.objects[o.id] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { seen(tries - 1) }; return }
                SelfTest.busy -= 1
                SelfTest.log("hw \(name) took \(String(format: "%.1f", Date().timeIntervalSince(began))) s")
                let added = strokes(o.ownerId) - before, gone = self.model.objects[o.id] == nil
                // the ink is where the typed words were: same left edge, first baseline within half a ruled line (12)
                let mine = self.model.on(o.ownerId).filter { $0.isStroke && !old.contains($0.id) }
                let left = mine.map { $0.x }.min() ?? -999
                let p = TextDraw.place(o)
                let base = o.y + num(p["firstBaseline"])
                let bottoms = mine.map { $0.y + $0.height }.filter { abs($0 - base) < 60 }.sorted()
                let mid = bottoms.isEmpty ? -999 : bottoms[bottoms.count / 2]
                let there = abs(left - (o.x + num(p["pad"]))) < 8 && abs(mid - base) < 14
                SelfTest.log(there ? "hw \(name) in place PASS (left \(Int(left - o.x)), baseline off \(Int(mid - base)))" : "hw \(name) in place FAIL (left \(Int(left - o.x)), baseline off \(Int(mid - base)))")
                SelfTest.log(added > 4 && gone ? "hw \(name) PASS (\(added) strokes)" : "hw \(name) FAIL (strokes +\(added), box gone \(gone))")
                if let s = snap { SelfTest.log("snap \(s)") }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { seen(80) }
        }
        let first: [(String, () -> Void)] = [
            ("handwriting: the test hand", { OrbitShell.command("handwritingTestHand") }),
            ("handwriting: a text box becomes my ink", { [weak self] in
                guard let self = self else { return }
                self.go(to: 0, animated: false)
                check("text", "Histamine is stored in mast cells.", y: 120, snap: nil)
            }),
            ("handwriting: Thai with marks above and below", { check("thai", "ยาต้านฮิสตามีนรุ่นที่ 2 ปู่ ฟ้า", y: 230, snap: "hw-text") }),
            ("handwriting: typed words open again with the Text tool", { [weak self] in
                guard let self = self, let page = self.pageViews.first(where: { (p: PageView) -> Bool in self.model.on(p.page.ownerId).contains { TypedInk.words($0) != nil } }),
                      let c = self.model.on(page.page.ownerId).first(where: { TypedInk.words($0) == "Histamine is stored in mast cells." }) else { SelfTest.log("hw edit FAIL (no typed ink)"); return }
                self.setTool(.text)
                self.clearSelection()
                let at = CGPoint(x: c.pageBounds.midX, y: c.pageBounds.midY)
                self.handleTextTap(page, at)
                let old = Set(self.selection)
                let picked = old.count > 4 && self.editingText == nil
                self.handleTextTap(page, at, hadSelection: true)
                let opened = self.textView?.text == "Histamine is stored in mast cells."
                // closed without a change: the same ink
                self.endTextEditing()
                let same = old.allSatisfy { self.model.objects[$0] != nil } && self.typedEdit == nil
                self.handleTextTap(page, at)
                self.handleTextTap(page, at, hadSelection: true)
                self.textView?.text = "Histamine H1"
                self.endTextEditing()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                    guard let self = self else { return }
                    let now = self.model.on(page.page.ownerId).filter { TypedInk.words($0) == "Histamine H1" }
                    let gone = old.allSatisfy { self.model.objects[$0] == nil }
                    let boxes = self.model.on(page.page.ownerId).filter { $0.type == "text" && ($0.data["text"] as? String ?? "").hasPrefix("Histamine") }.count
                    SelfTest.picture("hw-edited")
                    self.model.undo()
                    let back = old.allSatisfy { self.model.objects[$0] != nil } && now.allSatisfy { self.model.objects[$0.id] == nil }
                    let good: Bool = [picked, opened, same, !now.isEmpty, gone, boxes == 0, back].allSatisfy { $0 }
                    SelfTest.log(good ? "hw edit PASS" : "hw edit FAIL (picked \(picked), opened \(opened), unchanged \(same), written \(now.count), old gone \(gone), boxes \(boxes), undo \(back))")
                    self.setTool(.ink(self.config.penType))
                }
            }),
        ]
        let last: [(String, () -> Void)] = [
            ("handwriting: convert a block of text", { [weak self] in
                guard let self = self else { return }
                self.handwritingId = "test-hand"
                self.openHandwritingConvert(text: "The left side of the heart takes fresh, oxygen-rich blood.")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
                    let c = (self?.presentedViewController as? UINavigationController)?.viewControllers.first as? HandwritingConvertController
                    let n = c.map { v in (v.view.subviews.first { $0 is HandwritingPreview } as? HandwritingPreview)?.strokeCount ?? 0 } ?? -1
                    SelfTest.log(n > 4 ? "hw convert PASS (\(n) strokes)" : "hw convert FAIL (sheet \(c != nil), strokes \(n))")
                    SelfTest.log("snap hw-convert")
                    // later steps type ordinary text
                    self?.handwritingId = nil
                    // closed after its picture, so the notebook can close (the sidebar check comes next)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                        if self?.presentedViewController is UINavigationController { self?.presentedViewController?.dismiss(animated: false) }
                    }
                }
            }),
        ]
        return first + liveInkSelfTestSteps() + inkWordsSelfTestSteps() + last + textPanelSelfTestSteps()
    }

    /// in the library: the grid (writes a letter, saves it) and its Thai tab
    static func handwritingShellSteps() -> [(String, () -> Void)] {
        [
            ("native shell: My handwriting grid", {
                ShellHandwriting.open(id: "test-hand", name: "Test hand")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    guard let g = ShellHandwritingGrid.shown else { SelfTest.log("hw grid FAIL (not shown)"); return }
                    g.choose(tab: 0)
                    if let i = HandwritingKeys.tabs[0].keys.firstIndex(of: "h") { g.pickKey(i) }
                    g.view.layoutIfNeeded()
                    let ok = g.selfTestWrite()
                    SelfTest.log(ok ? "hw grid PASS (wrote “h”)" : "hw grid FAIL (not saved)")
                    // the sheet can't be dragged while writing (the signature-pad problem)
                    var pans = 0
                    var v: UIView? = g.view
                    while let x = v {
                        pans += (x.gestureRecognizers ?? []).filter { $0 is UIPanGestureRecognizer && $0.isEnabled && !($0.view is UIScrollView) }.count
                        if x === g.presentationController?.containerView { break }
                        v = x.superview
                    }
                    SelfTest.log(g.isModalInPresentation && pans == 0 ? "hw grid sheet stays put PASS" : "hw grid sheet stays put FAIL (modal \(g.isModalInPresentation), drags \(pans))")
                    let (small, h0, h1) = g.selfTestSmallBox()
                    SelfTest.log(small ? "hw small box PASS (\(Int(h0)) → \(Int(h1)))" : "hw small box FAIL (\(Int(h0)) → \(Int(h1)))")
                    SelfTest.log(!HandwritingPad.fingerWrites ? "hw pencil only PASS" : "hw pencil only FAIL (finger writes)")
                    SelfTest.log("hw versions \(g.selfTestVersions())")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { SelfTest.picture("hw-versions") }
                    SelfTest.log("snap hw-grid")
                }
            }),
            ("native shell: My handwriting as a font file", {
                ShellHandwriting.fontMade = { url in
                    let descs = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] ?? []
                    var n = 0, thai = false
                    if let d = descs.first {
                        let f = CTFontCreateWithFontDescriptor(d, 40, nil)
                        n = CTFontGetGlyphCount(f)
                        var c: [UniChar] = [0x0E17, 0x61], g: [CGGlyph] = [0, 0]
                        thai = CTFontGetGlyphsForCharacters(f, &c, &g, 2)
                    }
                    SelfTest.log(n > 40 && thai ? "hw font PASS (\(n) glyphs)" : "hw font FAIL (\(descs.count) fonts, \(n) glyphs, ก \(thai))")
                }
                OrbitShell.command("handwritingFont", ["id": "test-hand"])
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if ShellHandwriting.fontMade != nil { ShellHandwriting.fontMade = nil; SelfTest.log("hw font FAIL (no file)") } }
            }),
            ("native shell: My handwriting Thai tab", {
                guard let g = ShellHandwritingGrid.shown else { SelfTest.log("hw thai tab FAIL (grid gone)"); return }
                g.choose(tab: 1)
                g.pickKey(0)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    SelfTest.log(g.currentKey == "ก" && g.pad.key == "ก" ? "hw thai tab PASS" : "hw thai tab FAIL (\(g.currentKey))")
                    SelfTest.log("snap hw-thai")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { g.saveNow() }
                }
            }),
            ("native shell: My handwriting, a Thai vowel on its own", {
                guard let g = ShellHandwritingGrid.shown else { SelfTest.log("hw mark FAIL (grid gone)"); return }
                // a vowel saved with a ก written along (as the box once asked for): only the vowel is kept
                let ka: [Double] = [0.1, 0, 0.5, 0.1, -0.5, 0.5, 0.5, -0.5, 0.5, 0.5, 0, 0.5]
                let old: [String: Any] = ["advance": 0, "strokes": [ka, [0.2, -0.6, 0.5, 0.4, -0.7, 0.5, 0.5, -0.6, 0.5]]]
                let n = (HandwritingBox.fit(old, key: "ี")["strokes"] as? [[Double]])?.count ?? 0
                let f = UIFont.systemFont(ofSize: 100, weight: .light)
                let mark = HandwritingBox.ghostPath("ี", font: f).boundingBoxOfPath, letter = HandwritingBox.ghostPath("ก", font: f).boundingBoxOfPath
                let alone = !mark.isEmpty && mark.maxY < letter.minY + 12 && abs(mark.midX) < 1
                SelfTest.log(n == 1 && alone ? "hw mark PASS (only the vowel, centred)" : "hw mark FAIL (strokes \(n), ghost \(mark), ก \(letter))")
                if let i = HandwritingKeys.tabs[1].keys.firstIndex(of: "ี") { g.pickKey(i) }
                // as before it was written: the faint vowel in the middle
                g.pad.existing = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    SelfTest.picture("hw-mark")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { g.saveNow(); g.dismiss(animated: false) }
                }
            }),
        ]
    }
}
