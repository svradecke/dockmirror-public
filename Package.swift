// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DockMirror",
    platforms: [.macOS(.v26)],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1")],
    targets: [
        .executableTarget(name: "DockMirror", dependencies: [.product(name: "Sparkle", package: "Sparkle")],
                          swiftSettings: [.swiftLanguageMode(.v5)],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "DockMirrorTests", dependencies: ["DockMirror"],
                    swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
