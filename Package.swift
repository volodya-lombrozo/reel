// swift-tools-version: 6.0
import Foundation
import PackageDescription

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path

let package = Package(
  name: "Reel",
  platforms: [.macOS(.v15)],
  products: [.executable(name: "reel", targets: ["Reel"])],
  dependencies: [
    .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.6.0")
  ],
  targets: [
    .executableTarget(
      name: "Reel",
      dependencies: [.product(name: "ArgumentParser", package: "swift-argument-parser")],
      linkerSettings: [
        .unsafeFlags([
          "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
          "-Xlinker", "__info_plist", "-Xlinker", "\(root)/Resources/Info.plist",
        ])
      ]
    ),
    .testTarget(name: "ReelTests", dependencies: ["Reel"]),
  ],
  swiftLanguageModes: [.v5]
)
