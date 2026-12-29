import UIKit
import LocalAuthentication
import CryptoKit
import Security

/// Locked notebooks: Face ID / Touch ID, or Orbit's lock password (kept in the iPad's keychain, as a salted hash).
/// Unlocked notebooks stay open until Orbit goes to the background.
enum NotebookLock {
    static var unlocked = Set<String>()
    private static let service = "orbit-notebook-lock"
    private static var observer: NSObjectProtocol?

    static func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            unlocked.removeAll()
        }
    }

    // ---- the password (salt + SHA-256 in the keychain)

    private static func read() -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }
    private static func write(_ d: Data) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = d
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
    static var hasPassword: Bool { read() != nil }

    private static func hash(_ password: String, salt: Data) -> Data { Data(SHA256.hash(data: salt + Data(password.utf8))) }
    static func setPassword(_ p: String) {
        var salt = Data(count: 16)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        write(salt + hash(p, salt: salt))
    }
    static func check(_ p: String) -> Bool {
        guard let d = read(), d.count == 48 else { return false }
        let salt = d.prefix(16)
        return hash(p, salt: Data(salt)) == d.suffix(32)
    }

    // ---- asking

    static var biometryName: String {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch c.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return ""
        }
    }

    /// choose the lock password (twice); done(true) once it's set
    static func choosePassword(from vc: UIViewController, done: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: "Choose a lock password", message: "Locked notebooks open with \(biometryName.isEmpty ? "this password" : biometryName + " or this password"). It's kept only on this \(OrbitDevice.name).", preferredStyle: .alert)
        a.addTextField { $0.isSecureTextEntry = true; $0.placeholder = "Password" }
        a.addTextField { $0.isSecureTextEntry = true; $0.placeholder = "Again" }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(false) })
        a.addAction(UIAlertAction(title: "Set", style: .default) { [weak a] _ in
            let p1 = a?.textFields?[0].text ?? "", p2 = a?.textFields?[1].text ?? ""
            guard p1.count >= 4, p1 == p2 else {
                let e = UIAlertController(title: p1.count < 4 ? "Use at least 4 characters" : "The two didn't match", message: nil, preferredStyle: .alert)
                e.addAction(UIAlertAction(title: "Try again", style: .default) { _ in choosePassword(from: vc, done: done) })
                e.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(false) })
                vc.present(e, animated: true)
                return
            }
            setPassword(p1)
            done(true)
        })
        vc.present(a, animated: true)
    }

    /// Face ID first (if the iPad has it), then the password
    static func unlock(id: String, title: String, from vc: UIViewController, done: @escaping (Bool) -> Void) {
        if unlocked.contains(id) { done(true); return }
        let finish: (Bool) -> Void = { ok in
            if ok { unlocked.insert(id) }
            done(ok)
        }
        let c = LAContext()
        c.localizedFallbackTitle = hasPassword ? "Use password" : ""
        if c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) {
            c.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Open “\(title)”") { ok, _ in
                DispatchQueue.main.async { ok ? finish(true) : askPassword(title: title, from: vc, done: finish) }
            }
        } else {
            askPassword(title: title, from: vc, done: finish)
        }
    }

    static func askPassword(title: String, from vc: UIViewController, done: @escaping (Bool) -> Void) {
        guard hasPassword else {
            // no password yet (set on another iPad, say): the iPad's own passcode
            let c = LAContext()
            c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open “\(title)”") { ok, _ in DispatchQueue.main.async { done(ok) } }
            return
        }
        let a = UIAlertController(title: "“\(title)” is locked", message: "Enter your lock password", preferredStyle: .alert)
        a.addTextField { $0.isSecureTextEntry = true; $0.placeholder = "Password" }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(false) })
        a.addAction(UIAlertAction(title: "Forgot?", style: .default) { _ in
            // the iPad's own passcode resets it
            let c = LAContext()
            c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Choose a new lock password") { ok, _ in
                DispatchQueue.main.async {
                    guard ok else { done(false); return }
                    choosePassword(from: vc) { set in done(set) }
                }
            }
        })
        a.addAction(UIAlertAction(title: "Open", style: .default) { [weak a] _ in
            if check(a?.textFields?.first?.text ?? "") { done(true) } else {
                let e = UIAlertController(title: "Wrong password", message: nil, preferredStyle: .alert)
                e.addAction(UIAlertAction(title: "Try again", style: .default) { _ in askPassword(title: title, from: vc, done: done) })
                e.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(false) })
                vc.present(e, animated: true)
            }
        })
        vc.present(a, animated: true)
    }

    /// the cover a locked notebook shows (no page, no writing)
    static func cover(aspect: CGFloat) -> UIImage {
        let size = CGSize(width: 300, height: 300 * aspect)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor(red: 0.30, green: 0.34, blue: 0.40, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let img = UIImage(systemName: "lock.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 64, weight: .semibold))?.withTintColor(.white, renderingMode: .alwaysOriginal)
            img?.draw(at: CGPoint(x: size.width / 2 - (img?.size.width ?? 0) / 2, y: size.height / 2 - (img?.size.height ?? 0) / 2))
        }
    }
}
