import UIKit

/// what Samut runs on: the words say "iPhone" there, and a finger writes (there is no Apple Pencil)
enum OrbitDevice {
    static let phone = UIDevice.current.userInterfaceIdiom == .phone
    static let name: String = phone ? "iPhone" : "iPad"

    /// fingers and Pencil on this device. The iPhone keeps its own choice: the one that syncs is the iPad's
    static func inputMode(_ shared: String) -> String {
        phone ? UserDefaults.standard.string(forKey: "orbit-phone-input") ?? "finger-draw" : shared
    }
    static func keepInputMode(_ m: String) { UserDefaults.standard.set(m, forKey: "orbit-phone-input") }
}
