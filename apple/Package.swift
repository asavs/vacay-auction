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
    dependencies: [
        // One-month-at-a-time calendar on iOS. UIKit only, so it is linked on iOS alone;
        // macOS keeps the SwiftUI grid (see MonthCalendar.swift).
        .package(url: "https://github.com/airbnb/HorizonCalendar.git", exact: "2.0.0"),
    ],
    targets: [
        // Models, API client, view models. Foundation + Observation only (no UI imports).
        .target(name: "VacayKit"),
        // SwiftUI views shared by iOS and macOS.
        .target(name: "VacayUI", dependencies: [
            "VacayKit",
            .product(name: "HorizonCalendar", package: "HorizonCalendar", condition: .when(platforms: [.iOS])),
        ]),
        // Minimal macOS app entry point: `swift run VacayMac`.
        .executableTarget(name: "VacayMac", dependencies: ["VacayUI"]),
        .testTarget(name: "VacayKitTests", dependencies: ["VacayKit"]),
    ]
)
