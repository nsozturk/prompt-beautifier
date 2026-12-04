// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PromptBeautifier",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "PromptBeautifier", targets: ["PromptBeautifier"])
    ],
    targets: [
        .target(
            name: "PromptBeautifierCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "PromptBeautifier",
            dependencies: ["PromptBeautifierCore"],
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("AppKit"),
                .linkedFramework("Security"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "PromptBeautifierTests",
            dependencies: ["PromptBeautifierCore"]
        )
    ]
)
