import SwiftUI
import WTCore
import WTDesignSystem
import WTMap
import WTPersistence
import FeatureExplore
import FeatureAccount
import FeatureRoutes
import FeatureItinerary

public struct RootTabView: View {
    @State private var mapState = MapState()
    @State private var tab = Tab.home
    @State private var plans: [Itinerary] = []
    private let database: AppDatabase

    public init() {
        database = (try? AppDatabase.live()) ?? (try! AppDatabase.memory())
    }

    public var body: some View {
        TabView(selection: $tab) {
            HomeScreen(
                name: Profile.guest.displayName,
                plans: plans,
                weatherText: "28°",
                explored: 0,
                onOpenPlan: { tab = .plan },
                onExplore: { tab = .explore },
                onRoutes: { tab = .routes },
                onAccount: { tab = .account }
            )
                .tabItem { Label("Home", systemImage: "house") }
                .tag(Tab.home)

            ExploreView(
                mapState: $mapState,
                weatherText: "28°",
                warning: nil,
                areaLabel: "Central · 0%",
                pins: [],
                amenities: [],
                onPlan: { tab = .plan },
                onWalk: {},
                onShortcut: { _ in }
            )
            .tabItem { Label("Explore", systemImage: "map") }
            .tag(Tab.explore)

            RoutesScreen()
                .tabItem { Label("Routes", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                .tag(Tab.routes)

            PlanCalendarView(plans: plans)
                .tabItem { Label("Plan", systemImage: "calendar") }
                .tag(Tab.plan)

            AccountScreen(profile: .guest, explored: 0)
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
                .tag(Tab.account)
        }
        .tint(Theme.brand)
        .task { reloadPlans() }
    }

    private func reloadPlans() {
        plans = (try? database.cachedItineraries()) ?? []
    }
}

private enum Tab: Int, Hashable {
    case home, explore, routes, plan, account
}
