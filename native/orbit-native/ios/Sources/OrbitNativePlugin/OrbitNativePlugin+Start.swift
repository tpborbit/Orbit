import Capacitor
import Foundation
import UIKit
import WebKit

/// iPadOS can end the web part of the app while it is still starting (little memory, a busy iPad). Capacitor then asks
/// for a reload, but nothing had been loaded yet, so nothing came: Orbit stayed empty until it was closed by hand.
/// Here the first page is looked for, and loaded again if it isn't there.
extension OrbitNativePlugin {
    /// every 3 seconds until the page answers (at most 2 minutes); two empty answers in a row load it again
    func watchStart(_ tries: Int = 0, empty: Int = 0) {
        guard tries < 40 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self = self, let web = self.bridge?.webView else { return }
            // still on its way
            if web.isLoading { self.watchStart(tries + 1); return }
            var answered = false
            let judge: (Bool) -> Void = { [weak self] (there: Bool) in
                guard !answered else { return }
                answered = true
                if there { return }
                guard let self = self else { return }
                if empty + 1 < 2 { self.watchStart(tries + 1, empty: empty + 1); return }
                self.startAgain()
                self.watchStart(tries + 1)
            }
            web.evaluateJavaScript("location.protocol") { (result: Any?, error: Error?) in
                let scheme = (result as? String) ?? ""
                judge(error == nil && !scheme.isEmpty && scheme != "about:")
            }
            // a web part that has ended may never answer
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { judge(false) }
        }
    }

    private func startAgain() {
        guard let b = self.bridge, let web = b.webView, !web.isLoading else { return }
        CAPLog.print("[orbit] the web part ended while starting: loading it again")
        _ = web.load(URLRequest(url: b.config.appStartServerURL))
    }
}
