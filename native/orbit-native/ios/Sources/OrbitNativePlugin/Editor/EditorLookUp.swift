import UIKit
import SafariServices
import AVFoundation

/// Look Up, the same as Orbit's (LookUp.tsx): Dictionary (Wiktionary), Wikipedia summary, Search the web,
/// Translate (Google Translate to Thai / to English) — built natively.
final class LookUpController: UIViewController {
    private let term: String
    private weak var host: EditorViewController?
    private let stack = UIStackView()
    private let dictBox = UIStackView()
    private let wikiBox = UIStackView()
    /// Google Translate (Thai ↔ English), under Wikipedia, loaded right away
    private let transBox = UIStackView()
    private let speech = AVSpeechSynthesizer()
    private var dictDone = false
    private var wikiDone = false
    private let nothing = UILabel()

    static func isThai(_ s: String) -> Bool { s.unicodeScalars.contains { (0x0E00...0x0E7F).contains(Int($0.value)) } }

    /// single words / short phrases get a dictionary lookup
    static func dictionaryWord(_ s: String) -> String? {
        let w = s.trimmingCharacters(in: CharacterSet.letters.inverted)
        if isThai(w) { return w.count <= 30 && !w.contains(" ") ? w : nil }
        let ok = w.range(of: "^[A-Za-z][A-Za-z'’-]*( [A-Za-z][A-Za-z'’-]*){0,2}$", options: .regularExpression) != nil
        return ok ? w.lowercased() : nil
    }

    init(term: String, host: EditorViewController) {
        self.term = String(term.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).prefix(300))
        self.host = host
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .formSheet
        preferredContentSize = CGSize(width: 520, height: 620)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = host?.config.darkUI == true ? .dark : .unspecified
        view.backgroundColor = .systemBackground
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -22),
        ])
        let head = UILabel()
        head.text = "Look Up"
        head.font = .systemFont(ofSize: 13, weight: .semibold)
        head.textColor = .secondaryLabel
        let close = UIButton(type: .system)
        close.setImage(host?.icon("x", size: 18), for: .normal)
        close.tintColor = .label
        close.accessibilityLabel = "Close"
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        stack.addArrangedSubview(UIStackView(arrangedSubviews: [head, UIView(), close]))
        let title = UILabel()
        title.text = term.count > 120 ? String(term.prefix(120)) + "…" : term
        title.font = .systemFont(ofSize: 22, weight: .semibold)
        title.numberOfLines = 0
        stack.addArrangedSubview(title)
        dictBox.axis = .vertical
        dictBox.spacing = 6
        wikiBox.axis = .vertical
        wikiBox.spacing = 8
        stack.addArrangedSubview(dictBox)
        stack.addArrangedSubview(wikiBox)
        // Google Translate under the dictionary and Wikipedia
        transBox.axis = .vertical
        transBox.spacing = 6
        stack.addArrangedSubview(transBox)
        loadTranslation()
        nothing.text = "Nothing found in the dictionary or Wikipedia. Try the links below."
        nothing.font = .systemFont(ofSize: 14)
        nothing.textColor = .secondaryLabel
        nothing.numberOfLines = 0
        nothing.isHidden = true
        stack.addArrangedSubview(nothing)
        // links: Search the web, Translate
        let toThai = !LookUpController.isThai(term)
        let q = term.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        stack.addArrangedSubview(link("Search the web", "globe", "https://www.google.com/search?q=\(q)"))
        stack.addArrangedSubview(link(toThai ? "Translate to Thai" : "Translate to English", "languages", "https://translate.google.com/?sl=auto&tl=\(toThai ? "th" : "en")&text=\(q)&op=translate"))
        load()
    }

    /// the translation itself, inline (Google Translate), under the dictionary and Wikipedia
    private func loadTranslation() {
        let toThai = !LookUpController.isThai(term)
        transBox.addArrangedSubview(section(toThai ? "Google Translate · Thai" : "Google Translate · English", "languages"))
        let wait = placeholder()
        transBox.addArrangedSubview(wait)
        var c = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        c.queryItems = [URLQueryItem(name: "client", value: "gtx"), URLQueryItem(name: "sl", value: "auto"), URLQueryItem(name: "tl", value: toThai ? "th" : "en"),
                        URLQueryItem(name: "dt", value: "t"), URLQueryItem(name: "q", value: term)]
        guard let url = c.url else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let text = data.flatMap { LookUpController.parseTranslation($0) }
            DispatchQueue.main.async {
                guard let self = self else { return }
                wait.removeFromSuperview()
                guard let t = text, !t.isEmpty else {
                    self.transBox.addArrangedSubview(self.label("Couldn’t translate right now — use the Translate button below.", size: 14, color: .secondaryLabel))
                    return
                }
                let box = UIView()
                box.backgroundColor = .secondarySystemBackground
                box.layer.cornerRadius = 12
                let l = self.label(t, size: 18, weight: .medium)
                l.isUserInteractionEnabled = true
                l.accessibilityIdentifier = "lookup-translation"
                l.translatesAutoresizingMaskIntoConstraints = false
                box.addSubview(l)
                NSLayoutConstraint.activate([
                    l.topAnchor.constraint(equalTo: box.topAnchor, constant: 12), l.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12),
                    l.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14), l.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
                ])
                // hold to copy
                l.addInteraction(UIContextMenuInteraction(delegate: self))
                self.translation = t
                self.transBox.addArrangedSubview(box)
            }
        }.resume()
    }

    private var translation = ""

    /// Google's reply: [[["translated part","original part",…],…],…] → the parts joined
    static func parseTranslation(_ data: Data) -> String? {
        guard let a = try? JSONSerialization.jsonObject(with: data) as? [Any], let parts = a.first as? [Any] else { return nil }
        var out = ""
        for p in parts { if let seg = p as? [Any], let t = seg.first as? String { out += t } }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func section(_ title: String, _ icon: String) -> UIView {
        let l = UILabel()
        l.text = title.uppercased()
        l.font = .systemFont(ofSize: 12, weight: .semibold)
        l.textColor = .secondaryLabel
        let i = UIImageView(image: host?.icon(icon, size: 14))
        i.tintColor = .secondaryLabel
        let r = UIStackView(arrangedSubviews: [i, l, UIView()])
        r.spacing = 6
        return r
    }

    private func label(_ t: String, size: CGFloat, weight: UIFont.Weight = .regular, color: UIColor = .label) -> UILabel {
        let l = UILabel()
        l.text = t
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.numberOfLines = 0
        return l
    }

    private func placeholder() -> UIView {
        let v = UIView()
        v.backgroundColor = .secondarySystemBackground
        v.layer.cornerRadius = 12
        v.heightAnchor.constraint(equalToConstant: 64).isActive = true
        UIView.animate(withDuration: 0.8, delay: 0, options: [.repeat, .autoreverse, .allowUserInteraction]) { v.alpha = 0.4 }
        return v
    }

    private func link(_ title: String, _ icon: String, _ url: String) -> UIButton {
        var c = UIButton.Configuration.gray()
        c.title = title
        c.image = host?.icon(icon, size: 16)
        c.imagePadding = 8
        c.cornerStyle = .large
        c.baseForegroundColor = .label
        c.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)
        let b = UIButton(configuration: c)
        b.contentHorizontalAlignment = .leading
        b.addAction(UIAction { [weak self] _ in self?.open(url) }, for: .touchUpInside)
        return b
    }

    private func open(_ s: String) {
        guard let u = URL(string: s) else { return }
        present(SFSafariViewController(url: u), animated: true)
    }

    private func getJSON(_ s: String, _ done: @escaping (Any?) -> Void) {
        guard let u = URL(string: s) else { done(nil); return }
        var r = URLRequest(url: u, timeoutInterval: 7)
        r.setValue("Orbit/1.0 (study planner app)", forHTTPHeaderField: "Api-User-Agent")
        URLSession.shared.dataTask(with: r) { data, resp, _ in
            let ok = (resp as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
            let j = ok ? data.flatMap { try? JSONSerialization.jsonObject(with: $0) } : nil
            DispatchQueue.main.async { done(j) }
        }.resume()
    }

    private static func plain(_ html: String) -> String {
        guard let d = html.data(using: .utf8),
              let a = try? NSAttributedString(data: d, options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil) else {
            return html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        }
        return a.string.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    private func load() {
        let thai = LookUpController.isThai(term)
        if let word = LookUpController.dictionaryWord(term) {
            dictBox.addArrangedSubview(placeholder())
            let w = word.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? word
            getJSON("https://en.wiktionary.org/api/rest_v1/page/definition/\(w)?redirect=true") { [weak self] j in
                self?.showDict(word, j as? [String: Any], thai: thai)
            }
        } else { dictDone = true }
        wikiBox.addArrangedSubview(placeholder())
        let lang = thai ? "th" : "en"
        let t = term.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? term
        getJSON("https://\(lang).wikipedia.org/api/rest_v1/page/summary/\(t)?redirect=true") { [weak self] j in
            self?.showWiki(j as? [String: Any], lang: lang)
        }
    }

    private func showDict(_ word: String, _ j: [String: Any]?, thai: Bool) {
        dictBox.arrangedSubviews.forEach { $0.removeFromSuperview() }
        dictDone = true
        defer { checkNothing() }
        guard let j = j else { return }
        let entries = (j[thai ? "th" : "en"] as? [[String: Any]]) ?? (j.values.first as? [[String: Any]]) ?? []
        var blocks: [UIView] = []
        for m in entries.prefix(4) {
            let defs = (m["definitions"] as? [[String: Any]] ?? []).compactMap { d -> (String, String?)? in
                let text = LookUpController.plain(d["definition"] as? String ?? "")
                guard !text.isEmpty else { return nil }
                let ex = ((d["parsedExamples"] as? [[String: Any]])?.first?["example"] as? String) ?? (d["examples"] as? [String])?.first
                return (text, ex.map { LookUpController.plain($0) })
            }.prefix(3)
            guard !defs.isEmpty else { continue }
            let pos = label((m["partOfSpeech"] as? String ?? "").lowercased(), size: 13, weight: .semibold, color: .secondaryLabel)
            pos.font = .italicSystemFont(ofSize: 13)
            blocks.append(pos)
            for (n, d) in defs.enumerated() {
                blocks.append(label("\(n + 1). \(d.0)", size: 15))
                if let ex = d.1, !ex.isEmpty { blocks.append(label("   “\(ex)”", size: 14, color: .secondaryLabel)) }
            }
        }
        guard !blocks.isEmpty else { return }
        dictBox.addArrangedSubview(section("Dictionary", "book-open"))
        let speak = UIButton(type: .system)
        speak.setImage(host?.icon("volume-2", size: 16), for: .normal)
        speak.accessibilityLabel = "Pronounce"
        speak.addAction(UIAction { [weak self] _ in
            let u = AVSpeechUtterance(string: word)
            u.voice = AVSpeechSynthesisVoice(language: thai ? "th-TH" : "en-US")
            self?.speech.speak(u)
        }, for: .touchUpInside)
        dictBox.addArrangedSubview(UIStackView(arrangedSubviews: [label(word, size: 17, weight: .semibold), speak, UIView()]))
        blocks.forEach { dictBox.addArrangedSubview($0) }
    }

    private func showWiki(_ j: [String: Any]?, lang: String) {
        wikiBox.arrangedSubviews.forEach { $0.removeFromSuperview() }
        wikiDone = true
        defer { checkNothing() }
        guard let j = j, let extract = j["extract"] as? String, !extract.isEmpty, (j["type"] as? String) != "disambiguation" else { return }
        let title = j["title"] as? String ?? term
        let urls = j["content_urls"] as? [String: Any]
        let url = ((urls?["mobile"] as? [String: Any])?["page"] as? String) ?? ((urls?["desktop"] as? [String: Any])?["page"] as? String)
            ?? "https://\(lang).wikipedia.org/wiki/\(title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title)"
        wikiBox.addArrangedSubview(section("Wikipedia", "book-open"))
        let text = UIStackView(arrangedSubviews: [label(title, size: 17, weight: .semibold), label(extract, size: 15)])
        text.axis = .vertical
        text.spacing = 4
        let row = UIStackView(arrangedSubviews: [text])
        row.spacing = 12
        row.alignment = .top
        if let thumb = (j["thumbnail"] as? [String: Any])?["source"] as? String, let u = URL(string: thumb) {
            let iv = UIImageView()
            iv.contentMode = .scaleAspectFill
            iv.clipsToBounds = true
            iv.layer.cornerRadius = 10
            iv.widthAnchor.constraint(equalToConstant: 84).isActive = true
            iv.heightAnchor.constraint(equalToConstant: 84).isActive = true
            row.addArrangedSubview(iv)
            URLSession.shared.dataTask(with: u) { d, _, _ in
                let img = d.flatMap { UIImage(data: $0) }
                DispatchQueue.main.async { iv.image = img }
            }.resume()
        }
        wikiBox.addArrangedSubview(row)
        let more = UIButton(type: .system)
        more.setTitle("Read more on Wikipedia", for: .normal)
        more.contentHorizontalAlignment = .leading
        more.addAction(UIAction { [weak self] _ in self?.open(url) }, for: .touchUpInside)
        wikiBox.addArrangedSubview(more)
    }

    private func checkNothing() {
        nothing.isHidden = !(dictDone && wikiDone && dictBox.arrangedSubviews.isEmpty && wikiBox.arrangedSubviews.isEmpty)
    }
}

extension LookUpController: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [UIAction(title: "Copy translation", image: UIImage(systemName: "doc.on.doc")) { _ in UIPasteboard.general.string = self?.translation }])
        }
    }
}
