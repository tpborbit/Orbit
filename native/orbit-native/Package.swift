// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OrbitNative",
    platforms: [.iOS(.v15), .macCatalyst(.v16)],
    products: [
        .library(name: "OrbitNative", targets: ["OrbitNativePlugin"])
    ],
    dependencies: [
        .package(url: "https://github.com/ionic-team/capacitor-swift-pm.git", from: "8.0.0"),
        .package(path: "../orbit-ink")
    ],
    targets: [
        .target(
            name: "OrbitNativePlugin",
            dependencies: [
                .product(name: "Capacitor", package: "capacitor-swift-pm"),
                .product(name: "Cordova", package: "capacitor-swift-pm"),
                .product(name: "OrbitInk", package: "orbit-ink")
            ],
            path: "ios/Sources/OrbitNativePlugin",
            // Sarabun (open font licence), for "TH Sarabun New" text when that font isn't on the iPad
            resources: [.copy("Fonts"), .copy("Guide"), .copy("Wiki")])
    ]
)
