// swift-tools-version: 6.2
import PackageDescription

/// Logique métier pure de HomeFlow (aucune dépendance à SwiftUI, SwiftData
/// ou CloudKit). Testable sous Linux comme sous macOS avec `swift test`.
let package = Package(
    name: "HomeFlowCore",
    defaultLocalization: "fr",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "HomeFlowCore", targets: ["HomeFlowCore"])
    ],
    targets: [
        .target(name: "HomeFlowCore"),
        .testTarget(name: "HomeFlowCoreTests", dependencies: ["HomeFlowCore"])
    ]
)
