// swift-tools-version: 6.2
import PackageDescription

// The recognizer is a Rust static library; Scripts/setup.sh makes it before calling swift build.
let engine = Context.packageDirectory + "/Vendor/tinyasr/target/release"

let package = Package(
    name: "Murmur",
    platforms: [.macOS(.v15)],
    targets: [
        .systemLibrary(name: "CTinyASR"),
        .target(
            name: "MurmurCore",
            dependencies: ["CTinyASR"],
            linkerSettings: [.unsafeFlags(["\(engine)/libtinyasr.a"])]
        ),
        .executableTarget(
            name: "Murmur",
            dependencies: ["MurmurCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "MurmurCoreTests", dependencies: ["MurmurCore"]),
    ]
)
