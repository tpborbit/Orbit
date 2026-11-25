import Foundation
import UIKit
import Capacitor
import WebKit

extension WKWebView: WKWebViewLike {
    func clearScrollBackground() { scrollView.backgroundColor = .clear }
}

/// The native document editor (beta). The web app passes the document as JSON; changes come back
/// in small batches ("editorSave") and the web app stores and syncs them like its own.
enum OrbitEditorHost {
    static weak var current: EditorViewController?
    /// the editor while it has stepped aside for a web picker (kept alive here)
    static var parked: EditorViewController?
    /// the app's web view, set by the plugin
    static weak var webView: UIView?
    private static var home: (superview: UIView, index: Int, frame: CGRect, mask: UIView.AutoresizingMask, opaque: Bool, bg: UIColor?)?
    static let overlay = WebOverlayHost()

    /// Pets, Study With Me and the focus timer are the web app's own: the web view floats over the native
    /// editor (transparent), and only those take touches — everything else (and the Pencil) goes to the editor.
    static func attachWeb(into v: UIView) {
        guard let web = webView, web.superview !== overlay, let sup = web.superview else {
            if let web = webView, web.superview === overlay { v.bringSubviewToFront(overlay); overlay.frame = v.bounds }
            return
        }
        home = (sup, sup.subviews.firstIndex(of: web) ?? 0, web.frame, web.autoresizingMask, web.isOpaque, web.backgroundColor)
        overlay.frame = v.bounds
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        v.addSubview(overlay)
        web.isOpaque = false
        web.backgroundColor = .clear
        (web as? WKWebViewLike)?.clearScrollBackground()
        web.frame = overlay.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.addSubview(web)
    }

    static func detachWeb() {
        guard let web = webView, web.superview === overlay, let h = home else { return }
        web.removeFromSuperview()
        h.superview.insertSubview(web, at: min(h.index, h.superview.subviews.count))
        web.frame = h.superview.bounds
        web.autoresizingMask = h.mask
        web.isOpaque = h.opaque
        web.backgroundColor = h.bg
        overlay.removeFromSuperview()
        overlay.rects = []
        overlay.full = false
        home = nil
    }
}

/// lets touches through except on the web app's floating things (their rects come from the web app)
final class WebOverlayHost: UIView {
    var rects: [CGRect] = []
    var full = false

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if full { return super.hitTest(point, with: event) }
        // the Apple Pencil goes straight through to the page (like the web's pets)
        if let touches = event?.allTouches, touches.contains(where: { $0.type == .pencil }) { return nil }
        guard rects.contains(where: { $0.insetBy(dx: -4, dy: -4).contains(point) }) else { return nil }
        return super.hitTest(point, with: event)
    }
}

protocol WKWebViewLike { func clearScrollBackground() }

extension OrbitNativePlugin {
    /// where the web app's floating things are (pets, Study With Me, focus pill): { rects: [{x,y,w,h}], full }
    @objc func editorOverlay(_ call: CAPPluginCall) {
        let d = call.getString("json").flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let rects = (d?["rects"] as? [[String: Any]] ?? []).map {
            CGRect(x: num($0["x"]), y: num($0["y"]), width: num($0["w"]), height: num($0["h"]))
        }
        let full = d?["full"] as? Bool ?? false
        DispatchQueue.main.async {
            OrbitEditorHost.overlay.rects = rects
            OrbitEditorHost.overlay.full = full
            if full, let v = OrbitEditorHost.current?.view { v.bringSubviewToFront(OrbitEditorHost.overlay) }
            call.resolve()
        }
    }

    /// item images and PDF links, sent by the web app after the editor opened
    @objc func editorSnapshots(_ call: CAPPluginCall) {
        guard let json = call.getString("json"), let data = json.data(using: .utf8),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { call.resolve(); return }
        DispatchQueue.main.async {
            OrbitEditorHost.current?.applyExtras(d)
            call.resolve()
        }
    }

    /// back from a web picker, with the new items: { objects: [...] }
    @objc func editorResume(_ call: CAPPluginCall) {
        let d = call.getString("json").flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let objects = d?["objects"] as? [[String: Any]] ?? []
        DispatchQueue.main.async { [weak self] in
            guard let vc = OrbitEditorHost.parked, let host = self?.bridge?.viewController else { call.resolve(); return }
            OrbitEditorHost.parked = nil
            host.present(vc, animated: false) {
                vc.addObjects(objects)
                call.resolve()
            }
        }
    }

    @objc func openEditor(_ call: CAPPluginCall) {
        guard let json = call.getString("config"), let data = json.data(using: .utf8),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let cfg = EditorConfig(d) else {
            call.reject("The document couldn't be opened in the native editor")
            return
        }
        let objects = d["objects"] as? [[String: Any]] ?? []
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let host = self.bridge?.viewController else {
                call.reject("No window")
                return
            }
            let vc = EditorViewController(config: cfg, objects: objects)
            vc.model.onSave = { [weak self] puts, dels in
                let payload: [String: Any] = ["put": puts, "del": dels]
                guard JSONSerialization.isValidJSONObject(payload),
                      let out = try? JSONSerialization.data(withJSONObject: payload),
                      let s = String(data: out, encoding: .utf8) else { return }
                self?.notifyListeners("editorSave", data: ["json": s])
            }
            vc.onRequest = { [weak self, weak vc] req in
                guard let vc = vc, let s = String(data: (try? JSONSerialization.data(withJSONObject: req)) ?? Data(), encoding: .utf8) else { return }
                OrbitEditorHost.parked = vc
                OrbitEditorHost.detachWeb()
                vc.dismiss(animated: false) {
                    self?.notifyListeners("editorRequest", data: ["json": s])
                }
            }
            vc.onCommand = { [weak self] cmd in
                guard let s = String(data: (try? JSONSerialization.data(withJSONObject: cmd)) ?? Data(), encoding: .utf8) else { return }
                self?.notifyListeners("editorCommand", data: ["json": s])
            }
            vc.onClose = { [weak self] reason, pageId, tools in
                var r: [String: Any] = ["reason": reason, "tools": tools]
                if let p = pageId { r["pageId"] = p }
                self?.notifyListeners("editorClosed", data: r)
            }
            OrbitEditorHost.current = vc
            OrbitEditorHost.webView = self.bridge?.webView
            host.present(vc, animated: false) { call.resolve() }
        }
    }
}
