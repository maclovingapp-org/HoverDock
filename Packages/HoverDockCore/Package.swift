// swift-tools-version: 6.2
import PackageDescription

// HoverDock's domain logic: Dock geometry, the hover timing state machine, merging Accessibility and
// window-server snapshots into preview cards, strip layout, settings storage and the design palette.
// No interface code and no system calls into other apps; the app target adapts those.
let package = Package(
    name: "HoverDockCore",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "HoverDockCore", targets: ["HoverDockCore"]),
    ],
    targets: [
        .target(name: "HoverDockCore"),
        .testTarget(
            name: "HoverDockCoreTests",
            dependencies: ["HoverDockCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
