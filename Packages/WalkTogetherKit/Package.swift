// swift-tools-version: 6.2
import PackageDescription

let featureDeps: [Target.Dependency] = ["WTCore", "WTDesignSystem", "WTBackend", "WTPersistence"]

let package = Package(
    name: "WalkTogetherKit",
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
            name: "WTLocation",
            dependencies: ["WTCore", "WTPersistence"]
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
            name: "WTBackend",
            dependencies: [
                "WTCore",
                "WTPersistence",
                "WTLocation",
                "WTTransit",
                .product(name: "Supabase", package: "supabase-swift"),
            ],
            resources: [.process("Resources")]
        ),
        .target(name: "FeatureOnboarding", dependencies: featureDeps),
        .target(name: "FeatureExplore", dependencies: featureDeps + ["WTMap", "WTLocation", "FeatureItinerary", "FeatureAmenities", "FeatureProgress"]),
        .target(name: "FeatureAmenities", dependencies: featureDeps + ["WTMap"]),
        .target(name: "FeatureProgress", dependencies: featureDeps + ["WTMap", "WTLocation"]),
        .target(name: "FeatureTogether", dependencies: featureDeps + ["WTMap"]),
        .target(name: "FeatureItinerary", dependencies: featureDeps + ["WTMap", "WTTransit", "WTLocation"]),
        .target(name: "FeatureRoutes", dependencies: featureDeps + ["WTMap"]),
        .target(name: "FeatureModeration", dependencies: featureDeps),
        .target(name: "FeatureAccount", dependencies: featureDeps + ["FeatureModeration"]),
        .target(
            name: "AppFeature",
            dependencies: [
                "WTCore", "WTDesignSystem", "WTBackend", "WTMap",
                "FeatureOnboarding", "FeatureExplore", "FeatureProgress", "FeatureAmenities",
                "FeatureTogether", "FeatureItinerary", "FeatureRoutes", "FeatureModeration", "FeatureAccount",
            ],
        ),
        .testTarget(name: "WTCoreTests", dependencies: ["WTCore"]),
        .testTarget(name: "WTLocationTests", dependencies: ["WTLocation", "WTCore"]),
        .testTarget(name: "WTPersistenceTests", dependencies: ["WTPersistence"]),
    ]
)
