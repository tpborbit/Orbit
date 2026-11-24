import Foundation
import UIKit
import Capacitor

/// The native document editor (beta). The web app passes the document as JSON; changes come back
/// in small batches ("editorSave") and the web app stores and syncs them like its own.
enum OrbitEditorHost {
    static weak var current: EditorViewController?
}

extension OrbitNativePlugin {
    /// item images and PDF links, sent by the web app after the editor opened
    @objc func editorSnapshots(_ call: CAPPluginCall) {
        guard let json = call.getString("json"), let data = json.data(using: .utf8),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { call.resolve(); return }
        DispatchQueue.main.async {
            OrbitEditorHost.current?.applyExtras(d)
            call.resolve()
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
            vc.onClose = { [weak self] reason, pageId, tools in
                var r: [String: Any] = ["reason": reason, "tools": tools]
                if let p = pageId { r["pageId"] = p }
                self?.notifyListeners("editorClosed", data: r)
            }
            OrbitEditorHost.current = vc
            host.present(vc, animated: false) { call.resolve() }
        }
    }
}
