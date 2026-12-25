// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TimepassPanel",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "FocusCore", path: "Sources/FocusCore"),
        .executableTarget(
            name: "FocusCoreTests",
            dependencies: ["FocusCore"],
            path: "Sources/FocusCoreTests"
        ),
        .executableTarget(
            name: "TimepassMCP",
            dependencies: ["FocusCore"],
            path: "Sources/TimepassMCP"
        ),
        .executableTarget(
            name: "TimepassPanel",
            dependencies: ["FocusCore"],
            path: "mac/Sources"
        ),
    ]
)
