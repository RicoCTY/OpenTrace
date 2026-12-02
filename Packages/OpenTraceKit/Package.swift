// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OpenTraceKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "AppFeature", targets: ["AppFeature"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.0.0"),
    ],
    targets: [
        .target(name: "WTCore"),
        .target(
            name: "WTDesignSystem",
            dependencies: ["WTCore"]
        ),
        .target(
            name: "WTPersistence",
            dependencies: [
                "WTCore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            resources: [.process("Resources")]
        ),
        .target(
            name: "WTTransit",
            dependencies: ["WTCore"]
        ),
        .target(
            name: "WTMap",
            dependencies: ["WTCore", "WTDesignSystem"]
        ),
        .target(
            name: "FeatureExplore",
            dependencies: ["WTCore", "WTDesignSystem", "WTPersistence", "WTMap", "WTTransit"]
        ),
        .target(
            name: "AppFeature",
            dependencies: [
                "WTCore", "WTDesignSystem", "WTMap", "WTTransit",
                "FeatureExplore", "WTPersistence",
                .product(name: "Supabase", package: "supabase-swift"),
            ],
            linkerSettings: [
                .linkedFramework("Speech"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreLocation"),
            ]
        ),
        .testTarget(name: "WTCoreTests", dependencies: ["WTCore"]),
    ]
)
