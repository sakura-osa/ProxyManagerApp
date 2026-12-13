// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ProxySwitcher",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "ProxySwitcher", targets: ["ProxySwitcher"])
    ],
    targets: [
        .executableTarget(
            name: "ProxySwitcher",
            path: "ProxySwitcher",
            // Info.plist and Resources are only used when build_app.sh assembles the .app bundle.
            // Do NOT declare `resources:` here: SwiftPM would generate `Bundle.module`, which
            // calls fatalError() at launch when the resource bundle is not next to the app
            // (it never is inside a hand-assembled .app, nor on another machine).
            exclude: ["Info.plist", "Resources"]
        )
    ]
)
