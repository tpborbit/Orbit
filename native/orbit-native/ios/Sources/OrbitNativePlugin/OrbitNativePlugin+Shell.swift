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
            // every window gets the native layout (Split View, a notebook beside another): each its own
            OrbitShell.start(in: host, json: d) { [weak self] cmd in
                let json = (try? JSONSerialization.data(withJSONObject: cmd)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                self?.notifyListeners("shellCommand", data: ["json": json])
            }
            call.resolve(["owner": true])
        }
    }

    /// the start / sign-in screens (Shell/ShellGate.swift): which one to show, or "none"
    @objc func gate(_ call: CAPPluginCall) {
        let d = shellJSON(call) ?? [:]
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let host = self.bridge?.viewController else { call.resolve(); return }
            let g = ShellGate.gate(for: host)
            g.send = { [weak self] a in
                let json = (try? JSONSerialization.data(withJSONObject: a)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                self?.notifyListeners("gateAction", data: ["json": json])
            }
            g.apply(d)
            call.resolve()
        }
    }

    @objc func shellState(_ call: CAPPluginCall) {
        let d = shellJSON(call) ?? [:]
        DispatchQueue.main.async { [weak self] in
            OrbitShell.update(json: d, host: self?.bridge?.viewController)
            call.resolve()
        }
    }

    @objc func shellReply(_ call: CAPPluginCall) {
        let d = shellJSON(call) ?? [:]
        DispatchQueue.main.async { [weak self] in
            OrbitShell.reply(d, host: self?.bridge?.viewController)
            call.resolve()
        }
    }
}
