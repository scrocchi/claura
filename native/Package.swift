// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Claura",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ClauraClient", targets: ["ClauraClient"]),
        .executable(name: "Claura", targets: ["ClauraDesktop"]),
        .library(name: "ClauraKit", targets: ["ClauraKit"]),
        .executable(name: "claura-engine", targets: ["ClauraCLI"])
    ],
    targets: [
        .target(name: "ClauraWire"),
        .target(name: "ClauraScan"),
        .target(name: "ClauraTransport", dependencies: ["ClauraWire"]),
        .target(name: "ClauraClient", dependencies: ["ClauraTransport"]),
        .executableTarget(name: "ClauraDesktop", dependencies: ["ClauraClient"]),
        .target(name: "ClauraDSP"),
        .target(name: "ClauraKit", dependencies: ["ClauraDSP","ClauraWire","ClauraTransport","ClauraScan"],
                resources: [.process("Presets"), .copy("Ambiences")]),
        .executableTarget(name: "ClauraCLI", dependencies: ["ClauraKit","ClauraTransport","ClauraScan"]),
        .testTarget(name: "ClauraKitTests", dependencies: ["ClauraKit","ClauraScan"])
    ],
    cLanguageStandard: .c11
)
