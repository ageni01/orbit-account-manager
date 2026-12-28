// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Orbit",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Orbit", targets: ["Orbit"]),
        .executable(name: "orbit-import", targets: ["OrbitImport"]),
        .executable(name: "orbit-checks", targets: ["OrbitChecks"]),
    ],
    dependencies: [
        .package(url: "https://github.com/facebook/zstd.git", exact: "1.5.7")
    ],
    targets: [
        .target(name: "OrbitCore"),
        .target(
            name: "OrbitAdapters",
            dependencies: ["OrbitCore", .product(name: "libzstd", package: "zstd")]
        ),
        .executableTarget(name: "Orbit", dependencies: ["OrbitCore", "OrbitAdapters"]),
        // 导入器和回归工具有自己的入口，应用不会链接这两套代码。
        .target(
            name: "OrbitImportKit", dependencies: ["OrbitCore", "OrbitAdapters"], path: "Migration/ImportKit"),
        .executableTarget(
            name: "OrbitImport",
            dependencies: ["OrbitCore", "OrbitAdapters", "OrbitImportKit"],
            path: "Migration/CLI"
        ),
        .executableTarget(
            name: "OrbitChecks",
            dependencies: [
                "OrbitCore", "OrbitAdapters", "OrbitImportKit", .product(name: "libzstd", package: "zstd"),
            ],
            path: "Tests",
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
