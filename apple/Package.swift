// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VacayAuction",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "VacayKit", targets: ["VacayKit"]),
        .library(name: "VacayUI", targets: ["VacayUI"]),
        .executable(name: "VacayMac", targets: ["VacayMac"]),
    ],
    targets: [
        // Models, API client, view models. Foundation + Observation only (no UI imports).
        .target(name: "VacayKit"),
        // SwiftUI views shared by iOS and macOS.
        .target(name: "VacayUI", dependencies: ["VacayKit"]),
        // Minimal macOS app entry point: `swift run VacayMac`.
        .executableTarget(name: "VacayMac", dependencies: ["VacayUI"]),
        .testTarget(name: "VacayKitTests", dependencies: ["VacayKit"]),
    ]
)
