// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HaloKit",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "HaloShared", targets: ["HaloShared"]),
        .library(name: "HaloKit", targets: ["HaloKit"]),
        .executable(name: "halo", targets: ["halo"]),
        // The menu bar app sources. Lets `swift build` type-check them; the real Halo.app is
        // built by Xcode from project.yml (Tools/build.sh).
        .executable(name: "HaloApp", targets: ["HaloApp"]),
    ],
    targets: [
        // Foundation-only: messages, patterns, hook payloads, socket client. Shared by the app and the CLI.
        .target(name: "HaloShared"),
        // Everything that talks to the hardware and the system.
        .target(
            name: "HaloKit",
            dependencies: ["HaloShared"],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("Accelerate"),
                .linkedFramework("EventKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
            ]
        ),
        .executableTarget(name: "halo", dependencies: ["HaloShared"]),
        .executableTarget(name: "HaloApp", dependencies: ["HaloKit", "HaloShared"]),
        .testTarget(name: "HaloSharedTests", dependencies: ["HaloShared"]),
        .testTarget(name: "HaloKitTests", dependencies: ["HaloKit"]),
    ]
)
