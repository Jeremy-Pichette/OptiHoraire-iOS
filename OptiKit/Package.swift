// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OptiKit",
    defaultLocalization: "fr",
    platforms: [.iOS(.v18), .macOS(.v15), .tvOS(.v18), .watchOS(.v11), .visionOS(.v2)],
    products: [
        .library(name: "OptiKit", targets: ["OptiKit"]),
        .library(name: "OptiInterface", targets: ["OptiInterface"]),
    ],
    targets: [
        // The scheduling engine: plain values, no UI, callable from any thread.
        .target(name: "OptiKit", resources: [.process("Resources")]),
        // SwiftUI pieces shared by every app, the widgets included.
        .target(
            name: "OptiInterface",
            dependencies: ["OptiKit"],
            resources: [.process("Resources")],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "OptiKitTests", dependencies: ["OptiKit"]),
    ]
)
