// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DiarioSalute",
    platforms: [.iOS(.v17)],
    products: [
        // xtool vuole un solo prodotto "library": e' l'app principale.
        .library(name: "DiarioSalute", targets: ["DiarioSalute"])
    ],
    targets: [
        .target(
            name: "DiarioSalute",
            path: "Sources/DiarioSalute"
        )
    ]
)
