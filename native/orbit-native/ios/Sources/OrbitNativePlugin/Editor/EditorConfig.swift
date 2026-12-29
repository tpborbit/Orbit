import UIKit
import Foundation
import OrbitInk

/// What the web app hands the native editor when it opens a document.
struct EditorConfig {
    struct InkOpt { var color: String; var size: Double; var sizes: [Double] }

    let docId: String
    /// layers above the first (bottom to top): id, name, hidden, locked
    var layers: [[String: Any]] = []
    /// a whiteboard (one big canvas): no pages, tabs or page menu
    var board = false
    var title: String
    /// its file is still coming in: { name, words, part?, failed? }
    var importing: [String: Any]?
    var pages: [EdPage]
    var invert: Bool
    var inputMode: String
    /// the user's toolbar: tools in order (Settings → Toolbar)
    var toolbar: [String]
    var inputMode2: String = ""
    /// Orbit's accent colour and theme (the toolbar looks like the web app's)
    var accent: String
    /// the theme's colours by name (accent, bg, panel, text, pDark…), for "theme:<name>" bar colours
    var themePalette: [String: String] = [:]
    let darkUI: Bool
    /// the classic toolbar's other options: palettes, palette sets, custom colours, laser…
    var options: [String: Any]
    /// the Open tab: documents you have open, in your order
    var openDocs: [(id: String, title: String)]
    /// each open notebook's folder colour (the dot on its tab)
    var openDocColors: [String: String] = [:]
    /// pages waiting on the page clipboard
    var pageClip: Int
    /// where the toolbar sits (the web's choice on this device): top / bottom / left / right
    var toolbarSide: String
    /// desk pets walking over the editor (Cute mode)
    var pets: [String]
    /// your own toolbar icons ("tool:pen" → picture)
    var customIcons: [String: UIImage]
    let startPageId: String?
    let paper: String
    var tool: String
    var penType: InkTool
    var ink: [InkTool: InkOpt]
    var inkPalette: [String]
    var highlighterPalette: [String]
    var laserMode = "fade"
    var eraserMode: String
    /// what the eraser takes: all, pen (pens and pencils), highlighter or shapes
    var eraserOnly = "all"
    var eraserSize: Double
    let highlighterStraight: Bool
    /// Settings → Pressure sensitivity (off: new ink is even) and Snap to grid
    var usePressure = true
    var snapToGrid = false
    /// text tool: variant, colour, fontSize, font
    var text: [String: Any]
    /// shape tool: kind, stroke, fill, strokeWidth, radius
    var shape: [String: Any]

    init?(_ d: [String: Any]) {
        guard let docId = d["docId"] as? String, let pageList = d["pages"] as? [[String: Any]] else { return nil }
        self.docId = docId
        layers = d["layers"] as? [[String: Any]] ?? []
        board = d["board"] as? Bool ?? false
        title = d["title"] as? String ?? ""
        importing = d["importing"] as? [String: Any]
        pages = pageList.compactMap { EdPage($0, docId: docId) }
        invert = d["invert"] as? Bool ?? false
        usePressure = d["pressure"] as? Bool ?? true
        snapToGrid = d["snapToGrid"] as? Bool ?? false
        inputMode = OrbitDevice.inputMode(d["inputMode"] as? String ?? "pencil-write-finger-nav")
        toolbar = d["toolbar"] as? [String] ?? []
        pageClip = Int(num(d["pageClip"], 0))
        toolbarSide = d["toolbarSide"] as? String ?? "top"
        pets = d["pets"] as? [String] ?? []
        customIcons = (d["customIcons"] as? [String: String] ?? [:]).compactMapValues { Data(base64Encoded: $0).flatMap { UIImage(data: $0) } }
        openDocs = (d["openDocs"] as? [[String: Any]] ?? []).map { ($0["id"] as? String ?? "", $0["title"] as? String ?? "") }
        for o in d["openDocs"] as? [[String: Any]] ?? [] { if let id = o["id"] as? String, let c = o["color"] as? String, !c.isEmpty { openDocColors[id] = c } }
        let theme = d["theme"] as? [String: Any] ?? [:]
        accent = theme["accent"] as? String ?? "#ff5fa2"
        themePalette = theme["palette"] as? [String: String] ?? [:]
        darkUI = theme["dark"] as? Bool ?? true
        startPageId = d["startPageId"] as? String
        paper = d["paper"] as? String ?? "white"
        let t = d["tools"] as? [String: Any] ?? [:]
        tool = t["tool"] as? String ?? "fountain"
        penType = InkTool(rawValue: t["penType"] as? String ?? "fountain") ?? .fountain
        var ink: [InkTool: InkOpt] = [:]
        let rawInk = t["ink"] as? [String: Any] ?? [:]
        for tool in InkTool.allCases {
            let o = rawInk[tool.rawValue] as? [String: Any] ?? [:]
            let sizes = (o["sizes"] as? [Any])?.map { num($0) } ?? []
            let def: Double = tool == .highlighter ? 16 : tool == .brush ? 7 : 2.2
            ink[tool] = InkOpt(color: o["color"] as? String ?? (tool == .highlighter ? "#ffcc00" : "#1d1d1f"),
                               size: num(o["size"], def),
                               sizes: sizes.count == 3 ? sizes : [def * 0.7, def, def * 1.6])
        }
        self.ink = ink
        inkPalette = t["inkPalette"] as? [String] ?? ["#1d1d1f", "#ff3b30", "#0a84ff", "#34c759", "#bf5af2", "#ff9500"]
        highlighterPalette = t["highlighterPalette"] as? [String] ?? ["#ffcc00", "#34c759", "#5ac8fa", "#ff6482", "#bf5af2", "#ff9500"]
        let e = t["eraser"] as? [String: Any] ?? [:]
        eraserMode = e["mode"] as? String ?? "stroke"
        eraserOnly = e["only"] as? String ?? "all"
        eraserSize = num(e["size"], 14)
        highlighterStraight = t["highlighterStraight"] as? Bool ?? true
        options = t["options"] as? [String: Any] ?? [:]
        if let laser = options["laser"] as? [String: Any] { laserMode = laser["mode"] as? String ?? "fade" }
        text = t["text"] as? [String: Any] ?? ["variant": "text", "color": "#1d1d1f", "fontSize": 20, "font": "sans"]
        shape = t["shape"] as? [String: Any] ?? ["kind": "rect", "stroke": "#1d1d1f", "fill": "", "strokeWidth": 2, "radius": 6]
    }

    /// the tool settings to remember (sent back when the editor closes)
    func toolsJSON() -> [String: Any] {
        var ink: [String: Any] = [:]
        for (k, v) in self.ink { ink[k.rawValue] = ["color": v.color, "size": v.size, "sizes": v.sizes] }
        var o = options
        o["laser"] = ["mode": laserMode]
        var out: [String: Any] = ["tool": tool, "penType": penType.rawValue, "ink": ink, "eraser": ["mode": eraserMode, "size": eraserSize, "only": eraserOnly], "text": text, "shape": shape,
                "options": o, "toolbar": toolbar]
        // (an iPhone's choice stays on the iPhone)
        if !OrbitDevice.phone { out["inputMode"] = inputMode }
        return out
    }
}
