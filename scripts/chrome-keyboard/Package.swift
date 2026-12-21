// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "chrome-keyboard",
  platforms: [.macOS(.v13)],
  products: [.executable(name: "chrome-keyboard", targets: ["ChromeKeyboard"])],
  targets: [
    .executableTarget(name: "ChromeKeyboard", path: "Sources"),
    .testTarget(name: "ChromeKeyboardTests", dependencies: ["ChromeKeyboard"], path: "Tests"),
  ]
)
