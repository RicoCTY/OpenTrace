import MapKit
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap
import FeatureExplore
import FeatureAccount
import FeatureRoutes

public struct RootTabView: View {
    @State private var mapState = MapState()
    @State private var tab = AppPage.home
    @State private var menuOpen = false
    @State private var menuDrag: CGFloat = 0
    @State private var menuDragArmed = false
    @State private var chatLoad = 0
    @State private var chatSeed = ChatSeed(id: UUID(), messages: [])
    @State private var conversations: [ChatRecord] = ChatLibrary.load()
    @State private var savedRoutes: [SavedRoute] = SavedRouteLibrary.loadMerged(with: ChatLibrary.load())
    @State private var exploreQuery = ""
    @State private var mapPins: [WTMap.MapPin] = []
    @State private var route: [CLLocationCoordinate2D] = []
    @State private var activePlan: Itinerary?
    @State private var planToken = 0
    @State private var areaLabel = "Central · 0%"
    @State private var searchNotice = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var searchGeneration = 0
    @State private var keyboardVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public var body: some View {
        GeometryReader { geo in
            let drawerWidth = min(geo.size.width * 0.84, 340)
            HStack(spacing: 0) {
                FeatureDrawer(
                    selected: tab,
                    conversations: conversations,
                    activeConversationID: chatSeed.id,
                    drawerOpen: menuOpen,
                    profileName: Profile.guest.displayName,
                    onNewPlan: newPlan,
                    onSelect: select,
                    onOpenConversation: openConversation,
                    onPinConversation: pinConversation,
                    onDeleteConversation: deleteConversation,
                    onClose: closeMenu
                )
                .frame(width: drawerWidth)
                .background(Theme.surface)
                .geometryGroup()

                page
                    .blur(radius: menuOpen && !reduceMotion ? 2 : 0)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .overlay(alignment: .top) {
                        if keyboardVisible { keyboardDismissBar }
                    }
                    .overlay(alignment: .topLeading) { menuButton }
                    .overlay { revealedFrost }
            }
            .offset(x: menuOffset(drawerWidth: drawerWidth))
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .clipped()
            .simultaneousGesture(menuDismissDrag(drawerWidth: drawerWidth), isEnabled: menuOpen)
            .background(alignment: .leading) {
                menuBackdrop(drawerWidth: drawerWidth, screenWidth: geo.size.width)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let up = frame.minY < UIScreen.main.bounds.height - 1
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { keyboardVisible = up }
        }
    }

    /// Dismisses the keyboard from the header, leaving the menu button free to open the sidebar.
    private var keyboardDismissBar: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 72)
            .contentShape(Rectangle())
            .onTapGesture(perform: dismissKeyboard)
    }

    /// White under the drawer, including the status bar and home indicator. The revealed screen's top and bottom match its grey frost.
    private func menuBackdrop(drawerWidth: CGFloat, screenWidth: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Theme.background
            revealedScreenTint
                .frame(width: screenWidth)
                .offset(x: menuOffset(drawerWidth: drawerWidth) + drawerWidth)
                .opacity(menuOpen ? 0.34 : 0)
            Theme.surface
                .frame(width: drawerWidth)
                .offset(x: menuOffset(drawerWidth: drawerWidth))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .ignoresSafeArea()
    }

    private var revealedFrost: some View {
        revealedScreenTint
            .opacity(menuOpen ? 0.34 : 0)
            .contentShape(Rectangle())
            .onTapGesture(perform: closeMenu)
            .allowsHitTesting(menuOpen)
            .accessibilityLabel(menuCloseLabel)
            .accessibilityAddTraits(.isButton)
            .accessibilityHidden(!menuOpen)
    }

    /// Same strength as the old black dim, in light grey, so the home-screen words stay visible.
    private var revealedScreenTint: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 0.55, alpha: 1)
                : UIColor(white: 0.82, alpha: 1)
        })
    }

    private var page: some View {
        Group {
            switch tab {
            case .home:
                HomeScreen(
                    loadToken: chatLoad,
                    seed: chatSeed,
                    onOpenPlan: openPlan,
                    onConversationChange: upsertConversation
                )
                    .padding(.top, 52)
                    .geometryGroup()
            case .explore:
                ExploreView(
                    mapState: $mapState,
                    weatherText: "28°",
                    warning: nil,
                    areaLabel: areaLabel,
                    pins: mapPins,
                    route: route,
                    amenities: [],
                    itinerary: activePlan,
                    searchNotice: searchNotice,
                    planToken: planToken,
                    query: $exploreQuery,
                    onSearch: searchPlace,
                    onWalk: {},
                    onShortcut: { _ in }
                )
            case .routes:
                RoutesScreen()
                    .padding(.top, 52)
            case .saved:
                SavedRoutesScreen(routes: savedRoutes, onOpen: openPlan)
                    .padding(.top, 52)
                    .geometryGroup()
            case .account:
                AccountScreen(profile: .guest, explored: 0)
                    .padding(.top, 52)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }

    private var menuButton: some View {
        Button(action: openMenu) {
            Image(systemName: "line.3.horizontal")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 40, height: 40)
                .background(Theme.surface.opacity(0.96), in: Circle())
                .softShadow()
                .padding(.leading, 16)
                .padding(.top, 6)
                .padding(.trailing, 12)
                .padding(.bottom, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(menuOpen ? 0 : 1)
        .allowsHitTesting(!menuOpen)
        .accessibilityHidden(menuOpen)
        .accessibilityLabel(menuOpenLabel)
        .accessibilityHint(menuOpenHint)
    }

    /// Drawer travels most of the screen width, so the open eases out longer than the close.
    private var menuOpenAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.5)
    }

    private var menuCloseAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.36)
    }

    private var menuOpenLabel: String {
        Locale.current.language.languageCode == .chinese ? "選單" : "Menu"
    }

    private var menuOpenHint: String {
        Locale.current.language.languageCode == .chinese ? "由左邊打開功能" : "Opens features from the left"
    }

    private var menuCloseLabel: String {
        Locale.current.language.languageCode == .chinese ? "關閉選單" : "Close menu"
    }

    private func openMenu() {
        dismissKeyboard()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(menuOpenAnimation) {
            menuOpen = true
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func menuOffset(drawerWidth: CGFloat) -> CGFloat {
        let closed = -drawerWidth
        guard menuOpen else { return closed }
        return min(0, menuDrag)
    }

    /// Leftward swipe closes the open drawer. A mostly vertical drag still scrolls the list.
    private func menuDismissDrag(drawerWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 18, coordinateSpace: .local)
            .onChanged { value in
                guard menuOpen else { return }
                let dx = value.translation.width
                let dy = value.translation.height
                if !menuDragArmed {
                    guard dx < -12, abs(dx) > abs(dy) * 1.2 else { return }
                    menuDragArmed = true
                }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { menuDrag = min(0, dx) }
            }
            .onEnded { value in
                let traveled = min(menuDrag, value.translation.width)
                let predicted = value.predictedEndTranslation.width
                let shouldClose = menuDragArmed && (traveled < -72 || predicted < -drawerWidth * 0.35)
                menuDragArmed = false
                if shouldClose {
                    closeMenu()
                } else {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) {
                        menuDrag = 0
                    }
                }
            }
    }

    private func closeMenu() {
        withAnimation(menuCloseAnimation) {
            menuDrag = 0
            menuOpen = false
        }
        menuDragArmed = false
    }

    private func select(_ page: AppPage) {
        tab = page
        closeMenu()
    }

    private func newPlan() {
        chatSeed = ChatSeed(id: UUID(), messages: [])
        chatLoad += 1
        tab = .home
        closeMenu()
    }

    private func openConversation(_ record: ChatRecord) {
        if chatSeed.id != record.id {
            chatSeed = ChatSeed(id: record.id, messages: record.messages)
            chatLoad += 1
        }
        tab = .home
        closeMenu()
    }

    private func upsertConversation(_ record: ChatRecord) {
        if let index = conversations.firstIndex(where: { $0.id == record.id }) {
            var kept = conversations[index]
            kept.title = record.title
            kept.messages = record.messages
            kept.updatedAt = record.updatedAt
            conversations[index] = kept
        } else {
            var created = record
            created.createdAt = record.updatedAt
            conversations.append(created)
        }
        conversations.sort(by: ChatLibrary.order)
        ChatLibrary.save(conversations)
        for message in record.messages {
            if let plan = message.plan { SavedRouteLibrary.remember(plan, in: &savedRoutes) }
        }
        SavedRouteLibrary.save(savedRoutes)
        if chatSeed.id == record.id {
            chatSeed = ChatSeed(id: record.id, messages: record.messages)
        }
    }

    private func pinConversation(_ record: ChatRecord) {
        guard let index = conversations.firstIndex(where: { $0.id == record.id }) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            conversations[index].pinned.toggle()
            conversations.sort(by: ChatLibrary.order)
        }
        ChatLibrary.save(conversations)
    }

    private func deleteConversation(_ record: ChatRecord) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            conversations.removeAll { $0.id == record.id }
        }
        ChatLibrary.save(conversations)
        guard chatSeed.id == record.id else { return }
        chatSeed = ChatSeed(id: UUID(), messages: [])
        chatLoad += 1
        tab = .home
    }

    private func openPlan(_ plan: Itinerary) {
        searchGeneration += 1
        searchTask?.cancel()
        searchNotice = ""
        exploreQuery = ""
        activePlan = plan
        planToken += 1
        let chinese = Self.planUsesChinese(plan)
        let coordinates = plan.stops.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        route = coordinates
        mapPins = plan.stops.enumerated().map { index, stop in
            WTMap.MapPin(
                id: "plan-\(plan.id.uuidString)-\(stop.id)",
                latitude: stop.latitude,
                longitude: stop.longitude,
                title: chinese ? stop.nameZh : stop.nameEn,
                symbol: "\(index + 1).circle.fill",
                selected: index == 0
            )
        }
        areaLabel = plan.title
        mapState.show(Self.region(fitting: coordinates))
        tab = .explore
    }

    private func searchPlace(_ raw: String) {
        let typed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        let query = Self.placeQuery(typed)
        exploreQuery = typed
        searchNotice = ""
        searchGeneration += 1
        let generation = searchGeneration
        searchTask?.cancel()
        searchTask = Task {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = MapState.hongKong
            request.resultTypes = [.pointOfInterest, .address]
            do {
                let response = try await MKLocalSearch(request: request).start()
                if Task.isCancelled || generation != searchGeneration { return }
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
                activePlan = nil
                route = []
                mapState.show(region)
                mapPins = [WTMap.MapPin(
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
                if Task.isCancelled || generation != searchGeneration { return }
                searchNotice = Self.missedPlace
            }
        }
    }

    private static func planUsesChinese(_ plan: Itinerary) -> Bool {
        let sample = plan.title + plan.summary
        if sample.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) { return true }
        return Locale.current.language.languageCode == .chinese
    }

    private static func region(fitting coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = coordinates.first else { return MapState.hongKong }
        if coordinates.count == 1 {
            return MKCoordinateRegion(center: first, span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03))
        }
        var minLat = first.latitude
        var maxLat = first.latitude
        var minLon = first.longitude
        var maxLon = first.longitude
        for coordinate in coordinates.dropFirst() {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
            minLon = min(minLon, coordinate.longitude)
            maxLon = max(maxLon, coordinate.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(
                latitudeDelta: max(0.02, (maxLat - minLat) * 1.6),
                longitudeDelta: max(0.02, (maxLon - minLon) * 1.6)
            )
        )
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

