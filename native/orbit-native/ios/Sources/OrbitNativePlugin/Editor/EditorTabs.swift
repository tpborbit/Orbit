import UIKit

/// Open notebooks as browser-style tabs in the header (where the zoom % was): folder-colour dot · name · ✕, and ＋
/// for the library. With few notebooks the tabs share the whole width; with many they keep a readable width and
/// scroll sideways. Tap to switch, ✕ to close, hold and drag to reorder.
final class NotebookTabs: UIView {
    weak var host: EditorViewController?
    private let scroll = UIScrollView()
    private let row = UIStackView()
    private let base = UIView()
    private var drag: (tab: UIView, startX: CGFloat)?
    static let height: CGFloat = 40

    init(host: EditorViewController) {
        self.host = host
        super.init(frame: .zero)
        accessibilityIdentifier = "notebook-tabs"
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = false
        addSubview(scroll)
        row.spacing = 4
        row.alignment = .bottom
        scroll.addSubview(row)
        base.backgroundColor = host.config.darkUI ? UIColor(white: 1, alpha: 0.14) : UIColor(white: 0, alpha: 0.14)
        addSubview(base)
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError() }

    func rebuild() {
        guard let host = host else { return }
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for d in host.config.openDocs { row.addArrangedSubview(tab(d.id, d.title, on: d.id == host.config.docId)) }
        let plus = UIButton(type: .system)
        plus.setImage(host.icon("plus", size: 16), for: .normal)
        plus.tintColor = host.chromeInk
        plus.backgroundColor = UIColor(white: host.config.darkUI ? 1 : 0, alpha: 0.07)
        plus.layer.cornerRadius = 16
        plus.accessibilityLabel = "Open another notebook"
        plus.widthAnchor.constraint(equalToConstant: 32).isActive = true
        plus.heightAnchor.constraint(equalToConstant: 32).isActive = true
        plus.addAction(UIAction { [weak host] _ in host?.close("back") }, for: .touchUpInside)
        row.addArrangedSubview(plus)
        setNeedsLayout()
    }

    private func tab(_ id: String, _ title: String, on: Bool) -> UIView {
        guard let host = host else { return UIView() }
        let v = UIView()
        v.accessibilityIdentifier = id
        v.layer.cornerRadius = 11
        v.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        let ink = host.config.darkUI ? UIColor.white : UIColor.black
        v.backgroundColor = ink.withAlphaComponent(on ? 0.18 : 0.06)
        let dot = UIView()
        dot.layer.cornerRadius = 4.5
        dot.backgroundColor = host.config.openDocColors[id].map { parseColor($0) } ?? .clear
        dot.isHidden = host.config.openDocColors[id] == nil
        dot.widthAnchor.constraint(equalToConstant: 9).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 9).isActive = true
        let l = UILabel()
        l.text = title
        l.font = .systemFont(ofSize: 14, weight: on ? .semibold : .regular)
        l.textColor = on ? host.chromeInk : host.chromeInk.withAlphaComponent(0.72)
        l.lineBreakMode = .byTruncatingTail
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let x = UIButton(type: .system)
        x.setImage(host.icon("x", size: 13), for: .normal)
        x.tintColor = host.chromeInk.withAlphaComponent(0.6)
        x.accessibilityLabel = "Close \(title)"
        x.widthAnchor.constraint(equalToConstant: 24).isActive = true
        x.addAction(UIAction { [weak self] _ in self?.closeTab(id) }, for: .touchUpInside)
        let s = UIStackView(arrangedSubviews: [dot, l, x])
        s.spacing = 8
        s.alignment = .center
        s.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(s)
        NSLayoutConstraint.activate([
            s.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 12), s.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -6),
            s.centerYAnchor.constraint(equalTo: v.centerYAnchor), v.heightAnchor.constraint(equalToConstant: 36),
        ])
        v.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.35
        v.addGestureRecognizer(hold)
        v.isAccessibilityElement = false
        return v
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let host = host, let id = g.view?.accessibilityIdentifier else { return }
        // the notebook you're in: tap its tab to rename it
        if id == host.config.docId { host.renameNotebook(); return }
        host.close("open:" + id)
    }

    private func closeTab(_ id: String) {
        guard let host = host else { return }
        let list = host.config.openDocs
        host.onCommand?(["cmd": "close-open-doc", "id": id])
        host.config.openDocs.removeAll { $0.id == id }
        if id == host.config.docId {
            // closing the notebook you're in: the next tab opens (or the library)
            let i = list.firstIndex { $0.id == id } ?? 0
            let rest = list.filter { $0.id != id }
            if rest.isEmpty { host.close("back") } else { host.close("open:" + rest[min(i, rest.count - 1)].id) }
            return
        }
        rebuild()
    }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard let v = g.view, let host = host else { return }
        switch g.state {
        case .began:
            drag = (v, g.location(in: row).x)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            UIView.animate(withDuration: 0.15) { v.transform = CGAffineTransform(scaleX: 1.05, y: 1.05); v.alpha = 0.85 }
        case .changed:
            let x = g.location(in: row).x
            let tabs = row.arrangedSubviews.filter { $0.accessibilityIdentifier != nil }
            guard let cur = row.arrangedSubviews.firstIndex(of: v),
                  let t = tabs.first(where: { $0 !== v && $0.frame.minX < x && x < $0.frame.maxX }), let ti = row.arrangedSubviews.firstIndex(of: t), ti != cur else { return }
            UIView.animate(withDuration: 0.18) {
                self.row.removeArrangedSubview(v)
                self.row.insertArrangedSubview(v, at: ti)
                self.row.layoutIfNeeded()
            }
        default:
            UIView.animate(withDuration: 0.15) { v.transform = .identity; v.alpha = 1 }
            guard drag != nil else { return }
            drag = nil
            let ids = row.arrangedSubviews.compactMap { $0.accessibilityIdentifier }
            guard ids != host.config.openDocs.map({ $0.id }) else { return }
            var byId: [String: (id: String, title: String)] = [:]
            for d in host.config.openDocs { byId[d.id] = d }
            host.config.openDocs = ids.compactMap { byId[$0] }
            host.onCommand?(["cmd": "order-open-docs", "ids": ids])
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
        base.frame = CGRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1)
        let tabs = row.arrangedSubviews.filter { $0.accessibilityIdentifier != nil }
        let plusW: CGFloat = 36
        // few notebooks: share the width; many: at least 150 each, and scroll
        let avail = bounds.width - plusW - row.spacing * CGFloat(max(0, tabs.count))
        let each = tabs.isEmpty ? 0 : max(150, min(avail / CGFloat(tabs.count), 360))
        for t in tabs {
            t.constraints.filter { $0.identifier == "tab-w" }.forEach { $0.isActive = false }
            let c = t.widthAnchor.constraint(equalToConstant: each)
            c.identifier = "tab-w"
            c.isActive = true
        }
        let w = CGFloat(tabs.count) * (each + row.spacing) + plusW
        row.frame = CGRect(x: 0, y: bounds.height - 1 - 36, width: max(w, 1), height: 36)
        row.layoutIfNeeded()
        scroll.contentSize = CGSize(width: w, height: bounds.height)
        // the open notebook's tab in view
        if let on = tabs.first(where: { $0.accessibilityIdentifier == host?.config.docId }), scroll.contentSize.width > bounds.width, !scroll.isDragging {
            scroll.scrollRectToVisible(on.frame.insetBy(dx: -24, dy: 0), animated: false)
        }
    }
}
