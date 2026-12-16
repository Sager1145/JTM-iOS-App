// swift-tools-version: 6.0
import PackageDescription

// Host-side stroke bake over a builder output directory (`build-display-network.py`):
// `DisplayInput` reads one region and `RegionBake` runs the stroke engine over it
// (`RailCore.NetworkStrokeBake`, the very code the app draws with). `RailBake` is the
// command-line tool around it; its JTRP v2 pack subcommands were retired on 2026-12-12
// (plan decision 6 — RLPK/TRPK is the only shipping format), so it now only prints the
// retired usage. The app never links any of this.
//
// It depends on RailKit by path, like `ios/tools/bench`, so it bakes exactly the sources the app
// ships. Run its tests with:
//
//     swift test --package-path ios/tools/railbake --scratch-path /tmp/jtm-railbake
let package = Package(
    name: "RailBake",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "RailBakeKit", targets: ["RailBakeKit"]),
        .executable(name: "RailBake", targets: ["RailBake"]),
    ],
    dependencies: [.package(path: "../../RailKit")],
    targets: [
        .target(
            name: "RailBakeKit",
            dependencies: [
                .product(name: "RailCore", package: "RailKit"),
                .product(name: "RailPresentation", package: "RailKit"),
            ]
        ),
        .executableTarget(name: "RailBake", dependencies: ["RailBakeKit"]),
        .testTarget(
            name: "RailBakeKitTests",
            dependencies: ["RailBakeKit", .product(name: "RailCore", package: "RailKit")]
        ),
    ]
)
