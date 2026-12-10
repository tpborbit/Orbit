import Foundation
import Capacitor
import UIKit

extension OrbitNativePlugin {
    /// a locked notebook is being opened: Face ID or the lock password
    @objc func notebookUnlock(_ call: CAPPluginCall) {
        let id = call.getString("id") ?? "", title = call.getString("title") ?? "Notebook"
        DispatchQueue.main.async {
            NotebookLock.start()
            guard var vc = self.bridge?.viewController else { call.resolve(["ok": false]); return }
            while let p = vc.presentedViewController, !p.isBeingDismissed { vc = p }
            NotebookLock.unlock(id: id, title: title, from: vc) { ok in call.resolve(["ok": ok]) }
        }
    }
}
