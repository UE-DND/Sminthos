// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Sminthos",
  defaultLocalization: "en",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "SminthosCore", targets: ["MouseCore", "MouseHID"]),
    .executable(name: "mouse-probe", targets: ["MouseProbe"]),
  ],
  targets: [
    .target(
      name: "MouseCore",
      resources: [.process("Resources")]
    ),
    .target(
      name: "MouseHID",
      dependencies: ["MouseCore"],
      resources: [.process("Resources")]
    ),
    .executableTarget(name: "MouseProbe", dependencies: ["MouseCore", "MouseHID"]),
    .testTarget(name: "MouseCoreTests", dependencies: ["MouseCore", "MouseHID"]),
  ],
  swiftLanguageModes: [.v6]
)
