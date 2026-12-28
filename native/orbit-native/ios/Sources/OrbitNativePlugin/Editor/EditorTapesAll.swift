import UIKit

// MARK: every tape in the notebook: cover all / reveal all as one step in Undo

extension EdObject {
    /// study or washi tape
    var isTape: Bool { type == "shape" && ["tape", "washi"].contains(data["kind"] as? String ?? "") }
}

extension EditorViewController {
    /// "Cover all" or "Reveal all" on the tape's bar: this page or every page (one page only: straight away)
    func tapeAllPill(revealed: Bool) -> UIButton {
        let title = revealed ? "Reveal all" : "Cover all"
        let picture = (revealed ? TapeIcon.reveal : TapeIcon.cover).image(size: 20)
        if config.board || config.pages.count < 2 {
            return optionPill(picture, title, label: "\(title) washi on this page") { [weak self] _ in self?.setAllTape(revealed: revealed) }
        }
        let b = optionPill(picture, title, label: "\(title) washi") { _ in }
        b.accessibilityIdentifier = revealed ? "tape-reveal-all" : "tape-cover-all"
        let here = UIAction(title: "This page", image: UIImage(systemName: "doc")) { [weak self] _ in self?.setAllTape(revealed: revealed) }
        let everywhere = UIAction(title: "Every page", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in self?.setEveryTape(revealed: revealed) }
        b.menu = UIMenu(title: title, children: [here, everywhere])
        b.showsMenuAsPrimaryAction = true
        return b
    }

    /// the tapes on every page (locked ones and hidden layers stay as they are, like on one page)
    func setEveryTape(revealed: Bool) {
        let owners = Set(config.pages.map { $0.ownerId })
        let tapes: [EdObject] = model.objects.values.filter { (o: EdObject) -> Bool in
            guard o.isTape, !o.locked, owners.contains(o.ownerId), !model.hiddenLayers.contains(o.layer) else { return false }
            return (o.data["revealed"] as? Bool ?? false) != revealed
        }
        guard !tapes.isEmpty else { showToast(revealed ? "Nothing covered in this notebook" : "Nothing to cover in this notebook"); return }
        clearSelection()
        let changes: [(String, EdObject?)] = tapes.map { (o: EdObject) -> (String, EdObject?) in
            var n = o
            n.setData("revealed", revealed)
            n.touch()
            return (n.id, n)
        }
        model.commit(changes)
        sidebar?.reload()
        let pages = Set(tapes.map { $0.ownerId }).count
        showToast("\(revealed ? "Revealed" : "Covered") \(tapes.count) on \(pages) page\(pages == 1 ? "" : "s")", action: ("Undo", { [weak self] in self?.undoTap() }))
    }

    /// the pages that have a tape (hidden layers don't count: they aren't exported)
    var pagesWithTape: Set<String> {
        let tapes = model.objects.values.filter { (o: EdObject) -> Bool in o.isTape && !model.hiddenLayers.contains(o.layer) }
        return Set(tapes.map { $0.ownerId })
    }
}
