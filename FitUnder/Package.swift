// swift-tools-version: 6.0
import PackageDescription

// FitCore is plain Foundation, so it builds and tests on Linux too.
// FitTools and the `fitunder` CLI use Apple frameworks (ImageIO, PDFKit,
// AVFoundation, Vision) and are only defined when building on macOS.
//
// Language mode is Swift 5 for now; strict Swift 6 concurrency checking is a
// follow-up once the code has been compiled on a Mac.

let swift5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

var products: [Product] = [
    .library(name: "FitCore", targets: ["FitCore"]),
]

var targets: [Target] = [
    .target(name: "FitCore", swiftSettings: swift5),
    .testTarget(name: "FitCoreTests", dependencies: ["FitCore"], swiftSettings: swift5),
]

#if os(macOS)
products += [
    .library(name: "FitTools", targets: ["FitTools"]),
    .executable(name: "fitunder", targets: ["fitunder"]),
    .library(name: "FitApp", targets: ["FitApp"]),
    .executable(name: "FitUnderApp", targets: ["FitUnderApp"]),
]
targets += [
    .target(name: "FitTools", dependencies: ["FitCore"], swiftSettings: swift5),
    .executableTarget(name: "fitunder", dependencies: ["FitCore", "FitTools"], swiftSettings: swift5),
    .testTarget(name: "FitToolsTests", dependencies: ["FitCore", "FitTools"], swiftSettings: swift5),
    // The SwiftUI app: all screens and app services. The Xcode project (project.yml) wraps it
    // in a real .app bundle with Sparkle; `swift run FitUnderApp` runs it unbundled for quick checks.
    .target(name: "FitApp", dependencies: ["FitCore", "FitTools"], swiftSettings: swift5),
    .executableTarget(name: "FitUnderApp", dependencies: ["FitApp", "FitTools"], swiftSettings: swift5),
    .testTarget(name: "FitAppTests", dependencies: ["FitApp", "FitTools", "FitCore"], swiftSettings: swift5),
]
#endif

let package = Package(
    name: "FitUnder",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
