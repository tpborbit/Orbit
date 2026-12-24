import UIKit

/*
 * The pictures of the three focus rooms, all original and drawn in code: the Timer's dial, the Cookie oven and the
 * Café. Every room is seen through the same round window (a 1000 × 1000 box, clipped to a circle), so switching
 * rooms changes only what is in the window.
 */

/// the three rooms (the stored names are the ones the Focus page has always used)
enum FocusRoomKind: String, CaseIterable {
    case timer, cookie, cafe, video

    var title: String {
        switch self {
        case .timer: return "Timer"
        case .cookie: return "Cookie oven"
        case .cafe: return "Café"
        case .video: return "Study with me"
        }
    }

    /// the room you're in, remembered on this iPad (the Focus page and the notebook's panel share it)
    static var chosen: FocusRoomKind {
        get {
            let d = UserDefaults.standard
            if let k = d.string(forKey: "orbit-focus-look").flatMap({ FocusRoomKind(rawValue: $0) }) { return k }
            // the notebook's panel used to remember its Café tab by itself
            return d.integer(forKey: "orbit-focus-tab") == 1 ? .cafe : .timer
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "orbit-focus-look") }
    }

    /// the soft light behind the window
    func glow(_ t: ShellTheme) -> UIColor {
        switch self {
        case .timer: return FocusDial.color(t)
        case .cookie: return UIColor(red: 0.90, green: 0.59, blue: 0.31, alpha: 1)
        case .cafe: return UIColor(red: 0.59, green: 0.43, blue: 0.27, alpha: 1)
        case .video: return UIColor(red: 0.45, green: 0.38, blue: 0.78, alpha: 1)
        }
    }
}

/// where a session is; every room goes through the same ones
enum FocusPhase: Equatable {
    case ready, running, paused, finished, onBreak, breakPaused
    var isBreak: Bool { self == .onBreak || self == .breakPaused }
}

/// everything a picture depends on
struct FocusSceneState: Equatable {
    var room = FocusRoomKind.timer
    var phase = FocusPhase.ready
    /// 0…1 of the session gone
    var progress: CGFloat = 0
    var cookie = "chip"
    var sprinkles: CGFloat = 0
    var seed = 7
    var drink = "latte"
    var name = ""
    var rain = false
    var fire = false
    var hour = 12
    /// Study with me: the video whose picture is on the screen (and when that picture has arrived)
    var video = ""
    var pictured = false
    /// that video is playing now (the screen shows a pause button)
    var playing = false
}

enum FocusScenes {
    // MARK: small helpers (the same words the drawings are written in)

    static func hx(_ v: Int, _ a: CGFloat = 1) -> UIColor {
        let r = CGFloat((v >> 16) & 255) / 255
        let g = CGFloat((v >> 8) & 255) / 255
        let b = CGFloat(v & 255) / 255
        return UIColor(red: r, green: g, blue: b, alpha: a)
    }

    static func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var r0: CGFloat = 0, g0: CGFloat = 0, b0: CGFloat = 0, a0: CGFloat = 0
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        a.getRed(&r0, green: &g0, blue: &b0, alpha: &a0)
        b.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        return UIColor(red: r0 + (r1 - r0) * t, green: g0 + (g1 - g0) * t, blue: b0 + (b1 - b0) * t, alpha: a0 + (a1 - a0) * t)
    }

    static func ellipse(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: UIColor) {
        c.setFillColor(color.cgColor)
        c.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    }

    static func rounded(_ c: CGContext, _ r: CGRect, _ radius: CGFloat, _ color: UIColor) {
        c.addPath(UIBezierPath(roundedRect: r, cornerRadius: radius).cgPath)
        c.setFillColor(color.cgColor)
        c.fillPath()
    }

    private static func gradient(_ stops: [(CGFloat, UIColor)]) -> CGGradient? {
        let colors: [CGColor] = stops.map { $0.1.cgColor }
        let places: [CGFloat] = stops.map { $0.0 }
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: places)
    }

    /// a top to bottom shade inside a path
    static func shade(_ c: CGContext, _ path: CGPath, _ y0: CGFloat, _ y1: CGFloat, _ stops: [(CGFloat, UIColor)]) {
        guard let g = gradient(stops) else { return }
        c.saveGState()
        c.addPath(path)
        c.clip()
        c.drawLinearGradient(g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }

    /// a round light (or shadow), fading out at its edge
    static func light(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ stops: [(CGFloat, UIColor)]) {
        guard let g = gradient(stops) else { return }
        let p = CGPoint(x: x, y: y)
        c.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
    }

    static func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath {
        CGPath(rect: CGRect(x: x, y: y, width: w, height: h), transform: nil)
    }

    static func line(_ c: CGContext, _ pts: [CGPoint]) {
        guard let first = pts.first else { return }
        c.move(to: first)
        for p in pts.dropFirst() { c.addLine(to: p) }
        c.strokePath()
    }

    private static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    // MARK: a whole picture

    static func draw(_ s: FocusSceneState, in rect: CGRect, theme t: ShellTheme, _ c: CGContext) {
        let k = min(rect.width, rect.height) / 1000
        c.saveGState()
        c.translateBy(x: rect.midX - 500 * k, y: rect.midY - 500 * k)
        c.scaleBy(x: k, y: k)
        switch s.room {
        case .timer: FocusDial.draw(s, t, c)
        case .cookie: if s.phase == .finished || s.phase.isBreak { counter(s, c) } else { oven(s, c) }
        case .cafe: cafe(s, c)
        case .video: study(s, c)
        }
        c.restoreGState()
    }

    static func image(_ s: FocusSceneState, size: CGFloat, theme: ShellTheme) -> UIImage {
        let r = CGRect(x: 0, y: 0, width: size, height: size)
        return UIGraphicsImageRenderer(size: r.size).image { draw(s, in: r, theme: theme, $0.cgContext) }
    }

    /// where steam rises in this picture (in the 1000 box), or nil
    static func steam(_ s: FocusSceneState) -> (at: CGPoint, height: CGFloat)? {
        switch s.room {
        case .timer, .video: return nil
        case .cookie:
            if s.phase == .finished || (s.phase.isBreak && s.sprinkles == 0) { return (at: pt(500, 580), height: 250) }
            guard s.phase == .running, s.progress > 0.03 else { return nil }
            return (at: pt(500, 530), height: 200)
        case .cafe:
            guard s.phase == .running, s.progress < 0.92 else { return nil }
            return (at: pt(520, 836 - CafeCup.height(s.drink)), height: 170)
        }
    }

    /// Study with me: a screen in an evening room
    private static func study(_ s: FocusSceneState, _ c: CGContext) {
        window(c, rim: hx(0x3B3352)) {
            shade(c, box(0, 0, 1000, 1000), 0, 1000, [(0, hx(0x2A2146)), (1, hx(0x43305A))])
            light(c, 500, 430, 560, [(0, hx(0x8F7BFF, 0.55)), (1, hx(0x8F7BFF, 0))])
            shade(c, box(0, 730, 1000, 270), 730, 1000, [(0, hx(0x7A4F38)), (1, hx(0x412820))])
            FocusBig.screen(s, CGRect(x: 170, y: 270, width: 660, height: 371), c)
            rounded(c, CGRect(x: 120, y: 770, width: 170, height: 34), 8, hx(0x5B86AD))
            rounded(c, CGRect(x: 134, y: 738, width: 150, height: 32), 8, hx(0xE0B25C))
            rounded(c, CGRect(x: 736, y: 716, width: 92, height: 92), 16, hx(0xF4EADB))
            ellipse(c, 782, 718, 44, 11, hx(0x6B4027))
        }
    }

    /// the round window every room is seen through
    private static func window(_ c: CGContext, rim: UIColor, _ inside: () -> Void) {
        ellipse(c, 500, 500, 500, 500, rim)
        c.saveGState()
        c.addEllipse(in: CGRect(x: 38, y: 38, width: 924, height: 924))
        c.clip()
        inside()
        c.restoreGState()
        c.setLineWidth(10)
        c.setStrokeColor(UIColor(white: 0, alpha: 0.18).cgColor)
        c.strokeEllipse(in: CGRect(x: 40, y: 40, width: 920, height: 920))
        c.setLineWidth(3)
        c.setStrokeColor(UIColor(white: 1, alpha: 0.35).cgColor)
        c.strokeEllipse(in: CGRect(x: 2, y: 2, width: 996, height: 996))
    }

    // MARK: the Cookie oven

    private static let enamel = hx(0xEADFD0)

    /// through the oven's door: the cookie on its tray, the light warmer while it bakes
    private static func oven(_ s: FocusSceneState, _ c: CGContext) {
        let lit: CGFloat = s.phase == .running ? 1 : s.phase == .paused ? 0.55 : 0.35
        window(c, rim: enamel) {
            let top = mix(hx(0x211712), hx(0x4D2614), lit)
            let mid = mix(hx(0x33211A), hx(0x85401C), lit)
            let low = mix(hx(0x291A14), hx(0x9E4517), lit)
            shade(c, box(0, 0, 1000, 1000), 0, 1000, [(0, top), (0.6, mid), (1, low)])
            // the back wall and the lamp above
            let warm = UIColor(red: 1, green: 0.72, blue: 0.42, alpha: 0.05 + 0.07 * lit)
            rounded(c, CGRect(x: 170, y: 150, width: 660, height: 430), 40, warm)
            let lamp = UIColor(red: 1, green: 0.82, blue: 0.52, alpha: 1)
            light(c, 500, 120, 620, [(0, lamp.withAlphaComponent(0.34 * lit + 0.10)), (1, lamp.withAlphaComponent(0))])
            // shelf runners
            c.setLineCap(.round)
            c.setLineWidth(7)
            c.setStrokeColor(UIColor(red: 1, green: 0.86, blue: 0.7, alpha: 0.13).cgColor)
            for y in [330, 470] as [CGFloat] {
                line(c, [pt(40, y + 40), pt(172, y)])
                line(c, [pt(960, y + 40), pt(828, y)])
            }
            // the glowing element
            let heat = UIColor(red: 1, green: 0.5, blue: 0.16, alpha: 1)
            light(c, 500, 985, 560, [(0, heat.withAlphaComponent(0.75 * lit)), (1, heat.withAlphaComponent(0))])
            c.setLineWidth(16)
            c.setStrokeColor(mix(hx(0x593326), hx(0xFF8C33), lit).cgColor)
            line(c, [pt(230, 892), pt(770, 892)])
            // the rack
            c.setLineWidth(7)
            c.setStrokeColor(UIColor(red: 0.88, green: 0.8, blue: 0.73, alpha: 0.45).cgColor)
            for i in 0..<13 {
                let x = CGFloat(i) * 70 - 420
                line(c, [pt(500 + x * 0.86, 560), pt(500 + x * 1.2, 842)])
            }
            c.setLineWidth(10)
            c.setStrokeColor(UIColor(red: 0.92, green: 0.85, blue: 0.78, alpha: 0.6).cgColor)
            line(c, [pt(0, 846), pt(1000, 846)])
            // the tray and its paper
            for (y, col) in [(826, hx(0x4E4640)), (806, hx(0x857A71))] as [(CGFloat, UIColor)] {
                c.addPath(tray(y))
                c.setFillColor(col.cgColor)
                c.fillPath()
            }
            let paper = CGMutablePath()
            paper.addLines(between: [pt(232, 594), pt(768, 594), pt(836, 782), pt(164, 782)])
            paper.closeSubpath()
            shade(c, paper, 594, 782, [(0, mix(hx(0xB89E80), hx(0xF2C78C), lit)), (1, mix(hx(0xCCB394), hx(0xFFDEA8), lit))])
            CookieKinds.draw(s.cookie, p: s.progress, at: pt(500, 668), r: 214, seed: s.seed, squash: 0.56, in: c)
            // one soft reflection on the glass
            c.saveGState()
            c.translateBy(x: 230, y: 210)
            c.rotate(by: -0.62)
            rounded(c, CGRect(x: -150, y: -34, width: 300, height: 40), 20, UIColor(white: 1, alpha: 0.10))
            rounded(c, CGRect(x: -95, y: 28, width: 190, height: 20), 10, UIColor(white: 1, alpha: 0.07))
            c.restoreGState()
        }
    }

    private static func tray(_ y: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: pt(212, y - 230))
        p.addQuadCurve(to: pt(184, y - 210), control: pt(190, y - 230))
        p.addLine(to: pt(112, y - 26))
        p.addQuadCurve(to: pt(136, y), control: pt(104, y))
        p.addLine(to: pt(864, y))
        p.addQuadCurve(to: pt(888, y - 26), control: pt(896, y))
        p.addLine(to: pt(816, y - 210))
        p.addQuadCurve(to: pt(788, y - 230), control: pt(810, y - 230))
        p.closeSubpath()
        return p
    }

    /// out of the oven, cooling on a plate (on a break a tap decorates it)
    private static func counter(_ s: FocusSceneState, _ c: CGContext) {
        window(c, rim: enamel) {
            shade(c, box(0, 0, 1000, 1000), 0, 600, [(0, hx(0xF6E7D2)), (1, hx(0xF0D9BB))])
            c.setStrokeColor(UIColor(red: 0.75, green: 0.59, blue: 0.43, alpha: 0.20).cgColor)
            c.setLineWidth(4)
            c.setLineCap(.butt)
            for r in 0..<5 {
                let y = 80 + CGFloat(r) * 96
                line(c, [pt(0, y), pt(1000, y)])
                var x: CGFloat = r % 2 == 0 ? 80 : 0
                while x < 1000 { line(c, [pt(x, y), pt(x, y + 96)]); x += 160 }
            }
            shade(c, box(0, 560, 1000, 440), 560, 1000, [(0, hx(0xB98254)), (1, hx(0x8F5C37))])
            c.setFillColor(UIColor(red: 1, green: 0.92, blue: 0.8, alpha: 0.35).cgColor)
            c.fill(CGRect(x: 0, y: 560, width: 1000, height: 7))
            ellipse(c, 500, 742, 352, 172, UIColor(red: 0.24, green: 0.12, blue: 0.04, alpha: 0.28))
            ellipse(c, 500, 724, 344, 164, hx(0xFBF7F0))
            ellipse(c, 500, 722, 270, 126, hx(0xECE3D5))
            ellipse(c, 500, 727, 264, 121, hx(0xF8F3EA))
            CookieKinds.draw(s.cookie, p: 1, at: pt(500, 690), r: 206, sprinkles: s.phase.isBreak ? s.sprinkles : 0, seed: s.seed, squash: 0.6, in: c)
        }
    }

    // MARK: the Café

    /// what the café's window looks out on, by the real time of day
    private static func sky(_ hour: Int) -> (top: UIColor, low: UIColor, night: Bool, dusk: Bool) {
        if hour >= 5 && hour < 10 { return (hx(0xFFD9B0), hx(0xCFE6F5), false, false) }
        if hour >= 10 && hour < 17 { return (hx(0xA9D3F2), hx(0xEAF5FB), false, false) }
        if hour >= 17 && hour < 19 { return (hx(0xF59A78), hx(0xFFDC9A), false, true) }
        return (hx(0x131D3F), hx(0x35447A), true, false)
    }

    private static func cafe(_ s: FocusSceneState, _ c: CGContext) {
        let k = sky(s.hour), n = k.night
        window(c, rim: n ? hx(0x4A3529) : hx(0x8A5F41)) {
            c.setFillColor((n ? hx(0x4B382D) : hx(0xE9D6BD)).cgColor)
            c.fill(CGRect(x: 0, y: 0, width: 1000, height: 1000))
            let glass = UIBezierPath(roundedRect: CGRect(x: 110, y: 120, width: 780, height: 470), cornerRadius: 26).cgPath
            c.saveGState()
            c.addPath(glass)
            c.clip()
            street(k.top, k.low, night: n, dusk: k.dusk, rain: s.rain, c)
            c.restoreGState()
            // the window's frame
            c.setStrokeColor((n ? hx(0x2C1E17) : hx(0xFBF5EA)).cgColor)
            c.setLineCap(.butt)
            c.setLineWidth(24)
            c.addPath(glass)
            c.strokePath()
            c.setLineWidth(16)
            line(c, [pt(330, 120), pt(330, 590)])
            line(c, [pt(670, 120), pt(670, 590)])
            // the lamp
            c.setLineWidth(5)
            c.setStrokeColor(hx(0x3A322C).cgColor)
            line(c, [pt(500, 0), pt(500, 120)])
            if n || k.dusk { light(c, 500, 200, 420, [(0, hx(0xFFD682, 0.55)), (1, hx(0xFFD682, 0))]) }
            let shadeP = CGMutablePath()
            shadeP.move(to: pt(420, 196))
            shadeP.addQuadCurve(to: pt(500, 104), control: pt(428, 104))
            shadeP.addQuadCurve(to: pt(580, 196), control: pt(572, 104))
            shadeP.closeSubpath()
            c.addPath(shadeP)
            c.setFillColor(hx(0x3F4A43).cgColor)
            c.fillPath()
            ellipse(c, 500, 196, 80, 14, n ? hx(0xFFE9B0) : hx(0x566259))
            table(night: n, c)
            plant(night: n, c)
            if s.fire { candle(c) }
            let left: CGFloat = s.phase == .finished || s.phase.isBreak ? 0 : 1 - s.progress
            CafeCup.draw(s.drink, fill: left, name: s.name, at: pt(520, 850), in: c)
        }
    }

    private static func street(_ top: UIColor, _ low: UIColor, night n: Bool, dusk: Bool, rain: Bool, _ c: CGContext) {
        shade(c, box(110, 120, 780, 470), 120, 590, [(0, top), (1, low)])
        if n {
            ellipse(c, 730, 210, 30, 30, hx(0xF6EFCF))
            ellipse(c, 743, 202, 26, 26, top)
            for i in 0..<24 {
                let r: CGFloat = i % 3 == 0 ? 3.2 : 2
                ellipse(c, CGFloat(130 + (i * 137) % 740), CGFloat(140 + (i * 53) % 190), r, r, UIColor(white: 1, alpha: 0.75))
            }
        } else {
            ellipse(c, dusk ? 440 : 750, dusk ? 440 : 225, 44, 44, hx(0xFFF8D6, 0.9))
        }
        let far = n ? hx(0x232D57) : dusk ? hx(0xC98079) : hx(0xC3D2DE)
        let near = n ? hx(0x1B2447) : dusk ? hx(0xA9636A) : hx(0xA9BCCB)
        c.setFillColor(far.cgColor)
        for (x, y, w) in [(110, 410, 120), (330, 380, 110), (560, 400, 130), (790, 370, 110)] as [(CGFloat, CGFloat, CGFloat)] {
            c.fill(CGRect(x: x, y: y, width: w, height: 240))
        }
        for (i, b) in ([(215, 450, 130), (440, 440, 125), (680, 455, 120)] as [(CGFloat, CGFloat, CGFloat)]).enumerated() {
            c.setFillColor(near.cgColor)
            c.fill(CGRect(x: b.0, y: b.1, width: b.2, height: 200))
            for r in 0..<3 {
                for q in 0..<4 {
                    let on = (r + q + i) % 3 != 0
                    let pane = n ? (on ? hx(0xFFD678, 0.85) : UIColor(white: 1, alpha: 0.06)) : UIColor(white: 1, alpha: 0.35)
                    c.setFillColor(pane.cgColor)
                    c.fill(CGRect(x: b.0 + 14 + CGFloat(q) * 28, y: b.1 + 18 + CGFloat(r) * 38, width: 13, height: 18))
                }
            }
        }
        for (x, y, r) in [(180, 560, 64), (262, 580, 46), (770, 560, 70), (860, 585, 50)] as [(CGFloat, CGFloat, CGFloat)] {
            ellipse(c, x, y, r, r, n ? hx(0x1C3A30) : hx(0x7FAE86))
        }
        guard rain else { return }
        c.setLineCap(.round)
        c.setLineWidth(4)
        c.setStrokeColor(UIColor(red: 0.92, green: 0.96, blue: 0.99, alpha: 0.55).cgColor)
        for i in 0..<60 {
            let x = CGFloat(110 + (i * 97) % 780), y = CGFloat(120 + (i * 61) % 470)
            line(c, [pt(x, y), pt(x - 9, y + 34)])
        }
    }

    private static func table(night n: Bool, _ c: CGContext) {
        let p = CGMutablePath()
        p.move(to: pt(0, 668))
        p.addQuadCurve(to: pt(1000, 668), control: pt(500, 610))
        p.addLine(to: pt(1000, 1000))
        p.addLine(to: pt(0, 1000))
        p.closeSubpath()
        shade(c, p, 630, 1000, [(0, n ? hx(0x7B5135) : hx(0xB9814F)), (1, n ? hx(0x4C2F1E) : hx(0x8A5835))])
        c.setLineWidth(6)
        c.setStrokeColor(UIColor(red: 1, green: 0.88, blue: 0.73, alpha: 0.35).cgColor)
        c.move(to: pt(0, 670))
        c.addQuadCurve(to: pt(1000, 670), control: pt(500, 612))
        c.strokePath()
    }

    private static func plant(night n: Bool, _ c: CGContext) {
        let pot = CGMutablePath()
        pot.move(to: pt(196, 712))
        pot.addLine(to: pt(292, 712))
        pot.addLine(to: pt(280, 800))
        pot.addQuadCurve(to: pt(208, 800), control: pt(244, 810))
        pot.closeSubpath()
        c.addPath(pot)
        c.setFillColor((n ? hx(0xA8583F) : hx(0xC8694F)).cgColor)
        c.fillPath()
        let leaves: [(CGFloat, CGFloat)] = [(-74, -120), (70, -112), (-24, -168), (34, -160), (-104, -56), (100, -52)]
        for (i, d) in leaves.enumerated() {
            let x: CGFloat = 244, y: CGFloat = 712
            c.move(to: pt(x, y))
            c.addQuadCurve(to: pt(x + d.0, y + d.1), control: pt(x + d.0 * 0.1, y + d.1 * 0.9))
            c.addQuadCurve(to: pt(x, y), control: pt(x + d.0 * 0.9, y + d.1 * 0.25))
            c.setFillColor((i % 2 == 1 ? hx(0x4F9A63) : hx(0x3E8453)).cgColor)
            c.fillPath()
        }
    }

    /// the fire's sound is on: a candle on the table
    private static func candle(_ c: CGContext) {
        light(c, 770, 716, 190, [(0, hx(0xFFBE5A, 0.6)), (1, hx(0xFFBE5A, 0))])
        rounded(c, CGRect(x: 742, y: 730, width: 56, height: 74), 12, hx(0xFFF0D7, 0.8))
        c.move(to: pt(770, 672))
        c.addQuadCurve(to: pt(770, 732), control: pt(796, 716))
        c.addQuadCurve(to: pt(770, 672), control: pt(744, 716))
        c.setFillColor(hx(0xFFC45A).cgColor)
        c.fillPath()
    }
}

/// the Timer's dial: 60 fine ticks and an even ring of the time that's left
enum FocusDial {
    /// "Colour" in the Timer: the theme's own, or one of these
    static let colors: [(name: String, hex: Int)] = [("Red", 0xE0554A), ("Orange", 0xE8893A), ("Green", 0x4C9F70), ("Blue", 0x3F7FD9), ("Purple", 0x8A6BD1), ("Pink", 0xDB6A93)]
    static var chosen: String {
        get { UserDefaults.standard.string(forKey: "orbit-focus-ring") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-focus-ring") }
    }
    static func color(_ t: ShellTheme) -> UIColor { colors.first { $0.name == chosen }.map { FocusScenes.hx($0.hex) } ?? t.accent }
    static func breakColor(_ t: ShellTheme) -> UIColor { t.dark ? FocusScenes.hx(0x60BE8C) : FocusScenes.hx(0x469669) }

    static func draw(_ s: FocusSceneState, _ t: ShellTheme, _ c: CGContext) {
        let col = s.phase.isBreak ? breakColor(t) : color(t)
        let mid = CGPoint(x: 500, y: 500)
        func at(_ a: CGFloat, _ r: CGFloat) -> CGPoint { CGPoint(x: 500 + cos(a) * r, y: 500 + sin(a) * r) }
        c.setLineCap(.round)
        for i in 0..<60 {
            let a = CGFloat(i) / 60 * .pi * 2 - .pi / 2
            let big = i % 5 == 0
            c.setStrokeColor(t.text.withAlphaComponent(big ? 0.42 : 0.18).cgColor)
            c.setLineWidth(big ? 5 : 3.5)
            FocusScenes.line(c, [at(a, big ? 372 : 384), at(a, 402)])
        }
        c.setLineWidth(26)
        c.setStrokeColor(t.text.withAlphaComponent(0.08).cgColor)
        c.strokeEllipse(in: CGRect(x: 30, y: 30, width: 940, height: 940))
        let done = s.phase == .finished
        let left: CGFloat = done ? 1 : max(0, min(1, 1 - s.progress))
        let from: CGFloat = -.pi / 2
        let to: CGFloat = from + .pi * 2 * left
        if !done && left > 0.001 {
            let wedge = UIBezierPath()
            wedge.move(to: mid)
            wedge.addArc(withCenter: mid, radius: 350, startAngle: from, endAngle: to, clockwise: true)
            wedge.close()
            c.addPath(left > 0.999 ? CGPath(ellipseIn: CGRect(x: 150, y: 150, width: 700, height: 700), transform: nil) : wedge.cgPath)
            c.setFillColor(col.withAlphaComponent(0.13).cgColor)
            c.fillPath()
        }
        c.setStrokeColor(col.cgColor)
        if left > 0.999 { c.strokeEllipse(in: CGRect(x: 30, y: 30, width: 940, height: 940)) }
        else if left > 0.0005 {
            c.addPath(UIBezierPath(arcCenter: mid, radius: 470, startAngle: from, endAngle: to, clockwise: true).cgPath)
            c.strokePath()
        }
        if done {
            c.setLineWidth(34)
            c.setLineJoin(.round)
            FocusScenes.line(c, [CGPoint(x: 385, y: 510), CGPoint(x: 465, y: 590), CGPoint(x: 625, y: 420)])
        } else {
            c.setLineWidth(9)
            FocusScenes.line(c, [mid, at(to, 330)])
            FocusScenes.ellipse(c, 500, 500, 22, 22, col)
            FocusScenes.ellipse(c, 500, 500, 8, 8, t.bg)
        }
    }
}

/// the round window on screen: draws the room, with steam that rises softly over it
final class FocusSceneView: UIView {
    private(set) var state = FocusSceneState()
    var theme = ShellTheme()
    private var steamKey = ""
    private var steamLayers: [CAShapeLayer] = []
    /// in a big room: the line the cup stands on (from this view's top) and the whole room's size
    var big: (foot: CGFloat, page: CGSize)? {
        didSet {
            if big?.foot == oldValue?.foot, big?.page == oldValue?.page { return }
            steamKey = ""
            setNeedsDisplay()
            steam()
        }
    }
    /// the cookie was tapped (on a break it gets sprinkles)
    var onTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .image
        NotificationCenter.default.addObserver(self, selector: #selector(back), name: UIApplication.didBecomeActiveNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// animations stop while Orbit is away: the steam starts again
    @objc private func back() { steamKey = ""; steam() }
    override func didMoveToWindow() { super.didMoveToWindow(); steamKey = ""; if window != nil { steam() } }
    override func accessibilityActivate() -> Bool { onTap?(); return onTap != nil }

    /// a new picture; another room or moment fades in over the old one, in place
    func show(_ s: FocusSceneState, theme t: ShellTheme, fade: Bool) {
        let look = "\(theme.dark)\(theme.accent)\(theme.bg)" != "\(t.dark)\(t.accent)\(t.bg)"
        guard s != state || look else { return }
        let old = fade && window != nil && bounds.width > 0 ? snapshotView(afterScreenUpdates: false) : nil
        state = s
        theme = t
        setNeedsDisplay()
        steam()
        guard let o = old, let home = superview else { return }
        o.frame = frame
        o.isUserInteractionEnabled = false
        home.insertSubview(o, aboveSubview: self)
        OrbitMotion.fade(0.32, { o.alpha = 0 }, done: { o.removeFromSuperview() })
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        if let g = big { FocusBig.draw(state, in: bounds, foot: g.foot, page: g.page, theme: theme, c); return }
        FocusScenes.draw(state, in: bounds, theme: theme, c)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        steam()
    }

    private func steam() {
        var k = min(bounds.width, bounds.height) / 1000
        var from = FocusScenes.steam(state)
        if let g = big {
            // (worked out in this view's own points: put into the same thousandths)
            let f = FocusBig.steam(state, in: bounds, foot: g.foot, page: g.page)
            k = max(0.2, f?.scale ?? 1)
            from = f.map { (at: CGPoint(x: $0.at.x / k, y: $0.at.y / k), height: $0.height / k) }
        }
        let key = from.map { "\(Int(bounds.width))|\($0.at)|\($0.height)|\(OrbitMotion.reduced)" } ?? ""
        guard key != steamKey else { return }
        steamKey = key
        steamLayers.forEach { $0.removeFromSuperlayer() }
        steamLayers = []
        guard let f = from, bounds.width > 0 else { return }
        for i in 0..<3 {
            let h = f.height * (i == 1 ? 1 : 0.8)
            let x = f.at.x + CGFloat(i - 1) * 70
            let y = f.at.y - (i == 1 ? 30 : 0)
            let p = UIBezierPath()
            p.move(to: CGPoint(x: x * k, y: y * k))
            p.addCurve(to: CGPoint(x: x * k, y: (y - h) * k), controlPoint1: CGPoint(x: (x - 34) * k, y: (y - h * 0.33) * k), controlPoint2: CGPoint(x: (x + 34) * k, y: (y - h * 0.66) * k))
            let l = CAShapeLayer()
            l.path = p.cgPath
            l.strokeColor = UIColor(white: 1, alpha: 0.6).cgColor
            l.fillColor = nil
            l.lineWidth = 14 * k
            l.lineCap = .round
            l.opacity = OrbitMotion.reduced ? 0.45 : 0
            layer.addSublayer(l)
            steamLayers.append(l)
            if OrbitMotion.reduced { continue }
            let start = CACurrentMediaTime() + Double(i) * 1.1
            let o = CAKeyframeAnimation(keyPath: "opacity")
            o.values = [0, 0.75, 0]
            o.duration = 3.6
            o.beginTime = start
            o.repeatCount = .infinity
            let m = CABasicAnimation(keyPath: "transform.translation.y")
            m.fromValue = 14 * k
            m.toValue = -22 * k
            m.duration = 3.6
            m.beginTime = start
            m.repeatCount = .infinity
            l.add(o, forKey: "o")
            l.add(m, forKey: "m")
        }
    }
}
