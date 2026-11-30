import UIKit
import Capacitor

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        // a window opened for one document ("Open in New Window", or a notebook dragged to the side of the
        // screen): the web app asks for it when it starts (OrbitNative.windowStart)
        if let act = connectionOptions.userActivities.first(where: { $0.activityType == "com.ponpaul.orbit.document" }),
           let id = act.userInfo?["docId"] as? String, !id.isEmpty {
            var info = session.userInfo ?? [:]
            info["docId"] = id
            session.userInfo = info
        }

        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = CAPBridgeViewController()
        window?.makeKeyAndVisible()

        SceneDelegateProxy.shared.scene(scene, willConnectTo: session, options: connectionOptions)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        SceneDelegateProxy.shared.scene(scene, openURLContexts: URLContexts)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        SceneDelegateProxy.shared.scene(scene, continue: userActivity)
    }
}
