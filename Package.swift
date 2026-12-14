// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "QuotaStats",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "QuotaStats", targets: ["QuotaStats"])
    ],
    targets: [
        .executableTarget(
            name: "QuotaStats",
            path: "Sources/QuotaStats"
        )
    ]
)
