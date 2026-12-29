import UIKit

/// what Samut runs on: the words say "iPhone" there, and a finger writes (there is no Apple Pencil)
enum OrbitDevice {
    static let phone = UIDevice.current.userInterfaceIdiom == .phone
    static let name: String = phone ? "iPhone" : "iPad"

    /// fingers and Pencil on this device. The setting that syncs is the iPad's: on an iPhone one finger always
    /// writes, two move the page (and Pan moves it with one)
    static func inputMode(_ shared: String) -> String { phone ? "finger-draw" : shared }
}
