// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "midikeyboard",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "midikeyboard", targets: ["midikeyboard"])
    ],
    targets: [
        .executableTarget(
            name: "midikeyboard",
            path: "Sources/MIDIKeys",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreMIDI"),
                .linkedFramework("SwiftUI")
            ]
        )
    ]
)
