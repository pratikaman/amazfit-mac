// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AmazfitMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "AmazfitMac", targets: ["AmazfitMac"])
    ],
    targets: [
        .executableTarget(
            name: "AmazfitMac",
            path: "Sources/AmazfitMac",
            swiftSettings: [
                .unsafeFlags(["-parse-as-library"])
            ]
        )
    ]
)
