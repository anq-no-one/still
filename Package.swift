// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Still",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "StillCore", targets: ["StillCore"]),
        .library(name: "StillCapture", targets: ["StillCapture"]),
        .library(name: "StillEngine", targets: ["StillEngine"]),
        .library(name: "StillMCP", targets: ["StillMCP"]),
        .executable(name: "still-transcribe", targets: ["still-transcribe"]),
        .executable(name: "still-mcp", targets: ["still-mcp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio", exact: "0.18.5"),
    ],
    targets: [
        .target(name: "StillCore"),
        .target(name: "StillMCP", dependencies: ["StillCore"]),
        .target(name: "StillCapture", dependencies: ["StillCore"]),
        .target(name: "StillEngine", dependencies: ["StillCore", "FluidAudio"]),
        .executableTarget(name: "still-transcribe", dependencies: ["StillEngine"]),
        .executableTarget(name: "still-mcp", dependencies: ["StillMCP"]),
        .testTarget(name: "StillCoreTests", dependencies: ["StillCore"]),
        .testTarget(name: "StillEngineTests", dependencies: ["StillEngine", "StillCore"]),
        .testTarget(name: "StillMCPTests", dependencies: ["StillMCP"]),
        .testTarget(name: "StillCaptureTests", dependencies: ["StillCapture"]),
    ]
)
