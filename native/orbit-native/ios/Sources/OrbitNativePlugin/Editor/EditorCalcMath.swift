import Foundation

// MARK: - numbers the calculator works with

/// a complex number (real numbers are ones with im == 0)
struct Cx: Equatable {
    var re: Double
    var im: Double
    init(_ re: Double, _ im: Double = 0) { self.re = re; self.im = im }
    var isReal: Bool { Swift.abs(im) <= 1e-12 * max(1, Swift.abs(re)) }
    var abs: Double { hypot(re, im) }
    var arg: Double { atan2(im, re) }
    var conj: Cx { Cx(re, -im) }
    static func + (a: Cx, b: Cx) -> Cx { Cx(a.re + b.re, a.im + b.im) }
    static func - (a: Cx, b: Cx) -> Cx { Cx(a.re - b.re, a.im - b.im) }
    static func * (a: Cx, b: Cx) -> Cx { Cx(a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re) }
    static func / (a: Cx, b: Cx) -> Cx {
        let d = b.re * b.re + b.im * b.im
        return Cx((a.re * b.re + a.im * b.im) / d, (a.im * b.re - a.re * b.im) / d)
    }
    static prefix func - (a: Cx) -> Cx { Cx(-a.re, -a.im) }
    static func polar(_ r: Double, _ t: Double) -> Cx { Cx(r * cos(t), r * sin(t)) }
    func pow(_ e: Cx) -> Cx {
        if re == 0 && im == 0 { return e.re > 0 ? Cx(0) : Cx(.nan) }
        let l = Foundation.log(abs), t = arg
        let nr = Foundation.exp(e.re * l - e.im * t), nt = e.im * l + e.re * t
        return Cx.polar(nr, nt)
    }
    var sqrt: Cx { im == 0 && re >= 0 ? Cx(Foundation.sqrt(re)) : Cx.polar(Foundation.sqrt(abs), arg / 2) }
}

/// what a sum can give: a number, a matrix or a vector
enum CVal {
    case s(Cx)
    case m([[Double]])
    case v([Double])
    var real: Double? { if case .s(let c) = self, c.isReal { return c.re } else { return nil } }
}

// MARK: - settings

struct CalcSetup: Codable, Equatable {
    var angle = 0              // 0 Deg, 1 Rad, 2 Gra
    var exact = true           // answers as fractions / roots / π (else decimals)
    var fix: Int? = nil        // Fix 0–9 decimals
    var sci: Int? = nil        // Sci 1–10 significant figures
    var norm = 2               // Norm 1 / Norm 2 (when tiny numbers turn into ×10ⁿ)
    var mixed = false          // fractions as 1 5/12 rather than 17/12
    var polar = false          // complex answers as r∠θ
    var freq = false           // statistics: a Freq column
    var eqComplex = false      // equations: complex roots
    var tableG = false         // table: f(x) and g(x)
    var engSymbol = false      // answers with k, M, m, μ …
    var commaDecimal = false   // 1,5 rather than 1.5
    var digitSep = false       // 1 234 567
    static var saved: CalcSetup {
        get { (UserDefaults.standard.data(forKey: "orbit-calc-setup")).flatMap { try? JSONDecoder().decode(CalcSetup.self, from: $0) } ?? CalcSetup() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "orbit-calc-setup") }
    }
}

// MARK: - constants and conversions

enum CalcData {
    /// scientific constants: (group, symbol, name, value)
    static let constants: [(String, String, String, Double)] = [
        ("Universal", "h", "Planck constant", 6.62607015e-34), ("Universal", "ħ", "Reduced Planck constant", 1.054571817e-34),
        ("Universal", "c₀", "Speed of light in vacuum", 299792458), ("Universal", "ε₀", "Electric constant", 8.8541878128e-12),
        ("Universal", "μ₀", "Magnetic constant", 1.25663706212e-6), ("Universal", "Z₀", "Impedance of vacuum", 376.730313668),
        ("Universal", "G", "Newtonian gravitation", 6.67430e-11), ("Universal", "lP", "Planck length", 1.616255e-35),
        ("Universal", "tP", "Planck time", 5.391247e-44),
        ("Electromagnetic", "μN", "Nuclear magneton", 5.0507837461e-27), ("Electromagnetic", "μB", "Bohr magneton", 9.2740100783e-24),
        ("Electromagnetic", "e", "Elementary charge", 1.602176634e-19), ("Electromagnetic", "Φ₀", "Magnetic flux quantum", 2.067833848e-15),
        ("Electromagnetic", "G₀", "Conductance quantum", 7.748091729e-5), ("Electromagnetic", "KJ", "Josephson constant", 4.835978484e14),
        ("Electromagnetic", "RK", "von Klitzing constant", 25812.80745),
        ("Atomic & nuclear", "mp", "Proton mass", 1.67262192369e-27), ("Atomic & nuclear", "mn", "Neutron mass", 1.67492749804e-27),
        ("Atomic & nuclear", "me", "Electron mass", 9.1093837015e-31), ("Atomic & nuclear", "mμ", "Muon mass", 1.883531627e-28),
        ("Atomic & nuclear", "a₀", "Bohr radius", 5.29177210903e-11), ("Atomic & nuclear", "α", "Fine-structure constant", 7.2973525693e-3),
        ("Atomic & nuclear", "re", "Classical electron radius", 2.8179403262e-15), ("Atomic & nuclear", "λc", "Compton wavelength", 2.42631023867e-12),
        ("Atomic & nuclear", "γp", "Proton gyromagnetic ratio", 2.6752218744e8), ("Atomic & nuclear", "λcp", "Proton Compton wavelength", 1.32140985539e-15),
        ("Atomic & nuclear", "λcn", "Neutron Compton wavelength", 1.31959090581e-15), ("Atomic & nuclear", "R∞", "Rydberg constant", 10973731.568160),
        ("Atomic & nuclear", "μp", "Proton magnetic moment", 1.41060679736e-26), ("Atomic & nuclear", "μe", "Electron magnetic moment", -9.2847647043e-24),
        ("Atomic & nuclear", "μn", "Neutron magnetic moment", -9.6623651e-27), ("Atomic & nuclear", "μμ", "Muon magnetic moment", -4.49044830e-26),
        ("Atomic & nuclear", "mτ", "Tau mass", 3.16754e-27), ("Atomic & nuclear", "Eh", "Hartree energy", 4.3597447222071e-18),
        ("Atomic & nuclear", "σe", "Thomson cross section", 6.6524587321e-29),
        ("Physico-chemical", "u", "Atomic mass constant", 1.66053906660e-27), ("Physico-chemical", "F", "Faraday constant", 96485.33212),
        ("Physico-chemical", "NA", "Avogadro constant", 6.02214076e23), ("Physico-chemical", "k", "Boltzmann constant", 1.380649e-23),
        ("Physico-chemical", "Vm", "Molar volume (273.15 K, 100 kPa)", 22.71095464e-3), ("Physico-chemical", "R", "Molar gas constant", 8.314462618),
        ("Physico-chemical", "C₁", "First radiation constant", 3.741771852e-16), ("Physico-chemical", "C₂", "Second radiation constant", 1.438776877e-2),
        ("Physico-chemical", "σ", "Stefan–Boltzmann constant", 5.670374419e-8),
        ("Adopted values", "g", "Standard gravity", 9.80665), ("Adopted values", "atm", "Standard atmosphere", 101325),
        ("Adopted values", "RK-90", "von Klitzing (1990)", 25812.807), ("Adopted values", "KJ-90", "Josephson (1990)", 4.835979e14),
        ("Other", "t", "Celsius temperature", 273.15),
    ]

    /// unit conversions: (group, label, factor, offset) — value × factor + offset
    static let conversions: [(String, String, Double, Double)] = {
        let pairs: [(String, String, String, Double)] = [
            ("Length", "in", "cm", 2.54), ("Length", "ft", "m", 0.3048), ("Length", "yd", "m", 0.9144), ("Length", "mile", "km", 1.609344),
            ("Length", "n mile", "m", 1852), ("Length", "pc", "km", 3.0856775814913673e13),
            ("Area", "acre", "m²", 4046.8564224),
            ("Volume", "gal (US)", "L", 3.785411784), ("Volume", "gal (UK)", "L", 4.54609),
            ("Mass", "oz", "g", 28.349523125), ("Mass", "lb", "kg", 0.45359237),
            ("Velocity", "km/h", "m/s", 1 / 3.6),
            ("Pressure", "atm", "Pa", 101325), ("Pressure", "mmHg", "Pa", 133.322387415), ("Pressure", "kgf/cm²", "Pa", 98066.5), ("Pressure", "lbf/in²", "kPa", 6.894757293168),
            ("Energy", "kgf·m", "J", 9.80665), ("Energy", "cal", "J", 4.184),
            ("Power", "hp", "kW", 0.745699872),
        ]
        var out: [(String, String, Double, Double)] = []
        for (g, a, b, f) in pairs {
            out.append((g, "\(a)▸\(b)", f, 0))
            out.append((g, "\(b)▸\(a)", 1 / f, 0))
        }
        out.append(("Temperature", "°F▸°C", 5.0 / 9, -32 * 5.0 / 9))
        out.append(("Temperature", "°C▸°F", 9.0 / 5, 32))
        return out
    }()
}

// MARK: - reading a sum

/// a sum, read into a tree once and worked out as often as needed (∫, d/dx, Σ, SOLVE, tables)
indirect enum CNode {
    case num(Double)
    case imag
    case name(String)
    case cell(Int, Int)
    case range(Int, Int, Int, Int)
    case neg(CNode)
    case bin(String, CNode, CNode)
    case post(String, CNode)
    case call(String, [CNode])
}

struct CalcParser {
    enum Err: Error { case syntax, math, dimension, argument }
    static let wj: Character = "\u{2060}" // marks a constant or a conversion (invisible)
    private let s: [Character]
    private var i = 0
    var cells = false

    init(_ text: String, cells: Bool = false) {
        s = Array(text)
        self.cells = cells
    }

    static let vars = ["A", "B", "C", "D", "E", "F", "M", "X", "Y"]
    static let funcs = ["sinh⁻¹", "cosh⁻¹", "tanh⁻¹", "sin⁻¹", "cos⁻¹", "tan⁻¹", "sinh", "cosh", "tanh", "sin", "cos", "tan", "ln", "log", "√", "∛",
                        "Abs", "∫", "d/dx", "Σ", "Pol", "Rec", "RanInt", "Rnd", "GCD", "LCM", "Intg", "Int", "Arg", "Conjg", "ReP", "ImP",
                        "det", "Trn", "Identity", "UnitV", "Angle", "Sum", "Mean", "Min", "Max", "e^", "10^"]
    static let names = ["MatAns", "MatA", "MatB", "MatC", "MatD", "VctAns", "VctA", "VctB", "VctC", "VctD", "Ans", "PreAns", "Ran#", "π", "e"]

    mutating func parse() throws -> CNode {
        let n = try expr()
        // a missing ")" at the end is fine, like a real calculator; anything else left over isn't
        while i < s.count, s[i] == ")" { i += 1 }
        if i < s.count { throw Err.syntax }
        return n
    }

    private func peek(_ str: String) -> Bool {
        let a = Array(str)
        guard i + a.count <= s.count else { return false }
        return Array(s[i..<(i + a.count)]) == a
    }
    private mutating func eat(_ str: String) -> Bool {
        if peek(str) { i += Array(str).count; return true }
        return false
    }
    static func digit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

    private mutating func expr() throws -> CNode {
        var v = try term()
        while i < s.count {
            if eat("+") { v = .bin("+", v, try term()) } else if eat("−") || eat("-") { v = .bin("-", v, try term()) } else { break }
        }
        return v
    }

    private func startsValue() -> Bool {
        guard i < s.count else { return false }
        let c = s[i]
        if CalcParser.digit(c) || c == "." || c == "(" || c == "i" || c == CalcParser.wj { return true }
        if CalcParser.names.contains(where: { peek($0) }) { return true }
        if CalcParser.funcs.contains(where: { peek($0 + "(") }) { return true }
        if CalcParser.vars.contains(String(c)) { return true }
        return false
    }

    private mutating func term() throws -> CNode {
        var v = try unary()
        while i < s.count {
            if eat("×") { v = .bin("*", v, try unary()) }
            else if eat("÷") { v = .bin("/", v, try unary()) }
            else if eat("•") { v = .bin("dot", v, try unary()) }
            else if eat("ᴘ") { v = .bin("P", v, try unary()) }
            else if eat("ᴄ") { v = .bin("C", v, try unary()) }
            else if eat("∠") { v = .bin("∠", v, try unary()) }
            else if startsValue() { v = .bin("*", v, try power()) }
            else { break }
        }
        return v
    }

    private mutating func unary() throws -> CNode {
        if eat("−") || eat("-") || eat("(−)") { return .neg(try unary()) }
        if eat("+") { return try unary() }
        return try power()
    }

    private mutating func power() throws -> CNode {
        let base = try postfix()
        if eat("^(") || eat("^") {
            let e = try expr()
            _ = eat(")")
            return .bin("^", base, e)
        }
        if eat("ˣ√(") {
            let y = try expr()
            _ = eat(")")
            return .bin("root", base, y)
        }
        return base
    }

    private mutating func postfix() throws -> CNode {
        var v = try primary()
        while i < s.count {
            if eat("²") { v = .post("²", v) }
            else if eat("³") { v = .post("³", v) }
            else if eat("⁻¹") { v = .post("⁻¹", v) }
            else if eat("!") { v = .post("!", v) }
            else if eat("%") { v = .post("%", v) }
            else if eat("ʳ") { v = .post("ʳ", v) }
            else if eat("ᵍ") { v = .post("ᵍ", v) }
            else if s[i] == CalcParser.wj, let conv = CalcData.conversions.first(where: { peek(String(CalcParser.wj) + $0.1 + String(CalcParser.wj)) }) {
                i += Array(String(CalcParser.wj) + conv.1 + String(CalcParser.wj)).count
                v = .post("conv:" + conv.1, v)
            }
            else { break }
        }
        return v
    }

    private mutating func number() throws -> Double {
        let start = i
        while i < s.count, CalcParser.digit(s[i]) || s[i] == "." { i += 1 }
        guard let v = Double(String(s[start..<i])) else { throw Err.syntax }
        if eat("ᴇ") {
            var neg = false
            if eat("−") || eat("-") || eat("(−)") { neg = true }
            let es = i
            while i < s.count, CalcParser.digit(s[i]) { i += 1 }
            guard let e = Double(String(s[es..<i])) else { throw Err.syntax }
            return v * Foundation.pow(10, neg ? -e : e)
        }
        return v
    }

    private mutating func primary() throws -> CNode {
        guard i < s.count else { throw Err.syntax }
        let c = s[i]
        if CalcParser.digit(c) || c == "." {
            let a = try number()
            // fractions: 2⌟3, mixed 1⌟5⌟12
            if eat("⌟") {
                let b = try number()
                if eat("⌟") { let d = try number(); return .bin("+", .num(a), .bin("/", .num(b), .num(d))) }
                return .bin("/", .num(a), .num(b))
            }
            // degrees, minutes, seconds: 30°30°30°
            if eat("°") {
                var deg = a
                if i < s.count, CalcParser.digit(s[i]) || s[i] == "." {
                    let m = try number(); _ = eat("°"); deg += m / 60
                    if i < s.count, CalcParser.digit(s[i]) || s[i] == "." { let sec = try number(); _ = eat("°"); deg += sec / 3600 }
                }
                return .post("°", .num(deg))
            }
            return .num(a)
        }
        if eat("(") {
            let v = try expr()
            _ = eat(")")
            return v
        }
        if c == CalcParser.wj {
            for k in CalcData.constants where peek(String(CalcParser.wj) + k.1 + String(CalcParser.wj)) {
                i += Array(String(CalcParser.wj) + k.1 + String(CalcParser.wj)).count
                return .num(k.3)
            }
            throw Err.syntax
        }
        if eat("i") { return .imag }
        // spreadsheet cells A1–E45 (and ranges A1:A5)
        if cells, let rc = cellAhead() {
            if eat(":"), let rc2 = cellAhead() { return .range(rc.0, rc.1, rc2.0, rc2.1) }
            return .cell(rc.0, rc.1)
        }
        for f in CalcParser.funcs where peek(f + "(") {
            i += Array(f).count + 1
            var args: [CNode] = []
            if !peek(")") {
                args.append(try expr())
                while eat(",") { args.append(try expr()) }
            }
            _ = eat(")")
            return .call(f, args)
        }
        for n in CalcParser.names where eat(n) { return .name(n) }
        for v in CalcParser.vars where eat(v) { return .name(v) }
        throw Err.syntax
    }

    private mutating func cellAhead() -> (Int, Int)? {
        guard i < s.count, let col = "ABCDE".firstIndex(of: s[i]).map({ "ABCDE".distance(from: "ABCDE".startIndex, to: $0) }) else { return nil }
        var j = i + 1
        var digits = ""
        while j < s.count, CalcParser.digit(s[j]) { digits.append(s[j]); j += 1 }
        guard let r = Int(digits), r >= 1, r <= 45 else { return nil }
        i = j
        return (r - 1, col)
    }
}

// MARK: - working a sum out

struct CalcEnv {
    var setup = CalcSetup()
    var complexMode = false
    var ans: CVal = .s(Cx(0))
    var preAns: CVal = .s(Cx(0))
    var vars: [String: Cx] = [:]
    var mats: [String: [[Double]]] = [:]
    var vcts: [String: [Double]] = [:]
    var cell: ((Int, Int) -> Double?)? = nil

    private var toRad: Double { setup.angle == 0 ? .pi / 180 : setup.angle == 1 ? 1 : .pi / 200 }

    func run(_ text: String) throws -> CVal {
        var p = CalcParser(text, cells: cell != nil)
        let n = try p.parse()
        return try eval(n)
    }

    func real(_ n: CNode, x: Double? = nil) throws -> Double {
        guard let r = try eval(n, x: x).real else { throw CalcParser.Err.math }
        return r
    }

    func eval(_ n: CNode, x: Double? = nil) throws -> CVal {
        switch n {
        case .num(let v): return .s(Cx(v))
        case .imag:
            guard complexMode else { throw CalcParser.Err.syntax }
            return .s(Cx(0, 1))
        case .name(let k):
            switch k {
            case "π": return .s(Cx(.pi))
            case "e": return .s(Cx(M_E))
            case "Ans": return ans
            case "PreAns": return preAns
            case "Ran#": return .s(Cx((Double(Int.random(in: 0...999)) / 1000)))
            case "X": if let x = x { return .s(Cx(x)) }; return .s(vars["X"] ?? Cx(0))
            case "MatAns": if case .m = ans { return ans }; throw CalcParser.Err.math
            case "VctAns": if case .v = ans { return ans }; throw CalcParser.Err.math
            default:
                if k.hasPrefix("Mat") { guard let m = mats[k] else { throw CalcParser.Err.dimension }; return .m(m) }
                if k.hasPrefix("Vct") { guard let v = vcts[k] else { throw CalcParser.Err.dimension }; return .v(v) }
                return .s(vars[k] ?? Cx(0))
            }
        case .cell(let r, let c):
            guard let v = cell?(r, c) else { return .s(Cx(0)) }
            return .s(Cx(v))
        case .range: throw CalcParser.Err.syntax
        case .neg(let a): return try mul(.s(Cx(-1)), try eval(a, x: x))
        case .bin(let op, let a, let b):
            if op == "dot" {
                guard case .v(let p) = try eval(a, x: x), case .v(let q) = try eval(b, x: x), p.count == q.count else { throw CalcParser.Err.dimension }
                return .s(Cx(zip(p, q).map(*).reduce(0, +)))
            }
            let l = try eval(a, x: x), r = try eval(b, x: x)
            switch op {
            case "+": return try add(l, r, 1)
            case "-": return try add(l, r, -1)
            case "*": return try mul(l, r)
            case "/":
                guard case .s(let d) = r else { throw CalcParser.Err.math }
                if d.abs == 0 { throw CalcParser.Err.math }
                return try mul(l, .s(Cx(1) / d))
            case "^":
                if case .m(let m) = l, let e = r.real, e == e.rounded() { return .m(try CalcMatrix.power(m, Int(e))) }
                guard case .s(let p) = l, case .s(let q) = r else { throw CalcParser.Err.math }
                if p.isReal && q.isReal {
                    if p.re < 0 && q.re != q.re.rounded() {
                        // (−8)^(1/3) = −2 for odd roots
                        let inv = 1 / q.re
                        if inv == inv.rounded(), Int(inv) % 2 != 0 { return .s(Cx(-Foundation.pow(-p.re, q.re))) }
                        if complexMode { return .s(p.pow(q)) }
                        throw CalcParser.Err.math
                    }
                    let v = Foundation.pow(p.re, q.re)
                    if v.isNaN { throw CalcParser.Err.math }
                    return .s(Cx(v))
                }
                return .s(p.pow(q))
            case "root":
                guard let k = l.real, let y = r.real, k != 0 else { throw CalcParser.Err.math }
                if y < 0, k == k.rounded(), Int(k) % 2 != 0 { return .s(Cx(-Foundation.pow(-y, 1 / k))) }
                let v = Foundation.pow(y, 1 / k)
                if v.isNaN { throw CalcParser.Err.math }
                return .s(Cx(v))
            case "P":
                guard let a = l.real, let b = r.real else { throw CalcParser.Err.math }
                return .s(Cx(try CalcMath.perm(a, b)))
            case "C":
                guard let a = l.real, let b = r.real else { throw CalcParser.Err.math }
                return .s(Cx(try CalcMath.comb(a, b)))
            case "∠":
                guard let rr = l.real, let t = r.real else { throw CalcParser.Err.math }
                return .s(Cx.polar(rr, t * toRad))
            default: throw CalcParser.Err.syntax
            }
        case .post(let op, let a):
            let v = try eval(a, x: x)
            switch op {
            case "²": return try mul(v, v)
            case "³": return try mul(try mul(v, v), v)
            case "⁻¹":
                if case .m(let m) = v { return .m(try CalcMatrix.inverse(m)) }
                guard case .s(let c) = v, c.abs != 0 else { throw CalcParser.Err.math }
                return .s(Cx(1) / c)
            case "!": guard let r = v.real else { throw CalcParser.Err.math }; return .s(Cx(try CalcMath.fact(r)))
            case "%": return try mul(v, .s(Cx(0.01)))
            case "°": guard let r = v.real else { throw CalcParser.Err.math }; return .s(Cx(r * (.pi / 180) / toRad))
            case "ʳ": guard let r = v.real else { throw CalcParser.Err.math }; return .s(Cx(r / toRad))
            case "ᵍ": guard let r = v.real else { throw CalcParser.Err.math }; return .s(Cx(r * (.pi / 200) / toRad))
            default:
                if op.hasPrefix("conv:"), let c = CalcData.conversions.first(where: { "conv:" + $0.1 == op }), let r = v.real { return .s(Cx(r * c.2 + c.3)) }
                throw CalcParser.Err.syntax
            }
        case .call(let f, let args):
            return try call(f, args, x: x)
        }
    }

    private func add(_ a: CVal, _ b: CVal, _ sign: Double) throws -> CVal {
        switch (a, b) {
        case (.s(let p), .s(let q)): return .s(sign > 0 ? p + q : p - q)
        case (.m(let p), .m(let q)):
            guard p.count == q.count, p.first?.count == q.first?.count else { throw CalcParser.Err.dimension }
            return .m(zip(p, q).map { zip($0, $1).map { $0 + sign * $1 } })
        case (.v(let p), .v(let q)):
            guard p.count == q.count else { throw CalcParser.Err.dimension }
            return .v(zip(p, q).map { $0 + sign * $1 })
        default: throw CalcParser.Err.dimension
        }
    }

    private func mul(_ a: CVal, _ b: CVal) throws -> CVal {
        switch (a, b) {
        case (.s(let p), .s(let q)): return .s(p * q)
        case (.s(let p), .m(let m)), (.m(let m), .s(let p)):
            guard p.isReal else { throw CalcParser.Err.math }
            return .m(m.map { $0.map { $0 * p.re } })
        case (.s(let p), .v(let v)), (.v(let v), .s(let p)):
            guard p.isReal else { throw CalcParser.Err.math }
            return .v(v.map { $0 * p.re })
        case (.m(let p), .m(let q)): return .m(try CalcMatrix.mul(p, q))
        case (.v(let p), .v(let q)):
            // × between vectors: the cross product
            guard p.count == 3, q.count == 3 else {
                if p.count == 2, q.count == 2 { return .v([0, 0, p[0] * q[1] - p[1] * q[0]]) }
                throw CalcParser.Err.dimension
            }
            return .v([p[1] * q[2] - p[2] * q[1], p[2] * q[0] - p[0] * q[2], p[0] * q[1] - p[1] * q[0]])
        default: throw CalcParser.Err.dimension
        }
    }

    private func call(_ f: String, _ args: [CNode], x: Double?) throws -> CVal {
        func need(_ n: Int) throws { if args.count < n { throw CalcParser.Err.argument } }
        func r(_ k: Int) throws -> Double { try real(args[k], x: x) }
        switch f {
        case "∫":
            // ∫(f(X), a, b)
            try need(3)
            let a = try r(1), b = try r(2)
            return .s(Cx(try CalcMath.integrate({ try self.real(args[0], x: $0) }, a, b)))
        case "d/dx":
            try need(2)
            let at = try r(1)
            return .s(Cx(try CalcMath.derivative({ try self.real(args[0], x: $0) }, at)))
        case "Σ":
            try need(3)
            let a = try r(1), b = try r(2)
            guard a == a.rounded(), b == b.rounded(), b >= a, b - a <= 1_000_000 else { throw CalcParser.Err.math }
            var sum = 0.0
            var k = a
            while k <= b { sum += try real(args[0], x: k); k += 1 }
            return .s(Cx(sum))
        case "log":
            if args.count >= 2 {
                let base = try r(0), v = try r(1)
                guard base > 0, base != 1, v > 0 else { throw CalcParser.Err.math }
                return .s(Cx(Foundation.log(v) / Foundation.log(base)))
            }
        case "Abs":
            try need(1)
            switch try eval(args[0], x: x) {
            case .s(let c): return .s(Cx(c.abs))
            case .v(let v): return .s(Cx(Foundation.sqrt(v.map { $0 * $0 }.reduce(0, +))))
            case .m(let m): return .s(Cx(abs(try CalcMatrix.det(m))))
            }
        case "Arg": try need(1); guard case .s(let c) = try eval(args[0], x: x) else { throw CalcParser.Err.math }; return .s(Cx(c.arg / toRad))
        case "Conjg": try need(1); guard case .s(let c) = try eval(args[0], x: x) else { throw CalcParser.Err.math }; return .s(c.conj)
        case "ReP": try need(1); guard case .s(let c) = try eval(args[0], x: x) else { throw CalcParser.Err.math }; return .s(Cx(c.re))
        case "ImP": try need(1); guard case .s(let c) = try eval(args[0], x: x) else { throw CalcParser.Err.math }; return .s(Cx(c.im))
        case "√":
            try need(1)
            guard case .s(let c) = try eval(args[0], x: x) else { throw CalcParser.Err.math }
            if c.isReal && c.re >= 0 { return .s(Cx(Foundation.sqrt(c.re))) }
            if complexMode { return .s(c.sqrt) }
            throw CalcParser.Err.math
        case "e^":
            try need(1)
            guard case .s(let c) = try eval(args[0], x: x) else { throw CalcParser.Err.math }
            if c.isReal { return .s(Cx(Foundation.exp(c.re))) }
            return .s(Cx.polar(Foundation.exp(c.re), c.im))
        case "10^": try need(1); return .s(Cx(Foundation.pow(10, try r(0))))
        case "det": try need(1); guard case .m(let m) = try eval(args[0], x: x) else { throw CalcParser.Err.math }; return .s(Cx(try CalcMatrix.det(m)))
        case "Trn": try need(1); guard case .m(let m) = try eval(args[0], x: x) else { throw CalcParser.Err.math }; return .m(CalcMatrix.trn(m))
        case "Identity":
            try need(1)
            let n = try r(0)
            guard n >= 1, n <= 4, n == n.rounded() else { throw CalcParser.Err.math }
            return .m((0..<Int(n)).map { i in (0..<Int(n)).map { $0 == i ? 1 : 0 } })
        case "UnitV":
            try need(1)
            guard case .v(let v) = try eval(args[0], x: x) else { throw CalcParser.Err.math }
            let l = Foundation.sqrt(v.map { $0 * $0 }.reduce(0, +))
            guard l > 0 else { throw CalcParser.Err.math }
            return .v(v.map { $0 / l })
        case "Angle":
            try need(2)
            guard case .v(let p) = try eval(args[0], x: x), case .v(let q) = try eval(args[1], x: x), p.count == q.count else { throw CalcParser.Err.dimension }
            let d = zip(p, q).map(*).reduce(0, +)
            let l = Foundation.sqrt(p.map { $0 * $0 }.reduce(0, +)) * Foundation.sqrt(q.map { $0 * $0 }.reduce(0, +))
            guard l > 0 else { throw CalcParser.Err.math }
            return .s(Cx(acos(max(-1, min(1, d / l))) / toRad))
        case "Sum", "Mean", "Min", "Max":
            try need(1)
            var vals: [Double] = []
            for a in args {
                if case .range(let r1, let c1, let r2, let c2) = a {
                    for rr in min(r1, r2)...max(r1, r2) { for cc in min(c1, c2)...max(c1, c2) { if let v = cell?(rr, cc) { vals.append(v) } } }
                } else { vals.append(try real(a, x: x)) }
            }
            guard !vals.isEmpty else { throw CalcParser.Err.math }
            switch f {
            case "Sum": return .s(Cx(vals.reduce(0, +)))
            case "Mean": return .s(Cx(vals.reduce(0, +) / Double(vals.count)))
            case "Min": return .s(Cx(vals.min()!))
            default: return .s(Cx(vals.max()!))
            }
        default: break
        }
        // everything else takes real numbers
        let xs = try args.map { try real($0, x: x) }
        guard let a = xs.first else { throw CalcParser.Err.argument }
        var v: Double
        switch f {
        case "sin": v = Foundation.sin(a * toRad)
        case "cos": v = Foundation.cos(a * toRad)
        case "tan":
            let t = a * toRad
            if abs(Foundation.cos(t)) < 1e-15 { throw CalcParser.Err.math }
            v = Foundation.tan(t)
        case "sin⁻¹": if abs(a) > 1 { throw CalcParser.Err.math }; v = asin(a) / toRad
        case "cos⁻¹": if abs(a) > 1 { throw CalcParser.Err.math }; v = acos(a) / toRad
        case "tan⁻¹": v = atan(a) / toRad
        case "sinh": v = Foundation.sinh(a)
        case "cosh": v = Foundation.cosh(a)
        case "tanh": v = Foundation.tanh(a)
        case "sinh⁻¹": v = asinh(a)
        case "cosh⁻¹": if a < 1 { throw CalcParser.Err.math }; v = acosh(a)
        case "tanh⁻¹": if abs(a) >= 1 { throw CalcParser.Err.math }; v = atanh(a)
        case "ln": if a <= 0 { throw CalcParser.Err.math }; v = Foundation.log(a)
        case "log": if a <= 0 { throw CalcParser.Err.math }; v = log10(a)
        case "∛": v = cbrt(a)
        case "Pol":
            guard xs.count >= 2 else { throw CalcParser.Err.argument }
            return .v([hypot(a, xs[1]), atan2(xs[1], a) / toRad])
        case "Rec":
            guard xs.count >= 2 else { throw CalcParser.Err.argument }
            return .v([a * Foundation.cos(xs[1] * toRad), a * Foundation.sin(xs[1] * toRad)])
        case "RanInt":
            guard xs.count >= 2, a == a.rounded(), xs[1] == xs[1].rounded(), xs[1] >= a else { throw CalcParser.Err.math }
            v = Double(Int.random(in: Int(a)...Int(xs[1])))
        case "Rnd": v = Double(CalcFormat.decimal(a, setup)) ?? a
        case "GCD", "LCM":
            guard xs.count >= 2, xs.allSatisfy({ $0 == $0.rounded() && abs($0) < 1e15 }) else { throw CalcParser.Err.math }
            var g = abs(Int(a)), l = abs(Int(a))
            for y in xs.dropFirst() {
                let yy = abs(Int(y))
                let gg = CalcMath.gcd(l, yy)
                l = gg == 0 ? 0 : l / gg * yy
                g = CalcMath.gcd(g, yy)
            }
            v = Double(f == "GCD" ? g : l)
        case "Int": v = a < 0 ? -floor(-a) : floor(a)
        case "Intg": v = floor(a)
        default: throw CalcParser.Err.syntax
        }
        if abs(v) < 1e-13 { v = 0 }
        if !v.isFinite { throw CalcParser.Err.math }
        return .s(Cx(v))
    }
}

// MARK: - maths

enum CalcMath {
    static func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? abs(a) : gcd(b, a % b) }

    static func fact(_ n: Double) throws -> Double {
        if n < 0 || n > 170 || n != n.rounded() { throw CalcParser.Err.math }
        var r = 1.0
        var k = 2.0
        while k <= n { r *= k; k += 1 }
        return r
    }
    static func perm(_ n: Double, _ r: Double) throws -> Double {
        guard n == n.rounded(), r == r.rounded(), n >= 0, r >= 0, r <= n else { throw CalcParser.Err.math }
        var v = 1.0
        var k = n - r + 1
        while k <= n { v *= k; k += 1 }
        return v
    }
    static func comb(_ n: Double, _ r: Double) throws -> Double { try perm(n, r) / (try fact(r)) }

    /// ∫ from a to b: adaptive Gauss–Kronrod (15 points)
    static func integrate(_ f: (Double) throws -> Double, _ a: Double, _ b: Double) throws -> Double {
        if a == b { return 0 }
        let xgk: [Double] = [0.991455371120812639, 0.949107912342758525, 0.864864423359769073, 0.741531185599394440, 0.586087235467691130, 0.405845151377397167, 0.207784955007898468, 0]
        let wgk: [Double] = [0.022935322010529225, 0.063092092629978553, 0.104790010322250184, 0.140653259715525919, 0.169004726639267903, 0.190350578064785410, 0.204432940075298892, 0.209482141084727828]
        let wg: [Double] = [0.129484966168869693, 0.279705391489276668, 0.381830050505118945, 0.417959183673469388]
        var evals = 0
        func gk(_ lo: Double, _ hi: Double) throws -> (Double, Double) {
            let c = (lo + hi) / 2, h = (hi - lo) / 2
            let fc = try f(c)
            var k = fc * wgk[7], g = fc * wg[3]
            for j in 0..<7 {
                let dx = h * xgk[j]
                let s = try f(c - dx) + f(c + dx)
                k += wgk[j] * s
                if j % 2 == 1 { g += wg[j / 2] * s }
            }
            evals += 15
            return (k * h, abs((k - g) * h))
        }
        func rec(_ lo: Double, _ hi: Double, _ depth: Int) throws -> Double {
            let (v, err) = try gk(lo, hi)
            if err < 1e-11 * max(1, abs(v)) || depth > 18 || evals > 200_000 { return v }
            let m = (lo + hi) / 2
            return try rec(lo, m, depth + 1) + rec(m, hi, depth + 1)
        }
        let v = try rec(a, b, 0)
        guard v.isFinite else { throw CalcParser.Err.math }
        return v
    }

    /// d/dx at a point (central differences, Richardson)
    static func derivative(_ f: (Double) throws -> Double, _ x: Double) throws -> Double {
        var h = 1e-2 * max(1, abs(x))
        var table: [[Double]] = []
        for i in 0..<6 {
            let d = (try f(x + h) - f(x - h)) / (2 * h)
            var row = [d]
            for j in 0..<i {
                let p = Foundation.pow(4, Double(j + 1))
                row.append((p * row[j] - table[i - 1][j]) / (p - 1))
            }
            table.append(row)
            h /= 2
        }
        let v = table.last!.last!
        guard v.isFinite else { throw CalcParser.Err.math }
        return abs(v) < 1e-10 ? 0 : v
    }

    /// SOLVE: a root of f near a guess (Newton, then a widening search with bisection)
    static func solve(_ f: (Double) throws -> Double, guess: Double) throws -> Double {
        var x = guess
        for _ in 0..<80 {
            let y = try f(x)
            if abs(y) < 1e-14 { return clean(x) }
            let h = 1e-6 * max(1, abs(x))
            let d = (try f(x + h) - f(x - h)) / (2 * h)
            if d == 0 || !d.isFinite { break }
            let nx = x - y / d
            if !nx.isFinite { break }
            if abs(nx - x) < 1e-13 * max(1, abs(x)) { x = nx; let fx = abs(try f(x)); if fx < 1e-8 * max(1, abs(y)) || fx < 1e-9 { return clean(x) }; break }
            x = nx
        }
        if (try? f(x)).map({ abs($0) < 1e-9 }) == true { return clean(x) }
        // look for a change of sign around the guess, then halve the gap
        var step = max(1, abs(guess)) * 0.01
        let lo = guess
        let flo = try f(lo)
        for _ in 0..<60 {
            for hi in [guess + step, guess - step] {
                if let fhi = try? f(hi), fhi.isFinite, flo.isFinite, fhi * flo <= 0 {
                    var a = lo, b = hi, fa = flo
                    for _ in 0..<200 {
                        let m = (a + b) / 2
                        let fm = try f(m)
                        if fm == 0 || abs(b - a) < 1e-14 * max(1, abs(m)) { return clean(m) }
                        if fa * fm < 0 { b = m } else { a = m; fa = fm }
                    }
                    return clean((a + b) / 2)
                }
            }
            step *= 1.6
        }
        throw CalcParser.Err.math
    }
    static func clean(_ x: Double) -> Double { abs(x - x.rounded()) < 1e-10 ? x.rounded() : x }

    // ---- equations

    /// n linear equations in n unknowns: rows of [a1 … an, c]
    static func simultaneous(_ rows: [[Double]]) -> [Double]? {
        var m = rows
        let n = m.count
        for c in 0..<n {
            guard let p = (c..<n).max(by: { abs(m[$0][c]) < abs(m[$1][c]) }), abs(m[p][c]) > 1e-12 else { return nil }
            m.swapAt(c, p)
            for r in 0..<n where r != c {
                let k = m[r][c] / m[c][c]
                for j in c...n { m[r][j] -= k * m[c][j] }
            }
        }
        return (0..<n).map { clean(m[$0][n] / m[$0][$0]) }
    }

    /// the roots of a polynomial (highest power first), complex too
    static func polyRoots(_ coef: [Double]) -> [Cx]? {
        var c = coef
        while let f = c.first, f == 0 { c.removeFirst() }
        let n = c.count - 1
        guard n >= 1 else { return nil }
        if n == 1 { return [Cx(-c[1] / c[0])] }
        if n == 2 {
            let a = c[0], b = c[1], cc = c[2]
            let d = b * b - 4 * a * cc
            if d >= 0 {
                let q = -0.5 * (b + (b >= 0 ? 1 : -1) * Foundation.sqrt(d))
                let r1 = q / a, r2 = q == 0 ? 0 : cc / q
                return [Cx(clean(max(r1, r2))), Cx(clean(min(r1, r2)))]
            }
            return [Cx(-b / (2 * a), Foundation.sqrt(-d) / (2 * a)), Cx(-b / (2 * a), -Foundation.sqrt(-d) / (2 * a))]
        }
        // Durand–Kerner
        let lead = c[0]
        let mon = c.map { Cx($0 / lead) }
        var roots = (0..<n).map { Cx.polar(1, 0.4 + 2 * .pi * Double($0) / Double(n)) * Cx(1 + abs(c.last! / lead)) }
        func p(_ z: Cx) -> Cx { mon.reduce(Cx(0)) { $0 * z + $1 } }
        for _ in 0..<500 {
            var change = 0.0
            for i in 0..<n {
                var d = Cx(1)
                for j in 0..<n where j != i { d = d * (roots[i] - roots[j]) }
                if d.abs == 0 { d = Cx(1e-12) }
                let nr = roots[i] - p(roots[i]) / d
                change = max(change, (nr - roots[i]).abs)
                roots[i] = nr
            }
            if change < 1e-15 { break }
        }
        roots = roots.map { r in
            var r = r
            if abs(r.im) < 1e-9 * max(1, abs(r.re)) { r.im = 0 }
            r.re = clean(r.re)
            return r
        }
        return roots.sorted { ($0.im == 0 ? 0 : 1, -$0.re, -$0.im) < ($1.im == 0 ? 0 : 1, -$1.re, -$1.im) }
    }

    /// a polynomial inequality: the x where it holds, as words like "2 < x < 3"
    static func inequality(_ coef: [Double], _ kind: String, format: (Double) -> String) -> String {
        func p(_ x: Double) -> Double { coef.reduce(0) { $0 * x + $1 } }
        let roots = Array(Set((polyRoots(coef) ?? []).filter { $0.im == 0 }.map { $0.re })).sorted()
        let strict = kind == ">" || kind == "<"
        func holds(_ v: Double) -> Bool { kind == ">" ? v > 0 : kind == "<" ? v < 0 : kind == "≥" ? v >= 0 : v <= 0 }
        if roots.isEmpty { return holds(p(0)) ? "All real numbers" : "No solution" }
        // test each gap between roots
        let pts = [-Double.infinity] + roots + [Double.infinity]
        var parts: [(Double, Double)] = []
        for k in 0..<(pts.count - 1) {
            let a = pts[k], b = pts[k + 1]
            let mid = a == -.infinity ? b - 1 : b == .infinity ? a + 1 : (a + b) / 2
            if holds(p(mid)) {
                if let last = parts.last, last.1 == a, !strict { parts[parts.count - 1].1 = b } else { parts.append((a, b)) }
            }
        }
        let op = strict ? "<" : "≤"
        var words: [String] = parts.map { a, b in
            if a == -.infinity && b == .infinity { return "All real numbers" }
            if a == -.infinity { return "x \(op) \(format(b))" }
            if b == .infinity { return "\(format(a)) \(op) x" }
            return "\(format(a)) \(op) x \(op) \(format(b))"
        }
        // ≥ / ≤ also hold where it touches 0
        if !strict {
            for r in roots where !parts.contains(where: { $0.0 <= r && r <= $0.1 }) { words.append("x = \(format(r))") }
        }
        return words.isEmpty ? "No solution" : words.joined(separator: ",  ")
    }

    // ---- statistics

    struct Stats {
        var n = 0.0, meanX = 0.0, sumX = 0.0, sumX2 = 0.0, sx = 0.0, sxPop = 0.0
        var meanY = 0.0, sumY = 0.0, sumY2 = 0.0, sumXY = 0.0, sy = 0.0, syPop = 0.0
        var minX = 0.0, q1 = 0.0, med = 0.0, q3 = 0.0, maxX = 0.0, minY = 0.0, maxY = 0.0
        var a = 0.0, b = 0.0, c = 0.0, r: Double? = nil
    }

    static let regressions = ["1-Variable", "y=a+bx", "y=a+bx+cx²", "y=a+b·ln x", "y=a·e^(bx)", "y=a·b^x", "y=a·x^b", "y=a+b/x"]

    /// rows of (x, y, freq)
    static func stats(_ rows: [(Double, Double, Double)], type: Int) throws -> Stats {
        let data = rows.filter { $0.2 > 0 }
        guard !data.isEmpty else { throw CalcParser.Err.math }
        var s = Stats()
        s.n = data.map { $0.2 }.reduce(0, +)
        s.sumX = data.map { $0.0 * $0.2 }.reduce(0, +)
        s.sumX2 = data.map { $0.0 * $0.0 * $0.2 }.reduce(0, +)
        s.meanX = s.sumX / s.n
        let varX = max(0, s.sumX2 / s.n - s.meanX * s.meanX)
        s.sxPop = Foundation.sqrt(varX)
        s.sx = s.n > 1 ? Foundation.sqrt(varX * s.n / (s.n - 1)) : 0
        // quartiles: medians of the lower and upper halves
        var xs: [Double] = []
        for d in data { for _ in 0..<Int(min(d.2, 100_000)) { xs.append(d.0) } }
        xs.sort()
        func median(_ a: ArraySlice<Double>) -> Double {
            let k = a.count
            guard k > 0 else { return 0 }
            let st = a.startIndex
            return k % 2 == 1 ? a[st + k / 2] : (a[st + k / 2 - 1] + a[st + k / 2]) / 2
        }
        s.minX = xs.first ?? 0
        s.maxX = xs.last ?? 0
        s.med = median(xs[...])
        let half = xs.count / 2
        s.q1 = xs.count > 1 ? median(xs[0..<half]) : s.med
        s.q3 = xs.count > 1 ? median(xs[(xs.count - half)...]) : s.med
        guard type > 0 else { return s }
        s.sumY = data.map { $0.1 * $0.2 }.reduce(0, +)
        s.sumY2 = data.map { $0.1 * $0.1 * $0.2 }.reduce(0, +)
        s.sumXY = data.map { $0.0 * $0.1 * $0.2 }.reduce(0, +)
        s.meanY = s.sumY / s.n
        let varY = max(0, s.sumY2 / s.n - s.meanY * s.meanY)
        s.syPop = Foundation.sqrt(varY)
        s.sy = s.n > 1 ? Foundation.sqrt(varY * s.n / (s.n - 1)) : 0
        s.minY = data.map { $0.1 }.min() ?? 0
        s.maxY = data.map { $0.1 }.max() ?? 0
        // fit a straight line to (u, v), weighted
        func line(_ u: [Double], _ v: [Double], _ w: [Double]) throws -> (Double, Double, Double?) {
            let n = w.reduce(0, +)
            let su = zip(u, w).map(*).reduce(0, +), sv = zip(v, w).map(*).reduce(0, +)
            let suu = zip(zip(u, u).map(*), w).map(*).reduce(0, +), svv = zip(zip(v, v).map(*), w).map(*).reduce(0, +)
            let suv = zip(zip(u, v).map(*), w).map(*).reduce(0, +)
            let sxx = suu - su * su / n, syy = svv - sv * sv / n, sxy = suv - su * sv / n
            guard sxx != 0 else { throw CalcParser.Err.math }
            let b = sxy / sxx, a = (sv - b * su) / n
            let r: Double? = syy > 0 ? sxy / Foundation.sqrt(sxx * syy) : nil
            return (a, b, r)
        }
        let x = data.map { $0.0 }, y = data.map { $0.1 }, w = data.map { $0.2 }
        switch type {
        case 1: (s.a, s.b, s.r) = try line(x, y, w)
        case 2:
            // a + bx + cx²: least squares
            var m = [[Double]](repeating: [Double](repeating: 0, count: 4), count: 3)
            for (xi, (yi, wi)) in zip(x, zip(y, w)) {
                let p = [1, xi, xi * xi]
                for r in 0..<3 { for c in 0..<3 { m[r][c] += wi * p[r] * p[c] }; m[r][3] += wi * p[r] * yi }
            }
            guard let abc = simultaneous(m) else { throw CalcParser.Err.math }
            (s.a, s.b, s.c) = (abc[0], abc[1], abc[2])
            s.r = nil
        case 3:
            guard x.allSatisfy({ $0 > 0 }) else { throw CalcParser.Err.math }
            (s.a, s.b, s.r) = try line(x.map { Foundation.log($0) }, y, w)
        case 4:
            guard y.allSatisfy({ $0 > 0 }) else { throw CalcParser.Err.math }
            let (la, b, r) = try line(x, y.map { Foundation.log($0) }, w)
            (s.a, s.b, s.r) = (Foundation.exp(la), b, r)
        case 5:
            guard y.allSatisfy({ $0 > 0 }) else { throw CalcParser.Err.math }
            let (la, lb, r) = try line(x, y.map { Foundation.log($0) }, w)
            (s.a, s.b, s.r) = (Foundation.exp(la), Foundation.exp(lb), r)
        case 6:
            guard x.allSatisfy({ $0 > 0 }), y.allSatisfy({ $0 > 0 }) else { throw CalcParser.Err.math }
            let (la, b, r) = try line(x.map { Foundation.log($0) }, y.map { Foundation.log($0) }, w)
            (s.a, s.b, s.r) = (Foundation.exp(la), b, r)
        default:
            guard x.allSatisfy({ $0 != 0 }) else { throw CalcParser.Err.math }
            (s.a, s.b, s.r) = try line(x.map { 1 / $0 }, y, w)
        }
        return s
    }

    /// ŷ for an x on the fitted curve
    static func estimateY(_ s: Stats, type: Int, x: Double) -> Double {
        switch type {
        case 1: return s.a + s.b * x
        case 2: return s.a + s.b * x + s.c * x * x
        case 3: return s.a + s.b * Foundation.log(x)
        case 4: return s.a * Foundation.exp(s.b * x)
        case 5: return s.a * Foundation.pow(s.b, x)
        case 6: return s.a * Foundation.pow(x, s.b)
        default: return s.a + s.b / x
        }
    }

    // ---- distributions

    static func normalPD(_ x: Double, _ s: Double, _ m: Double) -> Double { Foundation.exp(-Foundation.pow((x - m) / s, 2) / 2) / (s * Foundation.sqrt(2 * .pi)) }
    static func phi(_ z: Double) -> Double { 0.5 * erfc(-z / Foundation.sqrt(2)) }
    static func normalCD(_ lo: Double, _ hi: Double, _ s: Double, _ m: Double) -> Double { phi((hi - m) / s) - phi((lo - m) / s) }
    /// the x with this much area to its left
    static func inverseNormal(_ p: Double, _ s: Double, _ m: Double) throws -> Double {
        guard p > 0, p < 1, s > 0 else { throw CalcParser.Err.math }
        // Acklam's approximation, then two Newton steps
        let a = [-3.969683028665376e+01, 2.209460984245205e+02, -2.759285104469687e+02, 1.383577518672690e+02, -3.066479806614716e+01, 2.506628277459239e+00]
        let b = [-5.447609879822406e+01, 1.615858368580409e+02, -1.556989798598866e+02, 6.680131188771972e+01, -1.328068155288572e+01]
        let c = [-7.784894002430293e-03, -3.223964580411365e-01, -2.400758277161838e+00, -2.549732539343734e+00, 4.374664141464968e+00, 2.938163982698783e+00]
        let d = [7.784695709041462e-03, 3.224671290700398e-01, 2.445134137142996e+00, 3.754408661907416e+00]
        var z: Double
        if p < 0.02425 {
            let q = Foundation.sqrt(-2 * Foundation.log(p))
            z = (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1)
        } else if p > 1 - 0.02425 {
            let q = Foundation.sqrt(-2 * Foundation.log(1 - p))
            z = -(((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1)
        } else {
            let q = p - 0.5, r = q * q
            z = (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q / (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1)
        }
        for _ in 0..<2 { z -= (phi(z) - p) / (Foundation.exp(-z * z / 2) / Foundation.sqrt(2 * .pi)) }
        return m + s * z
    }
    static func binomialPD(_ k: Double, _ n: Double, _ p: Double) throws -> Double {
        guard n >= 0, n == n.rounded(), p >= 0, p <= 1 else { throw CalcParser.Err.math }
        guard k >= 0, k <= n, k == k.rounded() else { return 0 }
        if p == 0 { return k == 0 ? 1 : 0 }
        if p == 1 { return k == n ? 1 : 0 }
        let ln: Double = lgamma(n + 1) - lgamma(k + 1) - lgamma(n - k + 1)
        let lp: Double = k * Foundation.log(p)
        let lq: Double = (n - k) * Foundation.log(1 - p)
        return Foundation.exp(ln + lp + lq)
    }
    static func binomialCD(_ lo: Double, _ hi: Double, _ n: Double, _ p: Double) throws -> Double {
        var s = 0.0
        var k = max(0, ceil(lo))
        while k <= min(n, floor(hi)) { s += try binomialPD(k, n, p); k += 1 }
        return min(1, s)
    }
    static func poissonPD(_ k: Double, _ mu: Double) throws -> Double {
        guard mu > 0 else { throw CalcParser.Err.math }
        guard k >= 0, k == k.rounded() else { return 0 }
        let a: Double = k * Foundation.log(mu)
        let b: Double = lgamma(k + 1)
        return Foundation.exp(a - mu - b)
    }
    static func poissonCD(_ lo: Double, _ hi: Double, _ mu: Double) throws -> Double {
        var s = 0.0
        var k = max(0, ceil(lo))
        while k <= floor(hi) && k < 100_000 { s += try poissonPD(k, mu); k += 1 }
        return min(1, s)
    }

    // ---- prime factors (FACT)

    static func factor(_ v: Double) -> String? {
        guard v == v.rounded(), v >= 2, v < 1e10 else { return nil }
        var n = Int(v)
        var parts: [(Int, Int)] = []
        var p = 2
        while p * p <= n {
            var k = 0
            while n % p == 0 { n /= p; k += 1 }
            if k > 0 { parts.append((p, k)) }
            p += p == 2 ? 1 : 2
        }
        if n > 1 { parts.append((n, 1)) }
        return parts.map { $0.1 > 1 ? "\($0.0)" + CalcFormat.sup($0.1) : "\($0.0)" }.joined(separator: "×")
    }
}

enum CalcMatrix {
    static func mul(_ a: [[Double]], _ b: [[Double]]) throws -> [[Double]] {
        guard let ac = a.first?.count, ac == b.count, let bc = b.first?.count else { throw CalcParser.Err.dimension }
        return a.map { row in (0..<bc).map { j in (0..<ac).map { row[$0] * b[$0][j] }.reduce(0, +) } }
    }
    static func trn(_ a: [[Double]]) -> [[Double]] {
        guard let c = a.first?.count else { return a }
        return (0..<c).map { j in a.map { $0[j] } }
    }
    static func det(_ a: [[Double]]) throws -> Double {
        let n = a.count
        guard a.allSatisfy({ $0.count == n }), n > 0 else { throw CalcParser.Err.dimension }
        var m = a
        var d = 1.0
        for c in 0..<n {
            guard let p = (c..<n).max(by: { abs(m[$0][c]) < abs(m[$1][c]) }) else { return 0 }
            if abs(m[p][c]) < 1e-14 { return 0 }
            if p != c { m.swapAt(p, c); d = -d }
            d *= m[c][c]
            for r in (c + 1)..<max(c + 1, n) {
                let k = m[r][c] / m[c][c]
                for j in c..<n { m[r][j] -= k * m[c][j] }
            }
        }
        return CalcMath.clean(d)
    }
    static func inverse(_ a: [[Double]]) throws -> [[Double]] {
        let n = a.count
        guard a.allSatisfy({ $0.count == n }) else { throw CalcParser.Err.dimension }
        var m = a.enumerated().map { i, row in row + (0..<n).map { $0 == i ? 1.0 : 0.0 } }
        for c in 0..<n {
            guard let p = (c..<n).max(by: { abs(m[$0][c]) < abs(m[$1][c]) }), abs(m[p][c]) > 1e-14 else { throw CalcParser.Err.math }
            m.swapAt(p, c)
            let k = m[c][c]
            m[c] = m[c].map { $0 / k }
            for r in 0..<n where r != c {
                let f = m[r][c]
                for j in 0..<(2 * n) { m[r][j] -= f * m[c][j] }
            }
        }
        return m.map { Array($0[n...]).map { CalcMath.clean($0) } }
    }
    static func power(_ a: [[Double]], _ e: Int) throws -> [[Double]] {
        if e < 0 { return try power(try inverse(a), -e) }
        guard a.count == a.first?.count else { throw CalcParser.Err.dimension }
        var r = (0..<a.count).map { i in (0..<a.count).map { $0 == i ? 1.0 : 0.0 } }
        for _ in 0..<e { r = try mul(r, a) }
        return r
    }
}

// MARK: - showing answers

enum CalcFormat {
    static func sup(_ n: Int) -> String {
        let m: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "-": "⁻"]
        return String(String(n).compactMap { m[$0] })
    }

    /// 12, 0.5, 3.141592654, 1.5×10¹² — up to 10 significant figures (or Fix / Sci)
    static func decimal(_ v: Double, _ st: CalcSetup) -> String {
        if v.isNaN { return "Math ERROR" }
        if v == 0 { return "0" }
        let a = abs(v)
        if let f = st.fix {
            if a < 1e10 { return String(format: "%.\(f)f", v) }
        }
        if let sc = st.sci { return sci(v, digits: sc) }
        let lowLimit = st.norm == 1 ? 1e-2 : 1e-9
        if a >= lowLimit && a < 1e10 {
            var t = String(format: "%.10g", v)
            if t.contains("e") { t = String(format: "%.9f", v) }
            if t.contains(".") { while t.hasSuffix("0") { t.removeLast() }; if t.hasSuffix(".") { t.removeLast() } }
            return t
        }
        return sci(v, digits: 10)
    }

    static func sci(_ v: Double, digits: Int) -> String {
        if v == 0 { return "0" }
        var e = Int(floor(log10(abs(v))))
        var m = String(format: "%.\(max(0, digits - 1))f", v / pow(10, Double(e)))
        // 9.9999… rounds up to 10: one more power of ten
        if let mv = Double(m), abs(mv) >= 10 { e += 1; m = String(format: "%.\(max(0, digits - 1))f", v / pow(10, Double(e))) }
        if digits == 10, m.contains(".") { while m.hasSuffix("0") { m.removeLast() }; if m.hasSuffix(".") { m.removeLast() } }
        return m + "×10" + sup(e)
    }

    /// engineering: the power of ten a multiple of 3 (shift moves it by 3)
    static func eng(_ v: Double, shift: Int, symbols: Bool) -> String {
        if v == 0 { return "0" }
        var e = Int(floor(log10(abs(v))))
        e = Int(floor(Double(e) / 3)) * 3 + shift * 3
        var m = String(format: "%.9g", v / pow(10, Double(e)))
        if m.contains("e") { m = String(format: "%.6f", v / pow(10, Double(e))) }
        let prefixes: [Int: String] = [12: "T", 9: "G", 6: "M", 3: "k", -3: "m", -6: "μ", -9: "n", -12: "p", -15: "f"]
        if symbols, let p = prefixes[e] { return m + " " + p }
        return e == 0 ? m : m + "×10" + sup(e)
    }

    /// degrees, minutes, seconds
    static func dms(_ v: Double) -> String {
        let neg = v < 0
        var a = abs(v)
        let d = floor(a); a = (a - d) * 60
        let m = floor(a); let s = (a - m) * 60
        var ss = String(format: "%.2f", s)
        if ss.hasSuffix(".00") { ss.removeLast(3) }
        return (neg ? "−" : "") + "\(Int(d))°\(Int(m))′\(ss)″"
    }

    /// the exact form: a fraction, a root or a multiple of π, when the answer is one
    static func exact(_ v: Double, mixed: Bool) -> String? {
        guard v.isFinite, v != v.rounded() else { return nil }
        if let pq = fraction(v, maxDen: 9999) { return frac(pq.0, pq.1, mixed: mixed) }
        // a√b / c
        if let pq = fraction(v * v, maxDen: 999), pq.0 < 1_000_000 {
            let (p, q) = pq
            // v = √(p/q) = √(p·q)/q
            var inner = p * q, outer = 1
            var f = 2
            while f * f <= inner { while inner % (f * f) == 0 { inner /= f * f; outer *= f }; f += 1 }
            if inner > 1 {
                let g = CalcMath.gcd(outer, q)
                let o = outer / g, d = q / g
                let sign = v < 0 ? "−" : ""
                let top = (o == 1 ? "" : "\(o)") + "√\(inner)"
                return sign + (d == 1 ? top : top + "/\(d)")
            }
        }
        // kπ / n
        if let pq = fraction(v / .pi, maxDen: 99), abs(pq.0) < 1000 {
            let (p, q) = pq
            let sign = p < 0 ? "−" : ""
            let k = abs(p) == 1 ? "" : "\(abs(p))"
            return sign + (q == 1 ? "\(k)π" : "\(k)π/\(q)")
        }
        return nil
    }

    static func frac(_ p: Int, _ q: Int, mixed: Bool) -> String {
        let sign = p < 0 ? "−" : ""
        let ap = abs(p)
        if mixed, ap > q { return sign + "\(ap / q) \(ap % q)/\(q)" }
        return sign + "\(ap)/\(q)"
    }

    static func fraction(_ v: Double, maxDen: Int) -> (Int, Int)? {
        guard abs(v) < 1e10 else { return nil }
        var h0 = 0, h1 = 1, k0 = 1, k1 = 0
        var x = abs(v)
        for _ in 0..<30 {
            let a = floor(x)
            guard a < 1e10 else { break }
            let ai = Int(a)
            let h2 = ai * h1 + h0, k2 = ai * k1 + k0
            if k2 > maxDen { break }
            h0 = h1; h1 = h2; k0 = k1; k1 = k2
            if abs(Double(h1) / Double(k1) - abs(v)) < 1e-10 * max(1, abs(v)) {
                return k1 == 1 ? nil : ((v < 0 ? -h1 : h1), k1)
            }
            let f = x - a
            if f < 1e-14 { break }
            x = 1 / f
        }
        return nil
    }

    /// a whole answer the way the screen shows it
    static func show(_ val: CVal, _ st: CalcSetup, exact: Bool) -> String {
        switch val {
        case .s(let c):
            if c.isReal { return number(c.re, st, exact: exact) }
            if st.polar {
                return number(c.abs, st, exact: exact) + "∠" + number(c.arg * (st.angle == 0 ? 180 / .pi : st.angle == 2 ? 200 / .pi : 1), st, exact: exact)
            }
            let re = abs(c.re) < 1e-13 ? "" : number(c.re, st, exact: exact)
            let imAbs = abs(c.im)
            let imS = abs(imAbs - 1) < 1e-13 ? "" : number(imAbs, st, exact: exact)
            if re.isEmpty { return (c.im < 0 ? "−" : "") + imS + "i" }
            return re + (c.im < 0 ? " − " : " + ") + imS + "i"
        case .m(let m):
            return m.map { "[" + $0.map { number($0, st, exact: exact) }.joined(separator: ", ") + "]" }.joined(separator: "\n")
        case .v(let v):
            return "[" + v.map { number($0, st, exact: exact) }.joined(separator: ", ") + "]"
        }
    }

    static func number(_ v: Double, _ st: CalcSetup, exact: Bool) -> String {
        var s = exact && st.fix == nil && st.sci == nil ? (CalcFormat.exact(v, mixed: st.mixed) ?? decimal(v, st)) : decimal(v, st)
        if v < 0, s.hasPrefix("-") { s = "−" + s.dropFirst() }
        if st.digitSep, !s.contains("×"), !s.contains("/") {
            let parts = s.split(separator: Character("."), maxSplits: 1).map(String.init)
            var whole = parts[0]
            let neg = whole.hasPrefix("−")
            if neg { whole.removeFirst() }
            if whole.count > 3, Int(whole) != nil {
                var out = ""
                for (k, ch) in whole.reversed().enumerated() { if k > 0, k % 3 == 0 { out.append(st.commaDecimal ? "." : ",") }; out.append(ch) }
                whole = String(out.reversed())
            }
            s = (neg ? "−" : "") + whole + (parts.count > 1 ? "." + parts[1] : "")
        }
        if st.commaDecimal, !st.digitSep { s = s.replacingOccurrences(of: ".", with: ",") }
        return s
    }

    /// LaTeX for copying
    static func latex(_ s: String) -> String {
        var t = s.replacingOccurrences(of: String(CalcParser.wj), with: "")
        let map: [(String, String)] = [("×10", "\\times10^"), ("×", "\\times "), ("÷", "\\div "), ("−", "-"), ("π", "\\pi "), ("√", "\\sqrt"), ("∫", "\\int"), ("Σ", "\\sum"),
                                       ("²", "^{2}"), ("³", "^{3}"), ("⁻¹", "^{-1}"), ("∠", "\\angle "), ("°", "^\\circ"), ("ᴇ", "\\times10^")]
        for (a, b) in map { t = t.replacingOccurrences(of: a, with: b) }
        return t
    }
}

// MARK: - Base-N (whole numbers, 32-bit)

enum CalcBase {
    static let names = ["DEC", "HEX", "BIN", "OCT"]
    static let radix = [10, 16, 2, 8]

    static func run(_ text: String, base: Int, ans: Int32) throws -> Int32 {
        var p = BaseParser(Array(text), radix: radix[base], ans: ans)
        let v = try p.expr()
        while p.i < p.s.count, p.s[p.i] == ")" { p.i += 1 }
        if p.i < p.s.count { throw CalcParser.Err.syntax }
        return v
    }

    static func show(_ v: Int32, base: Int) -> String {
        switch base {
        case 0: return String(v)
        case 1: return String(UInt32(bitPattern: v), radix: 16).uppercased()
        case 2:
            let b = String(UInt32(bitPattern: v), radix: 2)
            return String(repeating: "0", count: max(0, 16 - b.count)) + b
        default: return String(UInt32(bitPattern: v), radix: 8)
        }
    }

    struct BaseParser {
        let s: [Character]
        var i = 0
        let radix: Int
        let ans: Int32
        init(_ s: [Character], radix: Int, ans: Int32) { self.s = s; self.radix = radix; self.ans = ans }
        func peek(_ t: String) -> Bool { let a = Array(t); return i + a.count <= s.count && Array(s[i..<(i + a.count)]) == a }
        mutating func eat(_ t: String) -> Bool { if peek(t) { i += Array(t).count; return true }; return false }
        mutating func expr() throws -> Int32 {
            // or, xor, xnor lowest, then and, then + −, then × ÷
            var v = try andExpr()
            while true {
                if eat(" xnor ") { v = ~(v ^ (try andExpr())) }
                else if eat(" xor ") { v ^= try andExpr() }
                else if eat(" or ") { v |= try andExpr() }
                else { return v }
            }
        }
        mutating func andExpr() throws -> Int32 {
            var v = try sum()
            while eat(" and ") { v &= try sum() }
            return v
        }
        mutating func sum() throws -> Int32 {
            var v = try prod()
            while true {
                if eat("+") { v = v &+ (try prod()) } else if eat("−") || eat("-") { v = v &- (try prod()) } else { return v }
            }
        }
        mutating func prod() throws -> Int32 {
            var v = try unary()
            while true {
                if eat("×") { v = v &* (try unary()) }
                else if eat("÷") { let d = try unary(); if d == 0 { throw CalcParser.Err.math }; v /= d }
                else { return v }
            }
        }
        mutating func unary() throws -> Int32 {
            if eat("−") || eat("-") || eat("(−)") { return 0 &- (try unary()) }
            if eat("Not(") { let v = try expr(); _ = eat(")"); return ~v }
            if eat("Neg(") { let v = try expr(); _ = eat(")"); return 0 &- v }
            if eat("(") { let v = try expr(); _ = eat(")"); return v }
            if eat("Ans") { return ans }
            // a number in this base, or with its own mark (d h b o)
            var r = radix
            if let m = ["d": 10, "h": 16, "b": 2, "o": 8].first(where: { peek($0.key) }), i + 1 < s.count, s[i + 1].isHexDigit { r = m.value; i += 1 }
            let st = i
            while i < s.count, let d = s[i].hexDigitValue, d < r { i += 1 }
            guard i > st, let u = UInt32(String(s[st..<i]), radix: r) ?? (r == 10 ? Int32(String(s[st..<i])).map { UInt32(bitPattern: $0) } : nil) else { throw CalcParser.Err.syntax }
            return Int32(bitPattern: u)
        }
    }
}
