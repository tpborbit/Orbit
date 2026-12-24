import UIKit

/*
 * The big rooms: on the Focus page the room fills the whole screen (the café with its regulars, the kitchen, a view
 * from the window for the Timer, a study for Study with me). The room itself is drawn by the web app for this exact
 * screen (src/features/cafe/bigRooms.ts); the parts that live (the cup, the cookie and the oven's light, the dial, the
 * video) are drawn here, on the line both sides know: `base`.
 */
enum FocusBig {
    /// full screen, on unless you turned it off
    static var on: Bool {
        get { UserDefaults.standard.object(forKey: "orbit-focus-full") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-focus-full") }
    }
    static let ready = Notification.Name("OrbitBigRoom")
    private static let pictures: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 6
        return c
    }()
    private static var asked: [String: Date] = [:]

    /// the oven's window in a room of this size (keep in step with ovenPlaces in bigRooms.ts)
    static func ovenWindow(_ size: CGSize, base: CGFloat) -> CGRect {
        let u = min(size.width, size.height) / 1000
        let a = size.width * 0.66, b = 690 * u, c = (base - size.height * 0.37) * 1.5
        let ow = min(a, min(b, c))
        let w = ow * 0.86, h = ow * 0.5
        return CGRect(x: size.width / 2 - w / 2, y: base - h, width: w, height: h)
    }

    /// the room's picture, or nil: it's asked for and comes with `ready`
    static func picture(_ room: FocusRoomKind, size: CGSize, base: CGFloat, hour: Int, rain: Bool) -> (key: String, image: UIImage?) {
        let part = hour < 5 || hour >= 19 ? "night" : hour < 10 ? "morning" : hour < 17 ? "day" : "sunset"
        let key = "\(room.rawValue)|\(Int(size.width))x\(Int(size.height))|\(Int(base))|\(part)|\(rain)"
        if let i = pictures.object(forKey: key as NSString) { return (key, i) }
        // (asked again when nothing came)
        if let t = asked[key], Date().timeIntervalSince(t) < 6 { return (key, nil) }
        asked[key] = Date()
        var d: [String: Any] = ["room": room.rawValue == "video" ? "study" : room.rawValue, "key": key]
        d["w"] = Double(Int(size.width))
        d["h"] = Double(Int(size.height))
        d["base"] = Double(Int(base))
        d["hour"] = hour
        d["rain"] = rain
        d["scale"] = Double(UIScreen.main.scale)
        OrbitShell.command("bigRoom", d)
        return (key, nil)
    }

    /// the web app's answer
    static func got(_ d: [String: Any]) {
        guard let key = d["key"] as? String, let b = d["jpg"] as? String else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let data = Data(base64Encoded: b), let raw = UIImage(data: data) else { return }
            let img = raw.preparingForDisplay() ?? raw
            DispatchQueue.main.async {
                pictures.setObject(img, forKey: key as NSString)
                asked[key] = nil
                NotificationCenter.default.post(name: ready, object: key)
            }
        }
    }

    /// before the picture is there: the room's own colour
    static func tint(_ room: FocusRoomKind, hour: Int) -> UIColor {
        let night = hour < 5 || hour >= 19
        switch room {
        case .timer: return night ? FocusScenes.hx(0x1B2A5C) : FocusScenes.hx(0xB9DCF7)
        case .cookie: return night ? FocusScenes.hx(0x5B463A) : FocusScenes.hx(0xF7E8D5)
        case .cafe: return night ? FocusScenes.hx(0x40302A) : FocusScenes.hx(0xEFE0CB)
        case .video: return night ? FocusScenes.hx(0x2F2338) : FocusScenes.hx(0xE0D0B8)
        }
    }

    // MARK: what lives in the room, in a view whose line is `foot` from its top

    static func draw(_ s: FocusSceneState, in b: CGRect, foot: CGFloat, page: CGSize, theme t: ShellTheme, _ c: CGContext) {
        let u = min(page.width, page.height) / 1000
        switch s.room {
        case .cafe:
            let empty = s.phase == .finished || s.phase.isBreak
            let tall = min(foot * 0.6, 390 * u)
            CafeCup.draw(s.drink, fill: empty ? 0 : 1 - s.progress, name: s.name, at: CGPoint(x: b.midX, y: foot), scale: tall / 306, in: c)
        case .cookie:
            oven(s, ovenRect(page: page, in: b, foot: foot), c)
        case .timer:
            let d = min(b.width, foot - 6)
            FocusScenes.ellipse(c, b.midX, foot - d / 2, d / 2, d / 2, UIColor(red: 0.04, green: 0.07, blue: 0.16, alpha: 0.34))
            FocusScenes.draw(s, in: CGRect(x: b.midX - d / 2, y: foot - d, width: d, height: d), theme: t, c)
        case .video:
            screen(s, screenRect(in: b, foot: foot), c)
        }
    }

    private static var pageBase: CGFloat = 0
    /// the frame's own numbers, told once per layout
    static func place(base: CGFloat) { pageBase = base }
    private static func ovenRect(page: CGSize, in b: CGRect, foot: CGFloat) -> CGRect {
        let w = ovenWindow(page, base: pageBase)
        return CGRect(x: b.midX - w.width / 2, y: foot - w.height, width: w.width, height: w.height)
    }

    /// the big screen of the study: 16 to 9
    static func screenRect(in b: CGRect, foot: CGFloat) -> CGRect {
        let room = foot - 34
        let w = min(b.width - 24, room * 16 / 9)
        let h = w * 9 / 16
        return CGRect(x: b.midX - w / 2, y: foot - 26 - h, width: w, height: h)
    }

    /// inside the oven: its warm light, the rack, the tray and the cookie; on a break the plate in front of it
    private static func oven(_ s: FocusSceneState, _ win: CGRect, _ c: CGContext) {
        let out = s.phase == .finished || s.phase.isBreak
        let on = s.phase == .running || s.phase == .paused
        let radius = win.width * 0.032
        let glass = UIBezierPath(roundedRect: win, cornerRadius: radius).cgPath
        c.saveGState()
        c.addPath(glass)
        c.clip()
        let warm: CGFloat = out ? 0 : on ? 0.65 + 0.35 * min(1, s.progress * 2) : 0.35
        c.setFillColor(FocusScenes.mix(FocusScenes.hx(0x24120B), FocusScenes.hx(0x7A3614), warm).cgColor)
        c.fill(win)
        if warm > 0 {
            FocusScenes.light(c, win.midX, win.maxY, win.width * 0.62, [(0, FocusScenes.hx(0xFFB45A, 0.75 * warm)), (1, FocusScenes.hx(0xFFB45A, 0))])
            FocusScenes.light(c, win.midX, win.minY, win.width * 0.4, [(0, FocusScenes.hx(0xFFD79A, 0.45 * warm)), (1, FocusScenes.hx(0xFFD79A, 0))])
        }
        // the racks
        c.setStrokeColor(FocusScenes.hx(0xE6C9A8, out ? 0.25 : 0.5).cgColor)
        c.setLineWidth(max(2, win.width * 0.006))
        for f in [0.36, 0.80] as [CGFloat] {
            let y = win.minY + win.height * f
            FocusScenes.line(c, [CGPoint(x: win.minX, y: y), CGPoint(x: win.maxX, y: y)])
        }
        c.setLineWidth(max(1.5, win.width * 0.003))
        var x = win.minX + win.width * 0.05
        while x < win.maxX {
            let y = win.minY + win.height * 0.80
            FocusScenes.line(c, [CGPoint(x: x, y: y), CGPoint(x: x + (x - win.midX) * 0.06, y: y + win.height * 0.07)])
            x += win.width * 0.05
        }
        if !out {
            let y = win.minY + win.height * 0.80
            FocusScenes.rounded(c, CGRect(x: win.midX - win.width * 0.34, y: y - win.height * 0.075, width: win.width * 0.68, height: win.height * 0.075), 5, FocusScenes.hx(0xB9A898))
            FocusScenes.ellipse(c, win.midX, y - win.height * 0.07, win.width * 0.33, win.height * 0.055, FocusScenes.hx(0xE9D9C4))
            CookieKinds.draw(s.cookie, p: s.phase == .ready ? 0 : s.progress, at: CGPoint(x: win.midX, y: y - win.height * 0.17), r: win.height * 0.38, seed: s.seed, in: c)
        }
        // the shine of the glass
        c.saveGState()
        c.setFillColor(UIColor(white: 1, alpha: 0.06).cgColor)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: win.minX + win.width * 0.08, y: win.minY))
        p.addLine(to: CGPoint(x: win.minX + win.width * 0.26, y: win.minY))
        p.addLine(to: CGPoint(x: win.minX + win.width * 0.10, y: win.maxY))
        p.addLine(to: CGPoint(x: win.minX - win.width * 0.08, y: win.maxY))
        p.closeSubpath()
        c.addPath(p)
        c.fillPath()
        c.restoreGState()
        c.restoreGState()
        guard out else { return }
        // out of the oven: on a plate, big, in front
        let m = CGPoint(x: win.midX, y: win.minY + win.height * 0.60)
        let r = win.height * 0.38
        FocusScenes.ellipse(c, m.x, m.y + r * 0.62, r * 1.95, r * 0.86, FocusScenes.hx(0x000000, 0.22))
        FocusScenes.ellipse(c, m.x, m.y + r * 0.46, r * 1.9, r * 0.84, FocusScenes.hx(0xE9E2D8))
        FocusScenes.ellipse(c, m.x, m.y + r * 0.40, r * 1.9, r * 0.84, FocusScenes.hx(0xFFFDF8))
        FocusScenes.ellipse(c, m.x, m.y + r * 0.42, r * 1.45, r * 0.62, FocusScenes.hx(0xF1EAE0))
        CookieKinds.draw(s.cookie, p: 1, at: CGPoint(x: m.x, y: m.y + r * 0.12), r: r, sprinkles: s.sprinkles, seed: s.seed, in: c)
    }

    /// the study's screen, with your video's picture until it plays
    static func screen(_ s: FocusSceneState, _ r: CGRect, _ c: CGContext) {
        let edge = r.width * 0.016
        FocusScenes.rounded(c, CGRect(x: r.midX - r.width * 0.05, y: r.maxY, width: r.width * 0.10, height: r.width * 0.045), 2, FocusScenes.hx(0x23212B))
        FocusScenes.rounded(c, CGRect(x: r.midX - r.width * 0.15, y: r.maxY + r.width * 0.036, width: r.width * 0.30, height: r.width * 0.014), 4, FocusScenes.hx(0x2D2A36))
        FocusScenes.rounded(c, r, edge * 1.6, FocusScenes.hx(0x17151E))
        let inside = r.insetBy(dx: edge, dy: edge)
        c.saveGState()
        c.addPath(UIBezierPath(roundedRect: inside, cornerRadius: edge).cgPath)
        c.clip()
        if let img = FocusThumbs.kept(s.video), img.size.width > 0, img.size.height > 0 {
            let k = max(inside.width / img.size.width, inside.height / img.size.height)
            let w = img.size.width * k, h = img.size.height * k
            img.draw(in: CGRect(x: inside.midX - w / 2, y: inside.midY - h / 2, width: w, height: h))
            c.setFillColor(UIColor(white: 0, alpha: 0.28).cgColor)
            c.fill(inside)
        } else {
            FocusScenes.shade(c, CGPath(rect: inside, transform: nil), inside.minY, inside.maxY, [(0, FocusScenes.hx(0x4A3F7A)), (1, FocusScenes.hx(0x241D42))])
        }
        // play
        let k = min(inside.width, inside.height) * 0.13
        FocusScenes.ellipse(c, inside.midX, inside.midY, k, k, UIColor(white: 1, alpha: 0.92))
        if s.playing {
            for x in [-0.36, 0.10] as [CGFloat] { FocusScenes.rounded(c, CGRect(x: inside.midX + k * x, y: inside.midY - k * 0.42, width: k * 0.26, height: k * 0.84), k * 0.06, FocusScenes.hx(0x2A2440)) }
            c.restoreGState()
            return
        }
        let p = CGMutablePath()
        p.move(to: CGPoint(x: inside.midX - k * 0.30, y: inside.midY - k * 0.46))
        p.addLine(to: CGPoint(x: inside.midX + k * 0.52, y: inside.midY))
        p.addLine(to: CGPoint(x: inside.midX - k * 0.30, y: inside.midY + k * 0.46))
        p.closeSubpath()
        c.addPath(p)
        c.setFillColor(FocusScenes.hx(0x2A2440).cgColor)
        c.fillPath()
        c.restoreGState()
    }

    /// where steam rises (in the view), or nil
    static func steam(_ s: FocusSceneState, in b: CGRect, foot: CGFloat, page: CGSize) -> (at: CGPoint, height: CGFloat, scale: CGFloat)? {
        let u = min(page.width, page.height) / 1000
        switch s.room {
        case .timer, .video: return nil
        case .cafe:
            guard s.phase == .running || s.phase == .ready, s.progress < 0.92, !CafeCup.cold(s.drink) else { return nil }
            let tall = min(foot * 0.6, 390 * u)
            return (at: CGPoint(x: b.midX, y: foot - CafeCup.height(s.drink) * tall / 306 - 8), height: 120 * u, scale: u * 1.1)
        case .cookie:
            let win = ovenRect(page: page, in: b, foot: foot)
            if s.phase == .finished || (s.phase.isBreak && s.sprinkles == 0) { return (at: CGPoint(x: b.midX, y: win.minY + win.height * 0.32), height: 130 * u, scale: u) }
            guard s.phase == .running, s.progress > 0.02 else { return nil }
            return (at: CGPoint(x: b.midX, y: win.minY + win.height * 0.42), height: 70 * u, scale: u * 0.8)
        }
    }
}

/// a video's picture from YouTube, kept while the app is open
enum FocusThumbs {
    static let ready = Notification.Name("OrbitVideoPicture")
    private static let cache = NSCache<NSString, UIImage>()
    private static var asked = Set<String>()

    static func kept(_ id: String) -> UIImage? {
        guard !id.isEmpty else { return nil }
        if let i = cache.object(forKey: id as NSString) { return i }
        if !asked.contains(id) { asked.insert(id); load(id, ["maxresdefault", "mqdefault"]) }
        return nil
    }

    private static func load(_ id: String, _ names: [String]) {
        guard let name = names.first, let url = URL(string: "https://i.ytimg.com/vi/\(id)/\(name).jpg") else { return }
        URLSession.shared.dataTask(with: url) { data, answer, _ in
            let fine = (answer as? HTTPURLResponse)?.statusCode == 200
            let img = fine ? data.flatMap { UIImage(data: $0) } : nil
            DispatchQueue.main.async {
                if let i = img {
                    cache.setObject(i, forKey: id as NSString)
                    NotificationCenter.default.post(name: ready, object: id)
                } else if names.count > 1 { load(id, Array(names.dropFirst())) }
                else { DispatchQueue.main.asyncAfter(deadline: .now() + 20) { asked.remove(id) } } // no internet: tried again later
            }
        }.resume()
    }
}
