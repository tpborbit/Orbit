import UIKit
import VisionKit
import Vision

// MARK: document scanner: the iPad's document camera (edges found, straightened, cleaned, several pages in a row).
// The scans become one PDF with each page's text hidden underneath (for search and Convert), added after this page.

final class ScanDelegate: NSObject, VNDocumentCameraViewControllerDelegate {
    weak var host: EditorViewController?
    init(host: EditorViewController) { self.host = host }

    func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
        let images = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }
        controller.dismiss(animated: true) { [weak host] in host?.addScannedPages(images) }
    }
    func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
        controller.dismiss(animated: true)
        host?.scanDelegate = nil
    }
    func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
        controller.dismiss(animated: true) { [weak host] in host?.showToast("The scan didn't work: \(error.localizedDescription)") }
        host?.scanDelegate = nil
    }
}

enum ScanPDF {
    /// Page width in points (A4 width); the height follows the scan.
    static let pageWidth: CGFloat = 595

    /// Words found on a scan, in Vision's 0…1 coordinates (origin bottom-left).
    static func recognize(_ img: UIImage) -> [(String, CGRect)] {
        guard let cg = img.cgImage else { return [] }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: cg, orientation: .up).perform([req])
        return (req.results ?? []).compactMap { o in
            guard let t = o.topCandidates(1).first?.string, !t.isEmpty else { return nil }
            return (t, o.boundingBox)
        }
    }

    static func make(_ images: [UIImage]) -> Data {
        let r = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageWidth, height: pageWidth * 1.414))
        return r.pdfData { ctx in
            for img in images {
                let h = img.size.width > 0 ? pageWidth * img.size.height / img.size.width : pageWidth * 1.414
                let page = CGRect(x: 0, y: 0, width: pageWidth, height: h)
                ctx.beginPage(withBounds: page, pageInfo: [:])
                // the words first, invisible, then the picture over them: search finds them, nobody sees them
                for (text, box) in recognize(img) {
                    let rect = CGRect(x: box.minX * page.width, y: (1 - box.maxY) * page.height, width: box.width * page.width, height: box.height * page.height)
                    var size = max(4, rect.height * 0.85)
                    let w = (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size)]).width
                    if w > 0 { size = max(3, min(size, size * rect.width / w)) }
                    (text as NSString).draw(at: rect.origin, withAttributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: UIColor.clear])
                }
                let scaled = img.size.width > 2000 ? UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 2000 * img.size.height / img.size.width)).image { _ in img.draw(in: CGRect(x: 0, y: 0, width: 2000, height: 2000 * img.size.height / img.size.width)) } : img
                if let jpg = scaled.jpegData(compressionQuality: 0.8), let im = UIImage(data: jpg) { im.draw(in: page) } else { img.draw(in: page) }
            }
        }
    }
}

extension EditorViewController {
    func scanDocument() {
        guard VNDocumentCameraViewController.isSupported else { showToast("This \(OrbitDevice.name) can't scan documents"); return }
        let d = ScanDelegate(host: self)
        scanDelegate = d
        let cam = VNDocumentCameraViewController()
        cam.delegate = d
        present(cam, animated: true)
    }

    func addScannedPages(_ images: [UIImage]) {
        scanDelegate = nil
        guard !images.isEmpty, pageViews.indices.contains(currentPage) else { return }
        let pageId = pageViews[currentPage].page.id
        showToast(images.count == 1 ? "Adding the scan…" : "Adding \(images.count) scanned pages…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = ScanPDF.make(images)
            DispatchQueue.main.async {
                self?.onCommand?(["cmd": "scan-pages", "pageId": pageId, "data": data.base64EncodedString(), "count": images.count])
            }
        }
    }
}
