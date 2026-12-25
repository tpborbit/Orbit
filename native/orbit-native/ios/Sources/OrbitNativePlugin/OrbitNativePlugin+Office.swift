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
        // slides: 16:9 pages; documents: A4
        let paper = slides ? CGRect(x: 0, y: 0, width: 960, height: 540) : CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        let r = UIPrintPageRenderer()
        r.addPrintFormatter(web.viewPrintFormatter(), startingAtPageAt: 0)
        r.setValue(NSValue(cgRect: paper), forKey: "paperRect")
        // the whole page is printable: Word's own margins are already part of the document (with an extra margin of
        // ours everything came out smaller than in Word). 816 px across → 595 pt is Word's 96 px = 72 pt.
        r.setValue(NSValue(cgRect: paper), forKey: "printableRect")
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

/// Locked (password) PDFs: opened with the password, then every page drawn into a new PDF without the lock
/// (still vector: text stays sharp and selectable), so Orbit can show, annotate and export it like any other.
extension OrbitNativePlugin {
    @objc func unlockPdf(_ call: CAPPluginCall) {
        guard let b64 = call.getString("data"), let data = Data(base64Encoded: b64) else { return call.reject("Bad file data") }
        let password = call.getString("password") ?? ""
        DispatchQueue.global(qos: .userInitiated).async {
            switch PdfUnlock.unlock(data, password: password) {
            case .success(let out): call.resolve(["data": out.base64EncodedString()])
            case .failure(let e): call.reject(e.message)
            }
        }
    }

    /// { data, name } → { data }: the same, asking for the password here, over the library or an open notebook
    /// (data "" = cancelled)
    @objc func unlockPdfAsk(_ call: CAPPluginCall) {
        guard let b64 = call.getString("data"), let data = Data(base64Encoded: b64) else { return call.reject("Bad file data") }
        let name = call.getString("name") ?? "This PDF"
        DispatchQueue.main.async { [weak self] in self?.askPdfPassword(data, name: name, again: false, call: call) }
    }

    private func askPdfPassword(_ data: Data, name: String, again: Bool, call: CAPPluginCall) {
        guard var top: UIViewController = bridge?.viewController else { return call.reject("No window") }
        while let p = top.presentedViewController {
            if p.isBeingDismissed {
                // a sheet is still going away: right after it (now, nothing would show)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.askPdfPassword(data, name: name, again: again, call: call) }
                return
            }
            top = p
        }
        let a = UIAlertController(title: again ? "That password didn’t work" : "Locked PDF", message: "“\(name)” is locked. Type its password to import it.", preferredStyle: .alert)
        a.addTextField { (f: UITextField) in
            f.isSecureTextEntry = true
            f.placeholder = "Password"
            f.accessibilityIdentifier = "pdf-password"
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in call.resolve(["data": ""]) })
        a.addAction(UIAlertAction(title: "Unlock", style: .default) { [weak self, weak a] _ in
            let typed = a?.textFields?.first?.text ?? ""
            DispatchQueue.global(qos: .userInitiated).async {
                switch PdfUnlock.unlock(data, password: typed) {
                case .success(let out):
                    call.resolve(["data": out.base64EncodedString()])
                case .failure(let e):
                    if e.message == "wrong-password", let me = self {
                        DispatchQueue.main.async { me.askPdfPassword(data, name: name, again: true, call: call) }
                    } else {
                        call.reject(e.message)
                    }
                }
            }
        })
        top.present(a, animated: true)
    }
}

enum PdfUnlock {
    struct Failure: Error { let message: String }

    static func unlock(_ data: Data, password: String) -> Result<Data, Failure> {
        guard let provider = CGDataProvider(data: data as CFData), let doc = CGPDFDocument(provider) else { return .failure(Failure(message: "This PDF couldn't be opened.")) }
        if doc.isEncrypted && !doc.isUnlocked {
            guard doc.unlockWithPassword(password) else { return .failure(Failure(message: "wrong-password")) }
        }
        let out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out as CFMutableData), let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else { return .failure(Failure(message: "Couldn't make the PDF.")) }
        for i in 1...max(1, doc.numberOfPages) {
            guard let page = doc.page(at: i) else { continue }
            let box = page.getBoxRect(.cropBox)
            let angle = ((page.rotationAngle % 360) + 360) % 360
            let turned = angle == 90 || angle == 270
            var media = CGRect(x: 0, y: 0, width: turned ? box.height : box.width, height: turned ? box.width : box.height)
            let info = [kCGPDFContextMediaBox as String: Data(bytes: &media, count: MemoryLayout<CGRect>.size)] as CFDictionary
            ctx.beginPDFPage(info)
            ctx.saveGState()
            // the page as it's shown (its turn included), filling the new page
            ctx.concatenate(page.getDrawingTransform(.cropBox, rect: media, rotate: 0, preserveAspectRatio: true))
            ctx.clip(to: box)
            ctx.drawPDFPageSafely(page)
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return .success(out as Data)
    }
}
