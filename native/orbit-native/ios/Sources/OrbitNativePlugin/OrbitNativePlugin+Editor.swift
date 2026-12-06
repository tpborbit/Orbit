import Foundation
import UIKit
import Capacitor

/// The native document editor (beta). The web app passes the document as JSON; changes come back
/// in small batches ("editorSave") and the web app stores and syncs them like its own.
enum OrbitEditorHost {
    /// one per window (each Orbit window has its own web app and plugin): the editor open there, and the editor
    /// while it has stepped aside for a web picker (kept alive here)
    final class Slot {
        weak var current: EditorViewController?
        var parked: EditorViewController?
    }
    private static var slots: [ObjectIdentifier: Slot] = [:]
    static func slot(_ plugin: AnyObject) -> Slot {
        let k = ObjectIdentifier(plugin)
        if let s = slots[k] { return s }
        let s = Slot()
        slots[k] = s
        return s
    }
}

extension OrbitNativePlugin {
    /// desk pets for the whole app: { pets: [{ kind, species, speed, w, h, sets: { walk: [png…] … } }] }
    @objc func petsSet(_ call: CAPPluginCall) {
        let d = call.getString("json").flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let list = d?["pets"] as? [[String: Any]] ?? []
        DispatchQueue.main.async {
            OrbitPets.set(list)
            call.resolve()
        }
    }

    /// Study With Me for the whole app: { study: {...} | null }
    @objc func studySet(_ call: CAPPluginCall) {
        let d = call.getString("json").flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        DispatchQueue.main.async {
            OrbitStudy.set(d?["study"] as? [String: Any])
            call.resolve()
        }
    }

    /// the iPad simulator self-test (CI): launched with ORBIT_SELFTEST=1
    @objc func selfTest(_ call: CAPPluginCall) {
        call.resolve(["on": SelfTest.on])
    }

    /// the focus timer: "focus-done" / "break-done"
    @objc func petsCheer(_ call: CAPPluginCall) {
        let k = call.getString("kind") ?? ""
        DispatchQueue.main.async {
            OrbitPets.cheer(k)
            call.resolve()
        }
    }

    /// item images and PDF links, sent by the web app after the editor opened
    @objc func editorSnapshots(_ call: CAPPluginCall) {
        guard let json = call.getString("json"), let data = json.data(using: .utf8),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { call.resolve(); return }
        DispatchQueue.main.async {
            OrbitEditorHost.slot(self).current?.applyExtras(d)
            call.resolve()
        }
    }

    /// back from a web picker, with the new items: { objects: [...] }
    @objc func editorResume(_ call: CAPPluginCall) {
        let d = call.getString("json").flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let objects = d?["objects"] as? [[String: Any]] ?? []
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let vc = OrbitEditorHost.slot(self).parked, let host = self.bridge?.viewController else { call.resolve(); return }
            OrbitEditorHost.slot(self).parked = nil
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
        let fromDisk = d["disk"] as? Bool == true
        let writeDisk = d["writeDisk"] as? Bool == true
        let sent = d["objects"] as? [[String: Any]] ?? []
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let host = self.bridge?.viewController else {
                call.reject("No window")
                return
            }
            guard let vc = EditorViewController.make(cfg, sent: sent, fromDisk: fromDisk, writeDisk: writeDisk) else {
                call.reject("cold", "cold")
                return
            }
            vc.model.onSave = { [weak self] puts, dels in
                let payload: [String: Any] = ["put": puts, "del": dels]
                guard JSONSerialization.isValidJSONObject(payload),
                      let out = try? JSONSerialization.data(withJSONObject: payload),
                      let s = String(data: out, encoding: .utf8) else { return }
                self?.notifyListeners("editorSave", data: ["json": s])
            }
            vc.onRequest = { [weak self, weak vc] req in
                guard let vc = vc, let s = String(data: (try? JSONSerialization.data(withJSONObject: req)) ?? Data(), encoding: .utf8) else { return }
                if let me = self { OrbitEditorHost.slot(me).parked = vc }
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
            OrbitEditorHost.slot(self).current = vc
            host.present(vc, animated: false) { call.resolve() }
        }
    }

    // MARK: more than one window (iPad): two notebooks side by side, each window its own Orbit

    /// a new Orbit window showing this document (Split View / Stage Manager)
    @objc func openWindow(_ call: CAPPluginCall) {
        let docId = call.getString("docId") ?? ""
        DispatchQueue.main.async {
            guard UIApplication.shared.supportsMultipleScenes else { return call.reject("This iPad can't open another window.") }
            UIApplication.shared.requestSceneSessionActivation(nil, userActivity: OrbitWindows.activity(docId), options: nil) { e in
                call.reject(e.localizedDescription)
            }
            call.resolve()
        }
    }

    /// asked by a window's web app when it starts: the document it was opened for, if any
    @objc func windowStart(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            // the scene remembers which document it was opened for (see SceneDelegate)
            let session = self?.bridge?.viewController?.view.window?.windowScene?.session
            let id = session?.userInfo?["docId"] as? String ?? ""
            if !id.isEmpty { session?.userInfo?["docId"] = nil }
            call.resolve(["docId": id])
        }
    }
}

enum OrbitWindows {
    static let activityType = "com.ponpaul.orbit.document"
    /// "open this document": what a new window is asked for with (and what a dragged notebook carries)
    static func activity(_ docId: String, title: String? = nil) -> NSUserActivity {
        let a = NSUserActivity(activityType: activityType)
        a.userInfo = ["docId": docId]
        a.title = title
        a.targetContentIdentifier = docId
        return a
    }
}
