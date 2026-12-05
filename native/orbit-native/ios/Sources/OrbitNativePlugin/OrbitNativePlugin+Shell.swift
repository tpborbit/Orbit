import Foundation
import UIKit
import Capacitor

/// The native shell (sidebar, Notebooks, Settings): see Shell/ShellCore.swift.
extension OrbitNativePlugin {
    private func shellJSON(_ call: CAPPluginCall) -> [String: Any]? {
        call.getString("json").flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
    }

    @objc func shellStart(_ call: CAPPluginCall) {
        let d = shellJSON(call) ?? [:]
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let host = self.bridge?.viewController else { call.resolve(); return }
            // one window owns the native layout; another Orbit window (a notebook opened beside it) keeps the
            // web layout, so the two never fight over it (that crashed when themes changed with two windows open)
            if let r = OrbitShell.root, let owner = r.host, owner !== host, owner.view.window != nil {
                call.resolve(["owner": false])
                return
            }
            OrbitShell.send = { [weak self] cmd in
                let json = (try? JSONSerialization.data(withJSONObject: cmd)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                self?.notifyListeners("shellCommand", data: ["json": json])
            }
            OrbitShell.start(in: host, json: d)
            call.resolve(["owner": true])
        }
    }

    @objc func shellState(_ call: CAPPluginCall) {
        let d = shellJSON(call) ?? [:]
        DispatchQueue.main.async { [weak self] in
            // only the window that owns the native layout updates it
            if let owner = OrbitShell.root?.host, owner === self?.bridge?.viewController { OrbitShell.update(json: d) }
            call.resolve()
        }
    }

    @objc func shellReply(_ call: CAPPluginCall) {
        let d = shellJSON(call) ?? [:]
        DispatchQueue.main.async { [weak self] in
            if let owner = OrbitShell.root?.host, owner === self?.bridge?.viewController { OrbitShell.reply(d) }
            call.resolve()
        }
    }
}
