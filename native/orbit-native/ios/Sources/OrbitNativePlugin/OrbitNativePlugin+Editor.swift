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
        /// notebooks kept ready in this window (the one you just left, one loaded ahead): newest first
        var warm: [EditorViewController] = []
        static let warmMax = 2
        func take(_ docId: String) -> EditorViewController? {
            guard let i = warm.firstIndex(where: { $0.config.docId == docId }) else { return nil }
            return warm.remove(at: i)
        }
        /// keep this one ready; the oldest goes (never `protect`, the one about to open)
        func keep(_ vc: EditorViewController, protect: String? = nil) {
            warm.removeAll { $0 === vc || $0.config.docId == vc.config.docId }
            // kept light: only the page you were on stays drawn (the rest draw again as you scroll back)
            vc.keepOnlyCurrentPage()
            warm.insert(vc, at: 0)
            while warm.count > Slot.warmMax {
                if let i = warm.lastIndex(where: { $0.config.docId != protect }) { warm.remove(at: i) } else { break }
            }
        }
    }
    private static var slots: [ObjectIdentifier: Slot] = [:]
    /// memory is short: the notebooks kept ready go first
    private static let memoryWatch = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
        // only the oldest kept notebook goes (the last one you left stays ready); pictures are let go separately
        for s in slots.values where s.warm.count > 1 { s.warm.removeLast(); OrbitTrail.note("let go of a notebook kept ready") }
    }
    static func slot(_ plugin: AnyObject) -> Slot {
        _ = memoryWatch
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
        if SelfTest.on {
            // sync folders start off; then "Another folder" points at a test folder for the sync checks
            // (a slow Mac can load the pages a second time: by then the test folder below is on)
            if UserDefaults.standard.data(forKey: OrbitBackup.bookmarkKey("other")) == nil { SelfTest.log("sync default off \(OrbitSyncFolder.on.isEmpty ? "PASS" : "FAIL \(OrbitSyncFolder.on)")") }
            let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("selftest-sync", isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let b = try? dir.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(b, forKey: OrbitBackup.bookmarkKey("other"))
                OrbitSyncFolder.setOn("other", true)
            }
        }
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

    /// the notebooks kept ready in this window: { ids }
    @objc func editorWarm(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            call.resolve(["ids": OrbitEditorHost.slot(self).warm.map { $0.config.docId }])
        }
    }

    /// load a notebook ahead (not shown): opening it later is instant
    @objc func editorPrewarm(_ call: CAPPluginCall) {
        guard let json = call.getString("config"), let data = json.data(using: .utf8),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let cfg = EditorConfig(d) else { call.resolve(); return }
        let objects = d["objects"] as? [[String: Any]] ?? []
        OrbitTrail.note("load ahead: \(cfg.pages.count) pages, \(objects.count) items")
        // read here, not on the main thread (20,000 strokes held it for a good part of a second)
        let items = EdObject.read(objects)
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let host = self.bridge?.viewController, host.view.window != nil else { call.resolve(); return }
            let slot = OrbitEditorHost.slot(self)
            // memory is short, or it's already there / on screen
            if slot.current?.config.docId == cfg.docId || slot.warm.contains(where: { $0.config.docId == cfg.docId }) { call.resolve(); return }
            let vc = EditorViewController(config: cfg, objects: items)
            vc.view.frame = host.view.bounds
            vc.view.setNeedsLayout()
            vc.view.layoutIfNeeded()
            vc.keepOnlyCurrentPage()
            // after the one you just left (that one stays)
            slot.warm.append(vc)
            while slot.warm.count > OrbitEditorHost.Slot.warmMax { slot.warm.removeLast() }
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
            OrbitNativePlugin.put(vc, on: host) { _ in
                vc.addObjects(objects)
                call.resolve()
            }
        }
    }

    /// Shows the notebook as soon as nothing is in its way. A sheet still sliding away (New notebook's Create, the import's
    /// folder list) neither lets anything be shown over it nor answers another "close": the notebook never came until
    /// something else was tapped. So it's waited for, and looked at again until the notebook is really there.
    static func put(_ vc: UIViewController, on host: UIViewController, _ done: @escaping (Bool) -> Void) {
        var said = false
        attempt(vc, on: host, tries: 0, settled: { said }) { ok in
            guard !said else { return }
            said = true
            done(ok)
        }
    }

    private static func attempt(_ vc: UIViewController, on host: UIViewController, tries: Int, settled: @escaping () -> Bool, _ done: @escaping (Bool) -> Void) {
        // (shown, and perhaps already left again: looking once more would bring it back)
        if settled() { return }
        if tries > 0, (vc as? EditorViewController)?.leaving == true { return done(true) }
        let again: () -> Void = { [weak host] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                guard let h = host else { return done(false) }
                attempt(vc, on: h, tries: tries + 1, settled: settled, done)
            }
        }
        // (about ten seconds)
        guard tries < 200 else { OrbitTrail.note("the notebook couldn't be shown"); return done(false) }
        // there (its own answer didn't come)
        if host.presentedViewController === vc, !vc.isBeingDismissed { return vc.view.window == nil ? again() : done(true) }
        if let up = host.presentedViewController {
            // (a notebook being left closes itself)
            if !(up is EditorViewController), !up.isBeingDismissed, !up.isBeingPresented { up.dismiss(animated: false) }
            return again()
        }
        host.present(vc, animated: false) { done(true) }
        // (iPadOS refuses without a word; when it didn't, the next look finds the notebook there)
        again()
    }

    @objc func openEditor(_ call: CAPPluginCall) {
        guard let json = call.getString("config"), let data = json.data(using: .utf8),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let cfg = EditorConfig(d) else {
            call.reject("The document couldn't be opened in the native editor")
            return
        }
        let objects = d["objects"] as? [[String: Any]] ?? []
        OrbitTrail.note("open notebook: \(cfg.pages.count) pages, \(objects.count) items sent\(d["allIds"] != nil ? " (kept ready)" : "")")
        // read here, not on the main thread (one kept ready takes in only what changed, below)
        let items = d["allIds"] == nil ? EdObject.read(objects) : []
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let host = self.bridge?.viewController else {
                call.reject("No window")
                return
            }
            let slot = OrbitEditorHost.slot(self)
            // the web app restarted under an open notebook (iOS let its memory go): the notebook carries on as it
            // is, and everything in it is stored again (what was saved just before may not have arrived)
            if let cur = slot.current, cur.view.window != nil, cur.presentingViewController != nil, !cur.isBeingDismissed {
                if cur.config.docId == cfg.docId {
                    cur.model.flush()
                    cur.model.onSave?(cur.model.forSaving.map { $0.json() }, [])
                    call.resolve()
                    return
                }
            }
            // a restored version: the copy kept ready is thrown away (its pages may differ)
            if d["fresh"] as? Bool == true { _ = slot.take(cfg.docId) }
            let vc: EditorViewController
            if let w = slot.take(cfg.docId) {
                // kept ready: only what changed since comes in
                // (everything was sent: what isn't in it was removed meanwhile, on another device or by a restored
                // version. It stayed on the page, and came back for good once it was touched)
                let there: [String] = d["allIds"] as? [String] ?? objects.compactMap { $0["id"] as? String }
                w.reuse(cfg, objects: objects, allIds: there)
                vc = w
            } else if d["allIds"] != nil {
                // the web app sent only changes, but it isn't here any more: ask for the whole notebook
                call.reject("cold", "cold")
                return
            } else {
                vc = EditorViewController(config: cfg, objects: items)
            }
            vc.model.onSave = { [weak self] puts, dels in
                var payload: [String: Any] = ["put": puts, "del": dels]
                if !JSONSerialization.isValidJSONObject(payload) {
                    // one item with a size that isn't a number: only that one is left out, not everything written with it
                    payload["put"] = puts.filter { JSONSerialization.isValidJSONObject($0) }
                    OrbitTrail.note("an item couldn't be saved")
                }
                guard JSONSerialization.isValidJSONObject(payload),
                      let out = try? JSONSerialization.data(withJSONObject: payload),
                      let s = String(data: out, encoding: .utf8) else { return }
                // kept on disk until the web app has stored it (it may be ended before it does)
                let seq = OrbitSaveJournal.record(s)
                self?.notifyListeners("editorSave", data: ["json": s, "seq": seq])
            }
            vc.onRequest = { [weak self, weak vc] req in
                guard let vc = vc, let s = String(data: (try? JSONSerialization.data(withJSONObject: req)) ?? Data(), encoding: .utf8) else { return }
                if let me = self { OrbitEditorHost.slot(me).parked = vc }
                vc.dismiss(animated: false) {
                    self?.notifyListeners("editorRequest", data: ["json": s])
                }
            }
            vc.onCommand = { [weak self, weak vc] cmd in
                if let e = vc, !SamutPlan.allows(e, cmd) { return }
                guard let s = String(data: (try? JSONSerialization.data(withJSONObject: cmd)) ?? Data(), encoding: .utf8) else { return }
                self?.notifyListeners("editorCommand", data: ["json": s])
            }
            vc.onClose = { [weak self, weak vc] reason, pageId, tools in
                // left for another notebook or the library: kept ready for a quick way back
                if reason != "classic", let me = self, let vc = vc {
                    let target = reason.hasPrefix("open:") ? String(reason.dropFirst(5).split(separator: "#").first ?? "") : nil
                    OrbitEditorHost.slot(me).keep(vc, protect: target)
                }
                var r: [String: Any] = ["reason": reason, "tools": tools]
                if let p = pageId { r["pageId"] = p }
                OrbitTrail.note("notebook closed")
                self?.notifyListeners("editorClosed", data: r)
            }
            OrbitEditorHost.slot(self).current = vc
            // an alert or sheet still up (a message, a quiz, a picker) would stop iPadOS from showing the notebook:
            // it's closed first, then the notebook opens
            OrbitNativePlugin.put(vc, on: host) { ok in
                guard ok else { return call.reject("The notebook couldn't be shown. Please try again") }
                OrbitZoom.opened(vc, id: cfg.docId)
                call.resolve()
            }
        }
    }

    // MARK: more than one window (iPad): two notebooks side by side, each window its own Orbit

    /// a new Orbit window showing this document (Split View / Stage Manager)
    @objc func openWindow(_ call: CAPPluginCall) {
        let docId = call.getString("docId") ?? ""
        DispatchQueue.main.async {
            guard UIApplication.shared.supportsMultipleScenes else { return call.reject("This \(OrbitDevice.name) can't open another window.") }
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
