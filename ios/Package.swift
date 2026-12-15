// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DiarioSalute",
    platforms: [.iOS(.v17)],
    products: [
        .executable(name: "DiarioSalute", targets: ["DiarioSalute"])
    ],
    targets: [
        .executableTarget(
            name: "DiarioSalute",
            path: "Sources/DiarioSalute"
        )
    ]
)
