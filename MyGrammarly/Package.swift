// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MyGrammarly",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "MyGrammarly",
            path: "Sources/MyGrammarly",
            swiftSettings: [
                .unsafeFlags(["-parse-as-library"])
            ]
        ),
        .testTarget(
            name: "MyGrammarlyTests",
            dependencies: ["MyGrammarly"],
            path: "Tests/MyGrammarlyTests"
        )
    ]
)
