import UIKit
import Vision

/// Learn my spacing (My handwriting › Learn from my words): a few short lines written the usual way. The web app
/// matches the strokes to the letters (src/features/handwriting/learn.ts) and says how they sit together; the
/// before → after preview shows what that does to typed text. Any line can be skipped.
final class HandwritingLearnController: UIViewController {
    static weak var shown: HandwritingLearnController?
    static let lines = ["the quick brown fox", "jumps over a lazy dog", "mast cells and blood", "กินยา หลังอาหาร", "ปวดหัว มีไข้ต่ำ", "น้ำตาล ในเลือด"]
    static let sample = "Mast cells ยาแก้แพ้"

    static func open(id: String, from p: UIViewController) {
        let nav = UINavigationController(rootViewController: HandwritingLearnController(id: id))
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 700, height: 640)
        nav.isModalInPresentation = true
        nav.overrideUserInterfaceStyle = OrbitShell.state.theme.dark ? .dark : .light
        p.present(nav, animated: true)
    }

    private let id: String
    private var at = 0
    /// each line's strokes in em (baseline 0)
    private var written: [Int: [[Double]]] = [:]
    private var found: [Int: (Int, Int)] = [:]
    private var reading: [Int: String] = [:]
    private var asked = ""
    private var saving = false
    private let theme = OrbitShell.state.theme
    private let head = UILabel(), line = UILabel(), status = UILabel(), ba = UILabel(), keepLabel = UILabel(), arrow = UILabel()
    let pad = HandwritingPad()
    private let clear = UIButton(type: .system), forward = UIButton(type: .system)
    private let before = HandwritingPreview(), after = HandwritingPreview()
    private let keep = UISwitch()

    init(id: String) {
        self.id = id
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        HandwritingLearnController.shown = self
        view.backgroundColor = .systemBackground
        view.accessibilityIdentifier = "hw-learn-sheet"
        navigationController?.navigationBar.tintColor = theme.accent
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Skip", primaryAction: UIAction { [weak self] _ in self?.skip() })
        head.text = "WRITE THIS LINE"
        ba.text = "BEFORE → AFTER"
        for l in [head, ba] { l.font = .systemFont(ofSize: 12, weight: .semibold); l.textColor = .secondaryLabel }
        line.font = .systemFont(ofSize: 26, weight: .medium)
        line.accessibilityIdentifier = "hw-learn-line"
        status.font = .systemFont(ofSize: 14)
        status.textColor = .secondaryLabel
        status.numberOfLines = 2
        keepLabel.text = "Keep these letters as extra versions"
        keepLabel.font = .systemFont(ofSize: 14)
        keep.isOn = true
        keep.onTintColor = theme.accent
        keep.accessibilityLabel = keepLabel.text
        keep.addAction(UIAction { [weak self] _ in self?.send(save: false) }, for: .valueChanged)
        arrow.text = "→"
        arrow.textAlignment = .center
        arrow.textColor = .secondaryLabel
        pad.theme = theme
        pad.lineMode = true
        pad.accessibilityIdentifier = "hw-learn-pad"
        pad.onPause = { [weak self] in self?.take() }
        func style(_ b: UIButton, _ title: String, _ primary: Bool, _ tap: @escaping () -> Void) {
            var c = primary ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
            c.title = title
            c.cornerStyle = .large
            if primary { c.baseBackgroundColor = theme.accent }
            b.configuration = c
            b.addAction(UIAction { _ in tap() }, for: .touchUpInside)
        }
        style(clear, "Clear", false) { [weak self] in self?.clearLine() }
        style(forward, "Next line →", true) { [weak self] in self?.nextLine() }
        forward.accessibilityIdentifier = "hw-learn-next"
        [head, line, pad, status, clear, forward, ba, before, arrow, after, keepLabel, keep].forEach { view.addSubview($0) }
        showLine()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        holdStill()
    }

    /// writing never drags the sheet
    private func holdStill() {
        let container = navigationController?.presentationController?.containerView
        var v: UIView? = view
        while let x = v {
            x.gestureRecognizers?.filter { $0 is UIPanGestureRecognizer && $0.isEnabled }.forEach { $0.isEnabled = false }
            if x === container { break }
            v = x.superview
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds, sa = view.safeAreaInsets
        let x: CGFloat = 20, w = b.width - 40
        // a short sheet (the keyboard's away, but small windows exist): the writing box gives way first
        let room = b.height - sa.top - sa.bottom
        let ph = min(220, max(120, room - 330))
        head.frame = CGRect(x: x, y: sa.top + 12, width: w, height: 16)
        line.frame = CGRect(x: x, y: head.frame.maxY + 4, width: w, height: 38)
        pad.frame = CGRect(x: x, y: line.frame.maxY + 6, width: w, height: ph)
        // the whole line fits across the box
        pad.fixedEm = min(ph / 1.7, w / 11)
        status.frame = CGRect(x: x, y: pad.frame.maxY + 6, width: w, height: 38)
        clear.frame = CGRect(x: x, y: status.frame.maxY + 6, width: (w - 12) * 0.35, height: 44)
        forward.frame = CGRect(x: clear.frame.maxX + 12, y: clear.frame.minY, width: (w - 12) * 0.65, height: 44)
        ba.frame = CGRect(x: x, y: clear.frame.maxY + 18, width: w, height: 16)
        let half = (w - 28) / 2
        before.frame = CGRect(x: x, y: ba.frame.maxY + 6, width: half, height: 72)
        arrow.frame = CGRect(x: before.frame.maxX, y: before.frame.minY, width: 28, height: 72)
        after.frame = CGRect(x: arrow.frame.maxX, y: before.frame.minY, width: half, height: 72)
        keep.frame.origin = CGPoint(x: b.width - x - keep.bounds.width, y: after.frame.maxY + 12)
        keepLabel.frame = CGRect(x: x, y: keep.frame.minY, width: w - keep.bounds.width - 12, height: keep.bounds.height)
        holdStill()
    }

    private func showLine() {
        navigationItem.title = "Learn my spacing · \(at + 1) of \(HandwritingLearnController.lines.count)"
        let last = at == HandwritingLearnController.lines.count - 1
        line.text = HandwritingLearnController.lines[at]
        forward.configuration?.title = last ? "Done" : "Next line →"
        pad.clear()
        showStatus()
    }

    private func showStatus() {
        guard written[at] != nil else {
            status.text = "Write it the way you normally do. Separate letters work best."
            return
        }
        var parts: [String] = []
        if let r = reading[at], !r.isEmpty { parts.append("Orbit reads: \(r)") }
        if let (n, of) = found[at] {
            parts.append(n == of ? "✓ \(n) letters found" : (n == 0 ? "Letters are joined, so this line is left out" : "\(n) of \(of) letters found; joined words are left out"))
        }
        status.text = parts.isEmpty ? "Looking…" : parts.joined(separator: " · ")
    }

    private func clearLine() {
        pad.stopTimer()
        pad.clear()
        written[at] = nil
        found[at] = nil
        reading[at] = nil
        showStatus()
        send(save: false)
    }

    /// what's in the box now, measured
    func take() {
        guard !pad.strokes.isEmpty else { return }
        let e = pad.em, b = pad.baseY
        written[at] = pad.strokes.map { s in
            var o: [Double] = []
            var i = 0
            while i + 2 < s.count { o += [Double(s[i] / e), Double((s[i + 1] - b) / e), Double(s[i + 2])]; i += 3 }
            return o
        }
        let n = at
        if let img = pad.image() {
            ShellHandwritingRead.line(img) { [weak self] t in self?.reading[n] = t; self?.showStatus() }
        }
        showStatus()
        send(save: false)
    }

    private func send(save: Bool) {
        let order = written.keys.sorted()
        let list = order.map { ["text": HandwritingLearnController.lines[$0], "strokes": written[$0] ?? []] as [String: Any] }
        guard let d = try? JSONSerialization.data(withJSONObject: list), let s = String(data: d, encoding: .utf8) else { return }
        asked = UUID().uuidString + "|" + order.map { String($0) }.joined(separator: ",")
        saving = save
        OrbitShell.command("handwritingLearn", ["id": id, "lines": s, "save": save, "addVersions": keep.isOn, "sample": HandwritingLearnController.sample, "requestId": asked])
    }

    /// the web app's answer (only to the last question)
    func learned(_ d: [String: Any]) {
        guard d["requestId"] as? String == asked else { return }
        let order = asked.components(separatedBy: "|").last?.split(separator: ",").compactMap { Int($0) } ?? []
        for (i, l) in (d["lines"] as? [[String: Any]] ?? []).enumerated() where order.indices.contains(i) {
            found[order[i]] = (Int(num(l["found"], 0)), Int(num(l["of"], 0)))
        }
        let a = HandwritingPreview.items(d["before"]), b = HandwritingPreview.items(d["after"])
        let width = max(200, (a + b).map { $0.x + $0.width }.max() ?? 200)
        before.set(a, width: width)
        after.set(b, width: width)
        showStatus()
        if saving, d["saved"] as? Bool == true {
            saving = false
            let words = d["learned"] as? Bool == true ? "Your spacing is learned" : "Saved. Not enough separate letters to learn the spacing yet"
            let editor = navigationController?.presentingViewController as? EditorViewController
            dismiss(animated: true) { if let e = editor { e.showToast(words) } else { OrbitShell.root?.toast(words) } }
        }
    }

    private func nextLine() {
        pad.stopTimer()
        if !pad.strokes.isEmpty { take() }
        go()
    }
    private func skip() {
        pad.stopTimer()
        written[at] = nil
        found[at] = nil
        go()
    }
    private func go() {
        if at + 1 < HandwritingLearnController.lines.count { at += 1; showLine(); return }
        if written.isEmpty { dismiss(animated: true) } else { send(save: true) }
    }

    /// writes the first line with the test hand's own letters, and says what was found
    func selfTest(_ host: EditorViewController) {
        view.layoutIfNeeded()
        let pg = host.config.pages[0], e = Double(pad.em), y = Double(pad.baseY)
        host.handwrite(text: HandwritingLearnController.lines[0], ownerId: pg.ownerId, x: 0, y: 0, width: 4000, size: e, color: "#1d1d1f", handwritingId: id, replaceId: nil,
                       seed: "learn", preview: { [weak self] items, _ in
            guard let self = self else { return }
            var all: [[CGFloat]] = []
            for o in items where o.isStroke {
                var s: [CGFloat] = []
                var i = 0
                while i + 2 < o.points.count { s += [CGFloat(o.x + o.points[i]) + 20, CGFloat(o.y + o.points[i + 1]), CGFloat(o.points[i + 2])]; i += 3 }
                all.append(s)
            }
            // most letters end on the baseline: put that on the box's
            let lows = all.map { s in stride(from: 1, to: s.count, by: 3).map { s[$0] }.max() ?? 0 }.sorted()
            let dy = CGFloat(y) - (lows.isEmpty ? 0 : lows[lows.count / 2])
            self.pad.write(all.map { s in s.enumerated().map { $0.offset % 3 == 1 ? $0.element + dy : $0.element } })
            self.take()
            self.testAnswer(0)
        })
    }
}

enum ShellHandwritingRead {
    /// a written line as words (nil when it can't be read)
    static func line(_ img: UIImage, done: @escaping (String?) -> Void) {
        guard let cg = img.cgImage else { return done(nil) }
        DispatchQueue.global(qos: .userInitiated).async {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = Array(EditorViewController.ocrLanguages(req).filter { $0.hasPrefix("th") || $0.hasPrefix("en") }.prefix(2))
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
            let t = (req.results ?? []).sorted { $0.boundingBox.minX < $1.boundingBox.minX }.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
            DispatchQueue.main.async { done(t.isEmpty ? nil : t) }
        }
    }
}

extension HandwritingLearnController {
    /// (a busy Mac takes a few seconds)
    fileprivate func testAnswer(_ tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self else { return }
            let f = self.found[0] ?? (0, 0)
            let good = f.0 == 16 && f.1 == 16 && self.after.strokeCount > 4
            if !good && tries < 14 { self.testAnswer(tries + 1); return }
            SelfTest.log(good ? "hw learn PASS (16 letters)" : "hw learn FAIL (found \(f), preview \(self.after.strokeCount))")
            SelfTest.picture("hw-learn")
        }
    }
}
