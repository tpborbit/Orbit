import UIKit

// MARK: a notebook whose file is still coming in (as GoodNotes does): it's open at once, blank, and says how far it is

final class ImportingView: UIView {
    static let tagNumber = 77_410
    private let card = UIView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let title = UILabel()
    private let words = UILabel()
    private let bar = UIProgressView(progressViewStyle: .default)
    private let note = UILabel()
    private let close = UIButton(type: .system)
    var onClose: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        tag = ImportingView.tagNumber
        accessibilityIdentifier = "importing"
        backgroundColor = UIColor.black.withAlphaComponent(0.06)
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.16
        card.layer.shadowRadius = 22
        card.layer.shadowOffset = CGSize(width: 0, height: 8)
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        title.numberOfLines = 2
        title.lineBreakMode = .byTruncatingMiddle
        title.textAlignment = .center
        words.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        words.textColor = .secondaryLabel
        words.textAlignment = .center
        words.numberOfLines = 4
        note.font = .systemFont(ofSize: 12.5)
        note.textColor = .tertiaryLabel
        note.textAlignment = .center
        note.numberOfLines = 2
        note.text = "You can go back. It goes on by itself."
        close.setTitle("Close", for: .normal)
        close.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        close.accessibilityIdentifier = "importing-close"
        close.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [spinner, title, words, bar, note, close])
        stack.axis = .vertical
        stack.spacing = 10
        stack.setCustomSpacing(14, after: words)
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        card.addSubview(stack)
        let wide = card.widthAnchor.constraint(equalToConstant: 320)
        wide.priority = .defaultHigh
        NSLayoutConstraint.activate([
            wide, card.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -40),
            card.centerXAnchor.constraint(equalTo: centerXAnchor), card.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24), stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 22), stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -20),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    /// { name, words, part?, failed? }
    func show(_ d: [String: Any]) {
        let name = d["name"] as? String ?? ""
        let failed = d["failed"] as? String
        title.text = failed == nil ? "Importing “\(name)”" : "“\(name)” couldn’t be imported"
        words.text = failed ?? (d["words"] as? String ?? "")
        let part = d["part"] as? Double
        bar.isHidden = part == nil || failed != nil
        if let p = part { bar.setProgress(Float(max(0.03, min(1, p))), animated: window != nil) }
        if failed == nil { spinner.startAnimating() } else { spinner.stopAnimating() }
        note.isHidden = failed != nil
        close.isHidden = failed == nil
    }
}

extension EditorViewController {
    /// what the web app says about the file coming in; nil or { done }: it's in
    func showImporting(_ d: [String: Any]?) {
        let there = view.viewWithTag(ImportingView.tagNumber) as? ImportingView
        guard let d = d, d["done"] == nil else {
            guard let v = there else { return }
            UIView.animate(withDuration: 0.25, animations: { v.alpha = 0 }, completion: { _ in v.removeFromSuperview() })
            v.tag = 0
            return
        }
        let v: ImportingView
        if let t = there { v = t } else {
            v = ImportingView(frame: view.bounds)
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            // over the page, under the bars: the way back stays there
            view.insertSubview(v, aboveSubview: scroll)
        }
        v.onClose = { [weak self] in self?.close("back") }
        v.show(d)
    }

    /// a name given from outside (the file's own title)
    func showTitle(_ t: String) {
        config.title = t
        titleLabel.text = t
        if let i = config.openDocs.firstIndex(where: { $0.id == config.docId }) { config.openDocs[i].title = t }
        chrome.tabs?.rebuild()
    }
}
