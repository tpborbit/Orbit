import Capacitor
import UIKit
import WebKit

/// Word and PowerPoint (.doc .docx .ppt .pptx) → PDF, with iPadOS's own Office viewer: the file is shown in
/// a hidden web view, then printed page by page into a PDF that Orbit imports like any other PDF.
extension OrbitNativePlugin {
    @objc func officeToPdf(_ call: CAPPluginCall) {
        guard let b64 = call.getString("data"), let data = Data(base64Encoded: b64) else { return call.reject("Bad file data") }
        let name = call.getString("name") ?? "document.docx"
        let ext = (name as NSString).pathExtension.lowercased()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orbit-office-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("file.\(ext.isEmpty ? "docx" : ext)")
        do { try data.write(to: url) } catch { return call.reject("Couldn't read the file") }
        DispatchQueue.main.async {
            OfficeConverter.convert(url, slides: ext == "ppt" || ext == "pptx", in: self.bridge?.viewController?.view.window) { pdf in
                try? FileManager.default.removeItem(at: dir)
                guard let pdf = pdf, pdf.count > 0 else { return call.reject("This file couldn't be opened. Try saving it as PDF first.") }
                call.resolve(["data": pdf.base64EncodedString()])
            }
        }
    }
}

final class OfficeConverter: NSObject, WKNavigationDelegate {
    private static var running: [OfficeConverter] = []
    private let web: WKWebView
    private let slides: Bool
    private var done: ((Data?) -> Void)?

    static func convert(_ url: URL, slides: Bool, in window: UIWindow?, done: @escaping (Data?) -> Void) {
        let c = OfficeConverter(slides: slides, done: done)
        running.append(c)
        // the web view has to be on screen to lay the document out; it's out of sight and see-through
        c.web.frame = CGRect(x: -2000, y: 0, width: slides ? 1024 : 816, height: slides ? 768 : 1056)
        c.web.alpha = 0.01
        window?.addSubview(c.web)
        c.web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { c.finish(nil) } // gives up after 45 s
    }

    private init(slides: Bool, done: @escaping (Data?) -> Void) {
        web = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        self.slides = slides
        self.done = done
        super.init()
        web.navigationDelegate = self
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Office files finish drawing a moment after loading
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.render() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(nil) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(nil) }

    private func render() {
        // slides: 16:9 pages with no margin; documents: A4 with a small margin
        let paper = slides ? CGRect(x: 0, y: 0, width: 960, height: 540) : CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        let r = UIPrintPageRenderer()
        r.addPrintFormatter(web.viewPrintFormatter(), startingAtPageAt: 0)
        r.setValue(NSValue(cgRect: paper), forKey: "paperRect")
        r.setValue(NSValue(cgRect: slides ? paper : paper.insetBy(dx: 28, dy: 28)), forKey: "printableRect")
        let out = NSMutableData()
        UIGraphicsBeginPDFContextToData(out, paper, nil)
        r.prepare(forDrawingPages: NSRange(location: 0, length: r.numberOfPages))
        let bounds = UIGraphicsGetPDFContextBounds()
        for i in 0..<r.numberOfPages {
            UIGraphicsBeginPDFPage()
            r.drawPage(at: i, in: bounds)
        }
        UIGraphicsEndPDFContext()
        finish(r.numberOfPages > 0 ? out as Data : nil)
    }

    private func finish(_ data: Data?) {
        guard let d = done else { return }
        done = nil
        web.stopLoading()
        web.removeFromSuperview()
        d(data)
        OfficeConverter.running.removeAll { $0 === self }
    }
}
