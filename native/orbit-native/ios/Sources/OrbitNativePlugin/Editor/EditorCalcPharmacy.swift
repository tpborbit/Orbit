import Foundation

/// MENU → D. Pharmacy: the sums a pharmacy / medical student does every day, with units and the working.
///   Dose      weight × mg/kg → one dose, a day's doses, and mL of a liquid of a given strength
///   Drip      volume and time (and the set's drops per mL) → mL/h and drops a minute
///   Dilute    C1·V1 = C2·V2: leave the one you want empty
///   CrCl      Cockcroft–Gault: age, weight, serum creatinine (mg/dL), ×0.85 for women
///   BSA       Mosteller body surface area, with BMI
extension CalculatorView {
    static let pharmNames = ["Dose", "Drip", "Dilute", "CrCl", "BSA"]
    static let pharmCols: [[String]] = [
        ["Weight kg", "mg/kg", "Doses/day", "mg/mL"],
        ["Volume mL", "Time h", "Drops/mL"],
        ["C1", "V1", "C2", "V2"],
        ["Age", "Weight kg", "SCr mg/dL"],
        ["Height cm", "Weight kg"],
    ]

    func pharmacyItems() -> [CalcFormItem] {
        let t = form.pharmType
        var items: [CalcFormItem] = [.segments(CalculatorView.pharmNames, t) { [weak self] i in
            self?.form.pharmType = i
            self?.form.selected = "p:0"
            self?.refreshScreen()
        }]
        if t == 3 {
            items.append(.segments(["Male", "Female"], form.pharmFemale ? 1 : 0) { [weak self] i in self?.form.pharmFemale = i == 1; self?.refreshScreen() })
        }
        let cols = CalculatorView.pharmCols[t]
        items.append(.grid(cols: cols, rows: [], ids: [cols.indices.map { "p:\($0)" }]))
        items.append(.text(pharmacyText() + "\n\nFor studying only. Check every dose with a professional source."))
        return items
    }

    func pharmacyText() -> String {
        let v = (0..<4).map { cellValue("p:\($0)") }
        let r = CalcPharmacy.solve(form.pharmType, v, female: form.pharmFemale)
        return r.map { lines in lines.map { "\($0.0) = \(f($0.1)) \($0.2)".trimmingCharacters(in: .whitespaces) }.joined(separator: "\n") }
            ?? CalcPharmacy.hint(form.pharmType)
    }

    func pharmacySummary() -> String {
        let cols = CalculatorView.pharmCols[form.pharmType]
        let given = cols.indices.compactMap { i in cellValue("p:\(i)").map { "\(cols[i]) \(f($0))" } }.joined(separator: ", ")
        return "\(CalculatorView.pharmNames[form.pharmType])\(form.pharmType == 3 ? (form.pharmFemale ? " (female)" : " (male)") : ""): \(given)\n" + pharmacyText()
    }
}

/// the sums themselves (no UI), so they can be checked on their own
enum CalcPharmacy {
    static func hint(_ t: Int) -> String {
        ["Type the weight and the mg/kg (doses a day and mg/mL if you want them)",
         "Type the volume and the time (drops per mL for drops a minute: 20 for most sets, 60 for micro-drip)",
         "Fill three of C1, V1, C2, V2 and leave the one you want empty",
         "Type age, weight and serum creatinine (mg/dL)",
         "Type height and weight"][t]
    }

    /// [(name, value, unit)], or nil while something needed is missing
    static func solve(_ t: Int, _ v: [Double?], female: Bool) -> [(String, Double, String)]? {
        switch t {
        case 0:
            guard let w = v[0], let k = v[1] else { return nil }
            let dose = w * k
            var out = [("Dose", dose, "mg")]
            if let n = v[2], n > 0 { out.append(("Per day", dose * n, "mg")) }
            if let c = v[3], c > 0 { out.append(("Volume", dose / c, "mL")) }
            return out
        case 1:
            guard let vol = v[0], let h = v[1], h > 0 else { return nil }
            var out = [("Rate", vol / h, "mL/h")]
            if let df = v[2], df > 0 { out.append(("Drops", vol * df / (h * 60), "gtt/min")) }
            return out
        case 2:
            let names = ["C1", "V1", "C2", "V2"]
            let empty = v.indices.filter { v[$0] == nil }
            guard empty.count == 1, let i = empty.first else { return nil }
            let c1 = v[0] ?? 0, v1 = v[1] ?? 0, c2 = v[2] ?? 0, v2 = v[3] ?? 0
            let x: Double
            switch i {
            case 0: guard v1 != 0 else { return nil }; x = c2 * v2 / v1
            case 1: guard c1 != 0 else { return nil }; x = c2 * v2 / c1
            case 2: guard v2 != 0 else { return nil }; x = c1 * v1 / v2
            default: guard c2 != 0 else { return nil }; x = c1 * v1 / c2
            }
            var out = [(names[i], x, "")]
            if i == 3, let v1 = v[1] { out.append(("Add diluent", x - v1, "")) }
            return out
        case 3:
            guard let age = v[0], let w = v[1], let scr = v[2], scr > 0 else { return nil }
            return [("CrCl", (140 - age) * w / (72 * scr) * (female ? 0.85 : 1), "mL/min")]
        case 4:
            guard let h = v[0], let w = v[1], h > 0, w > 0 else { return nil }
            return [("BSA", (h * w / 3600).squareRoot(), "m²"), ("BMI", w / ((h / 100) * (h / 100)), "kg/m²")]
        default: return nil
        }
    }
}
