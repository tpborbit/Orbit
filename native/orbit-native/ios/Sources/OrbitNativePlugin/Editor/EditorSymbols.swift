import UIKit

// MARK: symbols while typing in a text box: raised and lowered characters, Greek letters, arrows, signs and the ones
// pharmacy notes need. They're ordinary Unicode characters, so they sync, search and export like any other text.

enum TextSymbols {
    private static let plainUp = "0123456789+-−=()abcdefghijklmnoprstuvwxyz"
    private static let raised = "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁻⁼⁽⁾ᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖʳˢᵗᵘᵛʷˣʸᶻ"
    private static let plainDown = "0123456789+-−=()aehijklmnoprstuvx"
    private static let lowered = "₀₁₂₃₄₅₆₇₈₉₊₋₋₌₍₎ₐₑₕᵢⱼₖₗₘₙₒₚᵣₛₜᵤᵥₓ"
    static let up: [Character: Character] = pairs(plainUp, raised)
    static let down: [Character: Character] = pairs(plainDown, lowered)
    /// back to the ordinary character
    private static let plain: [Character: Character] = {
        var out: [Character: Character] = [:]
        // (the minus has two ordinary forms: the keyboard's comes back)
        for (k, v) in up where k != "−" { out[v] = k }
        for (k, v) in down where k != "−" { out[v] = k }
        return out
    }()

    private static func pairs(_ a: String, _ b: String) -> [Character: Character] {
        var out: [Character: Character] = [:]
        for (x, y) in zip(a, b) { out[x] = y }
        return out
    }

    static let list: [String] = [
        "→", "←", "↑", "↓", "↔", "⇌", "±", "≤", "≥", "≠", "≈", "×", "÷", "°", "℃", "µ", "½", "∞", "√",
        "α", "β", "γ", "δ", "ε", "θ", "κ", "λ", "π", "ρ", "σ", "τ", "φ", "ψ", "ω", "Δ", "Σ", "Ω",
        "℞", "µg", "t½", "Na⁺", "K⁺", "Ca²⁺", "Mg²⁺", "Cl⁻", "HCO₃⁻", "O₂", "CO₂", "H₂O", "IC₅₀", "EC₅₀", "LD₅₀", "‰", "•",
    ]

    /// the last ones used, the latest first
    static var recent: [String] {
        get { (UserDefaults.standard.stringArray(forKey: "orbit-symbols-recent") ?? []).filter { list.contains($0) } }
        set { UserDefaults.standard.set(Array(newValue.prefix(8)), forKey: "orbit-symbols-recent") }
    }

    static func used(_ s: String) { recent = [s] + recent.filter { $0 != s } }

    static func ordered() -> [String] {
        let first = recent
        return first + list.filter { !first.contains($0) }
    }

    /// raised (or lowered) as far as Unicode has it; all of it raised already: back to ordinary.
    /// Every character stays one unit long, so the styles of a box's parts keep their places
    static func shifted(_ s: String, up isUp: Bool) -> String {
        let map = isUp ? up : down
        let forms = Set(map.values)
        let base = String(s.map { (c: Character) -> Character in plain[c] ?? c })
        let could = base.filter { map[$0] != nil }.count
        let already = s.filter { forms.contains($0) }.count
        if could > 0 && already == could { return base }
        return String(base.map { (c: Character) -> Character in map[c] ?? c })
    }

    private static let special: Set<Character> = {
        var out = Set(up.values).union(down.values)
        for s in list { for c in s where !c.isASCII { out.insert(c) } }
        return out
    }()

    /// only symbols: most come from another font than the box's, so their font says nothing about bold or italic
    static func only(_ s: String) -> Bool { !s.isEmpty && s.allSatisfy { special.contains($0) } }
}

/// the strip: raise · lower · the symbols (they scroll) · close
final class SymbolStrip: UIView {
    private weak var editor: EditorViewController?
    let raise = UIButton(type: .custom)
    let lower = UIButton(type: .custom)
    let row = UIStackView()

    init(editor: EditorViewController) {
        self.editor = editor
        super.init(frame: .zero)
        accessibilityIdentifier = "symbol-strip"
        let ink = editor.headerInk
        let back = editor.glass(16)
        back.translatesAutoresizingMaskIntoConstraints = false
        addSubview(back)
        style(raise, "x²", "Raised, like x²", ink)
        style(lower, "x₂", "Lowered, like x₂", ink)
        raise.addAction(UIAction { [weak editor] _ in editor?.shiftSymbols(1) }, for: .touchUpInside)
        lower.addAction(UIAction { [weak editor] _ in editor?.shiftSymbols(-1) }, for: .touchUpInside)
        row.spacing = 2
        for s in TextSymbols.ordered() {
            let b = UIButton(type: .custom)
            style(b, s, s, ink)
            b.addAction(UIAction { [weak editor] _ in editor?.insertSymbol(s) }, for: .touchUpInside)
            row.addArrangedSubview(b)
        }
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        row.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(row)
        let close = UIButton(type: .custom)
        close.setImage(editor.icon("x", size: 16), for: .normal)
        close.tintColor = ink.withAlphaComponent(0.7)
        close.accessibilityLabel = "Close symbols"
        close.widthAnchor.constraint(equalToConstant: 40).isActive = true
        close.heightAnchor.constraint(equalToConstant: 40).isActive = true
        close.addAction(UIAction { [weak editor] _ in editor?.toggleSymbols() }, for: .touchUpInside)
        let line = UIView()
        line.backgroundColor = ink.withAlphaComponent(0.2)
        line.widthAnchor.constraint(equalToConstant: 1).isActive = true
        line.heightAnchor.constraint(equalToConstant: 24).isActive = true
        let all = UIStackView(arrangedSubviews: [raise, lower, line, scroll, close])
        all.spacing = 4
        all.alignment = .center
        all.translatesAutoresizingMaskIntoConstraints = false
        back.contentView.addSubview(all)
        NSLayoutConstraint.activate([
            back.leadingAnchor.constraint(equalTo: leadingAnchor),
            back.trailingAnchor.constraint(equalTo: trailingAnchor),
            back.topAnchor.constraint(equalTo: topAnchor),
            back.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 48),
            all.leadingAnchor.constraint(equalTo: back.contentView.leadingAnchor, constant: 6),
            all.trailingAnchor.constraint(equalTo: back.contentView.trailingAnchor, constant: -4),
            all.topAnchor.constraint(equalTo: back.contentView.topAnchor),
            all.bottomAnchor.constraint(equalTo: back.contentView.bottomAnchor),
            scroll.heightAnchor.constraint(equalToConstant: 40),
            row.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            row.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        mark(0)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func style(_ b: UIButton, _ title: String, _ label: String, _ ink: UIColor) {
        let font = UIFont.systemFont(ofSize: 18, weight: .medium)
        b.setTitle(title, for: .normal)
        b.setTitleColor(ink, for: .normal)
        b.titleLabel?.font = font
        b.layer.cornerRadius = 10
        b.accessibilityLabel = label
        let wide = (title as NSString).size(withAttributes: [.font: font]).width + 16
        b.widthAnchor.constraint(equalToConstant: max(40, ceil(wide))).isActive = true
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        OrbitMotion.press(b)
    }

    /// what's typed next is raised (1), lowered (-1) or ordinary (0)
    func mark(_ shift: Int) {
        let soft: UIColor = editor?.accentSoft ?? .clear
        for (b, k) in [(raise, 1), (lower, -1)] {
            b.backgroundColor = shift == k ? soft : UIColor.clear
            b.accessibilityTraits = shift == k ? [.button, .selected] : .button
        }
    }
}

extension EditorViewController {
    /// left open: it's there again the next time you type
    static var symbolsOpen: Bool {
        get { UserDefaults.standard.bool(forKey: "orbit-symbols-open") }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-symbols-open") }
    }

    /// the text bar's button, and the strip's ×
    func toggleSymbols() {
        EditorViewController.symbolsOpen = symbolStrip == nil
        if symbolStrip == nil { showSymbols(); liftCaret() } else { hideSymbols() }
        rebuildTools()
    }

    /// above the keyboard; with a keyboard attached, at the bottom of the screen (above a toolbar that's there)
    func showSymbols() {
        guard symbolStrip == nil, textView != nil else { return }
        let s = SymbolStrip(editor: self)
        s.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(s)
        let low: CGFloat = toolbarSide == "bottom" ? toolbarHeight + 26 : 8
        let onKeyboard = s.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -8)
        onKeyboard.priority = UILayoutPriority(900)
        let wide = s.widthAnchor.constraint(equalToConstant: 680)
        wide.priority = UILayoutPriority(900)
        NSLayoutConstraint.activate([
            onKeyboard, wide,
            s.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -low),
            s.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            s.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -24),
        ])
        symbolStrip = s
        view.layoutIfNeeded()
        OrbitMotion.arrive(s)
    }

    func hideSymbols() {
        symbolShift = 0
        guard let s = symbolStrip else { return }
        symbolStrip = nil
        OrbitMotion.leave(s, dy: 6)
    }

    /// the strip never lies over the line being typed: the page moves up a little
    func liftCaret() {
        guard let s = symbolStrip, let tv = textView, let end = tv.selectedTextRange?.end else { return }
        let caret = tv.convert(tv.caretRect(for: end), to: view)
        let over = caret.maxY - (s.center.y - 36)
        guard over > 0, caret.maxY.isFinite else { return }
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: scroll.contentOffset.y + over), animated: false)
    }

    func insertSymbol(_ s: String) {
        guard let tv = textView else { return }
        if tv.markedTextRange != nil { tv.unmarkText() }
        // (typed like a key: over a selection, in the caret's style, one step in the keyboard's undo)
        tv.insertText(s)
        TextSymbols.used(s)
    }

    /// raise / lower: the selected characters, or else what's typed next (until a space, Return or another tap)
    func shiftSymbols(_ way: Int) {
        guard let tv = textView else { return }
        let r = tv.selectedRange
        guard r.length > 0 else {
            symbolShift = symbolShift == way ? 0 : way
            symbolStrip?.mark(symbolShift)
            return
        }
        if tv.markedTextRange != nil { tv.unmarkText() }
        let was = ((tv.text ?? "") as NSString).substring(with: r)
        let now = TextSymbols.shifted(was, up: way > 0)
        guard now != was else { showToast("Numbers, + − and some letters can be raised or lowered"); return }
        let styles = currentTextStyles()
        let whole = ((tv.text ?? "") as NSString).length
        tv.insertText(now)
        // each character keeps its colour and size, and stays selected
        if ((tv.text ?? "") as NSString).length == whole {
            if !styles.isEmpty { rebuildTypedText(styles) }
            tv.selectedRange = r
        }
    }

    /// a key pressed while Raised or Lowered is on (true: it's in, in its small form)
    func typeShifted(_ tv: UITextView, at range: NSRange, _ text: String) -> Bool {
        guard symbolShift != 0, tv.markedTextRange == nil, let c = text.first, text.count == 1 else { return false }
        if c.isWhitespace || c.isNewline {
            symbolShift = 0
            symbolStrip?.mark(0)
            return false
        }
        guard let small = symbolShift > 0 ? TextSymbols.up[c] : TextSymbols.down[c] else { return false }
        let s = String(small)
        replaceInTextView(tv, range: range, with: s)
        tv.selectedRange = NSRange(location: range.location + (s as NSString).length, length: 0)
        textDelegate.textViewDidChange(tv)
        return true
    }
}
