// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "SheetLite", platforms: [.macOS(.v13)],
  dependencies: [
    .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.20")
  ],
  targets: [.executableTarget(name: "SheetLite", dependencies: ["ZIPFoundation"], path: "Sources")])
