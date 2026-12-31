import AuthenticationServices
import Capacitor
import CryptoKit
import UIKit

/// Signing in without leaving Samut: Apple's own sheet (Face ID, no page and no email), and Apple's sign-in window for
/// Google. That window hands its last address straight back to the app; a link opened by another app (Gmail's browser,
/// a closed sheet) could lose it on the way.
extension OrbitNativePlugin {
    /// is this build signed for Sign in with Apple? (the app of the first account isn't)
    static var hasAppleSignIn: Bool { Bundle.main.bundleIdentifier == "com.samutnotes.app" }

    /// → { available }
    @objc func signInWays(_ call: CAPPluginCall) { call.resolve(["apple": OrbitNativePlugin.hasAppleSignIn]) }

    /// → { token, nonce, name } — rejected with "cancelled" when the sheet is closed
    @objc func appleSignIn(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard OrbitNativePlugin.hasAppleSignIn else { call.reject("Sign in with Apple isn't in this version."); return }
            SignInHelper.shared.apple(from: self?.bridge?.viewController?.view.window) { r in
                switch r {
                case .success(let d): call.resolve(d)
                case .failure(let e): call.reject(SignInHelper.words(e))
                }
            }
        }
    }

    /// { url, scheme } → { url }: the address the page ended on
    @objc func webSignIn(_ call: CAPPluginCall) {
        guard let u = call.getString("url").flatMap(URL.init(string:)), u.scheme == "https", let scheme = call.getString("scheme") else { call.reject("No address"); return }
        DispatchQueue.main.async { [weak self] in
            SignInHelper.shared.web(u, scheme: scheme, from: self?.bridge?.viewController?.view.window) { r in
                switch r {
                case .success(let back): call.resolve(["url": back.absoluteString])
                case .failure(let e): call.reject(SignInHelper.words(e))
                }
            }
        }
    }
}

final class SignInHelper: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding, ASWebAuthenticationPresentationContextProviding {
    static let shared = SignInHelper()
    private weak var window: UIWindow?
    private var nonce = ""
    private var appleDone: ((Result<[String: Any], Error>) -> Void)?
    private var session: ASWebAuthenticationSession?

    static func words(_ e: Error) -> String {
        if let a = e as? ASAuthorizationError, a.code == .canceled { return "cancelled" }
        if let a = e as? ASWebAuthenticationSessionError, a.code == .canceledLogin { return "cancelled" }
        if let a = e as? ASAuthorizationError, a.code == .unknown { return "Sign in to an Apple Account in the Settings app first, then try again." }
        return e.localizedDescription
    }

    // MARK: Apple

    func apple(from w: UIWindow?, _ done: @escaping (Result<[String: Any], Error>) -> Void) {
        appleDone?(.failure(ASAuthorizationError(.canceled)))
        window = w
        appleDone = done
        nonce = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        let r = ASAuthorizationAppleIDProvider().createRequest()
        r.requestedScopes = [.email, .fullName]
        // (Apple gets the nonce's hash and puts it in the token; the server is given the nonce itself and compares)
        r.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
        let c = ASAuthorizationController(authorizationRequests: [r])
        c.delegate = self
        c.presentationContextProvider = self
        c.performRequests()
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization a: ASAuthorization) {
        let done = appleDone
        appleDone = nil
        guard let c = a.credential as? ASAuthorizationAppleIDCredential, let t = c.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else {
            done?(.failure(ASAuthorizationError(.invalidResponse)))
            return
        }
        let name = c.fullName.map { PersonNameComponentsFormatter().string(from: $0) } ?? ""
        done?(.success(["token": t, "nonce": nonce, "name": name]))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError e: Error) {
        let done = appleDone
        appleDone = nil
        done?(.failure(e))
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor { window ?? ASPresentationAnchor() }

    // MARK: Google

    func web(_ url: URL, scheme: String, from w: UIWindow?, _ done: @escaping (Result<URL, Error>) -> Void) {
        window = w
        session?.cancel()
        let s = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { [weak self] back, error in
            self?.session = nil
            if let b = back { done(.success(b)) } else { done(.failure(error ?? ASWebAuthenticationSessionError(.canceledLogin))) }
        }
        s.presentationContextProvider = self
        session = s
        if !s.start() { session = nil; done(.failure(ASWebAuthenticationSessionError(.presentationContextInvalid))) }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window ?? ASPresentationAnchor() }
}
