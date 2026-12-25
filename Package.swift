// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MarkdownReview",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "MarkdownReview", targets: ["MarkdownReviewApp"])
    ],
    targets: [
        .executableTarget(
            name: "MarkdownReviewApp",
            path: "Sources/MarkdownReviewApp",
            resources: [.copy("Mermaid")],
            linkerSettings: [.linkedFramework("WebKit")]
        )
    ],
    swiftLanguageModes: [.v5]
)
