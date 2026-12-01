import UIKit
import WebKit
import Capacitor

/// Import from a link (a GoodNotes share link, Notability, Drive, any PDF link): the page opens in Orbit's own
/// browser; the first file downloaded there (GoodNotes web: ⋯ → Export / Download as PDF) comes back to the app.
extension OrbitNativePlugin {
    @objc func openWebImport(_ call: CAPPluginCall) {
        guard let s = call.getString("url"), let url = URL(string: s), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return call.reject("That isn’t a web link.") }
        DispatchQueue.main.async { [weak self] in
            guard let host = self?.bridge?.viewController else { return call.reject("No window") }
            let vc = WebImportController(url: url) { result in
                if let (data, name, mime) = result {
                    call.resolve(["data": data.base64EncodedString(), "name": name, "mime": mime])
                } else {
                    call.resolve(["data": "", "name": "", "mime": ""])
                }
            }
            let nav = UINavigationController(rootViewController: vc)
            nav.modalPresentationStyle = .pageSheet
            host.present(nav, animated: true)
        }
    }
}

final class WebImportController: UIViewController, WKNavigationDelegate, WKDownloadDelegate, WKUIDelegate {
    private let start: URL
    private var done: (((Data, String, String)?) -> Void)?
    private let web: WKWebView
    private var files: [ObjectIdentifier: (url: URL, name: String, mime: String)] = [:]
    private let status = UILabel()

    init(url: URL, done: @escaping ((Data, String, String)?) -> Void) {
        start = url
        self.done = done
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default() // signed in to GoodNotes etc. stays between visits
        web = WKWebView(frame: .zero, configuration: c)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = start.host
        view.backgroundColor = .systemBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.finish(nil) })
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(image: UIImage(systemName: "arrow.clockwise"), primaryAction: UIAction { [weak self] _ in self?.web.reload() }),
            UIBarButtonItem(image: UIImage(systemName: "chevron.backward"), primaryAction: UIAction { [weak self] _ in self?.web.goBack() }),
        ]
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        status.text = "Use Download / Export as PDF on this page — the file comes into Orbit."
        status.font = .systemFont(ofSize: 13, weight: .medium)
        status.textColor = .secondaryLabel
        status.textAlignment = .center
        status.numberOfLines = 2
        status.backgroundColor = .secondarySystemBackground
        status.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(status)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor), web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: status.topAnchor),
            status.leadingAnchor.constraint(equalTo: view.leadingAnchor), status.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            status.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor), status.heightAnchor.constraint(equalToConstant: 44),
        ])
        web.load(URLRequest(url: start))
    }

    private func finish(_ r: (Data, String, String)?) {
        guard let d = done else { return }
        done = nil
        dismiss(animated: true) { d(r) }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if let d = done { done = nil; d(nil) } // swiped away
    }

    // a link marked "download", or a file the page can't show (a PDF from a blob, a .goodnotes, a zip): download it
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.shouldPerformDownload ? .download : .allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let mime = response.response.mimeType ?? ""
        let attach = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().contains("attachment") ?? false
        // a PDF opened as the page itself is taken too (a direct PDF link)
        let take = attach || !response.canShowMIMEType || (mime == "application/pdf" && response.isForMainFrame)
        decisionHandler(take ? .download : .allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    // links that open a new tab (target=_blank) open here instead
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("web-import-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(suggestedFilename.isEmpty ? "Download.pdf" : suggestedFilename)
        files[ObjectIdentifier(download)] = (url, url.lastPathComponent, response.mimeType ?? "application/pdf")
        status.text = "Downloading “\(url.lastPathComponent)”…"
        completionHandler(url)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let f = files[ObjectIdentifier(download)], let data = try? Data(contentsOf: f.url) else { return }
        try? FileManager.default.removeItem(at: f.url.deletingLastPathComponent())
        status.text = "Got “\(f.name)”"
        finish((data, f.name, f.mime))
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        status.text = "The download didn’t finish: \(error.localizedDescription)"
    }
}
