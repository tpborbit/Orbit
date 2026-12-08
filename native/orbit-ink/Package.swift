// swift-tools-version: 5.9
import PackageDescription

// Orbit's ink engine in Swift (a faithful port of the web app's src/canvas/ink.ts + perfect-freehand),
// so strokes look identical on iPad (native), Android and the web. Pure Foundation: tested on macOS.
let package = Package(
    name: "OrbitInk",
    platforms: [.iOS(.v15), .macOS(.v12), .macCatalyst(.v16)],
    products: [
        .library(name: "OrbitInk", targets: ["OrbitInk"])
    ],
    targets: [
        .target(name: "OrbitInk", path: "Sources/OrbitInk"),
        .testTarget(name: "OrbitInkTests", dependencies: ["OrbitInk"], path: "Tests/OrbitInkTests", resources: [.copy("golden.json")])
    ]
)
