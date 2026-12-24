// swift-tools-version: 6.0
import Foundation
import PackageDescription

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path

#if arch(arm64)
  let host = "arm64"
#else
  let host = "x86_64"
#endif
let architecture = ProcessInfo.processInfo.environment["REEL_WHISPER_ARCH"] ?? host

let package = Package(
  name: "Reel",
  platforms: [.macOS(.v15)],
  products: [.executable(name: "reel", targets: ["Reel"])],
  dependencies: [
    .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.6.0")
  ],
  targets: [
    .systemLibrary(name: "CWhisper"),
    .executableTarget(
      name: "Reel",
      dependencies: [
        "CWhisper", .product(name: "ArgumentParser", package: "swift-argument-parser"),
      ],
      linkerSettings: [
        .linkedLibrary("c++"),
        .linkedFramework("Accelerate"),
        .linkedFramework("Metal"),
        .unsafeFlags([
          "\(root)/.build/native/\(architecture)/libreel-whisper.a",
          "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
          "-Xlinker", "__whisper_notice", "-Xlinker", "\(root)/Resources/whisper-LICENSE.txt",
          "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
          "-Xlinker", "__info_plist", "-Xlinker", "\(root)/Resources/Info.plist",
        ]),
      ]
    ),
    .testTarget(name: "ReelTests", dependencies: ["Reel"]),
  ],
  swiftLanguageModes: [.v5]
)
