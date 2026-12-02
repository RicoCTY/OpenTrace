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
    /// Whether the next tab sits to the right of the current one, so pages slide in from the right.
    @State private var slideForward = true
    @State private var homePath: [AppRoute] = []
    @State private var mapPath: [AppRoute] = []
    @State private var askPath: [AppRoute] = []
    @State private var routesPath: [AppRoute] = []
    @State private var youPath: [AppRoute] = []
    @State private var chatLoad = 0
    @State private var chatSeed = ChatSeed(id: UUID(), messages: [])
    @State private var planSession = PlanSession()
    @State private var session = SessionStore(client: AppServices.shared.client)
    @State private var content = ContentStore(services: .shared)
    @State private var conversations: [ChatRecord] = ChatLibrary.load()
    @State private var savedLinks: [SavedLink] = SavedLinkLibrary.load()
    @State private var pendingLinks: [PendingLink] = []
    @State private var linkNotice = ""
    /// The Routes paste sheet. Home's plus button opens Routes and this sheet together.
    @State private var pasteSheet = false
    @State private var prompt: PromptSeed?
    @State private var exploreQuery = ""
    @State private var mapPins: [WTMap.MapPin] = []
    @State private var mapRoute: [CLLocationCoordinate2D] = []
    @State private var restaurants: [NearbyAmenity] = []
    @State private var restaurantsActive = false
    @State private var mapRouteID: UUID?
    @State private var footprintRequest = 0
    @State private var activeShortcut: AmenityKind?
    @State private var areaLabel = "Central · 0%"
    @State private var cityEvents: [WhatsOnItem] = []
    @State private var weatherText = ""
    @State private var weatherWarning: WeatherWarning?
    @State private var presentedPlan: Itinerary?
    @State private var mapPlace: ExplorePlace?
    @State private var searchNotice = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var searchGeneration = 0
    @State private var keyboardVisible = false
    @State private var homeChrome = HomeChrome()
    @State private var feedMemory = HomeFeedMemory()
    /// The place opened from Home's Nearby page. Closing it goes back there.
    @State private var homePlaceID: String?
    @State private var barShrink = HomeChrome()
    /// Chat history covers the AI page and slides in from the left, where its button sits.
    @State private var historyOpen = false
    @State private var syncingUserItems = false
    @State private var lastUserItemSync: Date?
    /// Home-indicator inset. The capsule sits over part of it, lower than the safe-area line.
    @State private var bottomSafe: CGFloat = 34
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    private var chinese: Bool { locale.prefersChinese }
    /// The home tab bar stays off the post page. It returns when that page is dismissed.
    private var viewingNote: Bool {
        if case .note = homePath.last { return true }
        return false
    }
    private var activePathCount: Int {
        switch tab {
        case .home: homePath.count
        case .map: mapPath.count
        case .ask: askPath.count
        case .routes: routesPath.count
        case .you: youPath.count
        }
    }
    private var appearanceMode: AppearanceMode { AppearanceMode(rawValue: appearance) ?? .system }
    private var savedRoutes: [SavedRoute] { content.savedRoutes(chinese: chinese) }
    private var savedRouteIDs: Set<UUID> { Set(savedRoutes.map(\.id)) }
    private var sync: UserItemSync { UserItemSync(client: AppServices.shared.client, userID: session.userID) }

    public var body: some View {
        Group {
            switch session.phase {
            case .starting:
                launchScreen
            case .signedOut:
                AuthScreen(session: session)
            case .signedIn:
                signedInInterface
            }
        }
        .environment(content)
        .environment(session)
        .task { session.start() }
        .onChange(of: session.userID) { old, new in
            Task { await accountChanged(from: old, to: new) }
        }
        .onAppear { appearanceMode.apply() }
        .onChange(of: appearance) { _, _ in appearanceMode.apply() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, session.userID != nil {
                Task { await syncUserItems() }
            }
        }
        .onChange(of: historyOpen) { _, open in
            if open, session.userID != nil {
                Task { await syncUserItems() }
            }
        }
        .onChange(of: tab) { _, newTab in
            homeChrome.reveal(animated: false)
            barShrink.reveal(animated: false)
            if (newTab == .routes || newTab == .ask), session.userID != nil {
                Task { await syncUserItems() }
            }
        }
        .onChange(of: activePathCount) { _, _ in
            barShrink.reveal()
        }
    }

    private var launchScreen: some View {
        AppLogoMark(size: 64)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
    }

    /// Loads the account's data when someone signs in, and wipes it from the device when they sign out.
    private func accountChanged(from old: UUID?, to new: UUID?) async {
        if new == nil, old != nil {
            content.deactivate()
            ChatLibrary.clear()
            SavedLinkLibrary.clear()
            conversations = []
            savedLinks = []
            chatSeed = ChatSeed(id: UUID(), messages: [])
            clearAllPaths()
            lastUserItemSync = nil
            feedMemory = HomeFeedMemory()
            tab = .home
            clearShortcut()
            return
        }
        guard let new else { return }
        // Never carry one account's local cache into another account.
        if let owner = ChatLibrary.ownerID, owner != new {
            ChatLibrary.clear()
            conversations = []
            chatSeed = ChatSeed(id: UUID(), messages: [])
        }
        if let owner = SavedLinkLibrary.ownerID, owner != new {
            SavedLinkLibrary.clear()
            savedLinks = []
        }
        ChatLibrary.setOwner(new)
        SavedLinkLibrary.setOwner(new)
        await content.activate(userID: new)
        await syncUserItems(force: true)
    }

    private func syncUserItems(force: Bool = false) async {
        guard let userID = session.userID, !syncingUserItems else { return }
        if !force, let last = lastUserItemSync, Date().timeIntervalSince(last) < 5 { return }
        syncingUserItems = true
        defer { syncingUserItems = false }
        let userSync = UserItemSync(client: AppServices.shared.client, userID: userID)
        if let merged = await userSync.merge(.chats, local: conversations, updatedAt: \.updatedAt) {
            conversations = ChatLibrary.trimmed(merged)
            ChatLibrary.setOwner(userID)
            ChatLibrary.save(conversations)
            for record in conversations {
                for message in record.messages {
                    if let plan = message.plan { content.remember(plan) }
                }
            }
        }
        if let merged = await userSync.merge(.savedLinks, local: savedLinks, updatedAt: \.savedAt) {
            savedLinks = merged.sorted { $0.savedAt > $1.savedAt }
            SavedLinkLibrary.setOwner(userID)
            SavedLinkLibrary.save(savedLinks)
        }
        lastUserItemSync = Date()
    }

    /// The capsule stays off the post page and while the keyboard is up. Every other page uses it.
    private var showsTabBar: Bool { !keyboardVisible && !viewingNote }
    /// The home feed drives the bar through `homeChrome`, which also slides its header. Every other page uses `barShrink`.
    private var onHomeFeed: Bool { tab == .home && homePath.isEmpty }

    /// The glass bar floats over every page. Each page reserves room for it with `TabBarClearance`,
    /// so lists scroll under the glass with their last row clear of it, and fixed content
    /// (the map sheet, the chat box) sits above it.
    private var signedInInterface: some View {
        ZStack {
            page
                .id(tab)
                .transition(pageSlide)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if showsTabBar {
                FloatingTabBar(
                    selected: tab,
                    onHomeFeed: onHomeFeed,
                    homeChrome: homeChrome,
                    barShrink: barShrink,
                    onSelect: selectTab
                )
                .padding(.bottom, XTabBar.bottomGap)
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .background(Theme.surface.ignoresSafeArea())
        .onAppear { refreshBottomSafe() }
        .fullScreenCover(item: $presentedPlan) { plan in
            let saved = savedRoutes.first { $0.id == plan.id }
            RouteMapScreen(
                plan: plan,
                isSaved: saved != nil,
                isMine: saved?.mine ?? true,
                upload: saved?.upload ?? .none,
                onClose: { presentedPlan = nil },
                onAsk: askAbout,
                onSave: { saveRoute($0) },
                onUpload: uploadRoute,
                onRemoveFromCommunity: removeFromCommunity,
                onDelete: { target in
                    if let route = savedRoutes.first(where: { $0.id == target.id }) {
                        deleteRoute(route)
                    } else {
                        Task { await content.delete(target.id) }
                    }
                    presentedPlan = nil
                }
            )
        }
        .task {
            await refreshWeather()
            if cityEvents.isEmpty {
                cityEvents = await CityEvents.load()
            }
        }
        .alert(
            chinese ? zh("未能完成") : "Couldn't finish that",
            isPresented: Binding(get: { content.errorMessage != nil }, set: { if !$0 { content.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(content.errorMessage ?? "")
        }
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
                    onOpenAI: { switchTo(.ask) },
                    onOpenPlan: openPlan,
                    onOpenNote: { push(.note($0)) },
                    onShowPlace: showPlace,
                    onOpenGuide: openAuthor,
                    chrome: homeChrome,
                    memory: feedMemory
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
                    footprintRequest: footprintRequest,
                    place: mapPlace,
                    onClosePlace: closeMapSelection,
                    onOpenMenu: openYou,
                    onShowRestaurants: showRestaurants,
                    restaurantsActive: restaurantsActive,
                    spots: mapSuggestionSpots,
                    events: mapEventSpots,
                    onOpenSpot: openSpot
                )
            }
        case .ask:
            // History sits beside the AI stack, not inside it: the stack hides its navigation bar,
            // and a nested history page would inherit that and lose its buttons.
            ZStack {
                stack(.ask) {
                    PlannerScreen(
                        loadToken: chatLoad,
                        seed: chatSeed,
                        prompt: prompt,
                        onOpenPlan: openPlan,
                        onConversationChange: upsertConversation,
                        onOpenMenu: openYou,
                        onShowHistory: { setHistory(true) },
                        onNewChat: newPlan,
                        onPromptConsumed: { prompt = nil },
                        session: planSession
                    )
                    .geometryGroup()
                }
                if historyOpen {
                    NavigationStack {
                        ChatHistoryScreen(
                            conversations: conversations,
                            onOpen: { record in
                                openConversation(record)
                                setHistory(false)
                            },
                            onPin: pinConversation,
                            onDelete: deleteConversation,
                            onNew: {
                                newPlan()
                                setHistory(false)
                            },
                            onClose: { setHistory(false) }
                        )
                        .modifier(TabBarClearance(active: showsTabBar, height: tabBarClearance))
                    }
                    .tint(Theme.textPrimary)
                    .environment(\.tabBarShrink, barShrink)
                    .transition(.move(edge: .leading))
                    .zIndex(1)
                }
            }
        case .routes:
            stack(.routes) {
                MyRoutesScreen(
                    links: savedLinks,
                    pendingLinks: pendingLinks,
                    linkNotice: linkNotice,
                    onAddLink: { addLink($0) },
                    onShowLink: showOnMap,
                    onDeleteLink: deleteLink,
                    pasteSheet: $pasteSheet
                )
            }
        case .you:
            stack(.you) {
                ProfileScreen(
                    routes: savedRoutes,
                    onOpenPlan: openPlan,
                    onOpenNote: { push(.note($0)) },
                    onOpenAuthor: openAuthor,
                    onEdit: { push(.account) },
                    onPlan: newPlan,
                    onSettings: { push(.settings) },
                    onSavedPosts: { push(.savedPosts) }
                )
            }
        }
    }

    private func stack<Root: View>(_ owner: AppTab, @ViewBuilder root: () -> Root) -> some View {
        NavigationStack(path: pathBinding(owner)) {
            root()
                .modifier(TabBarClearance(active: showsTabBar, height: tabBarClearance))
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: AppRoute.self) { route in
                    destination(route)
                        .modifier(TabBarClearance(active: showsTabBar, height: tabBarClearance))
                }
        }
        .tint(Theme.textPrimary)
        .environment(\.tabBarShrink, barShrink)
    }

    /// Bottom inset each page keeps for the glass bar: from the safe-area line up to the capsule's top.
    private var tabBarClearance: CGFloat {
        max(0, XTabBar.height + XTabBar.bottomGap - bottomSafe)
    }

    private func pathBinding(_ owner: AppTab) -> Binding<[AppRoute]> {
        switch owner {
        case .home: $homePath
        case .map: $mapPath
        case .ask: $askPath
        case .routes: $routesPath
        case .you: $youPath
        }
    }

    private func clearPath(for owner: AppTab) {
        switch owner {
        case .home: if !homePath.isEmpty { homePath = [] }
        case .map: if !mapPath.isEmpty { mapPath = [] }
        case .ask: if !askPath.isEmpty { askPath = [] }
        case .routes: if !routesPath.isEmpty { routesPath = [] }
        case .you: if !youPath.isEmpty { youPath = [] }
        }
    }

    private func clearAllPaths() {
        if !homePath.isEmpty { homePath = [] }
        if !mapPath.isEmpty { mapPath = [] }
        if !askPath.isEmpty { askPath = [] }
        if !routesPath.isEmpty { routesPath = [] }
        if !youPath.isEmpty { youPath = [] }
    }

    @ViewBuilder
    private func destination(_ route: AppRoute) -> some View {
        switch route {
        case .saves:
            SavesScreen(
                links: savedLinks,
                pending: pendingLinks,
                notice: linkNotice,
                onAdd: { addLink($0) },
                onShowOnMap: showOnMap,
                onPlan: planLink,
                onDelete: deleteLink
            )
            .toolbar(.hidden, for: .navigationBar)
        case .savedPosts:
            SavedPostsScreen(
                onOpenNote: { push(.note($0)) },
                onOpenAuthor: openAuthor
            )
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
                routes: savedRoutes,
                onOpenPlan: openPlan,
                onOpenNote: { push(.note($0)) },
                onOpenAuthor: openAuthor,
                onEdit: { push(.account) },
                onPlan: newPlan
            )
        case .guide(let id):
            ProfileScreen(
                personID: id,
                onOpenPlan: openPlan,
                onOpenNote: { push(.note($0)) },
                onOpenAuthor: openAuthor
            )
        case .note(let id):
            if let route = content.route(id: id) {
                NotePostScreen(route: route, onOpenAuthor: openAuthor)
            }
        case .photoCredits:
            PhotoCreditsScreen()
        case .chatHistory:
            ChatHistoryScreen(
                conversations: conversations,
                onOpen: openConversation,
                onPin: pinConversation,
                onDelete: deleteConversation,
                onNew: newPlan,
                onClose: { clearPath(for: tab) }
            )
        }
    }

    // MARK: Navigation

    private func refreshBottomSafe() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let inset = scenes.flatMap(\.windows).map(\.safeAreaInsets.bottom).max() ?? 0
        if inset > 0 { bottomSafe = inset }
    }

    private func selectTab(_ next: AppTab) {
        dismissKeyboard()
        homeChrome.reveal()
        homePlaceID = nil
        if next == tab {
            clearPath(for: next)
        } else {
            slide(to: next)
        }
    }

    private func switchTo(_ next: AppTab) {
        clearPath(for: next)
        slide(to: next)
    }

    private var pageSlide: AnyTransition {
        .asymmetric(
            insertion: .move(edge: slideForward ? .trailing : .leading),
            removal: .move(edge: slideForward ? .leading : .trailing)
        )
    }

    /// The outgoing page keeps the transition from its last render, so when the direction flips
    /// it has to re-render with the new direction before the tab changes.
    private func slide(to next: AppTab) {
        guard next != tab else { return }
        let order = AppTab.allCases
        let forward = (order.firstIndex(of: next) ?? 0) > (order.firstIndex(of: tab) ?? 0)
        if forward == slideForward {
            withAnimation(reduceMotion ? nil : XTabBar.settle) { tab = next }
        } else {
            slideForward = forward
            Task { @MainActor in
                withAnimation(reduceMotion ? nil : XTabBar.settle) { tab = next }
            }
        }
    }

    private func setHistory(_ open: Bool) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) { historyOpen = open }
    }

    private func push(_ route: AppRoute) {
        dismissKeyboard()
        homeChrome.reveal(animated: false)
        switch tab {
        case .home: homePath.append(route)
        case .map: mapPath.append(route)
        case .ask: askPath.append(route)
        case .routes: routesPath.append(route)
        case .you: youPath.append(route)
        }
    }

    private func openAuthor(_ id: UUID) {
        if id == session.userID {
            push(.profile)
        } else {
            push(.guide(id))
        }
    }

    private func openYou() {
        dismissKeyboard()
        switchTo(.you)
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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
            let title = plan.localizedTitle(chinese: routeChinese)
            ask(routeChinese ? zh("請幫我修改「\(title)」（\(line)）：") : "Change “\(title)” (\(line)): ")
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
            if let plan = message.plan { content.remember(plan) }
        }
        if let saved = conversations.first(where: { $0.id == record.id }) {
            Task { await sync.push(.chats, saved, updatedAt: saved.updatedAt) }
        }
        if chatSeed.id == record.id {
            chatSeed = ChatSeed(id: record.id, messages: record.messages)
        }
    }

    private func pinConversation(_ record: ChatRecord) {
        guard let index = conversations.firstIndex(where: { $0.id == record.id }) else { return }
        let now = Date()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            conversations[index].pinned.toggle()
            conversations[index].updatedAt = now
            conversations.sort(by: ChatLibrary.order)
        }
        ChatLibrary.save(conversations)
        if let saved = conversations.first(where: { $0.id == record.id }) {
            Task { await sync.push(.chats, saved, updatedAt: saved.updatedAt) }
        }
    }

    private func deleteConversation(_ record: ChatRecord) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            conversations.removeAll { $0.id == record.id }
        }
        ChatLibrary.save(conversations)
        Task { await sync.delete(.chats, ids: [record.id]) }
        guard chatSeed.id == record.id else { return }
        chatSeed = ChatSeed(id: UUID(), messages: [])
        chatLoad += 1
    }

    // MARK: Routes

    private func openPlan(_ plan: Itinerary) {
        dismissKeyboard()
        presentedPlan = plan
    }

    private func saveRoute(_ plan: Itinerary) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Task {
            if let original = content.feedRoute(plan.id), original.stops.map(\.id) != plan.stops.map(\.id) {
                let copy = await content.saveEdited(plan)
                if presentedPlan?.id == plan.id { presentedPlan = copy }
            } else if content.isInMyRoutes(plan.id) {
                await content.saveEdited(plan)
            } else {
                await content.save(plan)
            }
        }
    }

    private func toggleSaveRoute(_ plan: Itinerary) {
        if let route = savedRoutes.first(where: { $0.id == plan.id }) {
            deleteRoute(route)
        } else {
            saveRoute(plan)
        }
    }

    private func uploadRoute(_ plan: Itinerary, tags: [String]) async -> ContentStore.UploadOutcome {
        await content.upload(plan, tags: tags, chinese: RouteText.usesChinese(plan, localeChinese: chinese))
    }

    private func removeFromCommunity(_ plan: Itinerary) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Task {
            await content.setShared(plan.id, false)
            await content.refreshFeed()
        }
    }

    private func deleteRoute(_ route: SavedRoute) {
        Task { await content.delete(route.id) }
        if mapRouteID == route.id { clearShortcut() }
    }

    // MARK: Saves

    private func addLink(_ text: String) {
        guard let (url, _) = LinkAnalyzer.extract(text) else {
            linkNotice = chinese ? zh("找不到連結，請貼上完整的網址。") : "That doesn't look like a link. Paste the full address."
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
            await sync.push(.savedLinks, link, updatedAt: link.savedAt)
        }
    }

    private func deleteLink(_ link: SavedLink) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            savedLinks.removeAll { $0.id == link.id }
        }
        SavedLinkLibrary.save(savedLinks)
        Task { await sync.delete(.savedLinks, ids: [link.id]) }
    }

    private func planLink(_ link: SavedLink) {
        let place = link.area.isEmpty ? link.placeName : "\(link.placeName)，\(link.area)"
        ask(chinese
            ? zh("我在\(link.platform.name(chinese: true))看到「\(place)」，請幫我規劃一條包括此地的路線。")
            : "I saw \(link.placeName)\(link.area.isEmpty ? "" : " in \(link.area)") on \(link.platform.name(chinese: false)). Plan a route that includes it.")
    }

    private func showOnMap(_ link: SavedLink) {
        guard let latitude = link.latitude, let longitude = link.longitude else {
            linkNotice = chinese ? zh("未能在地圖上找到這個地點。") : "This place isn't on the map yet."
            return
        }
        searchTask?.cancel()
        searchGeneration += 1
        clearShortcut()
        searchNotice = ""
        let id = "saved-\(link.id.uuidString)"
        mapPins = [WTMap.MapPin(
            id: id,
            latitude: latitude,
            longitude: longitude,
            title: link.placeName,
            symbol: link.kind.symbol,
            selected: true
        )]
        var details: [ExplorePlace.Detail] = []
        if !link.area.isEmpty {
            details.append(.init(symbol: "mappin.and.ellipse", text: link.area))
        }
        if !link.summary.isEmpty {
            details.append(.init(symbol: "text.alignleft", text: link.summary))
        }
        details.append(.init(symbol: link.platform.symbol, text: link.platform.name(chinese: chinese)))
        mapPlace = ExplorePlace(
            id: id,
            title: link.placeName,
            category: link.kind.title(chinese: chinese),
            symbol: link.kind.symbol,
            details: details,
            photoName: link.placeName,
            photoKey: id,
            link: URL(string: link.url),
            latitude: latitude,
            longitude: longitude
        )
        areaLabel = link.placeName
        homePlaceID = nil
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
            photo: place.photo,
            latitude: place.latitude,
            longitude: place.longitude
        )
        areaLabel = name
        homePlaceID = place.id
        switchTo(.map)
        mapState.show(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
        ))
    }

    // MARK: Storage

    private func clearChats() {
        let ids = conversations.map(\.id)
        conversations = []
        ChatLibrary.save([])
        chatSeed = ChatSeed(id: UUID(), messages: [])
        chatLoad += 1
        Task { await sync.delete(.chats, ids: ids) }
    }

    private func clearRoutes() {
        Task { await content.clearMyRoutes() }
    }

    private func clearLinks() {
        let ids = savedLinks.map(\.id)
        savedLinks = []
        SavedLinkLibrary.save([])
        Task { await sync.delete(.savedLinks, ids: ids) }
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
        restaurantsActive = false
        restaurants = []
        searchNotice = ""
    }

    /// Licensed restaurants (FEHD open data) around the middle of the map.
    private func showRestaurants() {
        dismissKeyboard()
        if restaurantsActive {
            clearShortcut()
            return
        }
        clearShortcut()
        restaurantsActive = true
        let center = mapState.region.center
        searchGeneration += 1
        let generation = searchGeneration
        Task {
            let found = await content.nearby("restaurant", latitude: center.latitude, longitude: center.longitude, radius: 600)
            guard generation == searchGeneration, restaurantsActive else { return }
            restaurants = found
            mapPins = found.map { place in
                WTMap.MapPin(
                    id: "restaurant-\(place.id.uuidString)",
                    latitude: place.latitude,
                    longitude: place.longitude,
                    title: place.name(chinese: chinese),
                    symbol: "fork.knife",
                    selected: false
                )
            }
            searchNotice = found.isEmpty ? (chinese ? zh("附近找不到餐廳") : "No restaurants nearby") : ""
            areaLabel = chinese ? zh("附近餐廳") : "Nearby restaurants"
            if !found.isEmpty { mapState.show(Self.region(fitting: mapPins.map(\.coordinate))) }
        }
    }

    private func showRestaurant(_ place: NearbyAmenity) {
        let name = place.name(chinese: chinese)
        mapPlace = ExplorePlace(
            id: "restaurant-\(place.id.uuidString)",
            title: name,
            category: chinese ? zh("持牌食肆") : "Licensed restaurant",
            symbol: "fork.knife",
            details: [
                .init(symbol: "mappin.and.ellipse", text: place.address(chinese: chinese)),
                .init(symbol: "figure.walk", text: RouteText.distance(place.distanceM, chinese: chinese)),
            ],
            photoName: place.nameEn,
            photoKey: "restaurant-\(place.id.uuidString)",
            latitude: place.latitude,
            longitude: place.longitude
        )
    }

    private func searchNearby(_ kind: AmenityKind) {
        dismissKeyboard()
        if activeShortcut == kind {
            clearShortcut()
            return
        }
        mapPlace = nil
        restaurantsActive = false
        restaurants = []
        mapRoute = []
        mapRouteID = nil
        activeShortcut = kind
        exploreQuery = ""
        searchNotice = ""
        searchGeneration += 1
        let generation = searchGeneration
        searchTask?.cancel()
        let origin = kind == .toilet ? (mapState.userCoordinate ?? mapState.region.center) : mapState.region.center
        let region = kind == .toilet
            ? MKCoordinateRegion(center: origin, span: MKCoordinateSpan(latitudeDelta: 0.09, longitudeDelta: 0.09))
            : mapState.region
        let chinese = self.chinese
        searchTask = Task {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = Self.nearbyQuery(kind, chinese: chinese)
            request.region = region
            request.resultTypes = [.pointOfInterest]
            do {
                let response = try await MKLocalSearch(request: request).start()
                if Task.isCancelled || generation != searchGeneration { return }
                let originLocation = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
                let nearby = response.mapItems.filter { item in
                    guard kind == .toilet else { return true }
                    let place = CLLocation(latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude)
                    return place.distance(from: originLocation) <= 5_000
                }
                let items = Array(nearby.prefix(kind == .toilet ? 12 : 8))
                guard !items.isEmpty else {
                    mapPins = []
                    searchNotice = kind == .toilet ? Self.missedToilets : Self.missedNearby
                    areaLabel = Self.nearbyTitle(kind, chinese: chinese)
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
                        selected: false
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
                searchNotice = kind == .toilet ? Self.missedToilets : Self.missedNearby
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
        if let restaurant = restaurants.first(where: { "restaurant-\($0.id.uuidString)" == id }) {
            showRestaurant(restaurant)
        } else {
            let category = activeShortcut.map { Self.nearbyTitle($0, chinese: chinese) } ?? (chinese ? zh("地點") : "Place")
            mapPlace = ExplorePlace(
                id: pin.id,
                title: pin.title,
                category: category,
                symbol: pin.symbol,
                photoName: pin.title,
                photoKey: pin.id,
                latitude: pin.coordinate.latitude,
                longitude: pin.coordinate.longitude
            )
        }
        mapState.show(
            MKCoordinateRegion(center: pin.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)),
            overRoute: true
        )
    }

    private func closeMapSelection() {
        if let id = homePlaceID, mapPlace?.id == id {
            homePlaceID = nil
            clearShortcut()
            slide(to: .home)
            return
        }
        homePlaceID = nil
        mapPlace = nil
        if restaurantsActive || activeShortcut != nil {
            mapPins = mapPins.map { pin in
                var copy = pin
                copy.selected = false
                return copy
            }
        } else {
            mapPins = []
            searchNotice = ""
        }
    }

    private func openSpot(_ spot: MapSpot) {
        searchTask?.cancel()
        activeShortcut = nil
        restaurantsActive = false
        restaurants = []
        searchNotice = ""
        mapPins = [WTMap.MapPin(
            id: spot.id,
            latitude: spot.latitude,
            longitude: spot.longitude,
            title: spot.title,
            symbol: spot.symbol,
            selected: true
        )]
        mapPlace = ExplorePlace(
            id: spot.id,
            title: spot.title,
            category: spot.subtitle,
            symbol: spot.symbol,
            details: spot.link == nil || spot.meta.isEmpty ? [] : [.init(symbol: "calendar", text: spot.meta)],
            photoName: spot.photoName,
            photoKey: spot.photoKey,
            photo: spot.photo,
            link: spot.link,
            latitude: spot.latitude,
            longitude: spot.longitude
        )
        mapState.show(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
        ))
    }

    private var mapSuggestionSpots: [MapSpot] {
        let origin = mapState.userCoordinate ?? mapState.region.center
        let here = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
        return content.places
            .map { place in
                (place, here.distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude)))
            }
            .sorted { $0.1 < $1.1 }
            .prefix(30)
            .map { place, meters in
                let local = chinese ? zh(place.nameZh) : place.nameEn
                let name = local.isEmpty ? place.nameEn : local
                return MapSpot(
                    id: place.id,
                    title: name,
                    subtitle: CatalogCategory.title(place.category, chinese: chinese),
                    meta: RouteText.distance(Int(meters), chinese: chinese),
                    symbol: CatalogCategory.symbol(place.category),
                    photoName: place.nameEn,
                    photoKey: place.id,
                    photo: place.photo,
                    latitude: place.latitude,
                    longitude: place.longitude
                )
            }
    }

    private var mapEventSpots: [MapSpot] {
        let origin = mapState.userCoordinate ?? mapState.region.center
        let here = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
        return cityEvents
            .map { item in
                (item, here.distance(from: CLLocation(latitude: item.latitude, longitude: item.longitude)))
            }
            .sorted { $0.1 < $1.1 }
            .prefix(30)
            .map { item, meters in
                MapSpot(
                    id: item.id,
                    title: item.title(chinese: chinese),
                    subtitle: item.venue(chinese: chinese),
                    meta: [item.when(chinese: chinese), RouteText.distance(Int(meters), chinese: chinese)]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "),
                    symbol: item.symbol,
                    photoName: item.photoName,
                    photoKey: item.photoKey,
                    link: item.link,
                    latitude: item.latitude,
                    longitude: item.longitude
                )
            }
    }

    private func searchPlace(_ raw: String) {
        let typed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        let query = Self.placeQuery(typed)
        mapPlace = nil
        exploreQuery = typed
        activeShortcut = nil
        restaurantsActive = false
        restaurants = []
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
                slide(to: .map)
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

    private static var missedToilets: String {
        Locale.current.language.languageCode == .chinese ? zh("5 公里內沒有廁所") : "No toilets within 5 km"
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
        case .toilet: chinese ? zh("5 公里內的廁所") : "Toilets within 5 km"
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

/// Isolates observation of `homeChrome.progress` and `barShrink.progress` so scrolling
/// redraws only the tab bar capsule, never `RootTabView` or its `NavigationStack`.
private struct FloatingTabBar: View {
    var selected: AppTab
    var onHomeFeed: Bool
    let homeChrome: HomeChrome
    let barShrink: HomeChrome
    var onSelect: (AppTab) -> Void

    var body: some View {
        XTabBar(
            selected: selected,
            compact: onHomeFeed ? homeChrome.progress : barShrink.progress,
            onSelect: onSelect
        )
    }
}
