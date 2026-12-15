// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "background_geolocation",
    platforms: [
        .iOS(.v15)
    ],
    products: [
        .library(
            name: "background-geolocation",
            targets: ["background_geolocation"]
        )
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "background_geolocation",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            cSettings: [
                .headerSearchPath("include/background_geolocation"),
                .headerSearchPath("Engine")
            ],
            linkerSettings: [
                .linkedFramework("CoreLocation"),
                .linkedFramework("CoreMotion"),
                .linkedFramework("Network"),
                .linkedFramework("UserNotifications"),
                .linkedLibrary("z"),
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
