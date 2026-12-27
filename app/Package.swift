// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BatteryHub",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "BatteryHub", targets: ["BatteryHub"]),
    ],
    targets: [
        .target(
            name: "battery_hub_coreFFI",
            path: "Sources/battery_hub_coreFFI",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "BatteryHub",
            dependencies: ["battery_hub_coreFFI"],
            path: "Sources/BatteryHub",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-L../target/release",
                    "-lbattery_hub_core",
                ]),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Charts"),
                .linkedLibrary("iconv"),
                .linkedLibrary("resolv"),
            ]
        ),
    ]
)
