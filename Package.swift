// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "AIPaperEditor",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.99.6")],
    targets: [
        .executableTarget(name: "PaperApp", dependencies: ["SwiftTerm"]),
        .executableTarget(name: "PaperDraft"),
        .testTarget(name: "PaperTests", dependencies: ["PaperApp"])
    ]
)
