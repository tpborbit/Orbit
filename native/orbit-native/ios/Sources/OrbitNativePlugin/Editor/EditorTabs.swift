import UIKit

/// Open notebooks as browser-style tabs in the header (where the zoom % was): folder-colour dot · name · ✕, and ＋
/// for the library. With few notebooks the tabs share the whole width; with many they keep a readable width and
/// scroll sideways. Tap to switch, ✕ to close, hold and drag to reorder — or drag a tab out to the side of the
/// screen to open that notebook in a new window.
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
        base.backgroundColor = .clear
        addSubview(base)
        row.addInteraction(UIDropInteraction(delegate: self))
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError() }

    func rebuild() {
        guard let host = host else { return }
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for d in host.config.openDocs { row.addArrangedSubview(tab(d.id, d.title, on: d.id == (host.switchingTo ?? host.config.docId))) }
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
        // each tab on its own near-solid backing (the header behind is see-through)
        v.backgroundColor = host.config.darkUI ? UIColor(white: on ? 0.27 : 0.15, alpha: 0.94) : UIColor(white: on ? 1 : 0.93, alpha: 0.96)
        v.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        v.layer.borderWidth = host.config.darkUI ? 0.5 : 1
        v.layer.borderColor = (host.config.darkUI ? UIColor(white: 1, alpha: on ? 0.22 : 0.1) : UIColor(white: 0, alpha: on ? 0.16 : 0.1)).cgColor
        let dot = UIView()
        dot.layer.cornerRadius = 4.5
        dot.backgroundColor = host.config.openDocColors[id].map { parseColor($0) } ?? .clear
        dot.isHidden = true // no colour dot: just the name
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
        // hold and drag: along the bar to reorder, or out to the side of the screen for a new window
        let di = UIDragInteraction(delegate: self)
        di.isEnabled = true
        v.addInteraction(di)
        v.isAccessibilityElement = false
        return v
    }

    /// a tab was tapped and that notebook is opening (more taps wait); back to false once this one shows again
    var switching = false

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let host = host, let id = g.view?.accessibilityIdentifier else { return }
        // the notebook you're in: tap its tab to rename it — only once it's been open a moment (a second tap
        // while switching to it, or a tap that landed as it opened, doesn't)
        if id == host.config.docId {
            if Date().timeIntervalSince(host.shownAt) > 1.2 { host.renameNotebook() }
            return
        }
        // switching: one tap is enough (more while it opens are ignored)
        guard !switching else { return }
        switching = true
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


extension NotebookTabs: UIDragInteractionDelegate, UIDropInteractionDelegate {
    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard let v = interaction.view, let id = v.accessibilityIdentifier,
              let d = host?.config.openDocs.first(where: { $0.id == id }) else { return [] }
        let provider = NSItemProvider()
        provider.registerObject(OrbitWindows.activity(id, title: d.title), visibility: .all)
        provider.suggestedName = d.title
        let item = UIDragItem(itemProvider: provider)
        item.localObject = id
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        return [item]
    }

    func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: UIDragSession) -> UITargetedDragPreview? {
        guard let v = interaction.view else { return nil }
        let p = UIDragPreviewParameters()
        p.visiblePath = UIBezierPath(roundedRect: v.bounds, cornerRadius: 11)
        return UITargetedDragPreview(view: v, parameters: p)
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        session.localDragSession?.items.contains { $0.localObject is String } ?? false
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: .move)
    }

    /// dropped back on the bar: the tab moves there
    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        guard let host = host, let id = session.localDragSession?.items.first?.localObject as? String,
              let v = row.arrangedSubviews.first(where: { $0.accessibilityIdentifier == id }) else { return }
        let x = session.location(in: row).x
        let tabs = row.arrangedSubviews.filter { $0.accessibilityIdentifier != nil && $0 !== v }
        let ti = tabs.firstIndex { x < $0.frame.midX } ?? tabs.count
        UIView.animate(withDuration: 0.18) {
            self.row.removeArrangedSubview(v)
            self.row.insertArrangedSubview(v, at: ti)
            self.row.layoutIfNeeded()
        }
        let ids = row.arrangedSubviews.compactMap { $0.accessibilityIdentifier }
        guard ids != host.config.openDocs.map({ $0.id }) else { return }
        var byId: [String: (id: String, title: String)] = [:]
        for d in host.config.openDocs { byId[d.id] = d }
        host.config.openDocs = ids.compactMap { byId[$0] }
        host.onCommand?(["cmd": "order-open-docs", "ids": ids])
    }
}
