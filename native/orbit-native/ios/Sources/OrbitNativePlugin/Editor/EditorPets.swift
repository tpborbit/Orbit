import UIKit

// Desk pets (Cute mode), translated from the web (Pets.tsx): they wander along the height they were last
// dropped at, nap, react when tapped, can be carried with a finger (they get flustered), cheer when a focus
// session ends and encourage after a break. The Apple Pencil goes straight through them.
// Their drawings are the web's own (PetArt.tsx), posed frame by frame (see nativeEditor/petArt.ts).

enum PetLines {
    static let held = ["cat": ["nya?!", "mrrp~ ♥", "(=^･ω･^=)"], "dog": ["wheee! ♥", "up up!", "woof?!"], "goose": ["HONK?!", "put me down!!", "hjonk >:("], "penguin": ["flap flap!", "wheee~ ♥", "brrr?!"]]
    static let drop = ["cat": ["purr~ ♥", "mew ♥"], "dog": ["again! again!", "wag wag ♥"], "goose": ["…fine. ♥", "honk."], "penguin": ["waddle waddle ♥", "squawk ♥"]]
    static let tap = ["cat": ["meow!", "mrrrow ♥"], "dog": ["woof!", "bork ♥"], "goose": ["HONK!", "honk honk"], "penguin": ["squawk!", "pip pip ♥"]]
    static let focusDone = ["cat": ["purrfect focus! 🎉", "you did it! mrrp ♥", "so proud of you ♥"], "dog": ["YOU DID IT!! 🎉", "good human!! ♥", "wag wag — amazing!"],
                            "goose": ["HONK! well done 🎉", "impressive. honk ♥", "HONK HONK! 🏆"], "penguin": ["great job! ✨", "pip pip hooray! 🎉", "flap flap — yay!"]]
    static let breakDone = ["cat": ["break’s over~ you got this! 💪", "let’s focus, nya!", "one more round ♥"], "dog": ["let’s go go go! 💪", "ready? you got this!", "back to it, buddy!"],
                            "goose": ["HONK. back to work. 💪", "focus time. no slacking!", "you can do it. honk."], "penguin": ["let’s waddle back in! 💪", "you got this! ✨", "focus time, pip!"]]
    static func pick(_ d: [String: [String]], _ sp: String) -> String { d[sp]?.randomElement() ?? "♥" }
}

/// the layer the pets walk on: lets every touch through except fingers on a pet (and never the Pencil)
final class PetsView: UIView {
    var pets: [PetView] = []
    private var link: CADisplayLink?
    private var last = CACurrentMediaTime()

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let t = event?.allTouches, t.contains(where: { $0.type == .pencil }) { return nil }
        for p in pets.reversed() where p.frame.insetBy(dx: -6, dy: -6).contains(point) { return p }
        return nil
    }

    func start() {
        guard link == nil else { return }
        last = CACurrentMediaTime()
        link = CADisplayLink(target: self, selector: #selector(step))
        setRate(true)
        link?.add(to: .main, forMode: .common)
    }

    func stop() { link?.invalidate(); link = nil }

    @objc private func step() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, now - last)
        last = now
        pets.forEach { $0.step(dt, now: now, in: bounds) }
        // all of them napping or sitting: a look now and then is enough (this woke the iPad 60 times a second, all day)
        let busy = pets.contains { $0.moving }
        if busy != fast { setRate(busy) }
    }

    private var fast = true
    private func setRate(_ on: Bool) {
        fast = on
        link?.preferredFrameRateRange = on ? CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30) : CAFrameRateRange(minimum: 4, maximum: 10, preferred: 5)
    }
}

final class PetView: UIView {
    let kind: String
    let species: String
    let speed: CGFloat
    let index: Int
    let sprite = UIImageView()
    private let body = UIView()
    private var frames: [String: [UIImage]] = [:]
    private var playing: [UIImage] = []
    private var playStart: CFTimeInterval = 0
    private var playLength: Double = 1
    /// (self-test) how often the picture changed
    private(set) var changes = 0

    private func play(_ now: CFTimeInterval) {
        guard playing.count > 1, playLength > 0 else { return }
        let turn: Double = max(0, now - playStart) / playLength
        let i = Int(turn * Double(playing.count)) % playing.count
        guard sprite.image !== playing[i] else { return }
        sprite.image = playing[i]
        changes += 1
    }
    private var mode = "walk"
    private var until: CFTimeInterval
    var x: CGFloat
    var bottom: CGFloat
    private var dir: CGFloat
    private var swing: CGFloat = 0
    private var bubble: UILabel?
    private var bubbleTimer: Timer?
    private var extra: UIView?
    private var phase: CGFloat = 0
    private static let store = "orbit-pets"

    init(kind: String, species: String, speed: Double, w: CGFloat, h: CGFloat, index: Int, sets: [String: [String]], screen: CGSize) {
        self.kind = kind
        self.species = species
        self.speed = CGFloat(speed)
        self.index = index
        let saved = (UserDefaults.standard.dictionary(forKey: PetView.store)?[kind] as? [String: Double])
        x = CGFloat(saved?["x"] ?? Double(screen.width) * (0.12 + (0.19 * Double(index)).truncatingRemainder(dividingBy: 0.78)))
        bottom = CGFloat(saved?["bottom"] ?? 8)
        dir = index % 2 == 1 ? -1 : 1
        until = CACurrentMediaTime() + 3 + Double.random(in: 0...4)
        super.init(frame: CGRect(x: 0, y: 0, width: w, height: h))
        for (k, list) in sets { frames[k] = list.compactMap { Data(base64Encoded: $0).flatMap { UIImage(data: $0) } } }
        body.frame = bounds
        addSubview(body)
        sprite.frame = bounds
        sprite.contentMode = .scaleAspectFit
        body.addSubview(sprite)
        accessibilityLabel = "Pet — drag to move"
        isAccessibilityElement = true
        let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        addGestureRecognizer(tap)
        setMode(UIAccessibility.isReduceMotionEnabled ? "idle" : "walk", 4)
    }

    /// (self-test) walk now, for a moment
    func walkNow() { setMode("walk", 6) }

    required init?(coder: NSCoder) { fatalError() }

    /// which picture set and how the whole pet moves for each mood (index.css pet-bob / hop / breathe / pump)
    private func setMode(_ m: String, _ seconds: Double) {
        mode = m
        until = CACurrentMediaTime() + seconds
        let set = m == "proud" ? "happy" : m
        let list = frames[set] ?? frames["walk"] ?? []
        // (played by step(): an image view's own animation was thrown away with the layer's below, and the pets slid along)
        playing = list
        playStart = CACurrentMediaTime()
        sprite.image = list.first
        playLength = m == "walk" ? (species == "penguin" ? 1.0 : 0.84) : m == "held" ? 0.7 : m == "sleep" ? 3.2 : m == "idle" ? 3.2 : 0.4
        sprite.layer.removeAllAnimations()
        func anim(_ key: String, _ values: [Any], _ dur: Double, rep: Float = .infinity, auto: Bool = false) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values
            a.duration = dur
            a.repeatCount = rep
            a.autoreverses = auto
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            sprite.layer.add(a, forKey: key)
        }
        sprite.layer.anchorPoint = CGPoint(x: 0.5, y: 1)
        sprite.layer.position = CGPoint(x: bounds.midX, y: bounds.maxY)
        switch m {
        case "walk":
            if species == "penguin" { anim("transform.rotation.z", [-6 * Double.pi / 180, 6 * Double.pi / 180], 0.5, auto: true) } else { anim("transform.translation.y", [0, -2], 0.42, auto: true) }
        case "happy": anim("transform.translation.y", [0, -9, 0], 0.45, rep: 3)
        case "proud": anim("transform.translation.y", [0, -9, 0], 0.5)
        case "cheer":
            anim("transform.translation.y", [0, -5, 0, 0], 0.6)
            anim("transform.rotation.z", [0, -5 * Double.pi / 180, 4 * Double.pi / 180, 0], 0.6)
        case "sleep": anim("transform.scale.y", [1, 0.95, 1], 2.4)
        default: break
        }
        // sleep: z z · proud: confetti · cheer: a fist
        extra?.removeFromSuperview()
        extra = nil
        if m == "sleep" {
            let z = UILabel(frame: CGRect(x: bounds.width - 24, y: -10, width: 30, height: 16))
            z.text = "z z"
            z.font = .boldSystemFont(ofSize: 13)
            z.textColor = UIColor(red: 0.6, green: 0.35, blue: 0.75, alpha: 1)
            addSubview(z)
            UIView.animate(withDuration: 1.2, delay: 0, options: [.repeat, .autoreverse]) { z.transform = CGAffineTransform(translationX: 0, y: -6); z.alpha = 0.4 }
            extra = z
        } else if m == "proud" {
            let row = UIView(frame: CGRect(x: -14, y: -12, width: bounds.width + 28, height: 16))
            for (i, c) in ["#ff6b93", "#ffd60a", "#5ac8fa", "#34c759"].enumerated() {
                let l = UILabel(frame: CGRect(x: CGFloat(i) * (row.bounds.width - 12) / 3, y: 0, width: 14, height: 14))
                l.text = "✦"
                l.font = .systemFont(ofSize: 13)
                l.textColor = parseColor(c)
                row.addSubview(l)
                UIView.animate(withDuration: 1.1, delay: Double(i) * 0.15, options: [.repeat]) { l.transform = CGAffineTransform(translationX: 0, y: -26).rotated(by: 2.8).scaledBy(x: 1.15, y: 1.15); l.alpha = 0 }
            }
            addSubview(row)
            extra = row
        } else if m == "cheer" {
            let f = UILabel(frame: CGRect(x: bounds.width - 8, y: -4, width: 22, height: 20))
            f.text = "✊"
            f.font = .systemFont(ofSize: 16)
            addSubview(f)
            UIView.animate(withDuration: 0.3, delay: 0, options: [.repeat, .autoreverse]) { f.transform = CGAffineTransform(translationX: 0, y: -5).rotated(by: -0.2) }
            extra = f
        }
    }

    /// walking, carried, or still swinging after being put down
    var moving: Bool { mode == "walk" || mode == "held" || abs(swing) > 0.5 || mode == "happy" || mode == "proud" || mode == "cheer" }

    func step(_ dt: Double, now: CFTimeInterval, in box: CGRect) {
        play(now)
        let maxX = max(0, box.width - bounds.width)
        let maxB = max(0, box.height - bounds.height - 4)
        if mode != "held" {
            if mode == "walk" && !UIAccessibility.isReduceMotionEnabled {
                x += dir * speed * CGFloat(dt)
                if x <= 0 || x >= maxX { dir = x <= 0 ? 1 : -1 }
            }
            if now > until {
                // next mood: mostly wander, sometimes pause, the cat naps the most
                let r = Double.random(in: 0..<1)
                let nap = species == "cat" ? 0.25 : species == "dog" ? 0.12 : 0.06
                if UIAccessibility.isReduceMotionEnabled { setMode(r < 0.5 ? "idle" : "sleep", 8) }
                else if r < nap { setMode("sleep", 6 + Double.random(in: 0...6)) }
                else if r < nap + 0.25 { setMode("idle", 1.5 + Double.random(in: 0...2.5)) }
                else {
                    if Double.random(in: 0..<1) < 0.35 { dir = -dir }
                    setMode("walk", 4 + Double.random(in: 0...6))
                }
            }
            swing *= 0.85
        }
        x = min(max(0, x), maxX)
        bottom = min(max(0, bottom), maxB)
        frame.origin = CGPoint(x: x, y: box.height - bottom - bounds.height)
        body.transform = CGAffineTransform(scaleX: dir, y: 1).rotated(by: swing * dir * .pi / 180)
    }

    private func say(_ text: String, _ seconds: Double = 1.8) {
        bubble?.removeFromSuperview()
        let l = PaddedLabel()
        l.text = text
        l.font = .boldSystemFont(ofSize: 12)
        l.textColor = UIColor(red: 0.23, green: 0.16, blue: 0.13, alpha: 1)
        l.backgroundColor = .white
        l.layer.cornerRadius = 11
        l.clipsToBounds = true
        let s = l.intrinsicContentSize
        l.frame = CGRect(x: (bounds.width - s.width) / 2, y: -s.height - 4, width: s.width, height: s.height)
        addSubview(l)
        l.transform = CGAffineTransform(scaleX: 0.4, y: 0.4)
        l.alpha = 0
        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 0) { l.transform = .identity; l.alpha = 1 }
        bubble = l
        bubbleTimer?.invalidate()
        bubbleTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak l] _ in l?.removeFromSuperview() }
    }

    private func hearts() {
        for i in 0..<3 {
            let h = UILabel(frame: CGRect(x: bounds.midX - 21 + CGFloat(i) * 14, y: -4, width: 14, height: 14))
            h.text = "♥"
            h.font = .systemFont(ofSize: 14)
            h.textColor = UIColor(red: 1, green: 0.42, blue: 0.58, alpha: 1)
            h.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
            addSubview(h)
            UIView.animate(withDuration: 1.2, delay: Double(i) * 0.12, options: [.curveEaseOut]) { h.transform = CGAffineTransform(translationX: 0, y: -34).scaledBy(x: 1.2, y: 1.2); h.alpha = 0 } completion: { _ in h.removeFromSuperview() }
        }
    }

    @objc private func tapped() {
        setMode("happy", 1.8)
        hearts()
        say(PetLines.pick(PetLines.tap, species))
    }

    private var grab = CGPoint.zero
    private var lastX: CGFloat = 0

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        guard let box = superview else { return }
        let p = g.location(in: box)
        switch g.state {
        case .began:
            grab = g.location(in: self)
            lastX = p.x
            setMode("held", 1e9)
            say(PetLines.pick(PetLines.held, species), 1e9)
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = 0.18
            layer.shadowRadius = 10
            layer.shadowOffset = CGSize(width: 0, height: 12)
        case .changed:
            x = p.x - grab.x
            bottom = box.bounds.height - (p.y - grab.y + bounds.height)
            swing = max(-28, min(28, swing * 0.6 + (p.x - lastX) * 1.6))
            if abs(p.x - lastX) > 1 { dir = p.x > lastX ? 1 : -1 }
            lastX = p.x
            frame.origin = CGPoint(x: x, y: box.bounds.height - bottom - bounds.height)
        default:
            layer.shadowOpacity = 0
            setMode("happy", 1.8)
            hearts()
            say(PetLines.pick(PetLines.drop, species))
            var all = UserDefaults.standard.dictionary(forKey: PetView.store) ?? [:]
            all[kind] = ["x": Double(x.rounded()), "bottom": Double(bottom.rounded())]
            UserDefaults.standard.set(all, forKey: PetView.store)
        }
    }

    /// the focus timer finished a session ("focus-done") or a break ("break-done"); pets take turns
    func cheer(_ what: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.7) { [weak self] in
            guard let self = self, self.mode != "held" else { return }
            if what == "focus-done" {
                self.setMode("proud", 5.2)
                self.hearts()
                self.say(PetLines.pick(PetLines.focusDone, self.species), 5)
            } else {
                self.setMode("cheer", 4.2)
                self.say(PetLines.pick(PetLines.breakDone, self.species), 4)
            }
        }
    }
}

final class PaddedLabel: UILabel {
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + 20, height: s.height + 8)
    }
    override func drawText(in rect: CGRect) { super.drawText(in: rect.insetBy(dx: 10, dy: 4)) }
}

/// Pets live in their own see-through window above the whole app (home, planner, the native editor…),
/// so they keep walking when screens change. Only a finger on a pet is caught; everything else and the
/// Apple Pencil go straight through.
final class PetsWindow: UIWindow {
    let petsView = PetsView()
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        petsView.hitTest(convert(point, to: petsView), with: event)
    }
}

final class PetsRootController: UIViewController {
    let pets: PetsView
    init(pets: PetsView) { self.pets = pets; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() { view = pets; pets.backgroundColor = .clear }
    // never take the status bar / rotation from the app below
    override var prefersStatusBarHidden: Bool { false }
}

enum OrbitPets {
    static var window: PetsWindow?

    /// show exactly these pets (from the web app: their frames, size and speed); [] hides them
    static func set(_ list: [[String: Any]]) {
        SelfTest.log("pets set \(list.count): " + list.map { "\($0["kind"] ?? "?") \(($0["sets"] as? [String: [String]])?.mapValues { $0.count } ?? [:])" }.joined(separator: ", "))
        guard !list.isEmpty else { window?.petsView.stop(); window?.isHidden = true; window?.petsView.pets.forEach { $0.removeFromSuperview() }; window?.petsView.pets = []; return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w: PetsWindow
        if let x = window { w = x } else {
            w = PetsWindow(windowScene: scene)
            w.windowLevel = .normal + 2
            w.backgroundColor = .clear
            // the pets' layer is the window's own view, so it is always exactly the screen's size
            let vc = PetsRootController(pets: w.petsView)
            w.rootViewController = vc
            w.frame = scene.coordinateSpace.bounds
            window = w
        }
        w.isHidden = false
        let pv = w.petsView
        let kinds = list.compactMap { $0["kind"] as? String }
        // gone from Settings: remove; new: add (pets already walking keep their place)
        for p in pv.pets where !kinds.contains(p.kind) { p.removeFromSuperview() }
        pv.pets.removeAll { !kinds.contains($0.kind) }
        for (i, d) in list.enumerated() {
            guard let kind = d["kind"] as? String, !pv.pets.contains(where: { $0.kind == kind }) else { continue }
            let p = PetView(kind: kind, species: d["species"] as? String ?? "cat", speed: num(d["speed"], 26), w: CGFloat(num(d["w"], 76)), h: CGFloat(num(d["h"], 62)),
                            index: i, sets: d["sets"] as? [String: [String]] ?? [:], screen: w.bounds.size)
            pv.pets.append(p)
            pv.addSubview(p)
        }
        pv.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            SelfTest.log("pets window \(w.frame) hidden \(w.isHidden) view \(pv.bounds) pets \(pv.pets.map { "\($0.frame) \($0.sprite.image?.size ?? .zero) drawn \(OrbitPets.visiblePixels($0.sprite.image))" })")
        }
    }

    /// (self-test) how many of the picture's pixels show anything
    static func visiblePixels(_ img: UIImage?) -> Int {
        guard let cg = img?.cgImage else { return -1 }
        let w = cg.width, h = cg.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return stride(from: 3, to: buf.count, by: 4).reduce(0) { $0 + (buf[$1] > 0 ? 1 : 0) }
    }

    static func cheer(_ what: String) { window?.petsView.pets.forEach { $0.cheer(what) } }
}
