import CoreLocation
import FeatureExplore
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap

struct FeedScreen: View {
    var weatherText: String
    var warning: WeatherWarning?
    /// Shown while a pasted link is being turned into a map pin.
    var linkStatus: String
    var onSaveLink: (String) -> Void
    var onOpenPlan: (Itinerary) -> Void
    var onOpenNote: (UUID) -> Void
    var onShowPlace: (CatalogPlace, [ExplorePlace.Detail]) -> Void
    var onOpenGuide: (UUID) -> Void
    /// Paging between the home tabs is switched off while the side menu is open.
    var pagingEnabled = true
    /// True while For you is the selected home page, so a right swipe from the left edge can open the menu.
    var onForYouVisible: (Bool) -> Void = { _ in }
    /// The home header slides away and the tab bar shrinks while a feed scrolls down.
    let chrome: HomeChrome
    /// Lives above this screen, so the feeds come back as they were after a trip to the map.
    @Bindable var memory: HomeFeedMemory

    @Environment(\.locale) private var locale
    @Environment(ContentStore.self) private var content
    @Environment(SessionStore.self) private var session
    private var tab: Int {
        get { memory.feedTab }
        nonmutating set { memory.feedTab = newValue }
    }
    private var page: Int? {
        get { memory.feedPage }
        nonmutating set { memory.feedPage = newValue }
    }
    private var catalog: [CatalogPlace] { content.places }
    private var nearby: [NearbyPlace] {
        get { memory.nearby }
        nonmutating set { memory.nearby = newValue }
    }
    private var nearbyState: NearbyState {
        get { memory.nearbyState }
        nonmutating set { memory.nearbyState = newValue }
    }
    private var nearbyFilter: String? {
        get { memory.nearbyFilter }
        nonmutating set { memory.nearbyFilter = newValue }
    }
    @State private var nearbyScroll = ScrollPosition(edge: .top)
    @State private var nearbyRestored = false
    @State private var locator = OneShotLocation()
    @State private var headerRowHeight: CGFloat = 52
    @State private var tabRowHeight: CGFloat = 46
    @State private var filterRowHeight: CGFloat = 56
    @State private var bottomInset: CGFloat = 0
    @State private var addSheet = false

    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                forYou.containerRelativeFrame(.horizontal).id(0)
                nearbyList.containerRelativeFrame(.horizontal).id(1)
            }
            .scrollTargetLayout()
            .background(HorizontalBounceLock())
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $memory.feedPage)
        .defaultScrollAnchor(memory.feedTab == 1 ? .trailing : .leading, for: .initialOffset)
        .scrollIndicators(.hidden)
        .scrollDisabled(!pagingEnabled)
        // The lists run under the glass tab bar; each keeps its last row clear of it.
        .ignoresSafeArea(.container, edges: .bottom)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        .overlay(alignment: .top) {
            HomeTopBar(chrome: chrome, height: headerRowHeight) {
                headerRow
                    .background(Theme.surface)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if abs(headerRowHeight - height) > 0.5 { headerRowHeight = height }
                    }
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: headerRowHeight * (1 - chrome.progress))
                    .allowsHitTesting(false)
                XTopTabs(
                    items: chinese ? [zh("為你推薦"), zh("附近")] : ["For you", "Nearby"],
                    selection: $memory.feedTab
                )
                .background(Theme.surface)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if abs(tabRowHeight - height) > 0.5 { tabRowHeight = height }
                }
            }
        }
        // Scroll views draw into the status bar area, so keep it solid once the header slides away.
        .overlay(alignment: .top) {
            Color.clear
                .frame(height: 0)
                .background(Theme.surface.ignoresSafeArea(edges: .top))
                .allowsHitTesting(false)
        }
        .background(Theme.surface)
        .sheet(isPresented: $addSheet) {
            AddLinkSheet(chinese: chinese) { text in
                addSheet = false
                onSaveLink(text)
            }
            .presentationDetents([.height(360)])
            .presentationCornerRadius(32)
            .presentationBackground(Theme.surfaceElevated)
        }
        .onChange(of: page) { _, new in
            guard let new, new != tab else { return }
            if pagingEnabled { tab = new } else { page = tab }
        }
        .onChange(of: tab) { _, index in
            if page != index { withAnimation(.smooth(duration: 0.28)) { page = index } }
            chrome.reveal()
            if index == 1, nearbyState == .idle { Task { await loadNearby() } }
            onForYouVisible(index == 0)
        }
        .onAppear {
            let saved = tab
            onForYouVisible(saved == 0)
            guard saved != 0 else { return }
            // The pager can report page 0 while it first lays out; put the saved page back.
            Task { @MainActor in
                if tab != saved { tab = saved }
                if page != saved { page = saved }
            }
        }
        .onChange(of: pagingEnabled) { _, enabled in
            if !enabled { chrome.reveal() }
        }
        .onChange(of: content.places.count) { old, _ in
            if old == 0, nearbyState != .idle { Task { await loadNearby() } }
        }
    }

    /// Wordmark row plus the pinned tabs. This height never follows the scroll, so the lists do not resize.
    private var chromeHeight: CGFloat { headerRowHeight + tabRowHeight }

    private var headerRow: some View {
        VStack(spacing: 0) {
            XHeader {
                weatherBadge
            } center: {
                Image("OpenTraceWordmark", bundle: .main)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(height: 26)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityLabel("OpenTrace")
                    .accessibilityAddTraits(.isHeader)
            } trailing: {
                XIconButton("plus", label: chinese ? zh("加入連結") : "Add a link") { addSheet = true }
            }
            if !linkStatus.isEmpty {
                Text(linkStatus)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
    }


    // MARK: Header

    @ViewBuilder
    private var weatherBadge: some View {
        if !weatherText.isEmpty {
            HStack(spacing: 4) {
                Image(systemName: warning == nil ? "cloud.sun" : "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                Text(weatherText).monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Theme.fill, in: Capsule())
            .padding(.leading, 6)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(chinese ? zh("現在 \(weatherText)") : "Now \(weatherText)")
        } else {
            Color.clear.frame(width: 44, height: 44)
        }
    }

    // MARK: For you

    private var forYou: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let warning {
                    warningBanner(warning)
                        .padding(.horizontal, 8)
                }
                if content.feed.isEmpty, content.feedPhase != .failed {
                    noteGrid(placeholders: true)
                } else if content.feed.isEmpty {
                    feedFailure
                        .padding(.horizontal, 8)
                } else {
                    noteGrid(placeholders: false)
                }
                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .offset(y: -chrome.progress * headerRowHeight)
        }
        .scrollIndicators(.visible, axes: .vertical)
        .safeAreaPadding(.top, chromeHeight)
        .safeAreaPadding(.bottom, bottomInset)
        .refreshable { await content.refreshAll() }
        .tracksHomeChrome(chrome, active: tab == 0, distance: headerRowHeight)
    }

    private var feedFailure: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chinese ? zh("暫時未能載入路線，請檢查網絡後再試。") : "Couldn't load routes. Check your connection and try again.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
            OutlineButton(chinese ? zh("再試一次") : "Try again", symbol: "arrow.clockwise") {
                Task { await content.refreshFeed() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    private func noteGrid(placeholders: Bool) -> some View {
        let left = content.feed.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
        let right = content.feed.enumerated().filter { !$0.offset.isMultiple(of: 2) }.map(\.element)
        return HStack(alignment: .top, spacing: 8) {
            LazyVStack(spacing: 14) {
                if placeholders {
                    ForEach(0..<3, id: \.self) { index in NoteTileSkeleton(tall: index.isMultiple(of: 2)) }
                } else {
                    ForEach(left) { route in
                        noteTile(route)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .clipped()
            LazyVStack(spacing: 14) {
                if placeholders {
                    ForEach(0..<3, id: \.self) { index in NoteTileSkeleton(tall: !index.isMultiple(of: 2)) }
                } else {
                    ForEach(right) { route in
                        noteTile(route)
                            .onAppear {
                                if route.id == content.feed.last?.id { Task { await content.loadMoreFeed() } }
                            }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .clipped()
        }
    }

    private func noteTile(_ route: RemoteRoute) -> some View {
        NoteTile(
            route: route,
            chinese: chinese,
            onOpen: {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onOpenNote(route.id)
            },
            onOpenAuthor: { onOpenGuide(route.author.id) },
            onLike: { Task { await content.toggleLike(route.id) } }
        )
    }

    @ViewBuilder
    private var guidesModule: some View {
        if !content.guides.isEmpty {
            guidesCarousel
        }
    }

    private var guidesCarousel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HomeSectionHeader(
                title: chinese ? zh("值得追蹤的導賞員") : "Guides to follow"
            )
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(content.guides) { guide in
                        guideCard(guide)
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollClipDisabled()
            .padding(.horizontal, -16)
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.vertical, 4)
    }

    private func guideCard(_ guide: GuideProfile) -> some View {
        let follows = guide.following
        let tint = guide.tint ?? Theme.brand
        return VStack(spacing: 6) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onOpenGuide(guide.id)
            } label: {
                VStack(spacing: 6) {
                    XAvatar(size: 60, initial: guide.displayName, tint: tint)
                        .padding(4)
                        .background(tint.opacity(0.16), in: Circle())
                    Text(guide.displayName)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(guide.bio(chinese: chinese))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2, reservesSpace: true)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(XPress())
            .accessibilityElement(children: .combine)
            .accessibilityHint(chinese ? zh("打開導賞員的個人檔案") : "Opens the guide's profile")
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Task { await content.toggleFollow(guide.id) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: follows ? "checkmark" : "plus").font(.caption.weight(.heavy))
                    Text(follows ? (chinese ? zh("追蹤中") : "Following") : (chinese ? zh("追蹤") : "Follow"))
                }
                .font(.footnote.weight(.bold))
                .foregroundStyle(follows ? Theme.textPrimary : Theme.onInk)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(follows ? Theme.fill : Theme.ink, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(XPress())
            .padding(.top, 4)
        }
        .padding(14)
        .frame(width: 164)
        .background(Theme.surfaceElevated, in: RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous))
        .homeCardShadow()
    }

    private func warningBanner(_ warning: WeatherWarning) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(warning.blocksOutdoor ? Theme.danger : Theme.warningText)
            VStack(alignment: .leading, spacing: 2) {
                Text(warning.name).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Text(chinese ? zh("AI 會優先選擇室內及有蓋路線。") : "The AI will favour indoor and covered routes.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.warningFill.opacity(0.14), in: RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: Nearby

    enum NearbyState: Equatable { case idle, locating, located, fallback }

    struct NearbyPlace: Identifiable {
        var place: CatalogPlace
        var meters: Double
        var address: String?
        var id: String { place.id }
        var walkMinutes: Int { max(1, Int((meters * 1.3 / 75).rounded())) }
    }

    private var filteredNearby: [NearbyPlace] {
        guard let nearbyFilter else { return nearby }
        return nearby.filter { $0.place.category == nearbyFilter }
    }

    private var nearbyCategories: [String] {
        var result: [String] = []
        if nearby.contains(where: { $0.place.category == "restaurant" }) {
            result.append("restaurant")
        }
        for category in nearby.map(\.place.category) where category != "restaurant" && !result.contains(category) {
            result.append(category)
        }
        return result
    }

    private var nearbyList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if nearbyState == .fallback {
                    Text(chinese ? zh("未能定位，暫時以中環為起點") : "Location is off, so this starts from Central")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 4)
                }
                let places = filteredNearby
                if places.isEmpty, nearbyState == .idle || nearbyState == .locating {
                    nearbyGrid(placeholders: true, places: [])
                } else if places.isEmpty {
                    Text(chinese ? zh("這個分類附近暫時沒有地點。") : "Nothing in this category nearby.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 28)
                } else {
                    nearbyGrid(placeholders: false, places: places)
                }
                Color.clear.frame(height: 24)
            }
            .offset(y: -chrome.progress * (headerRowHeight + filterRowHeight))
        }
        .scrollIndicators(.visible, axes: .vertical)
        .safeAreaPadding(.top, chromeHeight + filterRowHeight)
        .safeAreaPadding(.bottom, bottomInset)
        .tracksHomeChrome(chrome, active: tab == 1, distance: headerRowHeight + filterRowHeight)
        .overlay(alignment: .top) {
            // Sits under the home tabs, slides behind them on the way down and back out on the way up.
            nearbyFilters
                .background(Theme.surface)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if abs(filterRowHeight - height) > 0.5 { filterRowHeight = height }
                }
                .offset(y: chromeHeight - chrome.progress * (headerRowHeight + filterRowHeight))
        }
        .scrollPosition($nearbyScroll)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
            if nearbyRestored { memory.nearbyOffset = max(0, offset) }
        }
        .onAppear {
            if memory.nearbyOffset > 0 { nearbyScroll.scrollTo(y: memory.nearbyOffset) }
            nearbyRestored = true
        }
        .task {
            if nearbyState == .idle { await loadNearby() }
        }
    }

    private var nearbyFilters: some View {
        HStack(spacing: 0) {
            if nearbyCategories.isEmpty {
                Spacer()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        filterTab(chinese ? zh("全部") : "All", selected: nearbyFilter == nil) { selectFilter(nil) }
                        ForEach(nearbyCategories, id: \.self) { category in
                            filterTab(CatalogCategory.title(category, chinese: chinese), selected: nearbyFilter == category) {
                                selectFilter(category)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            Rectangle()
                .fill(Theme.stroke)
                .frame(width: 1, height: 24)
                .padding(.leading, 4)
            if nearbyState == .locating {
                ProgressView().frame(width: 44, height: 44)
            } else {
                Button {
                    Task { await loadNearby() }
                } label: {
                    Image(systemName: "location.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(XPress())
                .accessibilityLabel(chinese ? zh("重新定位") : "Locate again")
            }
        }
        .padding(.trailing, 4)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }

    /// Plain text tabs; the selected one sits in a light blue capsule.
    private func filterTab(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(selected ? Theme.brandText : Theme.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(selected ? Theme.brandSubtle : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(XPress())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func selectFilter(_ value: String?) {
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.smooth(duration: 0.25)) { nearbyFilter = value }
    }

    private func placeName(_ item: NearbyPlace) -> String {
        chinese ? zh(item.place.nameZh) : item.place.nameEn
    }

    private func walkText(_ item: NearbyPlace) -> String? {
        guard item.walkMinutes <= 45 else { return nil }
        return chinese ? zh("步行 \(item.walkMinutes) 分鐘") : "\(item.walkMinutes) min walk"
    }

    private func details(_ item: NearbyPlace) -> [ExplorePlace.Detail] {
        var result: [ExplorePlace.Detail] = []
        if let walk = walkText(item) { result.append(.init(symbol: "figure.walk", text: walk)) }
        result.append(.init(symbol: "location", text: RouteText.distance(Int(item.meters), chinese: chinese)))
        if let address = item.address, !address.isEmpty {
            result.append(.init(symbol: "mappin.and.ellipse", text: address))
        }
        return result
    }

    private func tileRatio(_ item: NearbyPlace) -> CGFloat {
        let choices: [CGFloat] = [0.75, 1, 0.82, 1.15]
        let seed = item.id.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return choices[seed % choices.count]
    }

    /// Two columns like For you. Each place goes into the shorter column so the columns stay even.
    private func nearbyColumns(_ places: [NearbyPlace]) -> ([NearbyPlace], [NearbyPlace]) {
        var left: [NearbyPlace] = [], right: [NearbyPlace] = []
        var leftHeight: CGFloat = 0, rightHeight: CGFloat = 0
        for item in places {
            let height = 1 / tileRatio(item) + 0.4
            if leftHeight <= rightHeight {
                left.append(item)
                leftHeight += height
            } else {
                right.append(item)
                rightHeight += height
            }
        }
        return (left, right)
    }

    private func nearbyGrid(placeholders: Bool, places: [NearbyPlace]) -> some View {
        let (left, right) = nearbyColumns(places)
        return HStack(alignment: .top, spacing: 8) {
            LazyVStack(spacing: 14) {
                if placeholders {
                    ForEach(0..<3, id: \.self) { index in NoteTileSkeleton(tall: index.isMultiple(of: 2)) }
                } else {
                    ForEach(left) { nearbyTile($0) }
                }
            }
            .frame(maxWidth: .infinity)
            .clipped()
            LazyVStack(spacing: 14) {
                if placeholders {
                    ForEach(0..<3, id: \.self) { index in NoteTileSkeleton(tall: !index.isMultiple(of: 2)) }
                } else {
                    ForEach(right) { nearbyTile($0) }
                }
            }
            .frame(maxWidth: .infinity)
            .clipped()
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }

    private func nearbyTile(_ item: NearbyPlace) -> some View {
        Button { showOnMap(item) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .aspectRatio(tileRatio(item), contentMode: .fit)
                    .overlay {
                        PlacePhoto(key: item.place.id, name: item.place.nameEn, latitude: item.place.latitude, longitude: item.place.longitude,
                                   known: item.place.photo)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(placeName(item))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                Text([walkText(item), RouteText.distance(Int(item.meters), chinese: chinese)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .padding(.horizontal, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(chinese ? zh("在地圖上顯示詳情") : "Shows details on the map")
    }

    private func showOnMap(_ item: NearbyPlace) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onShowPlace(item.place, details(item))
    }

    private static let nearbyRadius: Double = 10_000

    private func loadNearby() async {
        nearbyState = .locating
        let location = await locator.locate()
        let central = CLLocation(latitude: 22.2819, longitude: 114.1582)
        let usable = location.flatMap { fix -> CLLocation? in
            guard fix.horizontalAccuracy >= 0,
                  HongKong.contains(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude) else { return nil }
            return fix
        }
        let origin = usable ?? central
        let spots = catalog
            .map { place in
                NearbyPlace(place: place, meters: GeoMath.distanceMeters(
                    fromLat: origin.coordinate.latitude,
                    fromLon: origin.coordinate.longitude,
                    toLat: place.latitude,
                    toLon: place.longitude
                ))
            }
            .filter { $0.meters <= Self.nearbyRadius }
            .sorted { $0.meters < $1.meters }
            .prefix(24)
            .map { $0 }
        nearby = spots
        nearbyState = usable == nil ? .fallback : .located
        let found = await content.nearby(
            "restaurant",
            latitude: origin.coordinate.latitude,
            longitude: origin.coordinate.longitude,
            radius: Self.nearbyRadius
        )
        let restaurants = found.filter { Double($0.distanceM) <= Self.nearbyRadius }.prefix(12).map { place in
            NearbyPlace(
                place: CatalogPlace(
                    id: "restaurant-\(place.id.uuidString)",
                    nameEn: place.nameEn,
                    nameZh: place.nameZh,
                    category: "restaurant",
                    latitude: place.latitude,
                    longitude: place.longitude
                ),
                meters: Double(place.distanceM),
                address: place.address(chinese: chinese)
            )
        }
        nearby = (spots + restaurants).sorted { $0.meters < $1.meters }
        if let nearbyFilter, !nearby.contains(where: { $0.place.category == nearbyFilter }) {
            self.nearbyFilter = nil
        }
        PlacePhoto.prefetch(nearby.map { ($0.place.id, $0.place.nameEn, $0.place.latitude, $0.place.longitude, $0.place.photo) })
    }

}

/// Stops the home pager stretching past For you on the left and What's on on the right.
private struct HorizontalBounceLock: UIViewRepresentable {
    func makeUIView(context: Context) -> BounceLockView { BounceLockView() }
    func updateUIView(_ uiView: BounceLockView, context: Context) {
        uiView.lock()
    }
}

private final class BounceLockView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        lock()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        lock()
    }

    func lock() {
        var view: UIView? = superview
        while let current = view {
            if let scroll = current as? UIScrollView {
                if scroll.bounces || scroll.alwaysBounceHorizontal {
                    scroll.bounces = false
                    scroll.alwaysBounceHorizontal = false
                }
                return
            }
            view = current.superview
        }
    }
}

/// What the home feeds were showing. The home page is rebuilt each time its tab comes back.
@MainActor @Observable
final class HomeFeedMemory {
    var feedTab = 0
    var feedPage: Int? = 0
    var nearby: [FeedScreen.NearbyPlace] = []
    var nearbyState = FeedScreen.NearbyState.idle
    var nearbyFilter: String?
    var nearbyOffset: CGFloat = 0
}