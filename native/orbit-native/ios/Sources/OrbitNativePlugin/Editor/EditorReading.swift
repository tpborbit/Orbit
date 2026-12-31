import UIKit
import OrbitInk

/// Reading only: a plan has ended and this notebook isn't one of the three chosen (SamutPlanEnd.swift). It is held
/// like Pan (finger and Pencil move the page), the toolbar is away, and the model takes no changes. Export and copy
/// work as always.
extension EditorViewController {
    /// as the notebook comes on screen, and when the plan or the choice changes
    func lookAtReading() {
        let reading = !SamutPlan.mayWrite(config.docId)
        guard reading != readingOnly else { return }
        if reading {
            // what is being written right now is finished and saved first: never lost. (Ink still on its way from the
            // handwriting: left as it is this time)
            guard inkWaiting.isEmpty else { return }
            if live != nil { commitStroke() }
            restyleInkNow()
            endTextEditing()
            guard inkWaiting.isEmpty else { return }
            model.endGesture()
            model.flush()
            clearSelection()
            textSelection?.clear()
            toolBeforeReading = tool
            tool = .hand
        } else if let t = toolBeforeReading {
            tool = t
            toolBeforeReading = nil
        }
        readingOnly = reading
        model.readOnly = reading
        // (not through setTool: the tool you write with stays remembered as it was)
        pencilInput?.isEnabled = tool != .hand
        let twoFingers = (config.inputMode == "finger-draw" || config.inputMode == "pencil-only") && tool != .hand
        scroll.panGestureRecognizer.minimumNumberOfTouches = twoFingers ? 2 : 1
        var types = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        if tool == .hand { types.append(NSNumber(value: UITouch.TouchType.pencil.rawValue)) }
        scroll.panGestureRecognizer.allowedTouchTypes = types
        if !reading {
            toolBar.isHidden = toolbarMinimized
            chrome.optionsBar.isHidden = false
        }
        rebuildTools()
        updatePageMenu()
        sidebar?.reload()
        showReadingBar()
        view.setNeedsLayout()
    }

    /// (after every layout of the bars)
    func hideToolsForReading() {
        guard readingOnly else { return }
        toolBar.isHidden = true
        chrome.optionsBar.isHidden = true
        chrome.mini?.isHidden = true
        if let b = readingBar { view.bringSubviewToFront(b) }
    }

    /// "Reading only · Choose notebooks / See plans"
    private func showReadingBar() {
        readingBar?.removeFromSuperview()
        readingBar = nil
        guard readingOnly else { return }
        let bar = glass(19)
        bar.accessibilityIdentifier = "reading-bar"
        let words = UILabel()
        words.text = "Reading only"
        words.font = .systemFont(ofSize: 13, weight: .semibold)
        words.textColor = chromeInk
        words.adjustsFontSizeToFitWidth = true
        words.minimumScaleFactor = 0.7
        func button(_ title: String, _ id: String, _ run: @escaping () -> Void) -> UIButton {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
            b.tintColor = accent
            b.accessibilityIdentifier = id
            b.addAction(UIAction { _ in run() }, for: .touchUpInside)
            return b
        }
        let choose = button("Choose notebooks", "reading-choose") { [weak self] in
            if let r = self?.shellRoot { SamutChooseController.show(from: r) }
        }
        let plans = button("See plans", "reading-plans") { [weak self] in
            if let r = self?.shellRoot { SamutPlans.show(from: r) }
        }
        let row = UIStackView(arrangedSubviews: [words, choose, plans])
        row.spacing = 14
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.contentView.addSubview(row)
        view.addSubview(bar)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: bar.contentView.centerYAnchor),
            bar.heightAnchor.constraint(equalToConstant: 38),
            bar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            bar.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -16),
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 50),
        ])
    }

    private var shellRoot: ShellRootView? { OrbitShell.instance(for: presentingViewController)?.root ?? OrbitShell.root }

    /// press and hold on an item: only what changes nothing
    func showReadingMenu(_ o: EdObject, page: PageView, at p: CGPoint) {
        let ids = idsWithGroup(o)
        var acts: [(String, UIAlertAction.Style, () -> Void)] = [("Copy", .default, { [weak self] in
            guard let self = self else { return }
            self.selection = ids
            self.selectionOwner = page.page.ownerId
            self.copySelection()
            self.clearSelection()
        })]
        let link = o.raw["link"] as? [String: Any] ?? [:]
        if let u = link["url"] as? String, let url = URL(string: u) { acts.append(("Open link", .default, { UIApplication.shared.open(url) })) }
        if let pid = link["pageId"] as? String, let i = config.pages.firstIndex(where: { $0.id == pid }) { acts.append(("Go to linked page \(i + 1)", .default, { [weak self] in self?.go(to: i, animated: true) })) }
        if o.type == "text", let t = o.data["text"] as? String, !t.isEmpty { acts.append(("Look Up", .default, { [weak self] in self?.lookUp(t) })) }
        menuSheet(nil, at: p, in: page, acts)
    }
}
