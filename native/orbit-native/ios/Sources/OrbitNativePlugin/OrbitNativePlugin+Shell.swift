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
            OrbitShell.send = { [weak self] cmd in
                let json = (try? JSONSerialization.data(withJSONObject: cmd)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                self?.notifyListeners("shellCommand", data: ["json": json])
            }
            OrbitShell.start(in: host, json: d)
            call.resolve()
        }
    }

    @objc func shellState(_ call: CAPPluginCall) {
        let d = shellJSON(call) ?? [:]
        DispatchQueue.main.async {
            OrbitShell.update(json: d)
            call.resolve()
        }
    }

    @objc func shellReply(_ call: CAPPluginCall) {
        let d = shellJSON(call) ?? [:]
        DispatchQueue.main.async {
            OrbitShell.reply(d)
            call.resolve()
        }
    }
}
