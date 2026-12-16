// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "AIPaperEditor",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "KnowledgeCore", targets: ["KnowledgeCore"]),
        .executable(name: "PaperKnowledge", targets: ["PaperKnowledge"])
    ],
    dependencies: [.package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.99.6")],
    targets: [
        .target(name: "KnowledgeCore"),
        .executableTarget(name: "PaperApp", dependencies: ["SwiftTerm", "KnowledgeCore"]),
        .executableTarget(name: "PaperDraft"),
        .executableTarget(name: "PaperKnowledge", dependencies: ["KnowledgeCore"]),
        .testTarget(name: "PaperTests", dependencies: ["PaperApp", "KnowledgeCore"])
    ]
)
