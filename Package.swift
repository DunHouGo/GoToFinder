// swift-tools-version:5.9
import PackageDescription

// 采用 SwiftPM 而非 Xcode 工程：本机只有 Command Line Tools（xcodebuild 不可用），
// SwiftPM 可完成编译、测试；App bundle 由 Scripts/build_app.sh 组装，仍可双击运行。
let package = Package(
    name: "GoToFinder",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "GoToFinderKit", targets: ["GoToFinderKit"]),
        .executable(name: "GoToFinder", targets: ["GoToFinder"]),
    ],
    targets: [
        .target(
            name: "GoToFinderKit",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .executableTarget(
            name: "GoToFinder",
            dependencies: ["GoToFinderKit"]
        ),
        // 本机只有 Command Line Tools，没有 XCTest 模块；
        // 测试以独立可执行 target 提供，`swift run GoToFinderKitTests` 执行。
        // 在装有 Xcode 的环境里可改回 .testTarget(path:) 后 `swift test`。
        .executableTarget(
            name: "GoToFinderKitTests",
            dependencies: ["GoToFinderKit"],
            path: "Tests/GoToFinderKitTests"
        ),
    ]
)
