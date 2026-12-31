import UIKit
import OrbitInk

/// Apple Pencil Pro squeeze › the contextual palette: a small picker of tools and colours by the Pencil.
/// Made of the toolbar's own buttons, on the same dark glass.
final class SqueezePicker: UIViewController {}

extension EditorViewController {
    /// `at`: where the Pencil hovers (nil: it isn't near the screen, so the middle)
    func showSqueezePicker(at hover: CGPoint?) {
        // squeezed again: it goes away
        if presentedViewController is SqueezePicker { dismiss(animated: true); return }
        guard presentedViewController == nil, live == nil, !readingOnly else { return }
        let vc = SqueezePicker()
        let close: () -> Void = { [weak vc] in vc?.dismiss(animated: true) }
        let tools = UIStackView()
        tools.spacing = 4
        func add(_ symbol: String, _ label: String, on: Bool, _ pick: Tool) {
            let b = toolButton(symbol, label, active: false) { [weak self] in close(); self?.setTool(pick) }
            if on { b.backgroundColor = accentSoft; b.accessibilityTraits = [.button, .selected] }
            tools.addArrangedSubview(b)
        }
        let pen: InkTool = config.penType
        add(EditorViewController.penTypes.first { $0.0 == pen }?.2 ?? "pen-tool", "Pen", on: tool == .ink(pen), .ink(pen))
        add("pencil", "Pencil", on: tool == .ink(.pencil), .ink(.pencil))
        add("highlighter", "Highlighter", on: tool == .ink(.highlighter), .ink(.highlighter))
        add("eraser", "Eraser", on: tool == .eraser, .eraser)
        add("lasso", "Select", on: tool == .lasso, .lasso)
        tools.addArrangedSubview(toolButton("undo-2", "Undo", active: false) { [weak self] in self?.undoTap() })

        // the colours of the pen in hand (else of the pen)
        var ink: InkTool = pen
        if case .ink(let t) = tool { ink = t }
        let colours = UIStackView()
        colours.spacing = 12
        colours.alignment = .center
        for hex in palette(ink).prefix(7) {
            colours.addArrangedSubview(optionDot(hex, label: "Colour \(hex)") { [weak self] _ in
                close()
                self?.config.ink[ink]?.color = hex
                self?.setTool(.ink(ink))
            })
        }
        let stack = UIStackView(arrangedSubviews: [tools, colours])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.centerYAnchor),
        ])
        vc.preferredContentSize = CGSize(width: 292, height: 108)
        vc.modalPresentationStyle = .popover
        vc.overrideUserInterfaceStyle = .dark
        let p = hover ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        vc.popoverPresentationController?.sourceView = view
        vc.popoverPresentationController?.sourceRect = CGRect(x: p.x - 12, y: p.y - 12, width: 24, height: 24)
        vc.popoverPresentationController?.permittedArrowDirections = .any
        vc.popoverPresentationController?.delegate = PopoverCloser.keeper
        present(vc, animated: true)
    }
}
