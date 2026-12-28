import UIKit

/// The 12 calculator modes (MENU)
enum CalcMode: Int, CaseIterable {
    case calculate, complex, baseN, matrix, vector, statistics, distribution, spreadsheet, table, equation, inequality, ratio, pharmacy
    var title: String {
        ["Calculate", "Complex", "Base-N", "Matrix", "Vector", "Statistics", "Distribution", "Spreadsheet", "Table", "Equation/Func", "Inequality", "Ratio", "Pharmacy"][rawValue]
    }
    var icon: String {
        ["function", "i.circle", "number", "square.grid.3x3", "arrow.up.right", "chart.bar", "chart.xyaxis.line", "tablecells", "list.number", "equal.square", "lessthan.square", "divide.square", "pills"][rawValue]
    }
    var key: String { ["1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D"][rawValue] }
    /// modes that work in a grid (data, coefficients, cells) rather than one sum
    var isForm: Bool { [.statistics, .distribution, .spreadsheet, .table, .equation, .inequality, .ratio, .pharmacy].contains(self) }
}

/// A scientific calculator that floats over the notebook (⋯ → Calculator): drag it by its top, resize it from the
/// corner, fold it to a pill. SHIFT and ALPHA give every key a second and third job (orange and red labels);
/// MENU has 12 modes, SETUP the display settings, OPTN each mode's extra functions. Answers and working can be
/// put straight onto the page.
final class CalculatorView: UIView, UIScrollViewDelegate {
    // ---- sum being typed
    var tokens: [String] = []
    var cursor = 0
    var setup = CalcSetup.saved { didSet { CalcSetup.saved = setup; env.setup = setup } }
    var env = CalcEnv()
    var mode: CalcMode = CalcMode(rawValue: UserDefaults.standard.integer(forKey: "orbit-calc-mode")) ?? .calculate {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "orbit-calc-mode") }
    }
    var shift = false
    var alphaOn = false
    var hyp = false
    var storing = false
    var justEvaluated = false
    var result: CVal?
    var resultExact = true
    var engShift: Int?
    var showDMS = false
    var showFact = false
    var resultNote: String?           // a line under the answer (SOLVE's L−R, Pol's θ …)
    var hint: String?                 // what a template wants (∫( f(X), a, b ))
    var errorText: String?
    var history: [(String, String)] = CalculatorView.savedHistory
    var historyAt: Int?
    // CALC / SOLVE asking for values
    var prompt: (name: String, rest: [String], solve: Bool)?
    var promptTokens: [String] = []
    var calcExpr: [String] = []
    // Base-N
    var base = 0
    var baseAns: Int32 = 0
    // grid modes
    let form = CalcFormState.shared
    var formBuffer: [String] = []
    var editingStore: String?         // MatA / VctB being filled in (Matrix, Vector modes)
    private(set) var minimized = false

    var onClose: () -> Void = {}
    var onInsertText: (String) -> Void = { _ in }
    var onInsertImage: (UIImage) -> Void = { _ in }
    weak var host: UIViewController?

    // ---- views
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterialDark))
    private let head = UIView()
    let titleLabel = UILabel()
    private let toPage = UIButton(type: .system)
    private let minButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    let screen = UIView()
    let flags = UILabel()
    let exprLabel = UILabel()
    let resultLabel = UILabel()
    let noteLabel = UILabel()
    let formView = CalcFormView()
    private let pages = UIScrollView()
    private let dots = UIPageControl()
    private let funcGrid = UIView()
    private let numGrid = UIView()
    private let menuView = UIView()
    private let grip = UIImageView(image: UIImage(systemName: "arrow.up.left.and.arrow.down.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
    private let pill = UIButton(type: .system)
    private var keyButtons: [(UIButton, Key)] = []
    private var fullSize = CGSize(width: 360, height: 560)
    private var builtKeysFor: Bool?

    /// a key: what it does, with SHIFT (orange) and with ALPHA (red), like the small labels above real keys
    struct Key {
        let main: String
        let shift: String?
        let alpha: String?
        var kind: Kind = .input
        enum Kind { case input, shift, alpha, del, clear, equals, op, nav }
        init(_ main: String, _ shift: String? = nil, _ alpha: String? = nil, _ kind: Kind = .input) {
            self.main = main; self.shift = shift; self.alpha = alpha; self.kind = kind
        }
        init(main: String, shift: String?, alpha: String?, kind: Kind = .input) { self.init(main, shift, alpha, kind) }
    }

    static let funcKeys: [[Key]] = [
        [Key("SHIFT", nil, nil, .shift), Key("ALPHA", nil, nil, .alpha), Key("◀", nil, nil, .nav), Key("▶", nil, nil, .nav), Key("MENU", "SETUP", nil, .nav), Key("OPTN", nil, nil, .nav)],
        [Key("CALC", "SOLVE", "="), Key("∫", "d/dx"), Key("x⁻¹", "x!"), Key("log□", "Σ"), Key("□/□", "□□/□"), Key("√", "∛")],
        [Key("x²", "x³"), Key("xʸ", "ˣ√"), Key("log", "10ˣ"), Key("ln", "eˣ"), Key("(−)", "∠", "A"), Key("°′″", "FACT", "B")],
        [Key("hyp", "Abs", "C"), Key("sin", "sin⁻¹", "D"), Key("cos", "cos⁻¹", "E"), Key("tan", "tan⁻¹", "F"), Key("STO", "RCL"), Key("ENG", "←", "i")],
        [Key("(", "%"), Key(")", ",", "X"), Key("S⇔D", "a b/c", "Y"), Key("M+", "M−", "M"), Key("▲", nil, nil, .nav), Key("▼", nil, nil, .nav)],
    ]
    static let baseKeys: [[Key]] = [
        [Key("SHIFT", nil, nil, .shift), Key("ALPHA", nil, nil, .alpha), Key("◀", nil, nil, .nav), Key("▶", nil, nil, .nav), Key("MENU", "SETUP", nil, .nav), Key("OPTN", nil, nil, .nav)],
        [Key("DEC"), Key("HEX"), Key("BIN"), Key("OCT"), Key("("), Key(")")],
        [Key("A"), Key("B"), Key("C"), Key("D"), Key("E"), Key("F")],
        [Key("and"), Key("or"), Key("xor"), Key("xnor"), Key("Not"), Key("Neg")],
        [Key("STO", "RCL"), Key("Ans"), Key("(−)"), Key("▲", nil, nil, .nav), Key("▼", nil, nil, .nav), Key("AC", nil, nil, .clear)],
    ]
    static let numKeys: [[Key]] = [
        [Key("7", "CONST"), Key("8", "CONV"), Key("9", "RESET"), Key("DEL", "INS", nil, .del), Key("AC", nil, nil, .clear)],
        [Key("4", "MATRIX"), Key("5", "VECTOR"), Key("6", "STAT"), Key("×", "nPr", nil, .op), Key("÷", "nCr", nil, .op)],
        [Key("1", "DIST"), Key("2", "CMPLX"), Key("3", "TABLE"), Key("+", "Pol", nil, .op), Key("−", "Rec", nil, .op)],
        [Key("0", "Rnd"), Key(".", "Ran#", "RanInt"), Key("×10ˣ", "π", "e"), Key("Ans", "DRG▸"), Key("=", nil, nil, .equals)],
    ]
    var currentFuncKeys: [[Key]] { mode == .baseN ? CalculatorView.baseKeys : CalculatorView.funcKeys }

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
        env.setup = setup
        env.vars = CalculatorView.savedVars
        env.complexMode = mode == .complex
        form.ensureSelection(mode)

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = UIColor(white: 1, alpha: 0.7)
        head.addSubview(titleLabel)
        let handle = UIView()
        handle.backgroundColor = UIColor(white: 1, alpha: 0.35)
        handle.layer.cornerRadius = 2.5
        handle.tag = 51
        head.addSubview(handle)
        for (b, img, label) in [(toPage, "square.and.arrow.down.on.square", "Put on page"), (minButton, "minus", "Minimise calculator"), (closeButton, "xmark", "Close calculator")] {
            b.setImage(UIImage(systemName: img, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)), for: .normal)
            b.tintColor = .white
            b.accessibilityLabel = label
            head.addSubview(b)
        }
        minButton.accessibilityIdentifier = "calc-min"
        closeButton.accessibilityIdentifier = "calc-close"
        toPage.accessibilityIdentifier = "calc-to-page"
        toPage.showsMenuAsPrimaryAction = true
        toPage.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in done(self?.toPageActions() ?? []) }])
        minButton.addAction(UIAction { [weak self] _ in self?.setMinimized(true) }, for: .touchUpInside)
        closeButton.addAction(UIAction { [weak self] _ in self?.onClose() }, for: .touchUpInside)
        blur.contentView.addSubview(head)
        head.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))

        // the screen: lights, the sum, the answer
        screen.backgroundColor = UIColor(red: 0.913, green: 0.918, blue: 0.875, alpha: 1)
        screen.layer.cornerRadius = 12
        screen.clipsToBounds = true
        flags.font = .systemFont(ofSize: 10.5, weight: .bold)
        flags.textColor = UIColor(white: 0.15, alpha: 0.75)
        exprLabel.font = .monospacedSystemFont(ofSize: 18, weight: .medium)
        exprLabel.textColor = UIColor(white: 0.1, alpha: 1)
        exprLabel.numberOfLines = 2
        exprLabel.lineBreakMode = .byTruncatingHead
        exprLabel.accessibilityIdentifier = "calc-expr"
        resultLabel.font = .monospacedDigitSystemFont(ofSize: 30, weight: .semibold)
        resultLabel.textColor = UIColor(white: 0.05, alpha: 1)
        resultLabel.textAlignment = .right
        resultLabel.adjustsFontSizeToFitWidth = true
        resultLabel.minimumScaleFactor = 0.35
        resultLabel.numberOfLines = 0
        resultLabel.accessibilityIdentifier = "calc-result"
        noteLabel.font = .systemFont(ofSize: 11, weight: .medium)
        noteLabel.textColor = UIColor(white: 0.2, alpha: 0.8)
        noteLabel.textAlignment = .right
        [flags, exprLabel, resultLabel, noteLabel, formView].forEach { screen.addSubview($0) }
        formView.host = self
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
        buildKeys()

        grip.tintColor = UIColor(white: 1, alpha: 0.5)
        grip.contentMode = .center
        grip.isUserInteractionEnabled = true
        grip.accessibilityLabel = "Resize calculator"
        grip.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(resize(_:))))
        blur.contentView.addSubview(grip)

        menuView.isHidden = true
        menuView.backgroundColor = UIColor(white: 0.08, alpha: 0.97)
        menuView.layer.cornerRadius = 14
        blur.contentView.addSubview(menuView)
        buildMenu()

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
        refreshAll()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: keys

    private func buildKeys() {
        let isBase = mode == .baseN
        guard builtKeysFor != isBase else { return }
        builtKeysFor = isBase
        funcGrid.subviews.forEach { $0.removeFromSuperview() }
        numGrid.subviews.forEach { $0.removeFromSuperview() }
        keyButtons = []
        for row in currentFuncKeys { for k in row { funcGrid.addSubview(makeKey(k)) } }
        for row in CalculatorView.numKeys { for k in row { numGrid.addSubview(makeKey(k)) } }
        setNeedsLayout()
    }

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
        case .equals: return UIColor(red: 0.184, green: 0.435, blue: 0.839, alpha: 1)
        case .del, .clear: return UIColor(red: 0.76, green: 0.25, blue: 0.05, alpha: 1)
        case .op: return UIColor(white: 0.36, alpha: 1)
        case .nav: return k.main == "MENU" ? UIColor(red: 0.941, green: 0.925, blue: 0.894, alpha: 1) : UIColor(white: 0.22, alpha: 1)
        case .input:
            if k.main == "hyp" && hyp { return UIColor(white: 0.45, alpha: 1) }
            if mode == .baseN, CalcBase.names.firstIndex(of: k.main) == base { return UIColor(red: 0.941, green: 0.925, blue: 0.894, alpha: 1) }
            return Double(k.main) != nil || k.main == "." ? UIColor(white: 0.30, alpha: 1) : UIColor(white: 0.18, alpha: 1)
        }
    }

    /// what a key does right now (SHIFT / ALPHA / mode)
    func label(_ k: Key) -> String {
        if hyp, ["sin", "cos", "tan"].contains(k.main), !alphaOn { return k.main + (shift ? "h⁻¹" : "h") }
        if shift, let s = k.shift { return s }
        if alphaOn, let a = k.alpha { return a }
        if mode == .complex, k.main == "ENG" { return "i" }
        return k.main
    }

    private func refreshKeys() {
        let rows = CGFloat(max(1, currentFuncKeys.count))
        let keyH = max(26, funcGrid.bounds.height / rows - 6)
        let keyW = max(24, funcGrid.bounds.width / 6 - 6)
        let big = min(19, max(9, min(keyH * 0.36, keyW * 0.27)))
        for (b, k) in keyButtons {
            b.backgroundColor = keyColor(k)
            let now = label(k)
            let ink: UIColor = k.kind == .nav && k.main == "MENU" ? UIColor(red: 0.184, green: 0.243, blue: 0.322, alpha: 1) : .white
            let s = NSMutableAttributedString()
            if k.shift != nil || k.alpha != nil {
                let small = UIFont.systemFont(ofSize: max(7.5, big * 0.48), weight: .bold)
                if let sh = k.shift { s.append(NSAttributedString(string: sh, attributes: [.font: small, .foregroundColor: shift ? UIColor.systemOrange : UIColor(red: 1, green: 0.62, blue: 0.25, alpha: 0.75)])) }
                if let al = k.alpha { s.append(NSAttributedString(string: (k.shift != nil ? "  " : "") + al, attributes: [.font: small, .foregroundColor: alphaOn ? UIColor.systemRed : UIColor(red: 1, green: 0.4, blue: 0.4, alpha: 0.8)])) }
                s.append(NSAttributedString(string: "\n"))
            }
            s.append(NSAttributedString(string: now, attributes: [.font: UIFont.systemFont(ofSize: now.count > 4 ? big * 0.8 : big, weight: .semibold), .foregroundColor: ink]))
            b.setAttributedTitle(s, for: .normal)
            b.accessibilityLabel = now
        }
    }

    // MARK: the screen

    func refreshAll() {
        buildKeys()
        refreshScreen()
        refreshKeys()
    }

    /// the sum with a caret where you're typing
    func shownExpr(_ t: [String], caret: Int?) -> String {
        var parts = t.map { $0.replacingOccurrences(of: String(CalcParser.wj), with: "") }
        if let c = caret { parts.insert("│", at: max(0, min(parts.count, c))) }
        return parts.joined()
    }

    func refreshScreen() {
        titleLabel.text = mode == .baseN ? "Base-N · \(CalcBase.names[base])" : editingStore.map { "\(mode.title) · \($0)" } ?? mode.title
        var f: [String] = []
        if shift { f.append("S") }
        if alphaOn { f.append("A") }
        if hyp { f.append("hyp") }
        if storing { f.append("STO") }
        f.append(["D", "R", "G"][setup.angle])
        if mode != .baseN { f.append(setup.exact ? "Math" : "Decimal") }
        if let fx = setup.fix { f.append("FIX\(fx)") }
        if let sc = setup.sci { f.append("SCI\(sc)") }
        flags.text = f.joined(separator: "  ")
        let formMode = mode.isForm || editingStore != nil
        formView.isHidden = !formMode
        exprLabel.isHidden = formMode
        resultLabel.isHidden = formMode
        noteLabel.isHidden = formMode
        if formMode {
            formView.render()
            pill.configuration?.title = mode.title
            return
        }
        if let p = prompt {
            exprLabel.text = p.solve ? "Solve for \(p.name)\n\(p.name)? " + shownExpr(promptTokens, caret: promptTokens.count) : "\(p.name)? " + shownExpr(promptTokens, caret: promptTokens.count)
        } else {
            exprLabel.text = tokens.isEmpty ? "│" : shownExpr(tokens, caret: justEvaluated ? nil : cursor)
        }
        noteLabel.text = resultNote
        if let e = errorText {
            resultLabel.text = e
            resultLabel.textColor = UIColor(red: 0.6, green: 0.1, blue: 0.05, alpha: 1)
        } else if let h = hint, !justEvaluated {
            resultLabel.text = h
            resultLabel.textColor = UIColor(white: 0.35, alpha: 1)
        } else {
            resultLabel.textColor = UIColor(white: 0.05, alpha: 1)
            resultLabel.text = shownResult() ?? "0"
        }
        pill.configuration?.title = resultLabel.text?.isEmpty == false && errorText == nil ? resultLabel.text : "Calculator"
    }

    /// the answer as the screen shows it (exact / decimal, ENG, °′″, FACT)
    func shownResult() -> String? {
        if mode == .baseN { return result == nil && tokens.isEmpty ? "0" : CalcBase.show(baseAns, base: base) }
        guard let r = result else { return nil }
        if case .s(let c) = r, c.isReal {
            if showFact, let f = CalcMath.factor(c.re) { return f }
            if showDMS { return CalcFormat.dms(c.re) }
            if let e = engShift { return CalcFormat.eng(c.re, shift: e, symbols: setup.engSymbol) }
        }
        return CalcFormat.show(r, setup, exact: setup.exact && resultExact)
    }

    // MARK: pressing keys

    func press(_ k: Key) {
        let l = label(k)
        let wasShift = shift, wasAlpha = alphaOn
        shift = false
        alphaOn = false
        defer { refreshScreen(); refreshKeys() }
        switch k.kind {
        case .shift: shift = !wasShift; return
        case .alpha: alphaOn = !wasAlpha; return
        default: break
        }
        if mode.isForm || editingStore != nil { formKey(l, k); return }
        if mode == .baseN { baseKey(l, k); return }
        // giving values to CALC / SOLVE
        if prompt != nil {
            switch l {
            case "=": answerPrompt()
            case "AC": prompt = nil; promptTokens = []
            case "DEL": if !promptTokens.isEmpty { promptTokens.removeLast() }
            default: if let t = insertion(l) { promptTokens.append(t) }
            }
            return
        }
        switch l {
        case "MENU": showMenu(true)
        case "SETUP": openSetup()
        case "OPTN": openOptions()
        case "◀": if justEvaluated { justEvaluated = false; cursor = tokens.count } else { cursor = max(0, cursor - 1) }
        case "▶": if justEvaluated { justEvaluated = false; cursor = 0 } else { cursor = min(tokens.count, cursor + 1) }
        case "▲", "▼": browseHistory(l == "▲")
        case "DEL", "INS":
            if justEvaluated { justEvaluated = false; cursor = tokens.count }
            else if cursor > 0 { tokens.remove(at: cursor - 1); cursor -= 1 }
            hint = nil; errorText = nil; liveResult()
        case "AC":
            tokens = []; cursor = 0; result = nil; resultNote = nil; hint = nil; errorText = nil; justEvaluated = false; historyAt = nil
            engShift = nil; showDMS = false; showFact = false; storing = false; hyp = false
        case "=": evaluate()
        case "hyp": hyp.toggle()
        case "STO": storing.toggle()
        case "RCL": openRecall()
        case "CALC": startCalc()
        case "SOLVE": startSolve()
        case "S⇔D":
            if justEvaluated || result != nil { resultExact.toggle(); engShift = nil; showDMS = false; showFact = false }
        case "a b/c": setup.mixed.toggle()
        case "ENG": if result != nil && (justEvaluated || tokens.isEmpty) { engShift = (engShift ?? -1) + 1 } else { insert("ᴇ") }
        case "←": if result != nil { engShift = (engShift ?? 1) - 1 }
        case "°′″":
            if justEvaluated, result != nil { showDMS.toggle(); showFact = false; engShift = nil } else { insert("°") }
        case "FACT": if result != nil { showFact.toggle(); showDMS = false; engShift = nil }
        case "M+", "M−":
            if !justEvaluated && !tokens.isEmpty { evaluate() }
            if case .s(let c)? = result, errorText == nil {
                let m = env.vars["M"] ?? Cx(0)
                env.vars["M"] = l == "M+" ? m + c : m - c
                CalculatorView.savedVars = env.vars
                resultNote = "M = " + CalcFormat.show(.s(env.vars["M"]!), setup, exact: setup.exact)
            }
        case "CONST": openConstants()
        case "CONV": openConversions()
        case "RESET": openReset()
        case "DRG▸": openAngleMarks()
        case "MATRIX": switchMode(.matrix)
        case "VECTOR": switchMode(.vector)
        case "STAT": switchMode(.statistics)
        case "DIST": switchMode(.distribution)
        case "CMPLX": switchMode(.complex)
        case "TABLE": switchMode(.table)
        default:
            if storing, CalcParser.vars.contains(l) {
                if case .s(let c) = result ?? env.ans {
                    env.vars[l] = c
                    CalculatorView.savedVars = env.vars
                    resultNote = "\(l) = " + CalcFormat.show(.s(c), setup, exact: setup.exact)
                }
                storing = false
                return
            }
            storing = false
            if let t = insertion(l) {
                if justEvaluated {
                    // after =, an operator carries on from the answer; anything else starts afresh
                    tokens = CalculatorView.continues(t) ? ["Ans"] : []
                    cursor = tokens.count
                    justEvaluated = false
                    resultNote = nil
                }
                insert(t)
                if ["sin(", "cos(", "tan(", "sinh(", "cosh(", "tanh(", "sin⁻¹(", "cos⁻¹(", "tan⁻¹(", "sinh⁻¹(", "cosh⁻¹(", "tanh⁻¹("].contains(t) { hyp = false }
                hint = CalculatorView.templateHint(t)
                liveResult()
            }
        }
    }

    func insert(_ t: String) {
        cursor = max(0, min(tokens.count, cursor))
        tokens.insert(t, at: cursor)
        cursor += 1
        errorText = nil
        historyAt = nil
    }

    static func continues(_ t: String) -> Bool { ["+", "−", "×", "÷", "²", "³", "^(", "⁻¹", "!", "%", "ᴘ", "ᴄ", "ˣ√(", "ᴇ", "•"].contains(t) }

    static func templateHint(_ t: String) -> String? {
        switch t {
        case "∫(": return "∫( f(X) , from , to )"
        case "d/dx(": return "d/dx( f(X) , at X = )"
        case "Σ(": return "Σ( f(X) , X from , to )"
        case "log(": return nil
        case "Pol(": return "Pol( x , y )"
        case "Rec(": return "Rec( r , θ )"
        case "RanInt(": return "RanInt( from , to )"
        case "⌟": return "a ⌟ b  (a over b)"
        default: return nil
        }
    }

    /// what a key types into the sum
    func insertion(_ l: String) -> String? {
        switch l {
        case "sin", "cos", "tan", "sin⁻¹", "cos⁻¹", "tan⁻¹", "ln", "log": return l + "("
        case "sinh", "cosh", "tanh": return l + "("
        case "sinh⁻¹", "cosh⁻¹", "tanh⁻¹": return l + "("
        case "log□": return "log("
        case "√": return "√("
        case "∛": return "∛("
        case "Abs": return "Abs("
        case "eˣ": return "e^("
        case "10ˣ": return "10^("
        case "x²": return "²"
        case "x³": return "³"
        case "xʸ": return "^("
        case "ˣ√": return "ˣ√("
        case "x⁻¹": return "⁻¹"
        case "x!": return "!"
        case "nPr": return "ᴘ"
        case "nCr": return "ᴄ"
        case "×10ˣ": return "ᴇ"
        case "(−)": return "−"
        case "∫": return "∫("
        case "d/dx": return "d/dx("
        case "Σ": return "Σ("
        case "□/□", "□□/□": return "⌟"
        case "Pol": return "Pol("
        case "Rec": return "Rec("
        case "Rnd": return "Rnd("
        case "RanInt": return "RanInt("
        case "Ran#", "π", "e", "Ans", "i", "∠", "%", ",", "=", "(", ")", "+", "−", "×", "÷", ".": return l
        default:
            if l.count == 1, CalculatorView.isDigit(l) { return l }
            if CalcParser.vars.contains(l) { return l }
            if l.hasPrefix("Mat") || l.hasPrefix("Vct") { return l }
            return nil
        }
    }
    static func isDigit(_ s: String) -> Bool { s.count == 1 && s.first!.isASCII && s.first!.isNumber }

    var exprText: String { tokens.joined() }

    /// the answer so far, while you type (no error until =)
    func liveResult() {
        guard !exprText.contains("="), !exprText.contains("Ran") else { return }
        if let v = try? env.run(exprText), case .s(let c) = v, c.abs.isFinite { result = v; resultExact = true; engShift = nil; showDMS = false; showFact = false; resultNote = nil }
    }

    func evaluate() {
        guard !tokens.isEmpty else { return }
        hint = nil
        if exprText.contains("=") { startCalc(); return }
        do {
            env.complexMode = mode == .complex
            let v = try env.run(exprText)
            if case .s(let c) = v, !c.isReal, mode != .complex { throw CalcParser.Err.math }
            accept(v)
        } catch let e as CalcParser.Err {
            showError(e)
        } catch {
            showError(.math)
        }
    }

    func accept(_ v: CVal) {
        env.preAns = env.ans
        env.ans = v
        result = v
        resultExact = true
        engShift = nil
        showDMS = false
        showFact = false
        errorText = nil
        justEvaluated = true
        resultNote = nil
        // Pol / Rec give two numbers
        if case .v(let pair) = v, pair.count == 2, ["Pol(", "Rec("].contains(where: { tokens.contains($0) }) {
            let pol = tokens.contains("Pol(")
            env.vars["X"] = Cx(pair[0]); env.vars["Y"] = Cx(pair[1])
            CalculatorView.savedVars = env.vars
            result = .s(Cx(pair[0]))
            resultNote = pol ? "r = X,  θ = Y = " + CalcFormat.number(pair[1], setup, exact: false) : "x = X,  y = Y = " + CalcFormat.number(pair[1], setup, exact: false)
        }
        if case .m(let m) = v { env.mats["MatAns"] = m }
        if case .v(let vv) = v { env.vcts["VctAns"] = vv }
        history.removeAll { $0.0 == exprText }
        history.insert((exprText, shownResult() ?? ""), at: 0)
        if history.count > 40 { history.removeLast() }
        CalculatorView.savedHistory = history
        historyAt = nil
    }

    func showError(_ e: CalcParser.Err) {
        switch e {
        case .syntax: errorText = "Syntax ERROR"
        case .math: errorText = "Math ERROR"
        case .dimension: errorText = "Dimension ERROR"
        case .argument: errorText = "Argument ERROR"
        }
        justEvaluated = false
    }

    func browseHistory(_ up: Bool) {
        guard !history.isEmpty else { return }
        let next = up ? (historyAt.map { $0 + 1 } ?? 0) : (historyAt.map { $0 - 1 } ?? -1)
        guard next >= 0 else { historyAt = nil; return }
        historyAt = min(history.count - 1, next)
        // the old sum comes back to edit (tokens one character each, so the caret moves freely)
        tokens = CalculatorView.splitTokens(history[historyAt!].0)
        cursor = tokens.count
        justEvaluated = false
        hint = nil
        errorText = nil
        liveResult()
    }

    /// a sum's text into pieces the caret steps over (functions and names stay whole)
    static func splitTokens(_ s: String) -> [String] {
        let whole = CalcParser.funcs.map { $0 + "(" } + CalcParser.names + ["^(", "ˣ√(", "⁻¹"]
        var out: [String] = []
        var rest = Substring(s)
        while !rest.isEmpty {
            if rest.first == CalcParser.wj, let end = rest.dropFirst().firstIndex(of: CalcParser.wj) {
                out.append(String(rest[...end])); rest = rest[rest.index(after: end)...]; continue
            }
            if let w = whole.sorted(by: { $0.count > $1.count }).first(where: { rest.hasPrefix($0) }) {
                out.append(w); rest = rest.dropFirst(w.count); continue
            }
            out.append(String(rest.first!)); rest = rest.dropFirst()
        }
        return out
    }

    // MARK: CALC and SOLVE

    /// the letters a sum uses, in keyboard order
    func usedVars(_ t: String) -> [String] {
        var clean = t
        for f in CalcParser.funcs + CalcParser.names { clean = clean.replacingOccurrences(of: f, with: " ") }
        return CalcParser.vars.filter { clean.contains($0) }
    }

    func startCalc() {
        guard !tokens.isEmpty else { return }
        calcExpr = tokens
        var vs = usedVars(exprText)
        // y = … : y gets the answer, so it isn't asked for
        if let eq = exprText.firstIndex(of: "="), CalcParser.vars.contains(String(exprText[..<eq])) { vs.removeAll { $0 == String(exprText[..<eq]) } }
        if vs.isEmpty { finishCalc(); return }
        prompt = (vs[0], Array(vs.dropFirst()), false)
        promptTokens = CalculatorView.splitTokens(CalcFormat.decimal(env.vars[vs[0]]?.re ?? 0, setup))
    }

    func startSolve() {
        guard !tokens.isEmpty else { return }
        calcExpr = tokens
        let vs = usedVars(exprText)
        let unknown = vs.contains("X") ? "X" : vs.first ?? "X"
        prompt = (unknown, [], true)
        promptTokens = CalculatorView.splitTokens(CalcFormat.decimal(env.vars[unknown]?.re ?? 0, setup))
    }

    func answerPrompt() {
        guard let p = prompt else { return }
        let text = promptTokens.joined()
        let v: Double
        do {
            guard let r = try env.run(text.isEmpty ? "0" : text).real else { throw CalcParser.Err.math }
            v = r
        } catch { errorText = "Syntax ERROR"; return }
        if p.solve {
            prompt = nil
            promptTokens = []
            solve(p.name, guess: v)
            return
        }
        env.vars[p.name] = Cx(v)
        CalculatorView.savedVars = env.vars
        if let next = p.rest.first {
            prompt = (next, Array(p.rest.dropFirst()), false)
            promptTokens = CalculatorView.splitTokens(CalcFormat.decimal(env.vars[next]?.re ?? 0, setup))
        } else {
            prompt = nil
            promptTokens = []
            finishCalc()
        }
    }

    func finishCalc() {
        let text = calcExpr.joined()
        do {
            if let eq = text.firstIndex(of: "=") {
                let lhs = String(text[..<eq]), rhs = String(text[text.index(after: eq)...])
                if CalcParser.vars.contains(lhs) {
                    let v = try env.run(rhs)
                    if case .s(let c) = v { env.vars[lhs] = c; CalculatorView.savedVars = env.vars }
                    accept(v)
                    resultNote = "\(lhs) ="
                } else {
                    let l = try env.run(lhs), r = try env.run(rhs)
                    guard let a = l.real, let b = r.real else { throw CalcParser.Err.math }
                    accept(.s(Cx(a - b)))
                    resultNote = "L − R"
                }
            } else {
                accept(try env.run(text))
            }
        } catch let e as CalcParser.Err { showError(e) } catch { showError(.math) }
        tokens = calcExpr
        cursor = tokens.count
    }

    func solve(_ name: String, guess: Double) {
        let text = calcExpr.joined()
        var lhs = text, rhs = "0"
        if let eq = text.firstIndex(of: "=") { lhs = String(text[..<eq]); rhs = String(text[text.index(after: eq)...]) }
        do {
            var pl = CalcParser(lhs), pr = CalcParser(rhs)
            let nl = try pl.parse(), nr = try pr.parse()
            var e = env
            let f: (Double) throws -> Double = { x in
                e.vars[name] = Cx(x)
                return try e.real(nl, x: name == "X" ? x : nil) - e.real(nr, x: name == "X" ? x : nil)
            }
            let root = try CalcMath.solve(f, guess: guess)
            env.vars[name] = Cx(root)
            CalculatorView.savedVars = env.vars
            let lr = (try? f(root)) ?? 0
            accept(.s(Cx(root)))
            resultNote = "\(name) =   L−R = " + CalcFormat.decimal(abs(lr) < 1e-12 ? 0 : lr, setup)
        } catch {
            errorText = "Can't Solve"
        }
        tokens = calcExpr
        cursor = tokens.count
    }

    // MARK: Base-N

    func baseKey(_ l: String, _ k: Key) {
        switch l {
        case "MENU": showMenu(true)
        case "SETUP": openSetup()
        case "OPTN": openOptions()
        case "DEC", "HEX", "BIN", "OCT":
            base = CalcBase.names.firstIndex(of: l) ?? 0
            builtKeysFor = nil
            buildKeys()
        case "AC": tokens = []; cursor = 0; result = nil; errorText = nil; justEvaluated = false
        case "DEL": if cursor > 0 { tokens.remove(at: cursor - 1); cursor -= 1 }
        case "◀": cursor = max(0, cursor - 1)
        case "▶": cursor = min(tokens.count, cursor + 1)
        case "▲", "▼": browseHistory(l == "▲")
        case "=":
            do {
                baseAns = try CalcBase.run(exprText, base: base, ans: baseAns)
                result = .s(Cx(Double(baseAns)))
                errorText = nil
                justEvaluated = true
                resultNote = (0..<4).filter { $0 != base }.map { "\(CalcBase.names[$0]) " + CalcBase.show(baseAns, base: $0) }.joined(separator: "   ")
            } catch { errorText = "Math ERROR" }
        default:
            let digits = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E", "F"]
            var t: String?
            if let d = digits.firstIndex(of: l) { t = d < CalcBase.radix[base] ? l : nil }
            else if ["and", "or", "xor", "xnor"].contains(l) { t = " \(l) " }
            else if l == "Not" || l == "Neg" { t = l + "(" }
            else if ["+", "−", "×", "÷", "(", ")", "Ans"].contains(l) { t = l }
            else if l == "(−)" { t = "−" }
            guard let tt = t else { return }
            if justEvaluated { tokens = CalculatorView.continues(tt) || tt.hasPrefix(" ") ? ["Ans"] : []; cursor = tokens.count; justEvaluated = false }
            insert(tt)
        }
    }

    // MARK: folding, moving, resizing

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
        let w = min(maxW, max(270, frame.width + d.x)), h = min(maxH, max(380, frame.height + d.y))
        frame = CGRect(x: frame.minX, y: frame.minY, width: w, height: h)
        g.setTranslation(.zero, in: sv)
        if g.state == .ended || g.state == .cancelled { save() }
    }

    func keepInside() {
        guard let sv = superview else { return }
        let b = sv.bounds.inset(by: sv.safeAreaInsets).insetBy(dx: 6, dy: 6)
        var f = frame
        if f.width > b.width { f.size.width = max(270, b.width) }
        if f.height > b.height && !minimized { f.size.height = max(380, b.height) }
        f.origin.x = min(max(f.minX, b.minX), b.maxX - f.width)
        f.origin.y = min(max(f.minY, b.minY), b.maxY - f.height)
        frame = f
    }

    private func save() {
        UserDefaults.standard.set(NSCoder.string(for: minimized ? CGRect(origin: CGPoint(x: frame.minX, y: frame.minY), size: fullSize) : frame), forKey: "orbit-calc-frame")
    }

    static func savedFrame() -> CGRect? {
        guard let s = UserDefaults.standard.string(forKey: "orbit-calc-frame") else { return nil }
        let r = NSCoder.cgRect(for: s)
        return r.width > 100 ? r : nil
    }

    static var savedVars: [String: Cx] {
        get {
            let d = UserDefaults.standard.dictionary(forKey: "orbit-calc-vars") as? [String: [Double]] ?? [:]
            return d.mapValues { Cx($0.first ?? 0, $0.count > 1 ? $0[1] : 0) }
        }
        set { UserDefaults.standard.set(newValue.mapValues { [$0.re, $0.im] }, forKey: "orbit-calc-vars") }
    }
    static var savedHistory: [(String, String)] {
        get { (UserDefaults.standard.array(forKey: "orbit-calc-history") as? [[String]] ?? []).compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil } }
        set { UserDefaults.standard.set(newValue.map { [$0.0, $0.1] }, forKey: "orbit-calc-history") }
    }

    // MARK: layout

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
        titleLabel.frame = CGRect(x: 16, y: 12, width: w / 2 - 34, height: 22)
        toPage.frame = CGRect(x: w - 118, y: 6, width: 36, height: 30)
        minButton.frame = CGRect(x: w - 80, y: 6, width: 36, height: 30)
        closeButton.frame = CGRect(x: w - 42, y: 6, width: 36, height: 30)
        let formMode = mode.isForm || editingStore != nil
        let sh = formMode ? max(190, min(h * 0.46, h - 290)) : min(150, max(100, h * 0.22))
        screen.frame = CGRect(x: 12, y: 40, width: w - 24, height: sh)
        let sw = screen.bounds.width
        flags.frame = CGRect(x: 10, y: 5, width: sw - 20, height: 14)
        exprLabel.frame = CGRect(x: 10, y: 19, width: sw - 20, height: 44)
        resultLabel.frame = CGRect(x: 10, y: 62, width: sw - 20, height: sh - 62 - 16)
        noteLabel.frame = CGRect(x: 10, y: sh - 17, width: sw - 20, height: 14)
        formView.frame = CGRect(x: 0, y: 20, width: sw, height: sh - 20)
        menuView.frame = CGRect(x: 12, y: 40, width: w - 24, height: h - 40 - 12)
        layoutMenu()
        let wide = w >= 600
        let top = screen.frame.maxY + 10
        // tall enough for both key pages at once (every key at least 34 high): no swiping between them
        let rowsAll = CGFloat(currentFuncKeys.count + CalculatorView.numKeys.count)
        let keyH = (h - top - 22 - 10 - 6 * (rowsAll - 2)) / rowsAll
        let tall = !wide && !formMode && keyH >= 34
        let bottom: CGFloat = wide || tall ? 22 : 30
        pages.frame = CGRect(x: 12, y: top, width: w - 24, height: h - top - bottom)
        let pw = pages.bounds.width, ph = pages.bounds.height
        dots.isHidden = wide || tall
        dots.frame = CGRect(x: 0, y: h - 30, width: w, height: 22)
        grip.frame = CGRect(x: w - 26, y: h - 26, width: 24, height: 24)
        let fr = CGFloat(currentFuncKeys.count), nr = CGFloat(CalculatorView.numKeys.count)
        if wide {
            let fw = (pw - 10) * 6 / 11
            funcGrid.frame = CGRect(x: 0, y: 0, width: fw, height: ph)
            numGrid.frame = CGRect(x: fw + 10, y: 0, width: pw - fw - 10, height: ph)
            pages.contentSize = CGSize(width: pw, height: ph)
            pages.isScrollEnabled = false
            pages.contentOffset = .zero
        } else if tall {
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
            if abs(lastPagesW - pw) > 1 { pages.contentOffset = CGPoint(x: CGFloat(dots.currentPage) * pw, y: 0) }
        }
        lastPagesW = pw
        layoutGrid(funcGrid, rows: currentFuncKeys.count, cols: 6)
        layoutGrid(numGrid, rows: CalculatorView.numKeys.count, cols: 5)
        refreshKeys()
        if formMode { formView.render() }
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

    // MARK: MENU

    private func buildMenu() {
        let title = UILabel()
        title.text = "MENU"
        title.font = .systemFont(ofSize: 12, weight: .bold)
        title.textColor = UIColor(white: 1, alpha: 0.6)
        title.tag = 90
        menuView.addSubview(title)
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        close.tintColor = UIColor(white: 1, alpha: 0.5)
        close.tag = 91
        close.accessibilityLabel = "Close menu"
        close.addAction(UIAction { [weak self] _ in self?.showMenu(false) }, for: .touchUpInside)
        menuView.addSubview(close)
        for m in CalcMode.allCases {
            var c = UIButton.Configuration.filled()
            c.image = UIImage(systemName: m.icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
            c.imagePlacement = .top
            c.imagePadding = 6
            c.attributedTitle = AttributedString("\(m.key). \(m.title)", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 11, weight: .semibold)]))
            c.cornerStyle = .medium
            let b = UIButton(configuration: c)
            b.tag = 100 + m.rawValue
            b.accessibilityIdentifier = "calc-mode-\(m.rawValue)"
            b.addAction(UIAction { [weak self] _ in self?.switchMode(m) }, for: .touchUpInside)
            menuView.addSubview(b)
        }
    }

    private func layoutMenu() {
        let w = menuView.bounds.width, h = menuView.bounds.height
        menuView.viewWithTag(90)?.frame = CGRect(x: 14, y: 8, width: 100, height: 20)
        menuView.viewWithTag(91)?.frame = CGRect(x: w - 40, y: 4, width: 32, height: 28)
        let cols = 3, rows = (CalcMode.allCases.count + cols - 1) / cols
        let gap: CGFloat = 8
        let tw = (w - 20 - gap * CGFloat(cols - 1)) / CGFloat(cols)
        let th = min(86, (h - 44 - gap * CGFloat(rows - 1)) / CGFloat(rows))
        for m in CalcMode.allCases {
            guard let b = menuView.viewWithTag(100 + m.rawValue) as? UIButton else { continue }
            let r = m.rawValue / cols, c = m.rawValue % cols
            b.frame = CGRect(x: 10 + CGFloat(c) * (tw + gap), y: 36 + CGFloat(r) * (th + gap), width: tw, height: th)
            b.configuration?.baseBackgroundColor = m == mode ? UIColor(red: 0.941, green: 0.925, blue: 0.894, alpha: 1) : UIColor(white: 0.2, alpha: 1)
            b.configuration?.baseForegroundColor = m == mode ? UIColor(red: 0.184, green: 0.243, blue: 0.322, alpha: 1) : .white
        }
    }

    func showMenu(_ on: Bool) {
        layoutMenu()
        menuView.isHidden = !on
        if on { blur.contentView.bringSubviewToFront(menuView) }
    }

    func switchMode(_ m: CalcMode) {
        showMenu(false)
        mode = m
        tokens = []; cursor = 0; result = nil; resultNote = nil; hint = nil; errorText = nil; justEvaluated = false; prompt = nil
        formBuffer = []
        editingStore = nil
        env.complexMode = m == .complex
        builtKeysFor = nil
        form.ensureSelection(m)
        refreshAll()
        // number keys first in grid modes
        if m.isForm, pages.isScrollEnabled { pages.setContentOffset(CGPoint(x: pages.bounds.width, y: 0), animated: false); dots.currentPage = 1 }
        setNeedsLayout()
    }

    // MARK: panels

    func present(_ vc: UIViewController, from: UIView? = nil) {
        guard let h = host else { return }
        if let p = h.presentedViewController { p.dismiss(animated: false) }
        vc.modalPresentationStyle = .popover
        vc.popoverPresentationController?.sourceView = from ?? screen
        vc.popoverPresentationController?.sourceRect = (from ?? screen).bounds
        vc.popoverPresentationController?.permittedArrowDirections = [.left, .right, .up, .down]
        vc.popoverPresentationController?.delegate = OptionPanelPopover.shared
        h.present(vc, animated: true)
    }

    func insertFromPanel(_ t: String) {
        host?.presentedViewController?.dismiss(animated: true)
        if mode.isForm || editingStore != nil { formBuffer.append(t) }
        else {
            if justEvaluated { tokens = []; cursor = 0; justEvaluated = false }
            insert(t)
            liveResult()
        }
        refreshScreen()
    }

    func openConstants() {
        let groups = Array(NSOrderedSet(array: CalcData.constants.map { $0.0 })) as? [String] ?? []
        let p = CalcListPanel(title: "Constants", sections: groups.map { g in
            (g, CalcData.constants.filter { $0.0 == g }.map { c in
                (c.1 + "   " + c.2, CalcFormat.decimal(c.3, CalcSetup()), { [weak self] in self?.insertFromPanel(String(CalcParser.wj) + c.1 + String(CalcParser.wj)) })
            })
        })
        present(p)
    }

    func openConversions() {
        let groups = Array(NSOrderedSet(array: CalcData.conversions.map { $0.0 })) as? [String] ?? []
        let p = CalcListPanel(title: "Conversions", sections: groups.map { g in
            (g, CalcData.conversions.filter { $0.0 == g }.map { c in
                (c.1, "", { [weak self] in self?.insertFromPanel(String(CalcParser.wj) + c.1 + String(CalcParser.wj)) })
            })
        })
        present(p)
    }

    func openAngleMarks() {
        present(CalcListPanel(title: "Angle", sections: [("Mark a number as", [("° degrees", "", { [weak self] in self?.insertFromPanel("°") }),
                                                                              ("ʳ radians", "", { [weak self] in self?.insertFromPanel("ʳ") }),
                                                                              ("ᵍ grads", "", { [weak self] in self?.insertFromPanel("ᵍ") })])]))
    }

    func openRecall() {
        let rows: [(String, String, () -> Void)] = CalcParser.vars.map { v in
            (v, CalcFormat.show(.s(env.vars[v] ?? Cx(0)), setup, exact: setup.exact), { [weak self] in self?.insertFromPanel(v) })
        }
        present(CalcListPanel(title: "Memories", sections: [("Tap to use", rows)]))
    }

    func openReset() {
        present(CalcListPanel(title: "Reset", sections: [("", [
            ("Setup", "settings back to start", { [weak self] in self?.setup = CalcSetup(); self?.host?.presentedViewController?.dismiss(animated: true); self?.refreshAll() }),
            ("Memory", "A–F, M, X, Y and Ans", { [weak self] in
                guard let s = self else { return }
                s.env.vars = [:]; s.env.ans = .s(Cx(0)); CalculatorView.savedVars = [:]
                s.host?.presentedViewController?.dismiss(animated: true); s.refreshAll()
            }),
            ("Initialize all", "settings, memories, history, data", { [weak self] in
                guard let s = self else { return }
                s.setup = CalcSetup(); s.env.vars = [:]; s.env.ans = .s(Cx(0)); s.env.mats = [:]; s.env.vcts = [:]
                CalculatorView.savedVars = [:]; s.history = []; CalculatorView.savedHistory = []
                s.form.reset()
                s.host?.presentedViewController?.dismiss(animated: true); s.switchMode(.calculate)
            }),
        ])]))
    }

    func openSetup() {
        let p = OptionPanel()
        p.addSection("Input / Output")
        p.addSegments(["Math (fractions, √, π)", "Decimal"], selected: setup.exact ? 0 : 1) { [weak self] i in self?.setup.exact = i == 0; self?.refreshAll() }
        p.addSection("Angle unit")
        p.addSegments(["Degree", "Radian", "Gradian"], selected: setup.angle) { [weak self] i in self?.setup.angle = i; self?.refreshAll() }
        p.addSection("Number format")
        let fmt = setup.fix != nil ? 2 : setup.sci != nil ? 3 : setup.norm - 1
        p.addSegments(["Norm 1", "Norm 2", "Fix", "Sci"], selected: fmt) { [weak self] i in
            guard let s = self else { return }
            s.setup.fix = i == 2 ? (s.setup.fix ?? 2) : nil
            s.setup.sci = i == 3 ? (s.setup.sci ?? 4) : nil
            if i < 2 { s.setup.norm = i + 1 }
            s.refreshAll()
        }
        p.addSegments((0...9).map { "\($0)" }, selected: setup.fix ?? setup.sci.map { $0 % 10 }) { [weak self] i in
            guard let s = self else { return }
            if s.setup.sci != nil { s.setup.sci = i == 0 ? 10 : i } else { s.setup.fix = i }
            s.refreshAll()
        }
        p.addSection("Fraction result")
        p.addSegments(["d/c (17/12)", "a b/c (1 5/12)"], selected: setup.mixed ? 1 : 0) { [weak self] i in self?.setup.mixed = i == 1; self?.refreshAll() }
        p.addSection("Complex result")
        p.addSegments(["a+bi", "r∠θ"], selected: setup.polar ? 1 : 0) { [weak self] i in self?.setup.polar = i == 1; self?.refreshAll() }
        p.addSection("Engineer symbol")
        p.addSegments(["Off", "On (k, M, m, μ …)"], selected: setup.engSymbol ? 1 : 0) { [weak self] i in self?.setup.engSymbol = i == 1; self?.refreshAll() }
        p.addSection("Statistics · frequency column")
        p.addSegments(["Off", "On"], selected: setup.freq ? 1 : 0) { [weak self] i in self?.setup.freq = i == 1; self?.refreshAll() }
        p.addSection("Equation · complex roots")
        p.addSegments(["Off", "On"], selected: setup.eqComplex ? 1 : 0) { [weak self] i in self?.setup.eqComplex = i == 1; self?.refreshAll() }
        p.addSection("Table")
        p.addSegments(["f(x)", "f(x), g(x)"], selected: setup.tableG ? 1 : 0) { [weak self] i in self?.setup.tableG = i == 1; self?.refreshAll() }
        p.addSection("Decimal mark · digit separator")
        p.addSegments(["Dot", "Comma"], selected: setup.commaDecimal ? 1 : 0) { [weak self] i in self?.setup.commaDecimal = i == 1; self?.refreshAll() }
        p.addSegments(["No separator", "1,234,567"], selected: setup.digitSep ? 1 : 0) { [weak self] i in self?.setup.digitSep = i == 1; self?.refreshAll() }
        present(p)
    }

    /// OPTN: each mode's extra functions
    func openOptions() {
        func ins(_ t: String) -> () -> Void { { [weak self] in self?.insertFromPanel(t) } }
        var sections: [(String, [(String, String, () -> Void)])] = []
        switch mode {
        case .complex:
            sections = [("Complex", [("Argument", "Arg(", ins("Arg(")), ("Conjugate", "Conjg(", ins("Conjg(")), ("Real part", "ReP(", ins("ReP(")),
                                     ("Imaginary part", "ImP(", ins("ImP(")), ("i", "", ins("i")), ("∠ (polar entry)", "", ins("∠"))]),
                        ("Show answers as", [("r∠θ", "", { [weak self] in self?.setup.polar = true; self?.host?.presentedViewController?.dismiss(animated: true); self?.refreshAll() }),
                                             ("a+bi", "", { [weak self] in self?.setup.polar = false; self?.host?.presentedViewController?.dismiss(animated: true); self?.refreshAll() })])]
        case .matrix:
            sections = [("Define / edit", ["MatA", "MatB", "MatC", "MatD"].map { n in (n, env.mats[n].map { "\($0.count)×\($0.first?.count ?? 0)" } ?? "empty", { [weak self] in self?.editStore(n) }) }),
                        ("Use", ["MatA", "MatB", "MatC", "MatD", "MatAns"].map { ($0, "", ins($0)) }),
                        ("Functions", [("Determinant", "det(", ins("det(")), ("Transpose", "Trn(", ins("Trn(")), ("Identity", "Identity(", ins("Identity(")), ("Inverse", "⁻¹", ins("⁻¹"))])]
        case .vector:
            sections = [("Define / edit", ["VctA", "VctB", "VctC", "VctD"].map { n in (n, env.vcts[n].map { "\($0.count)D" } ?? "empty", { [weak self] in self?.editStore(n) }) }),
                        ("Use", ["VctA", "VctB", "VctC", "VctD", "VctAns"].map { ($0, "", ins($0)) }),
                        ("Functions", [("Dot product", "•", ins("•")), ("Cross product", "×", ins("×")), ("Angle", "Angle(", ins("Angle(")),
                                       ("Unit vector", "UnitV(", ins("UnitV(")), ("Length", "Abs(", ins("Abs("))])]
        case .baseN:
            sections = [("Logic", [("and", "", ins(" and ")), ("or", "", ins(" or ")), ("xor", "", ins(" xor ")), ("xnor", "", ins(" xnor ")), ("Not", "", ins("Not(")), ("Neg", "", ins("Neg("))]),
                        ("Mark a number", [("decimal d", "", ins("d")), ("hex h", "", ins("h")), ("binary b", "", ins("b")), ("octal o", "", ins("o"))])]
        case .calculate:
            sections = [("Hyperbolic", ["sinh", "cosh", "tanh", "sinh⁻¹", "cosh⁻¹", "tanh⁻¹"].map { ($0, "", ins($0 + "(")) }),
                        ("Numbers", [("GCD", "GCD(a, b)", ins("GCD(")), ("LCM", "LCM(a, b)", ins("LCM(")), ("Int", "whole part", ins("Int(")), ("Intg", "floor", ins("Intg(")),
                                     ("RanInt", "RanInt(a, b)", ins("RanInt(")), ("Ran#", "0 – 0.999", ins("Ran#"))]),
                        ("Probability", [("nPr", "", ins("ᴘ")), ("nCr", "", ins("ᴄ")), ("x!", "", ins("!"))]),
                        ("Angle marks", [("°", "", ins("°")), ("ʳ", "", ins("ʳ")), ("ᵍ", "", ins("ᵍ"))]),
                        ("Earlier answers", [("Ans", "", ins("Ans")), ("PreAns", "the one before", ins("PreAns"))])]
        default:
            sections = formOptions()
        }
        present(CalcListPanel(title: "OPTN", sections: sections))
    }

    func editStore(_ name: String) {
        host?.presentedViewController?.dismiss(animated: true)
        editingStore = name
        if name.hasPrefix("Mat"), env.mats[name] == nil { env.mats[name] = [[0, 0], [0, 0]] }
        if name.hasPrefix("Vct"), env.vcts[name] == nil { env.vcts[name] = [0, 0] }
        form.selected = "st:0:0"
        formBuffer = []
        refreshAll()
        setNeedsLayout()
    }

    // MARK: putting answers on the page

    func toPageActions() -> [UIMenuElement] {
        var items: [UIMenuElement] = []
        if mode.isForm || editingStore != nil {
            let text = formResultText()
            if !text.isEmpty {
                items.append(UIAction(title: "Put results on page", image: UIImage(systemName: "text.insert")) { [weak self] _ in self?.onInsertText(text) })
                items.append(UIAction(title: "Copy results", image: UIImage(systemName: "doc.on.doc")) { _ in UIPasteboard.general.string = text })
            }
            if let img = formGraph() {
                items.append(UIAction(title: "Put graph on page", image: UIImage(systemName: "chart.xyaxis.line")) { [weak self] _ in self?.onInsertImage(img) })
            }
            return items.isEmpty ? [UIAction(title: "Nothing to put on the page yet", attributes: .disabled) { _ in }] : items
        }
        let answer = errorText == nil ? (shownResult() ?? "") : ""
        let sum = shownExpr(tokens, caret: nil)
        guard !answer.isEmpty else { return [UIAction(title: "Work out a sum first", attributes: .disabled) { _ in }] }
        items.append(UIAction(title: "Put answer on page", image: UIImage(systemName: "text.insert")) { [weak self] _ in self?.onInsertText(answer) })
        if !sum.isEmpty {
            items.append(UIAction(title: "Put working on page", subtitle: "\(sum) = \(answer)", image: UIImage(systemName: "equal.square")) { [weak self] _ in
                self?.onInsertText("\(sum) = \(answer)" + (self?.resultNote.map { "\n" + $0 } ?? ""))
            })
        }
        items.append(UIMenu(options: .displayInline, children: [
            UIAction(title: "Copy answer", image: UIImage(systemName: "doc.on.doc")) { _ in UIPasteboard.general.string = answer },
            UIAction(title: "Copy as LaTeX", image: UIImage(systemName: "function")) { _ in UIPasteboard.general.string = CalcFormat.latex(sum.isEmpty ? answer : "\(sum) = \(answer)") },
        ]))
        if !history.isEmpty {
            items.append(UIMenu(title: "History", image: UIImage(systemName: "clock"), children: history.prefix(12).map { h in
                UIAction(title: h.1, subtitle: h.0.replacingOccurrences(of: String(CalcParser.wj), with: "")) { [weak self] _ in
                    guard let s = self else { return }
                    s.tokens = CalculatorView.splitTokens(h.0); s.cursor = s.tokens.count; s.justEvaluated = false; s.evaluate(); s.refreshScreen()
                }
            }))
        }
        return items
    }
}

/// a list to pick from (constants, conversions, memories, OPTN)
final class CalcListPanel: UITableViewController {
    let sections: [(String, [(String, String, () -> Void)])]
    init(title: String, sections: [(String, [(String, String, () -> Void)])]) {
        self.sections = sections
        super.init(style: .insetGrouped)
        self.title = title
        let rows = sections.map { $0.1.count }.reduce(0, +)
        preferredContentSize = CGSize(width: 340, height: min(560, CGFloat(rows) * 44 + CGFloat(sections.count) * 38 + 30))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { sections[s].1.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? { sections[s].0.isEmpty ? nil : sections[s].0 }
    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .value1, reuseIdentifier: nil)
        let r = sections[ip.section].1[ip.row]
        var conf = c.defaultContentConfiguration()
        conf.text = r.0
        conf.secondaryText = r.1.isEmpty ? nil : r.1
        conf.prefersSideBySideTextAndSecondaryText = true
        c.contentConfiguration = conf
        return c
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        sections[ip.section].1[ip.row].2()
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
        let start = CalculatorView.savedFrame() ?? CGRect(x: view.bounds.width - 392, y: chromeTop + 70, width: 360, height: 580)
        c.frame = start
        c.host = self
        c.onClose = { [weak c] in
            UIView.animate(withDuration: 0.15, animations: { c?.alpha = 0; c?.transform = CGAffineTransform(scaleX: 0.92, y: 0.92) }) { _ in c?.removeFromSuperview() }
        }
        c.onInsertText = { [weak self] text in self?.putCalculatorText(text) }
        c.onInsertImage = { [weak self] img in self?.sendImage(img, name: "graph.png", png: img.pngData()) }
        view.addSubview(c)
        c.keepInside()
        c.alpha = 0
        c.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        UIView.animate(withDuration: 0.18) { c.alpha = 1; c.transform = .identity }
        SamutWalk.arrived("calculator")
    }

    /// the calculator's answer or working as a text box in the middle of what's on screen
    func putCalculatorText(_ text: String) {
        guard let page = pageViews.indices.contains(currentPage) ? pageViews[currentPage] : nil else { return }
        let visible = scroll.convert(scroll.bounds, to: page).intersection(page.bounds)
        let c = visible.isNull ? CGPoint(x: page.bounds.midX, y: page.bounds.midY) : CGPoint(x: visible.midX, y: visible.midY)
        let now = isoNow()
        var data = textDefaults()
        data["variant"] = "text"
        data["text"] = text
        data.removeValue(forKey: "items")
        let lines = text.components(separatedBy: "\n").map { $0.count }.max() ?? 10
        let w = min(Double(page.bounds.width) * 0.8, max(120, Double(lines) * num(data["fontSize"], 20) * 0.62 + 24))
        let d: [String: Any] = ["id": newId(), "ownerId": page.page.ownerId, "type": "text", "x": Double(c.x) - w / 2, "y": Double(c.y) - 20, "width": w, "height": 40,
                                "rotation": 0, "z": model.nextZ(page.page.ownerId), "locked": false, "data": data, "createdAt": now, "updatedAt": now]
        if var o = EdObject(d) {
            o.height = TextDraw.fitHeight(o)
            model.commit([(o.id, o)])
            showToast("Put on the page", action: nil)
        }
    }
}
