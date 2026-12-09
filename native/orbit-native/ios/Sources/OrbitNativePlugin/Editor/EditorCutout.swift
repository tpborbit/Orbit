import UIKit
import Vision
import CoreImage

/// Background remover for pictures, on the iPad itself (Apple's subject lifting, as in Photos; iPadOS 17+).
/// A picture's menu › Remove background, or the photo panel's "Remove background" switch as pictures go in.
/// The cut-out replaces the picture (Undo brings it back); its original is kept, so "Fix cut-out…" can
/// brush parts back in or out.
enum Cutout {
    static var available: Bool { if #available(iOS 17.0, *) { return true } else { return false } }

    /// the photo panel's switch: cut new pictures out as they're added
    static var onAdd: Bool {
        get { UserDefaults.standard.bool(forKey: "orbit-cutout-on-add") }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-cutout-on-add") }
    }

    /// a picture drawn upright (photos keep their turn in a tag)
    static func upright(_ img: UIImage) -> UIImage {
        guard img.imageOrientation != .up else { return img }
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: img.size, format: f).image { _ in img.draw(in: CGRect(origin: .zero, size: img.size)) }
    }

    /// the subject(s) of a picture with the background see-through (nil: no subject found, or not available)
    static func cut(_ img: UIImage, done: @escaping (UIImage?) -> Void) {
        guard #available(iOS 17.0, *), let cg = upright(img).cgImage else { done(nil); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let req = VNGenerateForegroundInstanceMaskRequest()
            let h = VNImageRequestHandler(cgImage: cg, orientation: .up)
            var out: UIImage?
            if (try? h.perform([req])) != nil, let r = req.results?.first, !r.allInstances.isEmpty,
               let buf = try? r.generateMaskedImage(ofInstances: r.allInstances, from: h, croppedToInstancesExtent: false) {
                let ci = CIImage(cvPixelBuffer: buf)
                if let c = CIContext().createCGImage(ci, from: ci.extent) { out = UIImage(cgImage: c) }
            }
            DispatchQueue.main.async { done(out) }
        }
    }
}

extension EditorViewController {
    /// a picture's menu › Remove background
    func removeBackground(_ o: EdObject) {
        guard Cutout.available else { showToast("Removing backgrounds needs iPadOS 17 or later"); return }
        guard let fid = o.data["fileId"] as? String else { return }
        showToast("Removing the background…")
        requestImageFile(fid) { [weak self] data, _ in
            guard let self = self, let img = UIImage(data: data) else { return }
            Cutout.cut(img) { cut in
                guard let cut = cut, let png = cut.pngData() else { self.showToast("No subject found to keep in this picture"); return }
                // the first original stays known (a second Remove works from the cut-out)
                let original = o.data["originalFileId"] as? String ?? fid
                self.storePicture(png, type: "image/png", name: "Cut-out.png") { newId, _, _ in
                    guard var cur = self.model.objects[o.id] else { return }
                    cur = cur.updatingData { d in d["fileId"] = newId; d["originalFileId"] = original }
                    cur.touch()
                    self.model.commit([(o.id, cur)])
                    self.showToast("Background removed", more: [("Undo", { [weak self] in self?.clearSelection(); self?.model.undo() }),
                                                                ("Fix", { [weak self] in if let o2 = self?.model.objects[o.id] { self?.openCutoutFix(o2) } })])
                }
            }
        }
    }

    /// store a picture's file (the web app keeps it); its id and size come back
    func storePicture(_ data: Data, type: String, name: String, done: @escaping (String, Double, Double) -> Void) {
        let req = newId()
        storeWaiters[req] = { fileId, w, h in done(fileId, w, h) }
        onCommand?(["cmd": "store-file", "reqId": req, "data": data.base64EncodedString(), "name": name, "type": type])
    }

    /// a picture's menu › Fix cut-out…: brush parts of the original back in, or more of it away
    func openCutoutFix(_ o: EdObject) {
        guard let fid = o.data["fileId"] as? String else { return }
        let orig = o.data["originalFileId"] as? String ?? fid
        requestImageFile(orig) { [weak self] od, _ in
            self?.requestImageFile(fid) { cd, _ in
                guard let self = self, let original = UIImage(data: od), let cutImg = UIImage(data: cd) else { return }
                guard let vc = CutoutFixController(original: Cutout.upright(original), cut: Cutout.upright(cutImg), dark: self.config.darkUI, done: { [weak self] png in
                    guard let self = self else { return }
                    self.storePicture(png, type: "image/png", name: "Cut-out.png") { newId, _, _ in
                        guard var cur = self.model.objects[o.id] else { return }
                        cur = cur.updatingData { d in d["fileId"] = newId; d["originalFileId"] = orig }
                        cur.touch()
                        self.model.commit([(o.id, cur)])
                    }
                }) else { return }
                self.present(vc, animated: true)
            }
        }
    }

    /// a new picture with its background removed as it's added (the photo panel's switch); the original is
    /// stored too, for Fix cut-out
    func sendCutout(_ img: UIImage, name: String, at point: CGPoint? = nil, on target: PageView? = nil) {
        let up = Cutout.upright(img)
        showToast("Removing the background…")
        Cutout.cut(up) { [weak self] cut in
            guard let self = self else { return }
            guard let cut = cut, let png = cut.pngData(), let jpg = up.jpegData(compressionQuality: 0.88) else {
                self.showToast("No subject found — added as it is")
                self.sendImage(up, name: name, at: point, on: target, cutOut: false)
                return
            }
            self.storePicture(jpg, type: "image/jpeg", name: name) { origId, _, _ in
                self.sendImage(UIImage(data: png) ?? cut, name: "Cut-out.png", at: point, on: target, cutOut: false, png: png, originalFileId: origId)
            }
        }
    }
}

/// Fix a cut-out: Erase brushes the picture away, Restore brushes the original back. Finger or Pencil.
final class CutoutFixController: UIViewController {
    private let original: CGImage
    private let mask: CGContext
    private let done: (Data) -> Void
    private let dark: Bool
    private let canvas = UIView()
    private let ghost = CALayer()
    private let shown = CALayer()
    private let maskLayer = CALayer()
    private var restoring = false
    private var brush: CGFloat = 40
    private var last: CGPoint?
    private var undoStack: [CGImage] = []

    init?(original: UIImage, cut: UIImage, dark: Bool, done: @escaping (Data) -> Void) {
        guard let o = original.cgImage, let c = cut.cgImage else { return nil }
        self.original = o
        self.done = done
        self.dark = dark
        // the mask starts as the cut-out's see-through-ness, at the original's size
        // (kept as see-through-ness: the preview's mask reads it, and the final picture keeps it)
        guard let m = CGContext(data: nil, width: o.width, height: o.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        m.draw(c, in: CGRect(x: 0, y: 0, width: o.width, height: o.height))
        self.mask = m
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = dark ? UIColor(white: 0.1, alpha: 1) : UIColor(white: 0.95, alpha: 1)
        // a checkerboard shows what's see-through
        canvas.backgroundColor = UIColor(patternImage: CutoutFixController.checker())
        view.addSubview(canvas)
        ghost.contents = original
        ghost.opacity = 0.22 // the original, faintly: what Restore can bring back
        shown.contents = original
        shown.mask = maskLayer
        canvas.layer.addSublayer(ghost)
        canvas.layer.addSublayer(shown)
        refresh()

        let mode = UISegmentedControl(items: ["Erase", "Restore"])
        mode.selectedSegmentIndex = 0
        mode.addAction(UIAction { [weak self, weak mode] _ in self?.restoring = mode?.selectedSegmentIndex == 1 }, for: .valueChanged)
        let size = UISlider()
        size.minimumValue = 8
        size.maximumValue = 160
        size.value = Float(brush)
        size.addAction(UIAction { [weak self, weak size] _ in self?.brush = CGFloat(size?.value ?? 40) }, for: .valueChanged)
        size.widthAnchor.constraint(equalToConstant: 180).isActive = true
        let sizeLabel = UILabel()
        sizeLabel.text = "Brush"
        sizeLabel.font = .systemFont(ofSize: 14, weight: .medium)
        sizeLabel.textColor = .secondaryLabel
        func button(_ title: String, bold: Bool = false, _ act: @escaping () -> Void) -> UIButton {
            var c = bold ? UIButton.Configuration.filled() : UIButton.Configuration.plain()
            c.title = title
            c.cornerStyle = .capsule
            return UIButton(configuration: c, primaryAction: UIAction { _ in act() })
        }
        let undo = button("Undo") { [weak self] in self?.undoStep() }
        let bar = UIStackView(arrangedSubviews: [button("Cancel") { [weak self] in self?.dismiss(animated: true) }, UIView(), mode, sizeLabel, size, undo, UIView(),
                                                 button("Done", bold: true) { [weak self] in self?.finish() }])
        bar.spacing = 14
        bar.alignment = .center
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            bar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            bar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // the picture as big as fits below the bar
        let area = view.bounds.inset(by: view.safeAreaInsets).inset(by: UIEdgeInsets(top: 64, left: 20, bottom: 20, right: 20))
        let k = min(area.width / CGFloat(original.width), area.height / CGFloat(original.height))
        let s = CGSize(width: CGFloat(original.width) * k, height: CGFloat(original.height) * k)
        canvas.frame = CGRect(x: area.midX - s.width / 2, y: area.midY - s.height / 2, width: s.width, height: s.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in [ghost, shown, maskLayer] { l.frame = canvas.bounds }
        CATransaction.commit()
    }

    private func refresh() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        maskLayer.contents = mask.makeImage()
        CATransaction.commit()
    }

    /// a touch on the canvas → a point on the picture (bottom-up, in its pixels)
    private func pixel(_ t: UITouch) -> CGPoint? {
        let p = t.location(in: canvas)
        guard canvas.bounds.width > 0 else { return nil }
        let k = CGFloat(original.width) / canvas.bounds.width
        return CGPoint(x: p.x * k, y: CGFloat(original.height) - p.y * k)
    }

    private func paint(to p: CGPoint) {
        let k = CGFloat(original.width) / max(1, canvas.bounds.width)
        mask.setLineCap(.round)
        mask.setLineJoin(.round)
        mask.setLineWidth(brush * k)
        mask.setBlendMode(restoring ? .normal : .clear)
        mask.setStrokeColor(UIColor.white.cgColor)
        mask.move(to: last ?? p)
        mask.addLine(to: p)
        mask.strokePath()
        last = p
        refresh()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, let p = pixel(t) else { return }
        if let snap = mask.makeImage() { undoStack.append(snap); if undoStack.count > 20 { undoStack.removeFirst() } }
        last = nil
        paint(to: p)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        for c in event?.coalescedTouches(for: t) ?? [t] { if let p = pixel(c) { paint(to: p) } }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { last = nil }

    private func undoStep() {
        guard let snap = undoStack.popLast() else { return }
        let r = CGRect(x: 0, y: 0, width: original.width, height: original.height)
        mask.clear(r)
        mask.setBlendMode(.normal)
        mask.draw(snap, in: r)
        refresh()
    }

    /// the original through the mask → a see-through PNG
    private func finish() {
        let w = original.width, h = original.height
        guard let m = mask.makeImage(),
              let out = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let r = CGRect(x: 0, y: 0, width: w, height: h)
        out.draw(original, in: r)
        out.setBlendMode(.destinationIn) // keep the original only where the mask is
        out.draw(m, in: r)
        guard let img = out.makeImage(), let png = UIImage(cgImage: img).pngData() else { return }
        dismiss(animated: true) { [done] in done(png) }
    }

    private static func checker() -> UIImage {
        let s: CGFloat = 12
        return UIGraphicsImageRenderer(size: CGSize(width: s * 2, height: s * 2)).image { c in
            UIColor(white: 0.92, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: s * 2, height: s * 2))
            UIColor(white: 0.8, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 0, width: s, height: s)); c.fill(CGRect(x: s, y: s, width: s, height: s))
        }
    }
}
