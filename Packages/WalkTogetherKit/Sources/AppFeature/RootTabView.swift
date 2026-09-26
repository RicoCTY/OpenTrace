import MapKit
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
    @State private var exploreQuery = ""
    @State private var searchPins: [WTMap.MapPin] = []
    @State private var areaLabel = "Central · 0%"
    @State private var searchNotice = ""
    @State private var searchTask: Task<Void, Never>?
    private let database: AppDatabase

    public init() {
        database = (try? AppDatabase.live()) ?? (try! AppDatabase.memory())
    }

    public var body: some View {
        TabView(selection: $tab) {
            HomeScreen(
                name: Profile.guest.displayName,
                plans: plans,
                searchNotice: $searchNotice,
                onOpenPlan: { tab = .plan },
                onExplore: { tab = .explore },
                onRoutes: { tab = .routes },
                onAccount: { tab = .account },
                onSearch: searchPlace
            )
                .tabItem { Label("Home", systemImage: "house") }
                .tag(Tab.home)

            ExploreView(
                mapState: $mapState,
                weatherText: "28°",
                warning: nil,
                areaLabel: areaLabel,
                pins: searchPins,
                amenities: [],
                query: $exploreQuery,
                onSearch: searchPlace,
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

    private func searchPlace(_ raw: String) {
        let typed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        let query = Self.placeQuery(typed)
        exploreQuery = typed
        searchNotice = ""
        searchTask?.cancel()
        searchTask = Task {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = MapState.hongKong
            request.resultTypes = [.pointOfInterest, .address]
            do {
                let response = try await MKLocalSearch(request: request).start()
                if Task.isCancelled { return }
                guard let item = response.mapItems.first else {
                    searchNotice = Self.missedPlace
                    return
                }
                let coordinate = item.placemark.coordinate
                let bounds = response.boundingRegion.span
                let region = MKCoordinateRegion(
                    center: coordinate,
                    span: MKCoordinateSpan(
                        latitudeDelta: min(max(bounds.latitudeDelta, 0.012), 0.08),
                        longitudeDelta: min(max(bounds.longitudeDelta, 0.012), 0.08)
                    )
                )
                mapState.show(region)
                searchPins = [WTMap.MapPin(
                    id: "search-\(coordinate.latitude)-\(coordinate.longitude)",
                    latitude: coordinate.latitude,
                    longitude: coordinate.longitude,
                    title: item.name ?? typed,
                    symbol: "mappin",
                    selected: true
                )]
                areaLabel = item.name ?? typed
                searchNotice = ""
                tab = .explore
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                searchNotice = Self.missedPlace
            }
        }
    }

    private static var missedPlace: String {
        Locale.current.language.languageCode == .chinese ? "搵唔到呢個地方" : "No place found"
    }

    private static func placeQuery(_ typed: String) -> String {
        let key = typed.lowercased()
        let aliases = [
            "mk": "Mong Kok, Hong Kong",
            "mongkok": "Mong Kok, Hong Kong",
            "mong kok": "Mong Kok, Hong Kong",
            "旺角": "Mong Kok, Hong Kong",
            "tst": "Tsim Sha Tsui, Hong Kong",
            "尖沙咀": "Tsim Sha Tsui, Hong Kong",
            "cwb": "Causeway Bay, Hong Kong",
            "銅鑼灣": "Causeway Bay, Hong Kong",
            "tc": "Tung Chung, Hong Kong",
            "東涌": "Tung Chung, Hong Kong",
        ]
        if let alias = aliases[key] { return alias }
        if key.contains("hong kong") || typed.contains("香港") { return typed }
        return "\(typed), Hong Kong"
    }
}

private enum Tab: Int, Hashable {
    case home, explore, routes, plan, account
}
