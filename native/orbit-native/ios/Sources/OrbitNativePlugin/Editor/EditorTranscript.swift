import UIKit

/// A recording's transcript: tap a line to hear it from there; copy it or put it on the page.
final class TranscriptPanel: UITableViewController {
    var id = ""
    var lines: [(Double, String)] = []
    var state = ""
    weak var host: EditorViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "l")
        tableView.estimatedRowHeight = 44
        tableView.rowHeight = UITableView.automaticDimension
    }

    func update(_ t: [String: Any]) {
        id = t["id"] as? String ?? ""
        title = t["title"] as? String ?? "Transcript"
        state = t["state"] as? String ?? ""
        lines = (t["lines"] as? [[String: Any]] ?? []).map { (num($0["t"]), $0["text"] as? String ?? "") }
        let lang = t["lang"] as? String ?? ""
        let langs: [(String, String)] = [("", "\(OrbitDevice.name)'s language"), ("en-US", "English"), ("th-TH", "Thai"), ("zh-CN", "Chinese"), ("ja-JP", "Japanese"), ("ko-KR", "Korean"), ("fr-FR", "French"), ("de-DE", "German"), ("es-ES", "Spanish")]
        let more = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: UIMenu(children: [
            UIAction(title: "Copy all", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in UIPasteboard.general.string = self?.plain },
            UIAction(title: "Put on page", image: UIImage(systemName: "text.insert")) { [weak self] _ in
                guard let s = self else { return }
                s.host?.putCalculatorText(s.plain)
                s.dismiss(animated: true)
            },
            UIMenu(title: "Language", image: UIImage(systemName: "globe"), children: langs.map { k, n in
                UIAction(title: n, state: k == lang ? .on : .off) { [weak self] _ in self?.host?.onCommand?(["cmd": "transcribe-lang", "lang": k]) }
            }),
            UIAction(title: "Write out again", image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in
                guard let s = self else { return }
                s.host?.onCommand?(["cmd": "transcribe-again", "id": s.id])
            },
        ]))
        navigationItem.rightBarButtonItem = more
        tableView.reloadData()
    }

    var plain: String { lines.map { $0.1 }.joined(separator: "\n") }

    override func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int { max(1, lines.count) }
    override func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = t.dequeueReusableCell(withIdentifier: "l", for: ip)
        var conf = UIListContentConfiguration.subtitleCell()
        if lines.isEmpty {
            conf.text = state == "working" ? "Writing out what was said…" : state == "failed" ? "Couldn't write this recording out. Try again from ⋯ (speech recognition must be allowed in Settings › Samut)." : "No words found in this recording yet."
            conf.textProperties.color = .secondaryLabel
        } else {
            let l = lines[ip.row]
            conf.secondaryText = EditorViewController.time(l.0)
            conf.text = l.1
            conf.secondaryTextProperties.color = .secondaryLabel
            conf.prefersSideBySideTextAndSecondaryText = false
        }
        c.contentConfiguration = conf
        return c
    }
    override func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {
        t.deselectRow(at: ip, animated: true)
        guard lines.indices.contains(ip.row) else { return }
        host?.onCommand?(["cmd": "play", "id": id, "ms": max(0, lines[ip.row].0 - 500)])
    }
}

extension EditorViewController {
    func showTranscript(_ t: [String: Any]) {
        if let nav = presentedViewController as? UINavigationController, let p = nav.viewControllers.first as? TranscriptPanel {
            p.update(t)
            return
        }
        let p = TranscriptPanel(style: .insetGrouped)
        p.host = self
        p.update(t)
        let nav = UINavigationController(rootViewController: p)
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 540, height: 640)
        present(nav, animated: true)
    }
}
