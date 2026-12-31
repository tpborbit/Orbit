import UIKit

/// A file opened from another app while a notebook is open ("Open in Orbit", Share): asked right here, like
/// GoodNotes' "Import to Goodnotes" — before / after this page or at the end, or as a new document (that one
/// closes the editor and the library's "Select a Location" takes over).
extension EditorViewController {
    func showIncoming(_ d: [String: Any]) {
        // already asking: more files joined the list
        if let sheet = (presentedViewController as? UINavigationController)?.viewControllers.first as? IncomingSheet {
            sheet.update(d)
            return
        }
        let show = { [weak self] in
            guard let self = self else { return }
            let nav = UINavigationController(rootViewController: IncomingSheet(host: self, info: d))
            nav.modalPresentationStyle = .formSheet
            nav.preferredContentSize = CGSize(width: 440, height: 420)
            nav.overrideUserInterfaceStyle = self.config.darkUI ? .dark : .unspecified
            self.present(nav, animated: true)
        }
        if let p = presentedViewController { p.dismiss(animated: false) { show() } } else { show() }
    }
}

final class IncomingSheet: UIViewController {
    private weak var host: EditorViewController?
    private var info: [String: Any]
    private let whereControl = UISegmentedControl(items: ["Before", "After", "Last Page"])
    private let list = UIStackView()
    private var answered = false

    init(host: EditorViewController, info: [String: Any]) {
        self.host = host
        self.info = info
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(_ d: [String: Any]) {
        info = d
        fillList()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        title = "Import to Samut"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.answer("cancel") })
        whereControl.selectedSegmentIndex = 1
        whereControl.accessibilityIdentifier = "incoming-where"
        list.axis = .vertical
        list.spacing = 8
        fillList()
        let scroll = UIScrollView()
        scroll.addSubview(list)
        list.translatesAutoresizingMaskIntoConstraints = false
        var main = UIButton.Configuration.filled()
        main.title = "Import to Current Document"
        main.cornerStyle = .large
        main.baseBackgroundColor = host?.accent ?? .systemBlue
        let here = UIButton(configuration: main)
        here.accessibilityIdentifier = "incoming-here"
        here.addAction(UIAction { [weak self] _ in self?.answer("here") }, for: .touchUpInside)
        var alt = UIButton.Configuration.plain()
        alt.title = "Import as New Document"
        let new = UIButton(configuration: alt)
        new.accessibilityIdentifier = "incoming-new"
        new.addAction(UIAction { [weak self] _ in self?.answer("new") }, for: .touchUpInside)
        let planner = info["planner"] as? Bool ?? false
        if planner || host?.readingOnly == true {
            // a planner keeps its own pages (and a notebook that is only read takes none): only a new document
            here.isEnabled = false
            whereControl.isEnabled = false
        }
        let stack = UIStackView(arrangedSubviews: [whereControl, scroll, here, new])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -14),
            list.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            list.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            list.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor),
            here.heightAnchor.constraint(equalToConstant: 48),
        ])
    }

    private func fillList() {
        list.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for name in info["names"] as? [String] ?? [] {
            let icon = UIImageView(image: UIImage(systemName: name.lowercased().hasSuffix(".pdf") ? "doc.richtext" : "photo"))
            icon.tintColor = .secondaryLabel
            icon.widthAnchor.constraint(equalToConstant: 28).isActive = true
            icon.contentMode = .scaleAspectFit
            let l = UILabel()
            l.text = name
            l.font = .systemFont(ofSize: 15, weight: .medium)
            l.lineBreakMode = .byTruncatingMiddle
            let row = UIStackView(arrangedSubviews: [icon, l])
            row.spacing = 10
            row.isLayoutMarginsRelativeArrangement = true
            row.layoutMargins = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
            row.backgroundColor = .secondarySystemGroupedBackground
            row.layer.cornerRadius = 12
            list.addArrangedSubview(row)
        }
    }

    private func answer(_ action: String) {
        guard !answered, let host = host else { return }
        answered = true
        let wh = ["before", "after", "end"][max(0, whereControl.selectedSegmentIndex)]
        let pageId = host.config.pages.indices.contains(host.currentPage) ? host.config.pages[host.currentPage].id : ""
        host.onCommand?(["cmd": "incoming", "action": action, "where": wh, "pageId": pageId])
        dismiss(animated: true) {
            // a new document: back to the library, where its location is chosen
            if action == "new" { host.close("back") }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // swiped away: same as Cancel
        if !answered, let host = host { answered = true; host.onCommand?(["cmd": "incoming", "action": "cancel"]) }
    }
}
