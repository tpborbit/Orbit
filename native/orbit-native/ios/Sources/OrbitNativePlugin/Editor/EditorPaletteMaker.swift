import UIKit
import AVFoundation
import Compression
import simd

// MARK: New palette from a picture (camera, photos or a picture file): Orbit picks the main colours and shows a dot
// where each came from. Drag a dot to take another colour, tap the picture to add a dot, tap a dot to remove it.
// How many colours (5–30) and the mood (Balanced, Bright, Soft, Dark) change the palette at once.

final class PaletteMakerController: UIViewController, UITextFieldDelegate {
    private let image: UIImage
    private let done: (String, [String]) -> Void
    private let retake: (() -> Void)?
    private var nameText: String

    // the picture, small, for picking colours
    private var px: [UInt8] = []
    private var pw = 0, ph = 0

    private var dots: [CGPoint] = []          // 0…1 across and down the picture
    private var count = 10
    private var mood = 0                      // 0 Balanced, 1 Bright, 2 Soft, 3 Dark
    private let picture = UIImageView()
    private let dotLayer = UIView()
    private let strip = UIStackView()
    private let nameField = UITextField()
    private var dotViews: [UIView] = []

    static let counts = [5, 10, 15, 20, 30]
    static let moods = ["Balanced", "Bright", "Soft", "Dark"]

    init(image: UIImage, name: String, retake: (() -> Void)? = nil, done: @escaping (String, [String]) -> Void) {
        self.image = image
        self.nameText = name
        self.done = done
        self.retake = retake
        super.init(nibName: nil, bundle: nil)
        (px, pw, ph) = PaletteMakerController.pixels(image)
        dots = PaletteMakerController.mainColours(px, pw, ph, count: count).map { $0.at }
    }
    required init?(coder: NSCoder) { fatalError() }

    var colours: [String] { dots.map { PaletteMakerController.adjust(sample($0), mood: mood) } }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "New palette from picture"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        var right: [UIBarButtonItem] = [UIBarButtonItem(title: "Save", primaryAction: UIAction { [weak self] _ in self?.save() })]
        right[0].style = .done
        if retake != nil { right.append(UIBarButtonItem(title: "Retake", primaryAction: UIAction { [weak self] _ in
            guard let r = self?.retake else { return }
            self?.dismiss(animated: true) { r() }
        })) }
        navigationItem.rightBarButtonItems = right
        view.accessibilityIdentifier = "palette-maker"

        picture.image = image
        picture.contentMode = .scaleAspectFit
        picture.isUserInteractionEnabled = true
        picture.layer.cornerRadius = 12
        picture.clipsToBounds = true
        picture.backgroundColor = .secondarySystemBackground
        picture.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapPicture(_:))))
        picture.accessibilityLabel = "Picture: tap to add a colour"
        dotLayer.isUserInteractionEnabled = true
        picture.addSubview(dotLayer)

        let countSeg = UISegmentedControl(items: PaletteMakerController.counts.map { "\($0)" })
        countSeg.selectedSegmentIndex = PaletteMakerController.counts.firstIndex(of: count) ?? 1
        countSeg.accessibilityIdentifier = "maker-count"
        countSeg.addAction(UIAction { [weak self] a in
            guard let self = self, let s = a.sender as? UISegmentedControl else { return }
            self.count = PaletteMakerController.counts[s.selectedSegmentIndex]
            self.dots = PaletteMakerController.mainColours(self.px, self.pw, self.ph, count: self.count).map { $0.at }
            self.refresh()
        }, for: .valueChanged)
        let moodSeg = UISegmentedControl(items: PaletteMakerController.moods)
        moodSeg.selectedSegmentIndex = 0
        moodSeg.accessibilityIdentifier = "maker-mood"
        moodSeg.addAction(UIAction { [weak self] a in
            guard let self = self, let s = a.sender as? UISegmentedControl else { return }
            self.mood = s.selectedSegmentIndex
            self.refresh()
        }, for: .valueChanged)
        strip.distribution = .fillEqually
        strip.layer.cornerRadius = 8
        strip.clipsToBounds = true
        strip.heightAnchor.constraint(equalToConstant: 34).isActive = true
        nameField.text = nameText
        nameField.placeholder = "Palette name"
        nameField.borderStyle = .roundedRect
        nameField.clearButtonMode = .whileEditing
        nameField.returnKeyType = .done
        nameField.delegate = self
        let nameRow = UIStackView(arrangedSubviews: [label("Name"), nameField])
        nameRow.spacing = 10
        let hint = label("Drag a dot to take another colour · tap the picture to add one · tap a dot to remove it")
        hint.numberOfLines = 0
        hint.font = .systemFont(ofSize: 12)

        let stack = UIStackView(arrangedSubviews: [picture, hint, label("How many colours"), countSeg, label("Mood"), moodSeg, strip, nameRow])
        stack.axis = .vertical
        stack.spacing = 10
        stack.setCustomSpacing(14, after: moodSeg)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            picture.heightAnchor.constraint(equalTo: view.safeAreaLayoutGuide.heightAnchor, multiplier: 0.45),
        ])
        refresh()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        dotLayer.frame = AVMakeRect(aspectRatio: image.size, insideRect: picture.bounds)
        placeDots()
    }

    func textFieldShouldReturn(_ t: UITextField) -> Bool { t.resignFirstResponder(); return true }

    private func label(_ s: String) -> UILabel {
        let l = UILabel()
        l.text = s
        l.font = .systemFont(ofSize: 13, weight: .medium)
        l.textColor = .secondaryLabel
        l.setContentHuggingPriority(.required, for: .horizontal)
        return l
    }

    private func refresh() {
        let cs = colours
        strip.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for c in cs {
            let v = UIView()
            v.backgroundColor = parseColor(c)
            v.accessibilityLabel = c
            strip.addArrangedSubview(v)
        }
        dotViews.forEach { $0.removeFromSuperview() }
        dotViews = dots.indices.map { i in
            let d = UIView(frame: CGRect(x: 0, y: 0, width: 26, height: 26))
            d.layer.cornerRadius = 13
            d.layer.borderWidth = 3
            d.layer.borderColor = UIColor.white.cgColor
            d.layer.shadowColor = UIColor.black.cgColor
            d.layer.shadowOpacity = 0.5
            d.layer.shadowRadius = 2
            d.layer.shadowOffset = .zero
            d.tag = i
            d.accessibilityLabel = "Colour \(i + 1): tap to remove, drag to move"
            d.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragDot(_:))))
            d.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapDot(_:))))
            dotLayer.addSubview(d)
            return d
        }
        placeDots()
    }

    private func placeDots() {
        let b = dotLayer.bounds
        let cs = dots.map { sample($0) }
        for (i, d) in dotViews.enumerated() where dots.indices.contains(i) {
            d.center = CGPoint(x: dots[i].x * b.width, y: dots[i].y * b.height)
            d.backgroundColor = parseColor(cs[i])
        }
    }

    @objc private func tapPicture(_ g: UITapGestureRecognizer) {
        let p = g.location(in: dotLayer)
        let b = dotLayer.bounds
        guard b.contains(p), dots.count < 40 else { return }
        dots.append(CGPoint(x: p.x / b.width, y: p.y / b.height))
        refresh()
    }

    @objc private func tapDot(_ g: UITapGestureRecognizer) {
        guard let i = g.view?.tag, dots.indices.contains(i), dots.count > 1 else { return }
        dots.remove(at: i)
        refresh()
    }

    @objc private func dragDot(_ g: UIPanGestureRecognizer) {
        guard let d = g.view, dots.indices.contains(d.tag) else { return }
        let b = dotLayer.bounds
        let p = g.location(in: dotLayer)
        dots[d.tag] = CGPoint(x: min(1, max(0, p.x / b.width)), y: min(1, max(0, p.y / b.height)))
        if g.state == .ended { refresh() } else { placeDots(); if let c = colours[safe: d.tag], let v = strip.arrangedSubviews[safe: d.tag] { v.backgroundColor = parseColor(c) } }
    }

    private func save() {
        let n = nameField.text?.trimmingCharacters(in: .whitespaces) ?? ""
        let cs = colours
        let f = done
        dismiss(animated: true) { f(n.isEmpty ? self.nameText : n, cs) }
    }

    private func sample(_ at: CGPoint) -> String { PaletteMakerController.sample(px, pw, ph, at) }

    // MARK: picking colours

    /// the picture made small (at most 120 across), as RGBA bytes
    static func pixels(_ img: UIImage) -> ([UInt8], Int, Int) {
        let s = img.size
        guard s.width > 0, s.height > 0 else { return ([0, 0, 0, 255], 1, 1) }
        let k = min(1, 120 / max(s.width, s.height))
        let w = max(1, Int(s.width * k)), h = max(1, Int(s.height * k))
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        data.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            UIGraphicsPushContext(ctx)
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            img.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
            UIGraphicsPopContext()
        }
        return (data, w, h)
    }

    /// a picture's pixels at full size, as RGBA bytes
    static func rawPixels(_ img: UIImage) -> ([UInt8], Int, Int) {
        guard let cg = img.cgImage else { return ([0, 0, 0, 255], 1, 1) }
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        data.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (data, w, h)
    }

    /// the colour around a spot (3×3 average)
    static func sample(_ px: [UInt8], _ w: Int, _ h: Int, _ at: CGPoint) -> String {
        let cx = min(w - 1, max(0, Int(at.x * CGFloat(w)))), cy = min(h - 1, max(0, Int(at.y * CGFloat(h))))
        var r = 0, g = 0, b = 0, n = 0
        for y in max(0, cy - 1)...min(h - 1, cy + 1) {
            for x in max(0, cx - 1)...min(w - 1, cx + 1) {
                let i = (y * w + x) * 4
                r += Int(px[i]); g += Int(px[i + 1]); b += Int(px[i + 2]); n += 1
            }
        }
        return String(format: "#%02x%02x%02x", r / max(1, n), g / max(1, n), b / max(1, n))
    }

    /// the picture's main colours (k-means), biggest first, each with the spot where it shows best
    static func mainColours(_ px: [UInt8], _ w: Int, _ h: Int, count k: Int) -> [(hex: String, at: CGPoint)] {
        let n = w * h
        guard n > 0 else { return [] }
        var pts = [SIMD3<Float>](repeating: .zero, count: n)
        for i in 0..<n { pts[i] = SIMD3(Float(px[i * 4]), Float(px[i * 4 + 1]), Float(px[i * 4 + 2])) }
        let k = max(1, min(k, n))
        // spread-out starting colours (k-means++, but without chance: always the farthest next)
        var centres: [SIMD3<Float>] = []
        var mean = SIMD3<Float>.zero
        for p in pts { mean += p }
        mean /= Float(n)
        centres.append(pts.min { simd_distance(mean, $0) < simd_distance(mean, $1) } ?? mean)
        var near = pts.map { simd_distance($0, centres[0]) }
        while centres.count < k {
            guard let far = near.indices.max(by: { near[$0] < near[$1] }), near[far] > 1 else { break }
            centres.append(pts[far])
            for i in 0..<n { near[i] = min(near[i], simd_distance(pts[i], pts[far])) }
        }
        var label = [Int](repeating: 0, count: n)
        for _ in 0..<10 {
            for i in 0..<n {
                var best = 0, bd = Float.greatestFiniteMagnitude
                for (c, ce) in centres.enumerated() { let d = simd_distance(pts[i], ce); if d < bd { bd = d; best = c } }
                label[i] = best
            }
            var sum = [SIMD3<Float>](repeating: .zero, count: centres.count), cnt = [Int](repeating: 0, count: centres.count)
            for i in 0..<n { sum[label[i]] += pts[i]; cnt[label[i]] += 1 }
            for c in centres.indices where cnt[c] > 0 { centres[c] = sum[c] / Float(cnt[c]) }
        }
        var size = [Int](repeating: 0, count: centres.count)
        for l in label { size[l] += 1 }
        let order = centres.indices.sorted { size[$0] > size[$1] }
        return order.map { c in
            // the pixel nearest the cluster's colour: where the dot goes
            var best = 0, bd = Float.greatestFiniteMagnitude
            for i in 0..<n where label[i] == c { let d = simd_distance(pts[i], centres[c]); if d < bd { bd = d; best = i } }
            let at = CGPoint(x: (CGFloat(best % w) + 0.5) / CGFloat(w), y: (CGFloat(best / w) + 0.5) / CGFloat(h))
            let v = centres[c]
            return (String(format: "#%02x%02x%02x", Int(v.x.rounded()), Int(v.y.rounded()), Int(v.z.rounded())), at)
        }
    }

    /// Balanced keeps the colour; Bright, Soft and Dark lean it that way
    static func adjust(_ hex: String, mood: Int) -> String {
        guard mood != 0 else { return hex }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        parseColor(hex).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        switch mood {
        case 1: s = min(1, s * 1.35 + 0.05); b = min(1, b * 1.12 + 0.04)
        case 2: s *= 0.55; b = min(1, b * 0.75 + 0.25)
        default: b *= 0.62; s = min(1, s * 1.05)
        }
        return UIColor(hue: h, saturation: s, brightness: b, alpha: 1).hex
    }

    // MARK: palette files

    /// a palette file's name and colours: GIMP / Inkscape (.gpl), Adobe (.ase) or Procreate (.swatches)
    static func readPaletteFile(_ data: Data, name: String) -> (String, [String])? {
        if data.starts(with: [0x41, 0x53, 0x45, 0x46]) { return readASE(data, name: name) }            // "ASEF"
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) { return readSwatches(data, name: name) }       // a zip
        if let t = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1), t.hasPrefix("GIMP Palette") { return readGPL(t, name: name) }
        return nil
    }

    static func readGPL(_ t: String, name: String) -> (String, [String])? {
        var title = name, out: [String] = []
        for raw in t.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Name:") { title = line.dropFirst(5).trimmingCharacters(in: .whitespaces); continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 3, let r = Int(parts[0]), let g = Int(parts[1]), let b = Int(parts[2]) else { continue }
            out.append(String(format: "#%02x%02x%02x", min(255, max(0, r)), min(255, max(0, g)), min(255, max(0, b))))
        }
        return out.isEmpty ? nil : (title, out)
    }

    static func readASE(_ data: Data, name: String) -> (String, [String])? {
        let b = [UInt8](data)
        var o = 12
        func u16() -> Int { defer { o += 2 }; return o + 1 < b.count ? Int(b[o]) << 8 | Int(b[o + 1]) : 0 }
        func u32() -> Int { defer { o += 4 }; return o + 3 < b.count ? Int(b[o]) << 24 | Int(b[o + 1]) << 16 | Int(b[o + 2]) << 8 | Int(b[o + 3]) : 0 }
        func f32() -> Float { Float(bitPattern: UInt32(truncatingIfNeeded: u32())) }
        guard b.count >= 12 else { return nil }
        o = 8
        let blocks = u32()
        var title = name, out: [String] = []
        for _ in 0..<min(blocks, 100_000) {
            guard o + 6 <= b.count else { break }
            let type = u16(), len = u32(), end = o + len
            if type == 0x0001 || type == 0xC001 {
                let nl = u16()
                var chars: [UInt16] = []
                for _ in 0..<nl { chars.append(UInt16(u16())) }
                let nm = String(decoding: chars.filter { $0 != 0 }, as: UTF16.self)
                if type == 0xC001 { if !nm.isEmpty { title = nm } } else if o + 4 <= b.count {
                    let model = String(bytes: b[o..<o + 4], encoding: .ascii) ?? ""
                    o += 4
                    var rgb: (Double, Double, Double)?
                    switch model {
                    case "RGB ": rgb = (Double(f32()), Double(f32()), Double(f32()))
                    case "CMYK": let c = Double(f32()), m = Double(f32()), y = Double(f32()), k = Double(f32()); rgb = ((1 - c) * (1 - k), (1 - m) * (1 - k), (1 - y) * (1 - k))
                    case "Gray": let g = Double(f32()); rgb = (g, g, g)
                    case "LAB ": rgb = labToRGB(Double(f32()) * 100, Double(f32()), Double(f32()))
                    default: break
                    }
                    if let c = rgb { out.append(String(format: "#%02x%02x%02x", Int(min(1, max(0, c.0)) * 255), Int(min(1, max(0, c.1)) * 255), Int(min(1, max(0, c.2)) * 255))) }
                }
            }
            o = end
        }
        return out.isEmpty ? nil : (title, out)
    }

    static func labToRGB(_ l: Double, _ a: Double, _ bb: Double) -> (Double, Double, Double) {
        var y = (l + 16) / 116, x = a / 500 + y, z = y - bb / 200
        func f(_ t: Double) -> Double { t * t * t > 0.008856 ? t * t * t : (t - 16.0 / 116) / 7.787 }
        x = 0.95047 * f(x); y = f(y); z = 1.08883 * f(z)
        func g(_ c: Double) -> Double { c > 0.0031308 ? 1.055 * pow(c, 1 / 2.4) - 0.055 : 12.92 * c }
        return (g(x * 3.2406 + y * -1.5372 + z * -0.4986), g(x * -0.9689 + y * 1.8758 + z * 0.0415), g(x * 0.0557 + y * -0.2040 + z * 1.0570))
    }

    /// Procreate .swatches: a zip holding Swatches.json (hue, saturation, brightness 0…1)
    static func readSwatches(_ data: Data, name: String) -> (String, [String])? {
        guard let json = unzipFile(data, named: "Swatches.json"),
              let any = try? JSONSerialization.jsonObject(with: json) else { return nil }
        let dict = (any as? [[String: Any]])?.first ?? (any as? [String: Any])
        guard let d = dict else { return nil }
        let title = d["name"] as? String ?? name
        let list = (d["swatches"] as? [Any]) ?? []
        let out: [String] = list.compactMap { s in
            guard let s = s as? [String: Any] else { return nil }
            let h = s["hue"] as? Double ?? 0, sat = s["saturation"] as? Double ?? 0, br = s["brightness"] as? Double ?? 0
            return UIColor(hue: CGFloat(h), saturation: CGFloat(sat), brightness: CGFloat(br), alpha: 1).hex
        }
        return out.isEmpty ? nil : (title, out)
    }

    /// one file out of a zip (stored or deflated), found through the zip's directory at its end
    static func unzipFile(_ data: Data, named want: String) -> Data? {
        let b = [UInt8](data)
        func u16(_ o: Int) -> Int { o + 1 < b.count ? Int(b[o]) | Int(b[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { o + 3 < b.count ? Int(b[o]) | Int(b[o + 1]) << 8 | Int(b[o + 2]) << 16 | Int(b[o + 3]) << 24 : 0 }
        guard b.count > 22 else { return nil }
        var e = b.count - 22
        while e >= 0 && u32(e) != 0x06054b50 { e -= 1 }
        guard e >= 0 else { return nil }
        var o = u32(e + 16)
        for _ in 0..<u16(e + 10) {
            guard u32(o) == 0x02014b50 else { return nil }
            let method = u16(o + 10), comp = u32(o + 20), size = u32(o + 24)
            let nl = u16(o + 28), xl = u16(o + 30), cl = u16(o + 32), local = u32(o + 42)
            let nm = String(bytes: b[(o + 46)..<min(b.count, o + 46 + nl)], encoding: .utf8) ?? ""
            o += 46 + nl + xl + cl
            guard nm == want || nm.hasSuffix("/" + want) else { continue }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + comp <= b.count else { return nil }
            let raw = Array(b[start..<start + comp])
            if method == 0 { return Data(raw) }
            guard method == 8, size > 0 else { return nil }
            var dst = [UInt8](repeating: 0, count: size)
            let got = compression_decode_buffer(&dst, size, raw, raw.count, nil, COMPRESSION_ZLIB)
            return got == size ? Data(dst) : nil
        }
        return nil
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// keeps the picker delegates alive while they're open
final class PaletteSourceDelegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate, UIDocumentPickerDelegate {
    var image: ((UIImage) -> Void)?
    var file: ((URL) -> Void)?
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let img = info[.originalImage] as? UIImage
        picker.dismiss(animated: true) { if let i = img { self.image?(i) } }
    }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { if let u = urls.first { file?(u) } }
}
