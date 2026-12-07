import UIKit

/// The Café on the Focus page: the same native Café as in a notebook's focus panel (Editor/EditorCafe.swift),
/// talking to the web app through the shell (features/nativeShell/shellCafe.ts) instead of the editor.
final class ShellCafeHost: CafeHost {
    static let shared = ShellCafeHost()
    weak var view: CafeView?
    private var info: [String: Any] = [:]
    private var clock: Timer?

    func cafeSend(_ d: [String: Any]) { OrbitShell.command("cafeAction", d) }
    func cafeFocus(_ action: String, _ extra: [String: Any]) {
        var d = extra
        d["action"] = action
        OrbitShell.command("cafeAction", d)
    }
    var cafeAccent: UIColor { OrbitShell.state.theme.accent }
    var cafeAccentSoft: UIColor { OrbitShell.state.theme.accent.withAlphaComponent(0.32) }
    var cafePresenter: UIViewController? {
        var top = view?.window?.rootViewController
        while let p = top?.presentedViewController { top = p }
        return top
    }

    /// the Café for the Focus page (one at a time); asks for what it needs to know
    func make() -> CafeView {
        let v = view ?? CafeView(host: self)
        view = v
        if !info.isEmpty { v.update(FocusInfo(d: info)) }
        OrbitShell.command("focusInfo")
        clock?.invalidate()
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self, let v = self.view, v.window != nil else { return }
            v.tick(FocusInfo(d: self.info))
        }
        return v
    }

    /// answers from the web app
    func reply(_ d: [String: Any]) {
        switch d["kind"] as? String {
        case "focusInfo":
            info = d["focus"] as? [String: Any] ?? [:]
            view?.update(FocusInfo(d: info))
        case "cafeRoom": view?.setRoom(d)
        case "cafeCup": view?.setCup(d)
        default: break
        }
    }
}
