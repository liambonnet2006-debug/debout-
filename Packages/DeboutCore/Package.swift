// swift-tools-version: 5.10
import PackageDescription

// Cœur métier de Debout : 100 % Swift + Foundation, sans UIKit/SwiftUI.
// Compilable et testable avec `swift test` (macOS ou Linux).
let package = Package(
    name: "DeboutCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "DeboutCore", targets: ["DeboutCore"])
    ],
    targets: [
        .target(name: "DeboutCore"),
        .testTarget(name: "DeboutCoreTests", dependencies: ["DeboutCore"])
    ]
)
