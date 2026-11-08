import MapKit
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap
import FeatureExplore
import WTBackend

public struct RootTabView: View {
    @AppStorage(AppearanceMode.storageKey) private var appearance = AppearanceMode.system.rawValue
    @State private var mapState = MapState()
    @State private var tab = AppTab.home
    @State private var paths: [AppTab: [AppRoute]] = [:]
    @State private var menuOpen = false
    @State private var menuDrag: CGFloat = 0
    @State private var menuDragArmed = false
    @State private var chatLoad = 0
    @State private var chatSeed = ChatSeed(id: UUID(), messages: [])
    @State private var conversations: [ChatRecord] = ChatLibrary.load()
    @State private var savedRoutes: [SavedRoute] = SavedRouteLibrary.loadMerged(with: ChatLibrary.load())
    @State private var savedLinks: [SavedLink] = SavedLinkLibrary.load()
    @State private var pendingLinks: [PendingLink] = []
    @State private var linkNotice = ""
    @State private var prompt: PromptSeed?
    @State private var exploreQuery = ""
    @State private var mapPins: [WTMap.MapPin] = []
    @State private var mapRoute: [CLLocationCoordinate2D] = []
    @State private var mapLayer: ExploreLayer?
    @State private var mapRouteID: UUID?
    @State private var footprintRequest = 0
    @State private var activeShortcut: AmenityKind?
    @State private var areaLabel = "Central · 0%"
    @State private var weatherText = ""
    @State private var weatherWarning: WeatherWarning?
    @State private var presentedPlan: Itinerary?
    @State private var mapPlace: ExplorePlace?
    @State private var searchNotice = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var searchGeneration = 0
    @State private var keyboardVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    public init() {}

    private var chinese: Bool { locale.prefersChinese }
    private var appearanceMode: AppearanceMode { AppearanceMode(rawValue: appearance) ?? .system }
    private var savedRouteIDs: Set<UUID> { Set(savedRoutes.map(\.id)) }

    public var body: some View {
        GeometryReader { geo in
            let drawerWidth = min(geo.size.width * 0.84, 320)
            HStack(spacing: 0) {
                FeatureDrawer(
                    routeCount: savedRoutes.count,
                    placeCount: savedLinks.count,
                    onSelect: selectDrawer
                )
                .frame(width: drawerWidth)
                .background(Theme.surface)
                .geometryGroup()

                VStack(spacing: 0) {
                    page
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        // The leftward swipe that closes the menu would otherwise also page the home tabs.
                        .allowsHitTesting(!menuOpen)
                    if !keyboardVisible {
                        XTabBar(selected: tab, onSelect: selectTab)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .geometryGroup()
                .overlay { revealedFrost }
            }
            .offset(x: menuOffset(drawerWidth: drawerWidth))
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .simultaneousGesture(menuDismissDrag(drawerWidth: drawerWidth), isEnabled: menuOpen)
            .background(alignment: .leading) {
                menuBackdrop(drawerWidth: drawerWidth, screenWidth: geo.size.width)
            }
        }
        .fullScreenCover(item: $presentedPlan) { plan in
            let saved = savedRoutes.first { $0.id == plan.id }
            RouteMapScreen(
                plan: plan,
                weatherText: weatherText,
                isSaved: saved != nil,
                isShared: saved?.sharedAt != nil,
                onClose: { presentedPlan = nil },
                onAsk: askAbout,
                onSave: { saveRoute($0) },
                onToggleShare: toggleShare
            )
        }
        .task {
            LocalProfile.markJoinedIfNeeded()
            await refreshWeather()
        }
        .onAppear { appearanceMode.apply() }
        .onChange(of: appearance) { _, _ in appearanceMode.apply() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let up = frame.minY < UIScreen.main.bounds.height - 1
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { keyboardVisible = up }
        }
    }

    // MARK: Pages

    @ViewBuilder
    private var page: some View {
        switch tab {
        case .home:
            stack(.home) {
                FeedScreen(
                    weatherText: weatherText,
                    warning: weatherWarning,
                    savedRouteIDs: savedRouteIDs,
                    onOpenMenu: openMenu,
                    onOpenPlan: openPlan,
                    onSaveRoute: toggleSaveRoute,
                    onShowPlace: showPlace,
                    onShowEvent: showEvent,
                    onOpenGuide: { push(.guide($0)) }
                )
            }
        case .map:
            stack(.map) {
                ExploreView(
                    mapState: $mapState,
                    weatherText: weatherText,
                    warning: weatherWarning,
                    areaLabel: areaLabel,
                    pins: mapPins,
                    route: mapRoute,
                    amenities: [],
                    searchNotice: searchNotice,
                    query: $exploreQuery,
                    onSearch: searchPlace,
                    onWalk: {},
                    onShortcut: searchNearby,
                    onSelectPin: selectPin,
                    onClearShortcut: clearShortcut,
                    activeShortcut: activeShortcut,
                    layer: mapLayer,
                    onLayer: selectLayer,
                    routes: exploreRoutes,
                    selectedRouteID: mapRouteID,
                    onSelectRoute: { route in
                        guard let saved = savedRoutes.first(where: { $0.id == route.id }) else { return }
                        showRoute(saved.plan, id: saved.id)
                    },
                    footprintRequest: footprintRequest,
                    place: mapPlace,
                    onPlanPlace: planPlace,
                    onClosePlace: clearShortcut
                )
                .overlay(alignment: .topLeading) { mapAvatar }
            }
        case .ask:
            stack(.ask) {
                PlannerScreen(
                    loadToken: chatLoad,
                    seed: chatSeed,
                    prompt: prompt,
                    savedPlaces: savedPlaceNames,
                    onOpenPlan: openPlan,
                    onConversationChange: upsertConversation,
                    onOpenMenu: openMenu,
                    onShowHistory: { push(.chatHistory) },
                    onNewChat: newPlan,
                    onPromptConsumed: { prompt = nil }
                )
                .geometryGroup()
            }
        case .routes:
            stack(.routes) {
                MyRoutesScreen(
                    routes: savedRoutes,
                    onOpenMenu: openMenu,
                    onOpen: openPlan,
                    onToggleShare: { toggleShare($0.plan) },
                    onDelete: deleteRoute,
                    onNewRoute: newPlan,
                    onExplore: { switchTo(.home) }
                )
            }
        case .saves:
            stack(.saves) {
                SavesScreen(
                    links: savedLinks,
                    pending: pendingLinks,
                    notice: linkNotice,
                    onOpenMenu: openMenu,
                    onAdd: addLink,
                    onShowOnMap: showOnMap,
                    onPlan: planLink,
                    onDelete: deleteLink
                )
            }
        }
    }

    private func stack<Root: View>(_ owner: AppTab, @ViewBuilder root: () -> Root) -> some View {
        NavigationStack(path: pathBinding(owner)) {
            root()
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: AppRoute.self) { destination($0) }
        }
        .tint(Theme.textPrimary)
    }

    private func pathBinding(_ owner: AppTab) -> Binding<[AppRoute]> {
        Binding(
            get: { paths[owner] ?? [] },
            set: { paths[owner] = $0 }
        )
    }

    @ViewBuilder
    private func destination(_ route: AppRoute) -> some View {
        switch route {
        case .settings:
            AppSettingsScreen(onOpen: push)
        case .appearance:
            AppearanceScreen()
        case .account:
            AccountInfoScreen()
        case .privacy:
            PrivacyScreen()
        case .storage:
            StorageScreen(
                chatCount: conversations.count,
                routeCount: savedRoutes.count,
                linkCount: savedLinks.count,
                onClearChats: clearChats,
                onClearRoutes: clearRoutes,
                onClearLinks: clearLinks
            )
        case .about:
            AboutScreen()
        case .profile:
            ProfileScreen(
                sharedRoutes: savedRoutes.filter { $0.sharedAt != nil },
                links: savedLinks,
                onOpenPlan: openPlan,
                onEdit: { push(.account) },
                onPlan: newPlan,
                onShowLink: showOnMap
            )
        case .guide(let id):
            GuideProfileScreen(
                guideID: id,
                savedRouteIDs: savedRouteIDs,
                onOpenPlan: openPlan,
                onSaveRoute: toggleSaveRoute
            )
        case .chatHistory:
            ChatHistoryScreen(
                conversations: conversations,
                activeID: chatSeed.id,
                onOpen: openConversation,
                onPin: pinConversation,
                onDelete: deleteConversation,
                onNew: newPlan
            )
        }
    }

    private var mapAvatar: some View {
        Button(action: openMenu) {
            XAvatar(size: 34)
                .padding(3)
                .background(Theme.surfaceElevated, in: Circle())
                .softShadow()
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(XPress())
        .padding(.leading, 12)
        .padding(.top, 4)
        .opacity(menuOpen ? 0 : 1)
        .accessibilityLabel(chinese ? zh("打開選單") : "Open menu")
        .accessibilityHint(chinese ? zh("個人檔案及設定") : "Profile and settings")
    }

    // MARK: Navigation

    private func selectTab(_ next: AppTab) {
        dismissKeyboard()
        if next == tab {
            paths[next] = []
        } else {
            tab = next
        }
    }

    private func switchTo(_ next: AppTab) {
        paths[next] = []
        tab = next
    }

    private func push(_ route: AppRoute) {
        dismissKeyboard()
        paths[tab, default: []].append(route)
    }

    private func selectDrawer(_ item: DrawerItem) {
        closeMenu()
        switch item {
        case .profile: push(.profile)
        case .routes: switchTo(.routes)
        case .saves: switchTo(.saves)
        case .footprint:
            switchTo(.map)
            footprintRequest += 1
        case .ask: switchTo(.ask)
        case .settings: push(.settings)
        case .help: push(.about)
        }
    }

    // MARK: Drawer

    /// Background under the drawer and the status bar, plus the grey frost over the pushed-aside page.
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
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: closeMenu)
            .allowsHitTesting(menuOpen)
            .accessibilityLabel(chinese ? zh("關閉選單") : "Close menu")
            .accessibilityAddTraits(.isButton)
            .accessibilityHidden(!menuOpen)
    }

    /// Light grey like X's dimmed timeline, so the page stays readable behind the menu.
    private var revealedScreenTint: Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 0.36, alpha: 1)
                : UIColor(white: 0.62, alpha: 1)
        })
    }

    private var menuOpenAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.42)
    }

    private var menuCloseAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.3)
    }

    private func openMenu() {
        dismissKeyboard()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(menuOpenAnimation) {
            menuOpen = true
        }
    }

    private func closeMenu() {
        withAnimation(menuCloseAnimation) {
            menuDrag = 0
            menuOpen = false
        }
        menuDragArmed = false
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

    // MARK: Chat

    private func newPlan() {
        chatSeed = ChatSeed(id: UUID(), messages: [])
        chatLoad += 1
        switchTo(.ask)
    }

    /// Starts a fresh chat with the text waiting in the composer.
    private func ask(_ text: String) {
        presentedPlan = nil
        prompt = PromptSeed(text: text)
        newPlan()
    }

    private func askAbout(_ plan: Itinerary) {
        presentedPlan = nil
        let routeChinese = RouteText.usesChinese(plan, localeChinese: chinese)
        if let record = conversations.first(where: { $0.messages.contains { $0.plan?.id == plan.id } }) {
            prompt = PromptSeed(text: routeChinese ? zh("請幫我修改這條路線：") : "Change this route: ")
            openConversation(record)
        } else {
            let line = RouteText.routeLine(plan, chinese: routeChinese)
            ask(routeChinese ? zh("請幫我修改「\(plan.title)」（\(line)）：") : "Change “\(plan.title)” (\(line)): ")
        }
    }

    private func openConversation(_ record: ChatRecord) {
        if chatSeed.id != record.id {
            chatSeed = ChatSeed(id: record.id, messages: record.messages)
            chatLoad += 1
        }
        switchTo(.ask)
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
    }

    private var savedPlaceNames: [String] {
        var seen = Set<String>()
        return savedLinks.map(\.placeName).filter { seen.insert($0).inserted }
    }

    // MARK: Routes

    private func openPlan(_ plan: Itinerary) {
        dismissKeyboard()
        presentedPlan = plan
    }

    private func saveRoute(_ plan: Itinerary) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        SavedRouteLibrary.remember(plan, in: &savedRoutes, explicitly: true)
        SavedRouteLibrary.save(savedRoutes)
    }

    private func toggleSaveRoute(_ plan: Itinerary) {
        if let route = savedRoutes.first(where: { $0.id == plan.id }) {
            deleteRoute(route)
        } else {
            saveRoute(plan)
        }
    }

    private func toggleShare(_ plan: Itinerary) {
        if !savedRoutes.contains(where: { $0.id == plan.id }) {
            SavedRouteLibrary.remember(plan, in: &savedRoutes, explicitly: true)
        }
        guard let index = savedRoutes.firstIndex(where: { $0.id == plan.id }) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        savedRoutes[index].sharedAt = savedRoutes[index].sharedAt == nil ? Date() : nil
        SavedRouteLibrary.save(savedRoutes)
    }

    private func deleteRoute(_ route: SavedRoute) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            savedRoutes.removeAll { $0.id == route.id }
        }
        SavedRouteLibrary.forget([route.id])
        SavedRouteLibrary.save(savedRoutes)
        if mapRouteID == route.id { clearShortcut() }
    }

    private var exploreRoutes: [ExploreRoute] {
        savedRoutes.map { route in
            let routeChinese = RouteText.usesChinese(route.plan, localeChinese: chinese)
            return ExploreRoute(
                id: route.id,
                title: route.plan.title,
                subtitle: "\(RouteText.stopsCount(route.plan, chinese: routeChinese)) · \(RouteText.meta(route.plan, chinese: routeChinese))",
                points: RouteText.points(route.plan)
            )
        }
    }

    // MARK: Saves

    private func addLink(_ text: String) {
        guard let (url, _) = LinkAnalyzer.extract(text) else {
            linkNotice = chinese ? zh("找不到連結，請貼上完整網址。") : "That doesn't look like a link. Paste the full address."
            return
        }
        if savedLinks.contains(where: { $0.url == url.absoluteString }) {
            linkNotice = chinese ? zh("此連結已收藏。") : "You've already saved that link."
            return
        }
        linkNotice = ""
        let pending = PendingLink(text: url.absoluteString)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            pendingLinks.insert(pending, at: 0)
        }
        let configuration = AppConfiguration.load()
        let analyzer = LinkAnalyzer(apiKey: configuration.deepSeekAPIKey, model: configuration.deepSeekModel)
        let asksChinese = chinese
        Task {
            let link = await analyzer.analyze(text, chinese: asksChinese)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                pendingLinks.removeAll { $0.id == pending.id }
                if let link { savedLinks.insert(link, at: 0) }
            }
            guard let link else {
                linkNotice = asksChinese ? zh("無法讀取此連結，請再試一次。") : "Couldn't read that link. Try again."
                return
            }
            SavedLinkLibrary.save(savedLinks)
            UINotificationFeedbackGenerator().notificationOccurred(link.pinned ? .success : .warning)
            if mapLayer == .saved { mapPins = savedPins(selected: nil) }
        }
    }

    private func deleteLink(_ link: SavedLink) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            savedLinks.removeAll { $0.id == link.id }
        }
        SavedLinkLibrary.save(savedLinks)
        if mapLayer == .saved { mapPins = savedPins(selected: nil) }
    }

    private func planLink(_ link: SavedLink) {
        let place = link.area.isEmpty ? link.placeName : "\(link.placeName)，\(link.area)"
        ask(chinese
            ? zh("我在\(link.platform.name(chinese: true))看到「\(place)」，請幫我規劃一條包括此地的路線。")
            : "I saw \(link.placeName)\(link.area.isEmpty ? "" : " in \(link.area)") on \(link.platform.name(chinese: false)). Plan a route that includes it.")
    }

    private func showOnMap(_ link: SavedLink) {
        guard let latitude = link.latitude, let longitude = link.longitude else {
            planLink(link)
            return
        }
        searchTask?.cancel()
        searchGeneration += 1
        activeShortcut = nil
        searchNotice = ""
        mapRoute = []
        mapRouteID = nil
        mapPlace = nil
        mapLayer = .saved
        mapPins = savedPins(selected: link.id)
        areaLabel = link.placeName
        switchTo(.map)
        mapState.show(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
        ))
    }

    private func showPlace(_ place: CatalogPlace, details: [ExplorePlace.Detail]) {
        let localName = chinese ? zh(place.nameZh) : place.nameEn
        let name = localName.isEmpty ? place.nameEn : localName
        clearShortcut()
        searchTask?.cancel()
        searchGeneration += 1
        mapPins = [WTMap.MapPin(
            id: "place-\(place.id)",
            latitude: place.latitude,
            longitude: place.longitude,
            title: name,
            symbol: CatalogCategory.symbol(place.category),
            selected: true
        )]
        mapPlace = ExplorePlace(
            id: place.id,
            title: name,
            category: CatalogCategory.title(place.category, chinese: chinese),
            symbol: CatalogCategory.symbol(place.category),
            details: details,
            photoName: place.nameEn,
            photoKey: place.id,
            photo: PlacePhotoIndex.shared[place.id],
            latitude: place.latitude,
            longitude: place.longitude
        )
        areaLabel = name
        switchTo(.map)
        mapState.show(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
        ))
    }

    private func showEvent(_ item: WhatsOnItem) {
        let title = item.title(chinese: chinese)
        clearShortcut()
        searchTask?.cancel()
        searchGeneration += 1
        mapPins = [WTMap.MapPin(
            id: "event-\(item.id)",
            latitude: item.latitude,
            longitude: item.longitude,
            title: item.venue(chinese: chinese),
            symbol: item.symbol,
            selected: true
        )]
        mapPlace = ExplorePlace(
            id: item.id,
            title: title,
            category: item.category(chinese: chinese),
            symbol: item.symbol,
            details: [
                .init(symbol: "mappin.and.ellipse", text: item.venue(chinese: chinese)),
                .init(symbol: "clock", text: item.when(chinese: chinese)),
            ],
            photoName: item.photoName,
            photoKey: item.photoKey,
            link: item.link,
            latitude: item.latitude,
            longitude: item.longitude
        )
        areaLabel = title
        switchTo(.map)
        mapState.show(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: item.latitude, longitude: item.longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        ))
    }

    private func planPlace(_ place: ExplorePlace) {
        ask(chinese
            ? zh("我想去\(place.title)，請幫我規劃一條順路的步行路線，沿途有甚麼值得一去的地方？")
            : "Plan a walk to \(place.title), with good stops on the way.")
    }

    private func savedPins(selected: UUID?) -> [WTMap.MapPin] {
        savedLinks.compactMap { link in
            guard let latitude = link.latitude, let longitude = link.longitude else { return nil }
            return WTMap.MapPin(
                id: "saved-\(link.id.uuidString)",
                latitude: latitude,
                longitude: longitude,
                title: link.placeName,
                symbol: link.kind.symbol,
                selected: link.id == selected
            )
        }
    }

    // MARK: Storage

    private func clearChats() {
        conversations = []
        ChatLibrary.save([])
        chatSeed = ChatSeed(id: UUID(), messages: [])
        chatLoad += 1
    }

    private func clearRoutes() {
        SavedRouteLibrary.forget(savedRoutes.map(\.id))
        savedRoutes = []
        SavedRouteLibrary.save([])
        if mapLayer == .routes { clearShortcut() }
    }

    private func clearLinks() {
        savedLinks = []
        SavedLinkLibrary.save([])
        if mapLayer == .saved { clearShortcut() }
    }

    // MARK: Map

    private func refreshWeather() async {
        let snapshot = await HKOWeatherClient().current(language: chinese ? ChineseScript.weatherLanguage : "en")
        if let temperature = snapshot.temperatureC {
            weatherText = "\(Int(temperature.rounded()))°"
        }
        weatherWarning = snapshot.warnings.first { $0.blocksOutdoor } ?? snapshot.warnings.first
    }

    private func clearShortcut() {
        mapPlace = nil
        activeShortcut = nil
        mapPins = []
        mapRoute = []
        mapRouteID = nil
        mapLayer = nil
        searchNotice = ""
    }

    private func selectLayer(_ layer: ExploreLayer) {
        if mapLayer == layer {
            clearShortcut()
            return
        }
        mapPlace = nil
        searchTask?.cancel()
        searchGeneration += 1
        activeShortcut = nil
        searchNotice = ""
        mapRoute = []
        mapRouteID = nil
        mapLayer = layer
        switch layer {
        case .saved:
            mapPins = savedPins(selected: nil)
            areaLabel = chinese ? zh("收藏地點") : "Saved places"
            if !mapPins.isEmpty {
                mapState.show(Self.region(fitting: mapPins.map(\.coordinate)))
            }
        case .routes:
            mapPins = []
            if let latest = savedRoutes.first {
                showRoute(latest.plan, id: latest.id)
            }
        }
    }

    private func showRoute(_ plan: Itinerary, id: UUID) {
        let routeChinese = RouteText.usesChinese(plan, localeChinese: chinese)
        mapPlace = nil
        mapLayer = .routes
        mapRouteID = id
        mapRoute = plan.stops.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        mapPins = plan.stops.enumerated().map { index, stop in
            WTMap.MapPin(
                id: "route-\(id.uuidString)-\(stop.id)",
                latitude: stop.latitude,
                longitude: stop.longitude,
                title: RouteText.stopName(stop, chinese: routeChinese),
                symbol: "\(index + 1).circle.fill",
                selected: false
            )
        }
        areaLabel = plan.title
        mapState.show(Self.region(fitting: mapRoute))
    }

    private func searchNearby(_ kind: AmenityKind) {
        dismissKeyboard()
        if activeShortcut == kind {
            clearShortcut()
            return
        }
        mapPlace = nil
        mapLayer = nil
        mapRoute = []
        mapRouteID = nil
        activeShortcut = kind
        exploreQuery = ""
        searchNotice = ""
        searchGeneration += 1
        let generation = searchGeneration
        searchTask?.cancel()
        let region = mapState.region
        let chinese = self.chinese
        searchTask = Task {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = Self.nearbyQuery(kind, chinese: chinese)
            request.region = region
            request.resultTypes = [.pointOfInterest]
            do {
                let response = try await MKLocalSearch(request: request).start()
                if Task.isCancelled || generation != searchGeneration { return }
                let items = Array(response.mapItems.prefix(8))
                guard !items.isEmpty else {
                    mapPins = []
                    searchNotice = Self.missedNearby
                    return
                }
                mapPins = items.enumerated().map { index, item in
                    let coordinate = item.placemark.coordinate
                    return WTMap.MapPin(
                        id: "near-\(kind.rawValue)-\(index)-\(coordinate.latitude)-\(coordinate.longitude)",
                        latitude: coordinate.latitude,
                        longitude: coordinate.longitude,
                        title: item.name ?? Self.nearbyQuery(kind, chinese: chinese),
                        symbol: kind.symbol,
                        selected: index == 0
                    )
                }
                mapState.show(Self.region(fitting: mapPins.map(\.coordinate)))
                areaLabel = Self.nearbyTitle(kind, chinese: chinese)
                searchNotice = ""
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled || generation != searchGeneration { return }
                mapPins = []
                searchNotice = Self.missedNearby
            }
        }
    }

    private func selectPin(_ id: String) {
        mapPins = mapPins.map { pin in
            var copy = pin
            copy.selected = pin.id == id
            return copy
        }
        guard let pin = mapPins.first(where: { $0.id == id }) else { return }
        areaLabel = pin.title
        mapState.show(
            MKCoordinateRegion(center: pin.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)),
            overRoute: true
        )
    }

    private func searchPlace(_ raw: String) {
        let typed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        let query = Self.placeQuery(typed)
        mapPlace = nil
        exploreQuery = typed
        activeShortcut = nil
        mapLayer = nil
        mapRoute = []
        mapRouteID = nil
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
                    mapPins = []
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
                tab = .map
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled || generation != searchGeneration { return }
                mapPins = []
                searchNotice = Self.missedPlace
            }
        }
    }

    private static var missedPlace: String {
        Locale.current.language.languageCode == .chinese ? zh("找不到這個地方") : "No place found"
    }

    private static var missedNearby: String {
        Locale.current.language.languageCode == .chinese ? zh("附近找不到") : "Nothing nearby"
    }

    private static func nearbyQuery(_ kind: AmenityKind, chinese: Bool) -> String {
        switch kind {
        case .toilet: chinese ? zh("公廁") : "public toilet"
        case .airConditioned: chinese ? zh("商場") : "shopping mall"
        case .seating: chinese ? zh("公園") : "park"
        case .shelter: chinese ? zh("避暑中心") : "heat shelter"
        }
    }

    private static func nearbyTitle(_ kind: AmenityKind, chinese: Bool) -> String {
        switch kind {
        case .toilet: chinese ? zh("附近廁所") : "Nearby toilets"
        case .airConditioned: chinese ? zh("附近商場") : "Nearby malls"
        case .seating: chinese ? zh("附近公園") : "Nearby parks"
        case .shelter: chinese ? zh("附近避暑中心") : "Nearby shelters"
        }
    }

    private static func region(fitting coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = coordinates.first else { return MapState.hongKong }
        if coordinates.count == 1 {
            return MKCoordinateRegion(center: first, span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02))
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
                latitudeDelta: max(0.02, (maxLat - minLat) * 1.5),
                longitudeDelta: max(0.02, (maxLon - minLon) * 1.5)
            )
        )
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
        if let alias = aliases[key] ?? aliases[ChineseScript.traditional(key)] { return alias }
        if key.contains("hong kong") || ChineseScript.traditional(typed).contains("香港") { return typed }
        return "\(typed), Hong Kong"
    }
}
