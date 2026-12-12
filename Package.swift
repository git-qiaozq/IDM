// swift-tools-version: 6.0
import PackageDescription
import Foundation

// 仅装命令行工具的 Mac 有 Swift Testing，但可能没有 XCTest。完整 Xcode 默认运行所有测试。
let tests = "Tests/IDMTests"
let excluded: [String] = Context.environment["IDM_SWIFT_TESTING_ONLY"] == "1"
    ? try FileManager.default.contentsOfDirectory(atPath: tests).filter {
        guard $0.hasSuffix(".swift") else { return false }
        return (try String(contentsOfFile: tests + "/" + $0, encoding: .utf8)).contains("import XCTest")
    } : []

let package = Package(
    name: "IDM",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "IDM", targets: ["IDM"])],
    targets: [
        .target(name: "Isaac64", path: "Sources/Isaac64", publicHeadersPath: "include"),
        .executableTarget(name: "IDM", dependencies: ["Isaac64"], path: "Sources/IDM"),
        .executableTarget(name: "IDMMCP", path: "Sources/IDMMCP"),
        .testTarget(name: "IDMTests", dependencies: ["IDM"], path: tests, exclude: excluded)
    ]
)
