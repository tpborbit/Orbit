import UIKit

/// A scientific calculator that floats over the notebook (⋯ → Calculator): drag it anywhere by its top, resize it
/// from the corner, fold it to a small pill that shows the answer. SHIFT and ALPHA give each key a second and a
/// third job, like a real scientific calculator; when it's too narrow for every key, the keys come in two pages
/// you swipe between (functions · numbers).
final class CalculatorView: UIView, UIScrollViewDelegate {
    // ---- state
    private var tokens: [String] = []
    private var ans: Double = 0
    private var vars: [String: Double] = [:]
    private var shift = false
    private var alphaOn = false
    private var storing = false
    private var justEvaluated = false
    private var deg = UserDefaults.standard.object(forKey: "orbit-calc-deg") as? Bool ?? true {
        didSet { UserDefaults.standard.set(deg, forKey: "orbit-calc-deg") }
    }
    private(set) var minimized = false
    var onClose: () -> Void = {}

    // ---- views
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterialDark))
    private let head = UIView()
    private let titleLabel = UILabel()
    private let minButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private let screen = UIView()
    private let flags = UILabel()
    private let exprLabel = UILabel()
    private let resultLabel = UILabel()
    private let pages = UIScrollView()
    private let dots = UIPageControl()
    private let funcGrid = UIView()
    private let numGrid = UIView()
    private let grip = UIImageView(image: UIImage(systemName: "arrow.up.left.and.arrow.down.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
    private let pill = UIButton(type: .system)
    private var keyButtons: [(UIButton, Key)] = []
    private var fullSize = CGSize(width: 340, height: 520)

    /// a key: what it does normally, with SHIFT (orange) and with ALPHA (red), like the labels above real keys
    struct Key {
        let main: String
        let shift: String?
        let alpha: String?
        var kind: Kind = .input
        enum Kind { case input, shift, alpha, mode, sto, del, clear, equals, op }
    }

    static let funcKeys: [[Key]] = [
        [Key(main: "SHIFT", shift: nil, alpha: nil, kind: .shift), Key(main: "ALPHA", shift: nil, alpha: nil, kind: .alpha), Key(main: "DEG", shift: nil, alpha: nil, kind: .mode),
         Key(main: "STO", shift: nil, alpha: nil, kind: .sto), Key(main: "(", shift: nil, alpha: nil), Key(main: ")", shift: nil, alpha: nil)],
        [Key(main: "sin", shift: "sin⁻¹", alpha: "A"), Key(main: "cos", shift: "cos⁻¹", alpha: "B"), Key(main: "tan", shift: "tan⁻¹", alpha: "D"),
         Key(main: "ln", shift: "eˣ", alpha: "X"), Key(main: "log", shift: "10ˣ", alpha: "Y"), Key(main: "√", shift: "∛", alpha: "M")],
        [Key(main: "x²", shift: "x³", alpha: nil), Key(main: "xʸ", shift: "ˣ√", alpha: nil), Key(main: "x⁻¹", shift: "|x|", alpha: nil),
         Key(main: "n!", shift: "nPr", alpha: nil), Key(main: "π", shift: "e", alpha: nil), Key(main: "%", shift: "nCr", alpha: nil)],
        [Key(main: "sinh", shift: "sinh⁻¹", alpha: nil), Key(main: "cosh", shift: "cosh⁻¹", alpha: nil), Key(main: "tanh", shift: "tanh⁻¹", alpha: nil),
         Key(main: "×10ˣ", shift: nil, alpha: nil), Key(main: "Ans", shift: nil, alpha: nil), Key(main: "Ran#", shift: nil, alpha: nil)],
    ]
    static let numKeys: [[Key]] = [
        [Key(main: "7", shift: nil, alpha: nil), Key(main: "8", shift: nil, alpha: nil), Key(main: "9", shift: nil, alpha: nil), Key(main: "DEL", shift: nil, alpha: nil, kind: .del), Key(main: "AC", shift: nil, alpha: nil, kind: .clear)],
        [Key(main: "4", shift: nil, alpha: nil), Key(main: "5", shift: nil, alpha: nil), Key(main: "6", shift: nil, alpha: nil), Key(main: "×", shift: nil, alpha: nil, kind: .op), Key(main: "÷", shift: nil, alpha: nil, kind: .op)],
        [Key(main: "1", shift: nil, alpha: nil), Key(main: "2", shift: nil, alpha: nil), Key(main: "3", shift: nil, alpha: nil), Key(main: "+", shift: nil, alpha: nil, kind: .op), Key(main: "−", shift: nil, alpha: nil, kind: .op)],
        [Key(main: "0", shift: nil, alpha: nil), Key(main: ".", shift: nil, alpha: nil), Key(main: "(", shift: nil, alpha: nil), Key(main: ")", shift: nil, alpha: nil), Key(main: "=", shift: nil, alpha: nil, kind: .equals)],
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "calculator"
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        layer.borderColor = UIColor(white: 1, alpha: 0.18).cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 18
        layer.shadowOffset = CGSize(width: 0, height: 8)
        blur.layer.cornerRadius = 22
        blur.layer.cornerCurve = .continuous
        blur.clipsToBounds = true
        addSubview(blur)
        overrideUserInterfaceStyle = .dark

        titleLabel.text = "Calculator"
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = UIColor(white: 1, alpha: 0.7)
        head.addSubview(titleLabel)
        let handle = UIView()
        handle.backgroundColor = UIColor(white: 1, alpha: 0.35)
        handle.layer.cornerRadius = 2.5
        handle.tag = 51
        head.addSubview(handle)
        minButton.setImage(UIImage(systemName: "minus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)), for: .normal)
        minButton.tintColor = .white
        minButton.accessibilityLabel = "Minimise calculator"
        minButton.accessibilityIdentifier = "calc-min"
        minButton.addAction(UIAction { [weak self] _ in self?.setMinimized(true) }, for: .touchUpInside)
        closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)), for: .normal)
        closeButton.tintColor = .white
        closeButton.accessibilityLabel = "Close calculator"
        closeButton.accessibilityIdentifier = "calc-close"
        closeButton.addAction(UIAction { [weak self] _ in self?.onClose() }, for: .touchUpInside)
        head.addSubview(minButton)
        head.addSubview(closeButton)
        blur.contentView.addSubview(head)
        head.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))

        // the screen: SHIFT / ALPHA / DEG lights, what you typed, the answer
        screen.backgroundColor = UIColor(red: 0.80, green: 0.86, blue: 0.78, alpha: 1)
        screen.layer.cornerRadius = 12
        flags.font = .systemFont(ofSize: 11, weight: .bold)
        flags.textColor = UIColor(white: 0.15, alpha: 0.8)
        exprLabel.font = .monospacedSystemFont(ofSize: 18, weight: .medium)
        exprLabel.textColor = UIColor(white: 0.1, alpha: 1)
        exprLabel.lineBreakMode = .byTruncatingHead
        exprLabel.accessibilityIdentifier = "calc-expr"
        resultLabel.font = .monospacedDigitSystemFont(ofSize: 34, weight: .semibold)
        resultLabel.textColor = UIColor(white: 0.05, alpha: 1)
        resultLabel.textAlignment = .right
        resultLabel.adjustsFontSizeToFitWidth = true
        resultLabel.minimumScaleFactor = 0.4
        resultLabel.accessibilityIdentifier = "calc-result"
        [flags, exprLabel, resultLabel].forEach { screen.addSubview($0) }
        blur.contentView.addSubview(screen)

        pages.isPagingEnabled = true
        pages.showsHorizontalScrollIndicator = false
        pages.delegate = self
        pages.accessibilityIdentifier = "calc-pages"
        pages.addSubview(funcGrid)
        pages.addSubview(numGrid)
        blur.contentView.addSubview(pages)
        dots.numberOfPages = 2
        dots.currentPage = 1
        dots.isUserInteractionEnabled = false
        blur.contentView.addSubview(dots)
        for row in CalculatorView.funcKeys { for k in row { funcGrid.addSubview(makeKey(k)) } }
        for row in CalculatorView.numKeys { for k in row { numGrid.addSubview(makeKey(k)) } }

        grip.tintColor = UIColor(white: 1, alpha: 0.5)
        grip.contentMode = .center
        grip.isUserInteractionEnabled = true
        grip.accessibilityLabel = "Resize calculator"
        grip.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(resize(_:))))
        blur.contentView.addSubview(grip)

        // folded: a pill with the answer; tap to open again, drag to move
        var pc = UIButton.Configuration.filled()
        pc.image = UIImage(systemName: "plus.forwardslash.minus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold))
        pc.imagePadding = 8
        pc.cornerStyle = .capsule
        pc.baseBackgroundColor = UIColor(white: 0.12, alpha: 0.92)
        pc.baseForegroundColor = .white
        pill.configuration = pc
        pill.accessibilityIdentifier = "calc-pill"
        pill.isHidden = true
        pill.addAction(UIAction { [weak self] _ in self?.setMinimized(false) }, for: .touchUpInside)
        pill.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
        addSubview(pill)
        refreshScreen()
        refreshKeys()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func makeKey(_ k: Key) -> UIButton {
        let b = UIButton(type: .custom)
        b.layer.cornerRadius = 10
        b.layer.cornerCurve = .continuous
        b.titleLabel?.numberOfLines = 2
        b.titleLabel?.textAlignment = .center
        b.accessibilityIdentifier = "calc-key-\(k.main)"
        b.addAction(UIAction { [weak self] _ in self?.press(k) }, for: .touchUpInside)
        b.addAction(UIAction { _ in UIView.animate(withDuration: 0.06) { b.transform = CGAffineTransform(scaleX: 0.94, y: 0.94) } }, for: .touchDown)
        b.addAction(UIAction { _ in UIView.animate(withDuration: 0.1) { b.transform = .identity } }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        keyButtons.append((b, k))
        return b
    }

    private func keyColor(_ k: Key) -> UIColor {
        switch k.kind {
        case .shift: return shift ? UIColor.systemOrange : UIColor(red: 0.55, green: 0.32, blue: 0.08, alpha: 1)
        case .alpha: return alphaOn ? UIColor.systemRed : UIColor(red: 0.5, green: 0.12, blue: 0.12, alpha: 1)
        case .equals: return UIColor.systemBlue
        case .del, .clear: return UIColor(red: 0.85, green: 0.35, blue: 0.25, alpha: 1)
        case .op: return UIColor(white: 0.36, alpha: 1)
        case .mode, .sto: return UIColor(white: 0.22, alpha: 1)
        case .input: return Double(k.main) != nil || k.main == "." ? UIColor(white: 0.30, alpha: 1) : UIColor(white: 0.18, alpha: 1)
        }
    }

    /// the labels: the job it does now big, its SHIFT / ALPHA jobs small above (lit when that one is on)
    private func refreshKeys() {
        // as big as the keys allow, in both directions (narrow keys made "SHIFT" break onto two lines)
        let keyH = max(28, funcGrid.bounds.height / CGFloat(max(1, CalculatorView.funcKeys.count)) - 6)
        let keyW = max(24, funcGrid.bounds.width / 6 - 6)
        let big = min(20, max(9, min(keyH * 0.36, keyW * 0.26)))
        for (b, k) in keyButtons {
            b.backgroundColor = keyColor(k)
            var main = k.main
            if k.kind == .mode { main = deg ? "DEG" : "RAD" }
            if k.kind == .sto && storing { main = "STO…" }
            let now: String = shift ? (k.shift ?? main) : alphaOn ? (k.alpha ?? main) : main
            let s = NSMutableAttributedString()
            if k.shift != nil || k.alpha != nil {
                let small = UIFont.systemFont(ofSize: max(8, big * 0.5), weight: .bold)
                if let sh = k.shift { s.append(NSAttributedString(string: sh, attributes: [.font: small, .foregroundColor: shift ? UIColor.systemOrange : UIColor(red: 1, green: 0.62, blue: 0.25, alpha: 0.75)])) }
                if let al = k.alpha { s.append(NSAttributedString(string: (k.shift != nil ? "  " : "") + al, attributes: [.font: small, .foregroundColor: alphaOn ? UIColor.systemRed : UIColor(red: 1, green: 0.4, blue: 0.4, alpha: 0.8)])) }
                s.append(NSAttributedString(string: "\n"))
            }
            s.append(NSAttributedString(string: now, attributes: [.font: UIFont.systemFont(ofSize: big, weight: .semibold), .foregroundColor: UIColor.white]))
            b.setAttributedTitle(s, for: .normal)
            b.accessibilityLabel = now
        }
    }

    private func refreshScreen() {
        var f: [String] = []
        if shift { f.append("S") }
        if alphaOn { f.append("A") }
        if storing { f.append("STO") }
        f.append(deg ? "D" : "R")
        flags.text = f.joined(separator: "  ")
        exprLabel.text = tokens.isEmpty ? " " : tokens.joined()
        pill.configuration?.title = resultLabel.text?.isEmpty == false ? resultLabel.text : "Calculator"
    }

    // ---- pressing keys

    func press(_ k: Key) {
        switch k.kind {
        case .shift: shift.toggle(); alphaOn = false
        case .alpha: alphaOn.toggle(); shift = false
        case .mode: deg.toggle()
        case .sto: storing.toggle(); alphaOn = storing; shift = false
        case .del:
            if justEvaluated { justEvaluated = false } else if !tokens.isEmpty { tokens.removeLast() }
        case .clear: tokens = []; resultLabel.text = "0"; justEvaluated = false
        case .equals: evaluate()
        case .op, .input:
            let label = shift ? (k.shift ?? k.main) : alphaOn ? (k.alpha ?? k.main) : k.main
            if storing, ["A", "B", "D", "X", "Y", "M"].contains(label) {
                vars[label] = ans
                resultLabel.text = "\(label) = " + CalcEval.format(ans)
                storing = false; alphaOn = false; shift = false
                refreshScreen(); refreshKeys()
                return
            }
            if justEvaluated {
                // after =, an operator carries on from the answer; anything else starts afresh
                tokens = CalculatorView.continues(label) ? ["Ans"] : []
                justEvaluated = false
            }
            tokens.append(CalculatorView.insertion(label))
            shift = false; alphaOn = false
            liveResult()
        }
        refreshScreen()
        refreshKeys()
    }

    static func continues(_ label: String) -> Bool { ["+", "−", "×", "÷", "x²", "x³", "xʸ", "x⁻¹", "n!", "%", "nPr", "nCr", "ˣ√", "×10ˣ"].contains(label) }

    /// what a key types into the sum
    static func insertion(_ label: String) -> String {
        switch label {
        case "sin", "cos", "tan", "ln", "log", "sinh", "cosh", "tanh", "sin⁻¹", "cos⁻¹", "tan⁻¹", "sinh⁻¹", "cosh⁻¹", "tanh⁻¹": return label + "("
        case "√": return "√("
        case "∛": return "∛("
        case "|x|": return "Abs("
        case "eˣ": return "e^("
        case "10ˣ": return "10^("
        case "x²": return "²"
        case "x³": return "³"
        case "xʸ": return "^("
        case "ˣ√": return "ˣ√("
        case "x⁻¹": return "⁻¹"
        case "n!": return "!"
        case "nPr": return "P"
        case "nCr": return "C"
        case "×10ˣ": return "ᴇ"
        case "Ran#": return String(format: "%.3f", Double.random(in: 0..<1))
        default: return label
        }
    }

    /// the answer so far, small, while you type (no error shown until =)
    private func liveResult() {
        var e = CalcEval(tokens.joined(), deg: deg, ans: ans, vars: vars)
        if let v = try? e.run(), v.isFinite { resultLabel.text = CalcEval.format(v) }
    }

    private func evaluate() {
        guard !tokens.isEmpty else { return }
        do {
            var e = CalcEval(tokens.joined(), deg: deg, ans: ans, vars: vars)
            let v = try e.run()
            guard v.isFinite else { throw CalcEval.Err.math }
            ans = v
            resultLabel.text = CalcEval.format(v)
            justEvaluated = true
        } catch CalcEval.Err.syntax {
            resultLabel.text = "Syntax ERROR"
        } catch {
            resultLabel.text = "Math ERROR"
        }
    }

    // ---- folding, moving, resizing

    func setMinimized(_ on: Bool) {
        minimized = on
        let c = center
        if on {
            fullSize = bounds.size
            pill.isHidden = false
            blur.isHidden = true
            refreshScreen()
            let w = min(240, max(120, (pill.intrinsicContentSize.width) + 8))
            bounds = CGRect(x: 0, y: 0, width: w, height: 44)
            layer.cornerRadius = 22
        } else {
            pill.isHidden = true
            blur.isHidden = false
            bounds = CGRect(origin: .zero, size: fullSize)
        }
        center = c
        keepInside()
        UserDefaults.standard.set(on, forKey: "orbit-calc-min")
        setNeedsLayout()
    }

    @objc private func drag(_ g: UIPanGestureRecognizer) {
        guard let sv = superview else { return }
        let d = g.translation(in: sv)
        center = CGPoint(x: center.x + d.x, y: center.y + d.y)
        g.setTranslation(.zero, in: sv)
        if g.state == .ended || g.state == .cancelled { keepInside(); save() }
    }

    @objc private func resize(_ g: UIPanGestureRecognizer) {
        guard let sv = superview else { return }
        let d = g.translation(in: sv)
        let maxW = sv.bounds.width - frame.minX - 8, maxH = sv.bounds.height - frame.minY - 8
        let w = min(maxW, max(250, frame.width + d.x)), h = min(maxH, max(340, frame.height + d.y))
        frame = CGRect(x: frame.minX, y: frame.minY, width: w, height: h)
        g.setTranslation(.zero, in: sv)
        if g.state == .ended || g.state == .cancelled { save() }
    }

    func keepInside() {
        guard let sv = superview else { return }
        let b = sv.bounds.inset(by: sv.safeAreaInsets).insetBy(dx: 6, dy: 6)
        var f = frame
        if f.width > b.width { f.size.width = max(250, b.width) }
        if f.height > b.height && !minimized { f.size.height = max(340, b.height) }
        f.origin.x = min(max(f.minX, b.minX), b.maxX - f.width)
        f.origin.y = min(max(f.minY, b.minY), b.maxY - f.height)
        frame = f
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(NSCoder.string(for: minimized ? CGRect(origin: CGPoint(x: frame.minX, y: frame.minY), size: fullSize) : frame), forKey: "orbit-calc-frame")
    }

    static func savedFrame() -> CGRect? {
        guard let s = UserDefaults.standard.string(forKey: "orbit-calc-frame") else { return nil }
        let r = NSCoder.cgRect(for: s)
        return r.width > 100 ? r : nil
    }

    private var lastPagesW: CGFloat = 0
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 22).cgPath
        pill.frame = bounds
        blur.frame = bounds
        guard !minimized else { return }
        let w = bounds.width, h = bounds.height
        head.frame = CGRect(x: 0, y: 0, width: w, height: 38)
        head.viewWithTag(51)?.frame = CGRect(x: w / 2 - 18, y: 6, width: 36, height: 5)
        titleLabel.frame = CGRect(x: 16, y: 12, width: w - 100, height: 22)
        minButton.frame = CGRect(x: w - 80, y: 6, width: 36, height: 30)
        closeButton.frame = CGRect(x: w - 42, y: 6, width: 36, height: 30)
        let sh = min(120, max(84, h * 0.2))
        screen.frame = CGRect(x: 12, y: 40, width: w - 24, height: sh)
        flags.frame = CGRect(x: 10, y: 6, width: screen.bounds.width - 20, height: 14)
        exprLabel.frame = CGRect(x: 10, y: 20, width: screen.bounds.width - 20, height: 26)
        resultLabel.frame = CGRect(x: 10, y: 46, width: screen.bounds.width - 20, height: sh - 52)
        // room for both key pages side by side, or one above the other (tall and narrow)? then no swiping;
        // otherwise two pages you swipe
        let wide = w >= 560
        let tall = !wide && h >= 620
        let top = screen.frame.maxY + 10
        let bottom: CGFloat = wide || tall ? 22 : 30
        pages.frame = CGRect(x: 12, y: top, width: w - 24, height: h - top - bottom)
        let pw = pages.bounds.width, ph = pages.bounds.height
        dots.isHidden = wide || tall
        dots.frame = CGRect(x: 0, y: h - 30, width: w, height: 22)
        grip.frame = CGRect(x: w - 26, y: h - 26, width: 24, height: 24)
        if wide {
            let fw = (pw - 10) * 6 / 11
            funcGrid.frame = CGRect(x: 0, y: 0, width: fw, height: ph)
            numGrid.frame = CGRect(x: fw + 10, y: 0, width: pw - fw - 10, height: ph)
            pages.contentSize = CGSize(width: pw, height: ph)
            pages.isScrollEnabled = false
            pages.contentOffset = .zero
        } else if tall {
            let fr = CGFloat(CalculatorView.funcKeys.count), nr = CGFloat(CalculatorView.numKeys.count)
            let fh = (ph - 10) * fr / (fr + nr)
            funcGrid.frame = CGRect(x: 0, y: 0, width: pw, height: fh)
            numGrid.frame = CGRect(x: 0, y: fh + 10, width: pw, height: ph - fh - 10)
            pages.contentSize = CGSize(width: pw, height: ph)
            pages.isScrollEnabled = false
            pages.contentOffset = .zero
        } else {
            funcGrid.frame = CGRect(x: 0, y: 0, width: pw, height: ph)
            numGrid.frame = CGRect(x: pw, y: 0, width: pw, height: ph)
            pages.contentSize = CGSize(width: pw * 2, height: ph)
            pages.isScrollEnabled = true
            // stay on the page you were on (numbers first)
            if abs(lastPagesW - pw) > 1 { pages.contentOffset = CGPoint(x: CGFloat(dots.currentPage) * pw, y: 0) }
        }
        lastPagesW = pw
        layoutGrid(funcGrid, rows: CalculatorView.funcKeys.count, cols: 6)
        layoutGrid(numGrid, rows: CalculatorView.numKeys.count, cols: 5)
        refreshKeys()
    }

    private func layoutGrid(_ g: UIView, rows: Int, cols: Int) {
        let gap: CGFloat = 6
        let kw = (g.bounds.width - gap * CGFloat(cols - 1)) / CGFloat(cols)
        let kh = (g.bounds.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
        for (i, v) in g.subviews.enumerated() {
            let r = i / cols, c = i % cols
            v.frame = CGRect(x: CGFloat(c) * (kw + gap), y: CGFloat(r) * (kh + gap), width: kw, height: kh)
        }
    }

    func scrollViewDidScroll(_ s: UIScrollView) {
        guard s.bounds.width > 0, s.isScrollEnabled else { return }
        dots.currentPage = Int((s.contentOffset.x / s.bounds.width).rounded())
    }
}

/// works out a sum the way a scientific calculator reads it: × before +, powers right to left, 2π and 3(4) multiply,
/// sin / cos / tan in degrees or radians, n!, nPr, nCr, ×10ˣ, Ans and the stored letters
struct CalcEval {
    enum Err: Error { case syntax, math }
    private let s: [Character]
    private var i = 0
    let deg: Bool
    let ans: Double
    let vars: [String: Double]

    init(_ text: String, deg: Bool, ans: Double, vars: [String: Double]) {
        s = Array(text)
        self.deg = deg
        self.ans = ans
        self.vars = vars
    }

    /// 0–9 only (² and ³ count as numbers to Swift, but here they're powers)
    static func digit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

    mutating func run() throws -> Double {
        let v = try expr()
        // a missing ")" at the end is fine (like a real calculator); anything else left over isn't
        while i < s.count, s[i] == ")" { i += 1 }
        if i < s.count { throw Err.syntax }
        return v
    }

    private func peek(_ str: String) -> Bool {
        let a = Array(str)
        guard i + a.count <= s.count else { return false }
        return Array(s[i..<(i + a.count)]) == a
    }

    private mutating func eat(_ str: String) -> Bool {
        if peek(str) { i += str.count; return true }
        return false
    }

    private mutating func expr() throws -> Double {
        var v = try term()
        while i < s.count {
            if eat("+") { v += try term() } else if eat("−") || eat("-") { v -= try term() } else { break }
        }
        return v
    }

    private static let funcs = ["sin⁻¹", "cos⁻¹", "tan⁻¹", "sinh⁻¹", "cosh⁻¹", "tanh⁻¹", "sinh", "cosh", "tanh", "sin", "cos", "tan", "ln", "log", "√", "∛", "Abs"]

    /// does a value start here (for 2π, 3(4), 2sin(30): multiplying without a ×)
    private func startsValue() -> Bool {
        guard i < s.count else { return false }
        let c = s[i]
        if CalcEval.digit(c) || c == "." || c == "(" || c == "π" || c == "e" { return true }
        if ["A", "B", "D", "X", "Y", "M"].contains(String(c)) { return true }
        if peek("Ans") { return true }
        return CalcEval.funcs.contains { peek($0 + "(") }
    }

    private mutating func term() throws -> Double {
        var v = try unary()
        while i < s.count {
            if eat("×") { v *= try unary() }
            else if eat("÷") {
                let d = try unary()
                if d == 0 { throw Err.math }
                v /= d
            }
            else if eat("P") { v = try CalcEval.perm(v, try unary()) }
            else if eat("C") { v = try CalcEval.comb(v, try unary()) }
            else if startsValue() { v *= try power() }
            else { break }
        }
        return v
    }

    private mutating func unary() throws -> Double {
        if eat("−") || eat("-") { return -(try unary()) }
        if eat("+") { return try unary() }
        return try power()
    }

    private mutating func power() throws -> Double {
        let base = try postfix()
        if eat("^") {
            let e = try unary()
            let r = pow(base, e)
            if r.isNaN { throw Err.math }
            return r
        }
        if eat("ˣ√") {
            // x ˣ√ y: the x-th root of y
            let y = try unary()
            if base == 0 { throw Err.math }
            if y < 0, base.truncatingRemainder(dividingBy: 2) == 1 || base.truncatingRemainder(dividingBy: 2) == -1 { return -pow(-y, 1 / base) }
            let r = pow(y, 1 / base)
            if r.isNaN { throw Err.math }
            return r
        }
        return base
    }

    private mutating func postfix() throws -> Double {
        var v = try primary()
        while i < s.count {
            if eat("²") { v = v * v }
            else if eat("³") { v = v * v * v }
            else if eat("⁻¹") { if v == 0 { throw Err.math }; v = 1 / v }
            else if eat("!") { v = try CalcEval.fact(v) }
            else if eat("%") { v /= 100 }
            else { break }
        }
        return v
    }

    private mutating func number() throws -> Double {
        let start = i
        while i < s.count, CalcEval.digit(s[i]) || s[i] == "." { i += 1 }
        guard let v = Double(String(s[start..<i])) else { throw Err.syntax }
        if eat("ᴇ") {
            var neg = false
            if eat("−") || eat("-") { neg = true }
            let es = i
            while i < s.count, CalcEval.digit(s[i]) { i += 1 }
            guard let e = Double(String(s[es..<i])) else { throw Err.syntax }
            return v * pow(10, neg ? -e : e)
        }
        return v
    }

    private mutating func primary() throws -> Double {
        guard i < s.count else { throw Err.syntax }
        let c = s[i]
        if CalcEval.digit(c) || c == "." { return try number() }
        if eat("(") {
            let v = try expr()
            _ = eat(")")
            return v
        }
        if eat("π") { return .pi }
        if eat("Ans") { return ans }
        if eat("e") { return M_E }
        for name in ["A", "B", "D", "X", "Y", "M"] { if eat(name) { return vars[name] ?? 0 } }
        for f in CalcEval.funcs where peek(f + "(") {
            i += f.count + 1
            let x = try expr()
            _ = eat(")")
            return try apply(f, x)
        }
        throw Err.syntax
    }

    private func apply(_ f: String, _ x: Double) throws -> Double {
        let toRad = deg ? Double.pi / 180 : 1
        var r: Double
        switch f {
        case "sin": r = sin(x * toRad)
        case "cos": r = cos(x * toRad)
        case "tan":
            // tan 90° has no answer
            if deg, (x - 90).truncatingRemainder(dividingBy: 180) == 0 { throw Err.math }
            r = tan(x * toRad)
        case "sin⁻¹": if abs(x) > 1 { throw Err.math }; r = asin(x) / toRad
        case "cos⁻¹": if abs(x) > 1 { throw Err.math }; r = acos(x) / toRad
        case "tan⁻¹": r = atan(x) / toRad
        case "sinh": r = sinh(x)
        case "cosh": r = cosh(x)
        case "tanh": r = tanh(x)
        case "sinh⁻¹": r = asinh(x)
        case "cosh⁻¹": if x < 1 { throw Err.math }; r = acosh(x)
        case "tanh⁻¹": if abs(x) >= 1 { throw Err.math }; r = atanh(x)
        case "ln": if x <= 0 { throw Err.math }; r = log(x)
        case "log": if x <= 0 { throw Err.math }; r = log10(x)
        case "√": if x < 0 { throw Err.math }; r = sqrt(x)
        case "∛": r = cbrt(x)
        case "Abs": r = abs(x)
        default: throw Err.syntax
        }
        // sin 180° is 0, not 1.2e-16
        if abs(r) < 1e-12 { r = 0 }
        return r
    }

    static func fact(_ n: Double) throws -> Double {
        if n < 0 || n > 170 { throw Err.math }
        if n == n.rounded() {
            var r = 1.0
            var k = 2.0
            while k <= n { r *= k; k += 1 }
            return r
        }
        return tgamma(n + 1)
    }

    static func perm(_ n: Double, _ r: Double) throws -> Double {
        guard n == n.rounded(), r == r.rounded(), n >= 0, r >= 0, r <= n else { throw Err.math }
        var v = 1.0
        var k = n - r + 1
        while k <= n { v *= k; k += 1 }
        return v
    }

    static func comb(_ n: Double, _ r: Double) throws -> Double {
        let p = try perm(n, r)
        return p / (try fact(r))
    }

    /// 12, 0.5, 3.141592654, 1.5×10¹² — up to 10 significant figures, like a calculator's screen
    static func format(_ v: Double) -> String {
        if v == 0 { return "0" }
        let a = abs(v)
        if a >= 1e-9 && a < 1e10 {
            var t = String(format: "%.10g", v)
            if t.contains("e") { t = String(format: "%.9f", v) }
            if t.contains(".") { while t.hasSuffix("0") { t.removeLast() }; if t.hasSuffix(".") { t.removeLast() } }
            return t
        }
        let e = Int(floor(log10(a)))
        var m = String(format: "%.9g", v / pow(10, Double(e)))
        if m.contains(".") { while m.hasSuffix("0") { m.removeLast() }; if m.hasSuffix(".") { m.removeLast() } }
        let sup: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "-": "⁻"]
        return m + "×10" + String(String(e).compactMap { sup[$0] })
    }
}

extension EditorViewController {
    /// ⋯ → Calculator: opens (or brings back) the floating calculator
    @objc func toggleCalculator() {
        if let c = view.subviews.first(where: { $0 is CalculatorView }) as? CalculatorView {
            if c.minimized { c.setMinimized(false) } else { c.onClose() }
            return
        }
        let c = CalculatorView()
        let start = CalculatorView.savedFrame() ?? CGRect(x: view.bounds.width - 372, y: chromeTop + 70, width: 340, height: 520)
        c.frame = start
        c.onClose = { [weak c] in
            UIView.animate(withDuration: 0.15, animations: { c?.alpha = 0; c?.transform = CGAffineTransform(scaleX: 0.92, y: 0.92) }) { _ in c?.removeFromSuperview() }
        }
        view.addSubview(c)
        c.keepInside()
        c.alpha = 0
        c.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        UIView.animate(withDuration: 0.18) { c.alpha = 1; c.transform = .identity }
    }
}
