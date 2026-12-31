import UIKit
import OrbitInk

/// Your own stickers from what is on the page: a drawing, a picture, or several things together, without the paper
/// behind them. They go to Stickers › My stickers, for every notebook.
extension PageView {
    /// only these items, on nothing (page units)
    func picture(of ids: Set<String>, in r: CGRect, scale: CGFloat) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = scale
        fmt.opaque = false
        let keep = ids.compactMap { layer(for: $0) }
        guard let host = keep.first?.superlayer else { return UIGraphicsImageRenderer(bounds: r, format: fmt).image { _ in } }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let all = host.sublayers ?? []
        let was = all.map { $0.isHidden }
        for l in all { l.isHidden = !keep.contains { $0 === l } }
        let img = UIGraphicsImageRenderer(bounds: r, format: fmt).image { c in host.render(in: c.cgContext) }
        for (l, h) in zip(all, was) { l.isHidden = h }
        CATransaction.commit()
        return img
    }
}

extension EditorViewController {
    /// cards, comments and lines between things aren't pictures
    func canBeSticker(_ o: EdObject) -> Bool { o.isStroke || ["image", "shape", "text"].contains(o.type) }

    /// "As it is" or "With a white edge", like the one round Samut's books
    func stickerMenu(_ ids: [String]) -> UIMenu {
        UIMenu(title: "Save as sticker", image: UIImage(systemName: "face.smiling"), children: [
            UIAction(title: "As it is", image: UIImage(systemName: "scribble")) { [weak self] _ in self?.saveSticker(ids, edge: false) },
            UIAction(title: "With a white edge", image: UIImage(systemName: "seal")) { [weak self] _ in self?.saveSticker(ids, edge: true) },
        ])
    }

    /// the same two ways, asked over the item
    func askSticker(_ ids: [String], at p: CGPoint, in page: PageView) {
        menuSheet("Save as sticker", at: p, in: page, [
            ("As it is", .default, { [weak self] in self?.saveSticker(ids, edge: false) }),
            ("With a white edge", .default, { [weak self] in self?.saveSticker(ids, edge: true) }),
        ])
    }

    func saveSticker(_ ids: [String], edge: Bool) {
        let items = ids.compactMap { model.objects[$0] }.filter { canBeSticker($0) }
        guard !items.isEmpty else { showToast("Choose a drawing or a picture first"); return }
        // one whole picture: its own file, so a GIF goes on moving
        if !edge, items.count == 1, let o = items.first, o.type == "image", o.rotation == 0, o.data["crop"] == nil, let fid = o.data["fileId"] as? String {
            stickerWanted = false
            StickerPanelController.lastTab = 1
            onCommand?(["cmd": "save-sticker", "fileId": fid])
            return
        }
        guard let img = stickerPicture(items, edge: edge), let data = img.pngData() else { showToast("That couldn’t be made into a sticker"); return }
        stickerWanted = false
        StickerPanelController.lastTab = 1
        onCommand?(["cmd": "store-file", "reqId": newId(), "data": data.base64EncodedString(), "name": "Sticker", "type": "image/png", "sticker": true])
    }

    func stickerPicture(_ items: [EdObject], edge: Bool) -> UIImage? {
        guard let page = pageViews.first(where: { $0.page.ownerId == items[0].ownerId }) else { return nil }
        var box = CGRect.null
        for o in items { box = box.union(o.pageBounds.insetBy(dx: -CGFloat(o.isStroke ? o.size : 1), dy: -CGFloat(o.isStroke ? o.size : 1))) }
        guard !box.isNull, box.width > 1, box.height > 1 else { return nil }
        let w = max(3, min(9, max(box.width, box.height) * 0.03))
        box = box.insetBy(dx: edge ? -w - 2 : -2, dy: edge ? -w - 2 : -2)
        // sharp when made bigger, and never huge
        let scale = min(4, 1600 / max(box.width, box.height))
        let plain = page.picture(of: Set(items.map { $0.id }), in: box, scale: scale)
        guard edge else { return plain }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = scale
        fmt.opaque = false
        let r = CGRect(origin: .zero, size: box.size)
        let white = UIGraphicsImageRenderer(bounds: r, format: fmt).image { c in
            plain.draw(in: r)
            c.cgContext.setBlendMode(.sourceIn)
            UIColor.white.setFill()
            c.cgContext.fill(r)
        }
        return UIGraphicsImageRenderer(bounds: r, format: fmt).image { _ in
            for ring in [w, w * 0.5] {
                for i in 0..<28 {
                    let a = CGFloat(i) / 28 * 2 * .pi
                    white.draw(in: r.offsetBy(dx: cos(a) * ring, dy: sin(a) * ring))
                }
            }
            plain.draw(in: r)
        }
    }

    /// My stickers › From this page: circle it, and it asks
    func stickerFromPage() {
        clearSelection()
        setTool(.lasso)
        stickerWanted = true
        showToast("Circle a drawing or a picture")
    }

    /// something was circled for a sticker
    func offerSticker() {
        guard stickerWanted, let page = selPage else { return }
        stickerWanted = false
        let ids = selection
        let b = selectionBounds()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self = self, self.presentedViewController == nil, self.selection == ids else { return }
            self.askSticker(ids, at: CGPoint(x: b.midX, y: b.midY), in: page)
        }
    }
}

extension EditorViewController {
    /// the simulator's check: a drawn heart as it is, and with a white edge
    func testSticker() {
        guard pageViews.indices.contains(currentPage) else { SelfTest.log("sticker FAIL (no page)"); return }
        let page = pageViews[currentPage]
        var pts: [Double] = []
        for i in 0...60 {
            let t = Double(i) / 60 * 2 * .pi
            pts += [200 + 4 * 16 * pow(sin(t), 3), 200 - 4 * (13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)), 0.5]
        }
        let o = EdObject.newStroke(ownerId: page.page.ownerId, z: 9000, abs: pts, tool: .ballpoint, color: "#d9425f", size: 5, pressure: false)
        model.commit([(o.id, o)])
        SelfTest.busy += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            defer { SelfTest.busy -= 1 }
            guard let self = self, let now = self.model.objects[o.id] else { SelfTest.log("sticker FAIL (no drawing)"); return }
            let plain = self.stickerPicture([now], edge: false), edged = self.stickerPicture([now], edge: true)
            // something is drawn, and there is no paper behind it
            func part(_ img: UIImage?) -> Double {
                guard let c = img?.cgImage else { return -1 }
                let n = 48
                var px = [UInt8](repeating: 0, count: n * n * 4)
                guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
                ctx.draw(c, in: CGRect(x: 0, y: 0, width: n, height: n))
                return Double((0..<n * n).filter { px[$0 * 4 + 3] > 40 }.count) / Double(n * n)
            }
            let a = part(plain), b = part(edged)
            SelfTest.log(a > 0.02 && a < 0.7 && b > a && b < 0.95 ? "sticker PASS (\(Int(a * 100))% \(Int(b * 100))%)" : "sticker FAIL (\(a) \(b))")
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tour", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let p = plain, let e = edged {
                let both = UIGraphicsImageRenderer(size: CGSize(width: 520, height: 280)).image { c in
                    UIColor(red: 0.55, green: 0.65, blue: 0.6, alpha: 1).setFill()
                    c.fill(CGRect(x: 0, y: 0, width: 520, height: 280))
                    p.draw(in: CGRect(x: 20, y: 30, width: 220, height: 220 * p.size.height / p.size.width))
                    e.draw(in: CGRect(x: 280, y: 30, width: 220, height: 220 * e.size.height / e.size.width))
                }
                try? both.jpegData(compressionQuality: 0.9)?.write(to: dir.appendingPathComponent("own-sticker.jpg"))
            }
            self.model.commit([(o.id, nil)])
        }
    }
}
