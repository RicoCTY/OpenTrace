import SwiftUI
import WTCore
import WTDesignSystem
import WTMap
import WTPersistence
import FeatureExplore
import FeatureAccount
import FeatureProgress
import FeatureRoutes
import FeatureTogether

public struct RootTabView: View {
    @State private var mapState = MapState()
    @State private var tab = 0
    private let database: AppDatabase

    public init() {
        database = (try? AppDatabase.memory()) ?? (try! AppDatabase.memory())
    }

    public var body: some View {
        TabView(selection: $tab) {
            ExploreView(
                mapState: $mapState,
                weatherText: "28°",
                warning: nil,
                areaLabel: "Central · 0%",
                pins: [],
                amenities: [],
                onPlan: {},
                onWalk: {},
                onShortcut: { _ in },
                onProgress: { tab = 1 }
            )
            .tabItem { Label("Explore", systemImage: "map") }
            .tag(0)

            ProgressScreen(database: database, config: .bundled)
                .tabItem { Label("Progress", systemImage: "chart.bar") }
                .tag(1)

            RoutesScreen()
                .tabItem { Label("Routes", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                .tag(2)

            TogetherScreen()
                .tabItem { Label("Together", systemImage: "person.2") }
                .tag(3)

            AccountScreen(profile: .guest, explored: 0)
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
                .tag(4)
        }
        .tint(Theme.brand)
    }
}
