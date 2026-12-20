import UIKit

/// what the grid modes hold (kept while the app is open, like a real calculator until it's switched off)
final class CalcFormState {
    static let shared = CalcFormState()
    var cells: [String: String] = [:]
    var selected: String?
    var error: String?
    var statType = 0
    var distType = 1
    var eqType = 0
    var ineqDegree = 0
    var ineqKind = 1
    var ratioType = 0
    var pharmType = 0
    var pharmFemale = false
    func reset() {
        cells = [:]; selected = nil; error = nil
        statType = 0; distType = 1; eqType = 0; ineqDegree = 0; ineqKind = 1; ratioType = 0; pharmType = 0; pharmFemale = false
    }
    func ensureSelection(_ m: CalcMode) {
        error = nil
        switch m {
        case .statistics: selected = "s:0:0"
        case .distribution: selected = "d:0"
        case .spreadsheet: selected = "x:0:0"
        case .table: selected = "t:f"
        case .equation: selected = "e:0:0"
        case .inequality: selected = "i:0"
        case .ratio: selected = "r:0"
        case .pharmacy: selected = "p:0"
        default: selected = nil
        }
    }
}

enum CalcFormItem {
    case entry(String)
    case choice(String, [String], Int, (Int) -> Void)
    case segments([String], Int, (Int) -> Void)
    case grid(cols: [String], rows: [String], ids: [[String]])
    case output(cols: [String], rows: [[String]])
    case text(String)
    case image(UIImage)
}

/// the grid modes' screen: choices, cells to fill in, answers
final class CalcFormView: UIScrollView {
    weak var host: CalculatorView?
    private let content = UIView()
    private(set) var grids: [[[String]]] = []
    private var selectedFrame: CGRect?
    private var lastMode: CalcMode?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(content)
        alwaysBounceVertical = true
        showsHorizontalScrollIndicator = false
        accessibilityIdentifier = "calc-form"
    }
    required init?(coder: NSCoder) { fatalError() }

    private let ink = UIColor(white: 0.1, alpha: 1)
    private let blue = UIColor(red: 0.184, green: 0.549, blue: 1, alpha: 1)

    func render() {
        guard let h = host, bounds.width > 0 else { return }
        let keep = contentOffset
        content.subviews.forEach { $0.removeFromSuperview() }
        grids = []
        selectedFrame = nil
        let items = h.formItems()
        var y: CGFloat = 4
        var maxW = bounds.width
        let pad: CGFloat = 8
        let w = bounds.width - pad * 2
        for item in items {
            switch item {
            case .entry(let t):
                let l = UILabel(frame: CGRect(x: pad, y: y, width: w, height: 26))
                l.text = "  " + t
                l.font = .monospacedSystemFont(ofSize: 14, weight: .semibold)
                l.textColor = ink
                l.backgroundColor = UIColor(white: 1, alpha: 0.55)
                l.layer.cornerRadius = 7
                l.layer.masksToBounds = true
                l.lineBreakMode = .byTruncatingHead
                l.accessibilityIdentifier = "calc-form-entry"
                content.addSubview(l)
                y += 32
            case .choice(let title, let options, let sel, let changed):
                var c = UIButton.Configuration.filled()
                c.title = title + "  ▾"
                c.baseBackgroundColor = UIColor(red: 0.184, green: 0.243, blue: 0.322, alpha: 1)
                c.baseForegroundColor = .white
                c.cornerStyle = .medium
                c.titleLineBreakMode = .byTruncatingTail
                c.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
                let b = UIButton(configuration: c)
                b.frame = CGRect(x: pad, y: y, width: w, height: 30)
                b.contentHorizontalAlignment = .leading
                b.menu = UIMenu(children: options.enumerated().map { i, o in UIAction(title: o, state: i == sel ? .on : .off) { _ in changed(i) } })
                b.showsMenuAsPrimaryAction = true
                content.addSubview(b)
                y += 36
            case .segments(let options, let sel, let changed):
                let s = UISegmentedControl(items: options)
                s.selectedSegmentIndex = sel
                s.frame = CGRect(x: pad, y: y, width: w, height: 30)
                s.overrideUserInterfaceStyle = .light
                s.addAction(UIAction { _ in changed(s.selectedSegmentIndex) }, for: .valueChanged)
                content.addSubview(s)
                y += 36
            case .grid(let cols, let rows, let ids):
                grids.append(ids)
                let rowW: CGFloat = rows.isEmpty ? 0 : 30
                let colW = max(62, (w - rowW) / CGFloat(max(1, cols.count)))
                maxW = max(maxW, pad * 2 + rowW + colW * CGFloat(cols.count))
                for (c, t) in cols.enumerated() {
                    let l = UILabel(frame: CGRect(x: pad + rowW + CGFloat(c) * colW, y: y, width: colW, height: 20))
                    l.text = t
                    l.textAlignment = .center
                    l.font = .systemFont(ofSize: 11, weight: .bold)
                    l.textColor = UIColor(red: 0.184, green: 0.243, blue: 0.322, alpha: 1)
                    content.addSubview(l)
                }
                y += 22
                for (r, row) in ids.enumerated() {
                    if r < rows.count {
                        let l = UILabel(frame: CGRect(x: pad, y: y, width: rowW - 4, height: 30))
                        l.text = rows[r]
                        l.textAlignment = .right
                        l.font = .systemFont(ofSize: 11, weight: .semibold)
                        l.textColor = UIColor(white: 0.35, alpha: 1)
                        l.adjustsFontSizeToFitWidth = true
                        content.addSubview(l)
                    }
                    for (c, id) in row.enumerated() {
                        guard !id.isEmpty else { continue }
                        let f = CGRect(x: pad + rowW + CGFloat(c) * colW + 1, y: y, width: colW - 2, height: 30)
                        let l = UILabel(frame: f)
                        let sel = id == h.form.selected
                        l.text = h.cellShown(id, selected: sel)
                        l.font = .monospacedDigitSystemFont(ofSize: 14, weight: sel ? .semibold : .regular)
                        l.textColor = ink
                        l.textAlignment = .right
                        l.adjustsFontSizeToFitWidth = true
                        l.minimumScaleFactor = 0.5
                        l.backgroundColor = sel ? UIColor.white : UIColor(white: 1, alpha: 0.4)
                        l.layer.borderWidth = sel ? 2 : 0.5
                        l.layer.borderColor = (sel ? blue : UIColor(white: 0, alpha: 0.15)).cgColor
                        l.layer.cornerRadius = 4
                        l.layer.masksToBounds = true
                        l.isUserInteractionEnabled = true
                        l.accessibilityIdentifier = "calc-cell-\(id)"
                        l.addGestureRecognizer(CalcTap(id: id, target: self, action: #selector(tapCell(_:))))
                        content.addSubview(l)
                        if sel { selectedFrame = f.insetBy(dx: -4, dy: -30) }
                    }
                    y += 32
                }
                y += 4
            case .output(let cols, let rows):
                let colW = max(70, w / CGFloat(max(1, cols.count)))
                maxW = max(maxW, pad * 2 + colW * CGFloat(cols.count))
                for (c, t) in cols.enumerated() {
                    let l = UILabel(frame: CGRect(x: pad + CGFloat(c) * colW, y: y, width: colW, height: 20))
                    l.text = t
                    l.textAlignment = .center
                    l.font = .systemFont(ofSize: 11, weight: .bold)
                    l.textColor = UIColor(red: 0.184, green: 0.243, blue: 0.322, alpha: 1)
                    content.addSubview(l)
                }
                y += 22
                for row in rows {
                    for (c, t) in row.enumerated() {
                        let l = UILabel(frame: CGRect(x: pad + CGFloat(c) * colW + 1, y: y, width: colW - 2, height: 24))
                        l.text = t
                        l.font = .monospacedDigitSystemFont(ofSize: 13, weight: c == 0 ? .semibold : .regular)
                        l.textColor = ink
                        l.textAlignment = .right
                        l.adjustsFontSizeToFitWidth = true
                        l.minimumScaleFactor = 0.5
                        l.backgroundColor = UIColor(white: 1, alpha: c == 0 ? 0.2 : 0.45)
                        content.addSubview(l)
                    }
                    y += 25
                }
                y += 4
            case .text(let t):
                let l = UILabel()
                l.text = t
                l.numberOfLines = 0
                l.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
                l.textColor = ink
                let size = l.sizeThatFits(CGSize(width: w - 12, height: .greatestFiniteMagnitude))
                l.frame = CGRect(x: pad + 6, y: y, width: w - 12, height: size.height + 4)
                l.accessibilityIdentifier = "calc-form-result"
                content.addSubview(l)
                y += size.height + 10
            case .image(let img):
                let v = UIImageView(image: img)
                v.contentMode = .scaleAspectFit
                v.frame = CGRect(x: pad, y: y, width: w, height: min(150, w * img.size.height / max(1, img.size.width)))
                v.layer.cornerRadius = 8
                v.clipsToBounds = true
                content.addSubview(v)
                y += v.frame.height + 8
            }
        }
        content.frame = CGRect(x: 0, y: 0, width: maxW, height: y + 6)
        contentSize = content.frame.size
        // the same place as before, then the selected cell in view
        if lastMode == h.mode {
            contentOffset = CGPoint(x: min(keep.x, max(0, contentSize.width - bounds.width)), y: min(keep.y, max(0, contentSize.height - bounds.height)))
        } else { contentOffset = .zero }
        lastMode = h.mode
        if let f = selectedFrame { scrollRectToVisible(f, animated: false) }
    }

    @objc private func tapCell(_ g: CalcTap) { host?.selectCell(g.id) }
}

final class CalcTap: UITapGestureRecognizer {
    let id: String
    init(id: String, target: Any?, action: Selector?) {
        self.id = id
        super.init(target: target, action: action)
    }
}

// MARK: - the grid modes

extension CalculatorView {
    static let distNames = ["Normal PD", "Normal CD", "Inverse Normal", "Binomial PD", "Binomial CD", "Poisson PD", "Poisson CD"]
    static let distParams: [[(String, String)]] = [
        [("x", "0"), ("σ", "1"), ("μ", "0")],
        [("Lower", "−1ᴇ99"), ("Upper", "0"), ("σ", "1"), ("μ", "0")],
        [("Area (left)", "0.5"), ("σ", "1"), ("μ", "0")],
        [("x", "0"), ("N", "10"), ("p", "0.5")],
        [("Lower", "0"), ("Upper", "5"), ("N", "10"), ("p", "0.5")],
        [("x", "0"), ("μ", "1")],
        [("Lower", "0"), ("Upper", "2"), ("μ", "1")],
    ]
    static let eqNames = ["Simultaneous · 2 unknowns", "Simultaneous · 3 unknowns", "Simultaneous · 4 unknowns", "Polynomial · ax²+bx+c", "Polynomial · ax³+bx²+cx+d", "Polynomial · ax⁴+bx³+cx²+dx+e"]
    static let ineqKinds = [">", "<", "≥", "≤"]

    /// the number a cell holds
    func cellValue(_ id: String) -> Double? {
        guard let t = form.cells[id], !t.isEmpty else { return nil }
        return try? env.run(t).real
    }

    func f(_ v: Double) -> String { CalcFormat.number(v, setup, exact: false) }
    func fx(_ v: Double) -> String { CalcFormat.number(v, setup, exact: setup.exact) }

    /// what a cell shows (while typing: what's typed)
    func cellShown(_ id: String, selected: Bool) -> String {
        if selected, !formBuffer.isEmpty { return shownExpr(formBuffer, caret: formBuffer.count) }
        if id.hasPrefix("st:") {
            let p = id.split(separator: Character(":")).compactMap { Int($0) }
            guard let n = editingStore, p.count == 2 else { return "" }
            if n.hasPrefix("Mat"), let m = env.mats[n], p[0] < m.count, p[1] < m[p[0]].count { return f(m[p[0]][p[1]]) }
            if n.hasPrefix("Vct"), let v = env.vcts[n], p[1] < v.count { return f(v[p[1]]) }
            return ""
        }
        if id.hasPrefix("x:") { return sheetValue(id).map { f($0) } ?? (form.cells[id] == nil ? "" : "ERROR") }
        if id == "t:f" || id == "t:g" { return (form.cells[id] ?? "").replacingOccurrences(of: String(CalcParser.wj), with: "") }
        guard let t = form.cells[id], !t.isEmpty else { return "" }
        return cellValue(id).map { f($0) } ?? "ERROR"
    }

    func selectCell(_ id: String) {
        if !formBuffer.isEmpty { commitCell(advance: false) }
        form.selected = id
        form.error = nil
        refreshScreen()
    }

    // ---- spreadsheet values (cells may use other cells)

    func sheetValue(_ id: String, depth: Int = 0) -> Double? {
        guard depth < 40, let t = form.cells[id], !t.isEmpty else { return nil }
        var e = env
        e.cell = { [weak self] r, c in self?.sheetValue("x:\(r):\(c)", depth: depth + 1) }
        return try? e.run(t).real
    }

    // ---- keys in grid modes

    func formKey(_ l: String, _ k: Key) {
        switch l {
        case "MENU": showMenu(true)
        case "SETUP": openSetup()
        case "OPTN": openOptions()
        case "AC":
            if formBuffer.isEmpty, editingStore != nil { editingStore = nil; setNeedsLayout() }
            formBuffer = []
            form.error = nil
        case "DEL", "INS":
            if !formBuffer.isEmpty { formBuffer.removeLast() }
            else if let id = form.selected { clearCell(id) }
        case "=": commitCell(advance: true)
        case "◀", "▶", "▲", "▼":
            if !formBuffer.isEmpty { commitCell(advance: false) }
            move(l)
        case "CALC", "SOLVE", "S⇔D", "a b/c", "ENG", "←", "°′″", "FACT", "M+", "M−", "STO", "RCL", "hyp": break
        case "CONST": openConstants()
        case "CONV": openConversions()
        case "RESET": openReset()
        case "MATRIX": switchMode(.matrix)
        case "VECTOR": switchMode(.vector)
        case "STAT": switchMode(.statistics)
        case "DIST": switchMode(.distribution)
        case "CMPLX": switchMode(.complex)
        case "TABLE": switchMode(.table)
        default:
            if let t = insertion(l) { formBuffer.append(t); form.error = nil }
        }
    }

    func clearCell(_ id: String) {
        if id.hasPrefix("st:") { return }
        form.cells[id] = nil
    }

    func commitCell(advance: Bool) {
        guard let id = form.selected else { return }
        let text = formBuffer.joined()
        if !text.isEmpty {
            if id.hasPrefix("st:"), let n = editingStore {
                guard let v = try? env.run(text).real else { form.error = "Syntax ERROR"; return }
                let p = id.split(separator: Character(":")).compactMap { Int($0) }
                if n.hasPrefix("Mat"), var m = env.mats[n], p[0] < m.count, p[1] < m[p[0]].count { m[p[0]][p[1]] = v; env.mats[n] = m }
                if n.hasPrefix("Vct"), var vv = env.vcts[n], p[1] < vv.count { vv[p[1]] = v; env.vcts[n] = vv }
            } else if id == "t:f" || id == "t:g" || id.hasPrefix("x:") {
                // formulas: kept as typed (checked they read)
                var p = CalcParser(text, cells: id.hasPrefix("x:"))
                guard (try? p.parse()) != nil else { form.error = "Syntax ERROR"; return }
                form.cells[id] = text
            } else {
                guard (try? env.run(text).real) != nil else { form.error = "Syntax ERROR"; return }
                form.cells[id] = text
            }
            formBuffer = []
            form.error = nil
        }
        if advance { move(downward ? "▼" : "next") }
    }

    /// in data tables "=" goes down a column; elsewhere along the row
    var downward: Bool { [.statistics, .spreadsheet].contains(mode) }

    func move(_ dir: String) {
        guard let sel = form.selected else { return }
        // find the cell in the grids drawn last
        let grids = formView.grids
        for (gi, g) in grids.enumerated() {
            for (r, row) in g.enumerated() {
                guard let c = row.firstIndex(of: sel) else { continue }
                func at(_ rr: Int, _ cc: Int) -> String? { rr >= 0 && rr < g.count && cc >= 0 && cc < g[rr].count && !g[rr][cc].isEmpty ? g[rr][cc] : nil }
                var next: String?
                switch dir {
                case "◀": next = at(r, c - 1)
                case "▶": next = at(r, c + 1)
                case "▲": next = at(r - 1, c) ?? (gi > 0 ? grids[gi - 1].last?.first : nil)
                case "▼": next = at(r + 1, c) ?? (gi + 1 < grids.count ? grids[gi + 1].first?.first : nil)
                default:
                    next = at(r, c + 1) ?? at(r + 1, 0) ?? (gi + 1 < grids.count ? grids[gi + 1].first?.first : nil)
                }
                if let n = next { form.selected = n }
                return
            }
        }
    }

    // ---- what each grid mode shows

    func formItems() -> [CalcFormItem] {
        var items: [CalcFormItem] = []
        let selName = form.selected.map { cellName($0) } ?? ""
        let typed = formBuffer.isEmpty ? (form.selected.flatMap { form.cells[$0] }?.replacingOccurrences(of: String(CalcParser.wj), with: "") ?? "") : shownExpr(formBuffer, caret: formBuffer.count)
        items.append(.entry(form.error ?? "\(selName) = \(typed)"))
        if let n = editingStore { return items + storeItems(n) }
        switch mode {
        case .statistics: items += statItems()
        case .distribution: items += distItems()
        case .spreadsheet: items += sheetItems()
        case .table: items += tableItems()
        case .equation: items += equationItems()
        case .inequality: items += inequalityItems()
        case .ratio: items += ratioItems()
        case .pharmacy: items += pharmacyItems()
        default: break
        }
        return items
    }

    func cellName(_ id: String) -> String {
        let p = id.split(separator: Character(":")).map(String.init)
        switch p.first {
        case "s": return (["x", "y", "Freq"][Int(p[2]) ?? 0]) + "\(Int(p[1])! + 1)"
        case "d": let ps = CalculatorView.distParams[form.distType]; let i = Int(p[1]) ?? 0; return i < ps.count ? ps[i].0 : ""
        case "x": return "ABCDE".map(String.init)[Int(p[2]) ?? 0] + "\(Int(p[1])! + 1)"
        case "t": return ["f": "f(x)", "g": "g(x)", "start": "Start", "end": "End", "step": "Step"][p[1]] ?? ""
        case "e": return "row \(Int(p[1])! + 1), \(coefName(Int(p[2]) ?? 0, last: form.eqType < 3 ? form.eqType + 2 : -1))"
        case "i": return coefName(Int(p[1]) ?? 0, last: -1)
        case "r": return ["A", "B", form.ratioType == 0 ? "D" : "C"][min(2, Int(p[1]) ?? 0)]
        case "p": let cs = CalculatorView.pharmCols[form.pharmType]; let i = Int(p[1]) ?? 0; return i < cs.count ? cs[i] : ""
        case "est": return "x"
        case "st": return "(\(Int(p[1])! + 1), \(Int(p[2])! + 1))"
        default: return ""
        }
    }

    func coefName(_ c: Int, last: Int) -> String {
        if c == last { return "c (=)" }
        return "abcde".map(String.init)[min(4, c)]
    }

    // Statistics
    func statRows() -> Int {
        var n = 0
        while n < 160, form.cells["s:\(n):0"] != nil { n += 1 }
        return n
    }

    func statData() -> [(Double, Double, Double)] {
        (0..<statRows()).compactMap { r in
            guard let x = cellValue("s:\(r):0") else { return nil }
            return (x, cellValue("s:\(r):1") ?? 0, setup.freq ? (cellValue("s:\(r):2") ?? 1) : 1)
        }
    }

    func statItems() -> [CalcFormItem] {
        let type = form.statType
        var items: [CalcFormItem] = [.choice(CalcMath.regressions[type], CalcMath.regressions, type) { [weak self] i in self?.form.statType = i; self?.refreshScreen() }]
        var cols = ["x"]
        if type > 0 { cols.append("y") }
        if setup.freq { cols.append("Freq") }
        let n = min(160, statRows() + 1)
        let ids = (0..<n).map { r in cols.indices.map { c in "s:\(r):\(cols[c] == "x" ? 0 : cols[c] == "y" ? 1 : 2)" } }
        items.append(.grid(cols: cols, rows: (1...n).map { "\($0)" }, ids: ids))
        let text = statText()
        if !text.isEmpty { items.append(.text(text)) }
        if type > 0, let img = formGraph() { items.append(.image(img)) }
        if type > 0 {
            items.append(.grid(cols: ["x for ŷ"], rows: [], ids: [["est:x"]]))
            if let x = cellValue("est:x"), let s = try? CalcMath.stats(statData(), type: type) {
                items.append(.text("ŷ = " + f(CalcMath.estimateY(s, type: type, x: x))))
            }
        }
        return items
    }

    func statText() -> String {
        let type = form.statType
        guard let s = try? CalcMath.stats(statData(), type: type) else { return statRows() == 0 ? "Type the data: a number, then =" : "Math ERROR" }
        var lines = ["n = \(f(s.n))", "x̄ = \(f(s.meanX))", "Σx = \(f(s.sumX))   Σx² = \(f(s.sumX2))",
                     "σx = \(f(s.sxPop))   σ²x = \(f(s.sxPop * s.sxPop))", "sx = \(f(s.sx))   s²x = \(f(s.sx * s.sx))",
                     "min = \(f(s.minX))   max = \(f(s.maxX))", "Q1 = \(f(s.q1))   Med = \(f(s.med))   Q3 = \(f(s.q3))"]
        if type > 0 {
            lines += ["ȳ = \(f(s.meanY))   Σy = \(f(s.sumY))", "Σy² = \(f(s.sumY2))   Σxy = \(f(s.sumXY))", "σy = \(f(s.syPop))   sy = \(f(s.sy))",
                      "", CalcMath.regressions[type], "a = \(f(s.a))", "b = \(f(s.b))"]
            if type == 2 { lines.append("c = \(f(s.c))") }
            if let r = s.r { lines.append("r = \(f(r))") }
        }
        return lines.joined(separator: "\n")
    }

    // Distribution
    func distItems() -> [CalcFormItem] {
        let t = form.distType
        let ps = CalculatorView.distParams[t]
        var items: [CalcFormItem] = [.choice(CalculatorView.distNames[t], CalculatorView.distNames, t) { [weak self] i in
            self?.form.distType = i; self?.form.selected = "d:0"; self?.refreshScreen()
        }]
        items.append(.grid(cols: [""], rows: ps.map { $0.0 }, ids: ps.indices.map { ["d:\($0)"] }))
        items.append(.text(distText()))
        if let img = formGraph() { items.append(.image(img)) }
        return items
    }

    func distParam(_ i: Int) -> Double? {
        let ps = CalculatorView.distParams[form.distType]
        if let v = cellValue("d:\(i)") { return v }
        return i < ps.count ? (try? env.run(ps[i].1).real) : nil
    }

    func distResult() -> (String, Double)? {
        let t = form.distType
        let p = (0..<4).map { distParam($0) ?? 0 }
        do {
            switch t {
            case 0: guard p[1] > 0 else { return nil }; return ("p", CalcMath.normalPD(p[0], p[1], p[2]))
            case 1: guard p[2] > 0 else { return nil }; return ("P", CalcMath.normalCD(p[0], p[1], p[2], p[3]))
            case 2: return ("xInv", try CalcMath.inverseNormal(p[0], p[1], p[2]))
            case 3: return ("P", try CalcMath.binomialPD(p[0], p[1], p[2]))
            case 4: return ("P", try CalcMath.binomialCD(p[0], p[1], p[2], p[3]))
            case 5: return ("P", try CalcMath.poissonPD(p[0], p[1]))
            default: return ("P", try CalcMath.poissonCD(p[0], p[1], p[2]))
            }
        } catch { return nil }
    }

    func distText() -> String {
        guard let nv = distResult() else { return "Math ERROR" }
        let (n, v) = nv
        let shown = CalcFormat.decimal(v, CalcSetup())
        return "\(n) = \(shown)"
    }

    // Spreadsheet
    func sheetItems() -> [CalcFormItem] {
        var items: [CalcFormItem] = []
        let ids = (0..<45).map { r in (0..<5).map { "x:\(r):\($0)" } }
        items.append(.grid(cols: ["A", "B", "C", "D", "E"], rows: (1...45).map { "\($0)" }, ids: ids))
        return items
    }

    // Table
    func tableItems() -> [CalcFormItem] {
        var rows = ["f(x)"], ids = [["t:f"]]
        if setup.tableG { rows.append("g(x)"); ids.append(["t:g"]) }
        rows += ["Start", "End", "Step"]
        ids += [["t:start"], ["t:end"], ["t:step"]]
        var items: [CalcFormItem] = [.grid(cols: ["use X"], rows: rows, ids: ids)]
        let (cols, out) = tableRows()
        if !out.isEmpty {
            items.append(.output(cols: cols, rows: out))
            if let img = formGraph() { items.append(.image(img)) }
        } else {
            items.append(.text("Type f(x) with ALPHA X, then Start, End and Step"))
        }
        return items
    }

    func tableFunctions() -> [(Double) -> Double?] {
        var fs: [(Double) -> Double?] = []
        for id in setup.tableG ? ["t:f", "t:g"] : ["t:f"] {
            guard let t = form.cells[id], !t.isEmpty else { continue }
            var p = CalcParser(t)
            guard let n = try? p.parse() else { continue }
            let e = env
            fs.append { x in try? e.real(n, x: x) }
        }
        return fs
    }

    func tableRows() -> ([String], [[String]]) {
        let fs = tableFunctions()
        let a = cellValue("t:start") ?? 1, b = cellValue("t:end") ?? 5, st = cellValue("t:step") ?? 1
        guard !fs.isEmpty, st > 0, b >= a else { return ([], []) }
        let limit = setup.tableG ? 30 : 45
        var out: [[String]] = []
        var x = a
        while x <= b + st * 1e-9, out.count < limit {
            out.append([f(x)] + fs.map { $0(x).map { f($0) } ?? "ERROR" })
            x += st
        }
        return (["x", "f(x)", "g(x)"].prefix(fs.count + 1).map { $0 }, out)
    }

    // Equation
    func equationItems() -> [CalcFormItem] {
        let t = form.eqType
        var items: [CalcFormItem] = [.choice(CalculatorView.eqNames[t], CalculatorView.eqNames, t) { [weak self] i in
            self?.form.eqType = i; self?.form.selected = "e:0:0"; self?.refreshScreen()
        }]
        if t < 3 {
            let n = t + 2
            items.append(.grid(cols: Array(["a", "b", "c", "d"].prefix(n)) + ["="], rows: (1...n).map { "\($0)" }, ids: (0..<n).map { r in (0...n).map { "e:\(r):\($0)" } }))
        } else {
            let deg = t - 1
            let names = Array(["a", "b", "c", "d", "e"].prefix(deg + 1))
            items.append(.grid(cols: names, rows: [], ids: [(0...deg).map { "e:0:\($0)" }]))
        }
        items.append(.text(equationText()))
        return items
    }

    func equationText() -> String {
        let t = form.eqType
        if t < 3 {
            let n = t + 2
            let rows = (0..<n).map { r in (0...n).map { cellValue("e:\(r):\($0)") ?? 0 } }
            guard let sol = CalcMath.simultaneous(rows) else { return "No unique solution" }
            return zip(["x", "y", "z", "t"], sol).map { "\($0) = \(fx($1))" }.joined(separator: "\n")
        }
        let deg = t - 1
        let coef = (0...deg).map { cellValue("e:0:\($0)") ?? 0 }
        guard coef[0] != 0 else { return "a can't be 0" }
        guard let roots = CalcMath.polyRoots(coef) else { return "Math ERROR" }
        var lines: [String] = []
        var complex = false
        for (k, r) in roots.enumerated() {
            if r.im == 0 { lines.append("x\(sub(k + 1)) = \(fx(r.re))") }
            else if setup.eqComplex { lines.append("x\(sub(k + 1)) = " + CalcFormat.show(.s(r), setup, exact: setup.exact)) }
            else { complex = true }
        }
        if complex { lines.append("(other roots are complex — SETUP › Equation · complex roots)") }
        if deg == 2 {
            let xv = -coef[1] / (2 * coef[0]), yv = coef[2] - coef[1] * coef[1] / (4 * coef[0])
            lines.append("\(coef[0] > 0 ? "min" : "max") at x = \(fx(xv)), y = \(fx(yv))")
        }
        return lines.joined(separator: "\n")
    }

    func sub(_ n: Int) -> String {
        let m: [Character: Character] = ["0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉"]
        return String(String(n).compactMap { m[$0] })
    }

    // Inequality
    func inequalityItems() -> [CalcFormItem] {
        let deg = form.ineqDegree + 2
        var items: [CalcFormItem] = [.segments(["ax²+…", "ax³+…", "ax⁴+…"], form.ineqDegree) { [weak self] i in self?.form.ineqDegree = i; self?.refreshScreen() },
                                     .segments(CalculatorView.ineqKinds.map { "… \($0) 0" }, form.ineqKind) { [weak self] i in self?.form.ineqKind = i; self?.refreshScreen() }]
        items.append(.grid(cols: Array(["a", "b", "c", "d", "e"].prefix(deg + 1)), rows: [], ids: [(0...deg).map { "i:\($0)" }]))
        items.append(.text(inequalityText()))
        return items
    }

    func inequalityText() -> String {
        let deg = form.ineqDegree + 2
        let coef = (0...deg).map { cellValue("i:\($0)") ?? 0 }
        guard coef[0] != 0 else { return "a can't be 0" }
        return CalcMath.inequality(coef, CalculatorView.ineqKinds[form.ineqKind]) { [weak self] v in self?.fx(v) ?? "\(v)" }
    }

    // Ratio
    func ratioItems() -> [CalcFormItem] {
        let t = form.ratioType
        var items: [CalcFormItem] = [.segments(["A : B = X : D", "A : B = C : X"], t) { [weak self] i in self?.form.ratioType = i; self?.refreshScreen() }]
        items.append(.grid(cols: ["A", "B", t == 0 ? "D" : "C"], rows: [], ids: [["r:0", "r:1", "r:2"]]))
        items.append(.text(ratioText()))
        return items
    }

    func ratioText() -> String {
        guard let a = cellValue("r:0"), let b = cellValue("r:1"), let c = cellValue("r:2") else { return "Type A, B and \(form.ratioType == 0 ? "D" : "C")" }
        if form.ratioType == 0 { guard b != 0 else { return "Math ERROR" }; return "X = " + fx(a * c / b) }
        guard a != 0 else { return "Math ERROR" }
        return "X = " + fx(b * c / a)
    }

    // Matrix / vector being filled in
    func storeItems(_ n: String) -> [CalcFormItem] {
        var items: [CalcFormItem] = []
        if n.hasPrefix("Mat") {
            let m = env.mats[n] ?? [[0]]
            let rows = m.count, cols = m.first?.count ?? 1
            items.append(.segments(["1 row", "2", "3", "4"], rows - 1) { [weak self] i in self?.resizeMat(n, rows: i + 1, cols: cols) })
            items.append(.segments(["1 col", "2", "3", "4"], cols - 1) { [weak self] i in self?.resizeMat(n, rows: rows, cols: i + 1) })
            items.append(.grid(cols: (1...cols).map { "\($0)" }, rows: (1...rows).map { "\($0)" }, ids: (0..<rows).map { r in (0..<cols).map { "st:\(r):\($0)" } }))
        } else {
            let v = env.vcts[n] ?? [0, 0]
            items.append(.segments(["2D", "3D"], v.count == 3 ? 1 : 0) { [weak self] i in
                guard let s = self else { return }
                var vv = s.env.vcts[n] ?? [0, 0]
                while vv.count < i + 2 { vv.append(0) }
                s.env.vcts[n] = Array(vv.prefix(i + 2))
                s.refreshScreen()
            })
            items.append(.grid(cols: ["x", "y", "z"].prefix(v.count).map { $0 }, rows: [], ids: [(0..<v.count).map { "st:0:\($0)" }]))
        }
        items.append(.text("AC when done · OPTN to use \(n) in a sum"))
        return items
    }

    func resizeMat(_ n: String, rows: Int, cols: Int) {
        let m = env.mats[n] ?? []
        env.mats[n] = (0..<rows).map { r in (0..<cols).map { c in r < m.count && c < m[r].count ? m[r][c] : 0 } }
        form.selected = "st:0:0"
        refreshScreen()
    }

    // ---- OPTN in grid modes

    func formOptions() -> [(String, [(String, String, () -> Void)])] {
        func ins(_ t: String) -> () -> Void { { [weak self] in self?.insertFromPanel(t) } }
        func done(_ f: @escaping () -> Void) -> () -> Void { { [weak self] in f(); self?.host?.presentedViewController?.dismiss(animated: true); self?.refreshAll() } }
        switch mode {
        case .statistics:
            return [("Type", CalcMath.regressions.enumerated().map { i, n in (n, i == form.statType ? "✓" : "", done { [weak self] in self?.form.statType = i }) }),
                    ("Data", [("Frequency column", setup.freq ? "on" : "off", done { [weak self] in self?.setup.freq.toggle() }),
                              ("Clear all data", "", done { [weak self] in self?.form.cells = self?.form.cells.filter { !$0.key.hasPrefix("s:") } ?? [:]; self?.form.selected = "s:0:0" })])]
        case .distribution:
            return [("Type", CalculatorView.distNames.enumerated().map { i, n in (n, i == form.distType ? "✓" : "", done { [weak self] in self?.form.distType = i; self?.form.selected = "d:0" }) })]
        case .spreadsheet:
            return [("Functions", [("Sum", "Sum(A1:A5)", ins("Sum(")), ("Mean", "Mean(A1:A5)", ins("Mean(")), ("Min", "", ins("Min(")), ("Max", "", ins("Max(")), (":", "range", ins(":"))]),
                    ("Cells", ["A", "B", "C", "D", "E"].map { ($0, "", ins($0)) } + [("Clear all", "", done { [weak self] in self?.form.cells = self?.form.cells.filter { !$0.key.hasPrefix("x:") } ?? [:] })])]
        case .table:
            return [("Table", [("f(x) only", setup.tableG ? "" : "✓", done { [weak self] in self?.setup.tableG = false }), ("f(x) and g(x)", setup.tableG ? "✓" : "", done { [weak self] in self?.setup.tableG = true })]),
                    ("Type", [("X", "", ins("X"))])]
        case .equation:
            return [("Type", CalculatorView.eqNames.enumerated().map { i, n in (n, i == form.eqType ? "✓" : "", done { [weak self] in self?.form.eqType = i; self?.form.selected = "e:0:0" }) })]
        default:
            return [("", [("Clear", "", done { [weak self] in
                guard let s = self else { return }
                let prefix = s.mode == .inequality ? "i:" : "r:"
                s.form.cells = s.form.cells.filter { !$0.key.hasPrefix(prefix) }
            })])]
        }
    }

    // ---- for the page

    func formResultText() -> String {
        if let n = editingStore {
            if let m = env.mats[n] { return "\(n) =\n" + CalcFormat.show(.m(m), setup, exact: setup.exact) }
            if let v = env.vcts[n] { return "\(n) = " + CalcFormat.show(.v(v), setup, exact: setup.exact) }
            return ""
        }
        switch mode {
        case .statistics: return statRows() == 0 ? "" : statText()
        case .distribution:
            let ps = CalculatorView.distParams[form.distType]
            let given = ps.indices.map { "\(ps[$0].0) = \(distParam($0).map { f($0) } ?? "")" }.joined(separator: ", ")
            return "\(CalculatorView.distNames[form.distType]): \(given)\n" + distText()
        case .spreadsheet:
            var lines: [String] = []
            for r in 0..<45 {
                let vals = (0..<5).map { sheetValue("x:\(r):\($0)").map { f($0) } ?? "" }
                if vals.contains(where: { !$0.isEmpty }) { lines.append("\(r + 1)\t" + vals.joined(separator: "\t")) }
            }
            return lines.isEmpty ? "" : "\tA\tB\tC\tD\tE\n" + lines.joined(separator: "\n")
        case .table:
            let (cols, rows) = tableRows()
            guard !rows.isEmpty else { return "" }
            let fs = ["f(x) = " + (form.cells["t:f"] ?? ""), setup.tableG ? "g(x) = " + (form.cells["t:g"] ?? "") : ""].filter { !$0.isEmpty }
                .map { $0.replacingOccurrences(of: String(CalcParser.wj), with: "") }
            return fs.joined(separator: "\n") + "\n" + ([cols] + rows).map { $0.joined(separator: "\t") }.joined(separator: "\n")
        case .equation:
            let t = form.eqType
            var given = ""
            if t < 3 {
                let n = t + 2
                let names = ["x", "y", "z", "t"]
                given = (0..<n).map { r in
                    (0..<n).map { c in "\(f(cellValue("e:\(r):\(c)") ?? 0))\(names[c])" }.joined(separator: " + ") + " = \(f(cellValue("e:\(r):\(n)") ?? 0))"
                }.joined(separator: "\n")
            } else {
                let deg = t - 1
                given = (0...deg).map { k in "\(f(cellValue("e:0:\(k)") ?? 0))" + (deg - k > 1 ? "x" + CalcFormat.sup(deg - k) : deg - k == 1 ? "x" : "") }.joined(separator: " + ") + " = 0"
            }
            return given.replacingOccurrences(of: "+ −", with: "− ") + "\n" + equationText()
        case .inequality:
            let deg = form.ineqDegree + 2
            let lhs = (0...deg).map { k in "\(f(cellValue("i:\(k)") ?? 0))" + (deg - k > 1 ? "x" + CalcFormat.sup(deg - k) : deg - k == 1 ? "x" : "") }.joined(separator: " + ")
            return lhs.replacingOccurrences(of: "+ −", with: "− ") + " \(CalculatorView.ineqKinds[form.ineqKind]) 0\n" + inequalityText()
        case .ratio:
            guard let a = cellValue("r:0"), let b = cellValue("r:1"), let c = cellValue("r:2") else { return "" }
            return (form.ratioType == 0 ? "\(f(a)) : \(f(b)) = X : \(f(c))" : "\(f(a)) : \(f(b)) = \(f(c)) : X") + "\n" + ratioText()
        case .pharmacy:
            return pharmacySummary()
        default: return ""
        }
    }

    func formGraph() -> UIImage? {
        switch mode {
        case .table:
            let fs = tableFunctions()
            let a = cellValue("t:start") ?? 1, b = cellValue("t:end") ?? 5
            guard !fs.isEmpty, b > a else { return nil }
            return CalcGraph.plot(fs, from: a, to: b)
        case .statistics:
            let t = form.statType
            let data = statData()
            guard t > 0, data.count >= 2, let s = try? CalcMath.stats(data, type: t), let lo = data.map({ $0.0 }).min(), let hi = data.map({ $0.0 }).max(), hi > lo else { return nil }
            let pad = (hi - lo) * 0.08
            return CalcGraph.plot([{ x in CalcMath.estimateY(s, type: t, x: x) }], from: lo - pad, to: hi + pad, points: data.map { ($0.0, $0.1) })
        case .distribution:
            let t = form.distType
            let p = (0..<4).map { distParam($0) ?? 0 }
            if t <= 2 {
                let sigma = t == 1 ? p[2] : p[1], mu = t == 1 ? p[3] : p[2]
                guard sigma > 0 else { return nil }
                var shade: (Double, Double)?
                if t == 1 { shade = (max(p[0], mu - 4 * sigma), min(p[1], mu + 4 * sigma)) }
                if t == 2, let x = try? CalcMath.inverseNormal(p[0], sigma, mu) { shade = (mu - 4 * sigma, x) }
                if t == 0 { shade = (p[0], p[0]) }
                return CalcGraph.plot([{ x in CalcMath.normalPD(x, sigma, mu) }], from: mu - 4 * sigma, to: mu + 4 * sigma, shade: shade)
            }
            let bars: [(Double, Double)]
            var hiLite: ClosedRange<Double>
            if t <= 4 {
                let n = t == 3 ? p[1] : p[2], pr = t == 3 ? p[2] : p[3]
                guard n >= 0, n <= 200 else { return nil }
                bars = stride(from: 0.0, through: n, by: 1).map { ($0, (try? CalcMath.binomialPD($0, n, pr)) ?? 0) }
                hiLite = t == 3 ? p[0]...p[0] : min(p[0], p[1])...max(p[0], p[1])
            } else {
                let mu = t == 5 ? p[1] : p[2]
                guard mu > 0, mu < 200 else { return nil }
                bars = stride(from: 0.0, through: max(10, mu * 3), by: 1).map { ($0, (try? CalcMath.poissonPD($0, mu)) ?? 0) }
                hiLite = t == 5 ? p[0]...p[0] : min(p[0], p[1])...max(p[0], p[1])
            }
            return CalcGraph.bars(bars, highlight: hiLite)
        default: return nil
        }
    }
}

// MARK: - graphs

enum CalcGraph {
    static let navy = UIColor(red: 0.184, green: 0.243, blue: 0.322, alpha: 1)
    static let blue = UIColor(red: 0.184, green: 0.435, blue: 0.839, alpha: 1)
    static let orange = UIColor(red: 0.88, green: 0.48, blue: 0.12, alpha: 1)

    static func plot(_ fs: [(Double) -> Double?], from a: Double, to b: Double, points: [(Double, Double)] = [], shade: (Double, Double)? = nil) -> UIImage? {
        let size = CGSize(width: 600, height: 380)
        let n = 240
        let samples = fs.map { f in (0...n).map { i -> (Double, Double?) in let x = a + (b - a) * Double(i) / Double(n); return (x, f(x).flatMap { $0.isFinite ? $0 : nil }) } }
        var ys = samples.flatMap { $0.compactMap { $0.1 } } + points.map { $0.1 }
        guard !ys.isEmpty else { return nil }
        ys.sort()
        // ignore wild spikes (tan, 1/x)
        var lo = ys[Int(Double(ys.count - 1) * 0.02)], hi = ys[Int(Double(ys.count - 1) * 0.98)]
        if let mn = points.map({ $0.1 }).min() { lo = min(lo, mn) }
        if let mx = points.map({ $0.1 }).max() { hi = max(hi, mx) }
        if lo > 0 && lo < (hi - lo) * 0.5 { lo = 0 }
        if hi < 0 && -hi < (hi - lo) * 0.5 { hi = 0 }
        if hi - lo < 1e-12 { lo -= 1; hi += 1 }
        let padY = (hi - lo) * 0.08
        lo -= padY; hi += padY
        let box = CGRect(x: 54, y: 16, width: size.width - 70, height: size.height - 48)
        func px(_ x: Double) -> CGFloat { box.minX + CGFloat((x - a) / (b - a)) * box.width }
        func py(_ y: Double) -> CGFloat { box.maxY - CGFloat((y - lo) / (hi - lo)) * box.height }
        let r = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 2; f.opaque = true; return f }())
        return r.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let g = ctx.cgContext
            // grid and labels
            let font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 0.4, alpha: 1)]
            g.setStrokeColor(UIColor(white: 0.9, alpha: 1).cgColor)
            g.setLineWidth(1)
            for k in 0...4 {
                let y = lo + (hi - lo) * Double(k) / 4, x = a + (b - a) * Double(k) / 4
                g.move(to: CGPoint(x: box.minX, y: py(y))); g.addLine(to: CGPoint(x: box.maxX, y: py(y)))
                g.move(to: CGPoint(x: px(x), y: box.minY)); g.addLine(to: CGPoint(x: px(x), y: box.maxY))
                (short(y) as NSString).draw(at: CGPoint(x: 4, y: py(y) - 8), withAttributes: attrs)
                let t = short(x) as NSString
                t.draw(at: CGPoint(x: min(size.width - t.size(withAttributes: attrs).width - 4, max(box.minX, px(x) - t.size(withAttributes: attrs).width / 2)), y: box.maxY + 6), withAttributes: attrs)
            }
            g.strokePath()
            // axes
            g.setStrokeColor(UIColor(white: 0.55, alpha: 1).cgColor)
            g.setLineWidth(1.4)
            if lo < 0 && hi > 0 { g.move(to: CGPoint(x: box.minX, y: py(0))); g.addLine(to: CGPoint(x: box.maxX, y: py(0))) }
            if a < 0 && b > 0 { g.move(to: CGPoint(x: px(0), y: box.minY)); g.addLine(to: CGPoint(x: px(0), y: box.maxY)) }
            g.strokePath()
            g.saveGState()
            g.clip(to: box)
            // the area found (Normal CD)
            if let sh = shade, let f = fs.first {
                let (s0, s1) = sh
                if s0 == s1 {
                    g.setStrokeColor(orange.cgColor); g.setLineWidth(2)
                    g.move(to: CGPoint(x: px(s0), y: py(0))); g.addLine(to: CGPoint(x: px(s0), y: py(f(s0) ?? 0))); g.strokePath()
                } else {
                    let path = UIBezierPath()
                    path.move(to: CGPoint(x: px(s0), y: py(0)))
                    for i in 0...120 { let x = s0 + (s1 - s0) * Double(i) / 120; path.addLine(to: CGPoint(x: px(x), y: py(f(x) ?? 0))) }
                    path.addLine(to: CGPoint(x: px(s1), y: py(0)))
                    path.close()
                    blue.withAlphaComponent(0.22).setFill()
                    path.fill()
                }
            }
            for (k, s) in samples.enumerated() {
                let path = UIBezierPath()
                var on = false
                var lastY: Double?
                for (x, y) in s {
                    guard let y = y else { on = false; continue }
                    // a jump across the screen (tan at 90°) breaks the line
                    if let l = lastY, abs(y - l) > (hi - lo) * 3 { on = false }
                    let p = CGPoint(x: px(x), y: py(y))
                    if on { path.addLine(to: p) } else { path.move(to: p); on = true }
                    lastY = y
                }
                (k == 0 ? navy : orange).setStroke()
                path.lineWidth = 3
                path.lineJoinStyle = .round
                path.stroke()
            }
            for (x, y) in points {
                orange.setFill()
                UIBezierPath(ovalIn: CGRect(x: px(x) - 5, y: py(y) - 5, width: 10, height: 10)).fill()
            }
            g.restoreGState()
            g.setStrokeColor(UIColor(white: 0.75, alpha: 1).cgColor)
            g.setLineWidth(1)
            g.stroke(box)
        }
    }

    static func bars(_ data: [(Double, Double)], highlight: ClosedRange<Double>) -> UIImage? {
        guard !data.isEmpty, let mx = data.map({ $0.1 }).max(), mx > 0 else { return nil }
        let size = CGSize(width: 600, height: 300)
        let box = CGRect(x: 20, y: 16, width: size.width - 40, height: size.height - 44)
        let r = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 2; f.opaque = true; return f }())
        return r.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let bw = box.width / CGFloat(data.count)
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: UIColor(white: 0.4, alpha: 1)]
            let every = max(1, data.count / 12)
            for (i, (x, y)) in data.enumerated() {
                let h = CGFloat(y / mx) * box.height
                (highlight.contains(x) ? blue : UIColor(white: 0.8, alpha: 1)).setFill()
                UIBezierPath(roundedRect: CGRect(x: box.minX + CGFloat(i) * bw + bw * 0.12, y: box.maxY - h, width: bw * 0.76, height: h), cornerRadius: min(3, bw * 0.2)).fill()
                if i % every == 0 { ("\(Int(x))" as NSString).draw(at: CGPoint(x: box.minX + CGFloat(i) * bw + bw / 2 - 6, y: box.maxY + 6), withAttributes: attrs) }
            }
        }
    }

    static func short(_ v: Double) -> String {
        if v == 0 { return "0" }
        if abs(v) >= 1e5 || abs(v) < 1e-3 { return String(format: "%.1e", v) }
        let s = String(format: "%.3g", v)
        return s
    }
}
