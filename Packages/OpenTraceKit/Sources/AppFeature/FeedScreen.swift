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
    var savedRouteIDs: Set<UUID>
    var onOpenMenu: () -> Void
    var onOpenPlan: (Itinerary) -> Void
    var onSaveRoute: (Itinerary) -> Void
    var onAsk: (String) -> Void
    var onShowPlace: (CatalogPlace, [ExplorePlace.Detail]) -> Void
    var onOpenGuide: (String) -> Void

    @Environment(\.locale) private var locale
    @State private var tab = 0
    private let catalog = PlaceCatalog.shared
    @State private var liked: Set<String> = []
    @AppStorage(FollowedGuides.key) private var followingRaw = ""
    @State private var nearby: [NearbyPlace] = []
    @State private var nearbyState = NearbyState.idle
    @State private var nearbyFilter: String?
    @State private var locator = OneShotLocation()

    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        VStack(spacing: 0) {
            XHeader {
                AvatarButton(action: onOpenMenu)
            } center: {
                EmptyView()
            } trailing: {
                weatherBadge
            }
            XTopTabs(
                items: chinese ? [zh("為你推薦"), zh("附近"), zh("今日好去處")] : ["For you", "Nearby", "What's on"],
                selection: $tab
            )
            TabView(selection: $tab) {
                forYou.tag(0)
                nearbyList.tag(1)
                whatsOnList.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(Theme.background)
        .onChange(of: tab) { _, index in
            if index == 1, nearbyState == .idle { Task { await loadNearby() } }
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
            .padding(.trailing, 6)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(chinese ? zh("現在 \(weatherText)") : "Now \(weatherText)")
        } else {
            Color.clear.frame(width: 44, height: 44)
        }
    }

    // MARK: For you

    private var forYou: some View {
        ScrollView {
            LazyVStack(spacing: 18) {
                if let warning {
                    warningBanner(warning)
                }
                ForEach(Array(CommunityContent.posts.enumerated()), id: \.element.id) { index, post in
                    postCard(post)
                    if index == 1 { whatsOnModule }
                    if index == 3 { guidesModule }
                }
                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func postCard(_ post: RoutePost) -> some View {
        if let base = CommunityContent.itinerary(for: post, catalog: catalog) {
            let plan = CommunityContent.localized(base, post: post, chinese: chinese)
            let guide = CommunityContent.guide(post.guideID)
            RouteCard(
                author: guide.name,
                tint: Color(hex: guide.tint),
                time: chinese ? zh("\(post.hoursAgo)小時前") : "\(post.hoursAgo)h ago",
                topic: post.topic,
                text: post.text(chinese: chinese),
                plan: plan,
                chinese: chinese,
                likes: post.likes,
                saves: post.saves,
                liked: liked.contains(post.id),
                saved: savedRouteIDs.contains(plan.id),
                onOpen: { onOpenPlan(plan) },
                onLike: { toggle(&liked, post.id) },
                onSave: { onSaveRoute(plan) }
            )
        }
    }

    private var whatsOnModule: some View {
        let items = Array(CommunityContent.whatsOn.prefix(3))
        return VStack(alignment: .leading, spacing: 0) {
            Text(chinese ? zh("今日好去處") : "What's on today")
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 2)
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                whatsOnRow(item)
                if index < items.count - 1 {
                    Hairline().padding(.leading, 16)
                }
            }
            Hairline()
            Button {
                withAnimation(.smooth(duration: 0.28)) { tab = 2 }
            } label: {
                Text(chinese ? zh("顯示更多") : "Show more")
                    .font(.subheadline)
                    .foregroundStyle(Theme.brandText)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(Theme.surfaceElevated, in: RoundedRectangle(cornerRadius: HomeShape.card, style: .continuous))
        .homeCardShadow()
    }

    private var guidesModule: some View {
        VStack(alignment: .leading, spacing: 6) {
            HomeSectionHeader(
                title: chinese ? zh("值得追蹤的導賞員") : "Guides to follow"
            )
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(CommunityContent.guides) { guide in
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

    private func guideCard(_ guide: Guide) -> some View {
        let follows = FollowedGuides.contains(followingRaw, guide.id)
        let tint = Color(hex: guide.tint)
        return VStack(spacing: 6) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onOpenGuide(guide.id)
            } label: {
                VStack(spacing: 6) {
                    XAvatar(size: 60, initial: guide.name, tint: tint)
                        .padding(4)
                        .background(tint.opacity(0.16), in: Circle())
                    Text(guide.name)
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
                withAnimation(Motion.spring) { followingRaw = FollowedGuides.toggled(followingRaw, guide.id) }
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

    // MARK: What's on

    private var whatsOnList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    XSectionTitle(chinese ? zh("今日") : "Today")
                    Text(todayLine)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 4)
                ForEach(CommunityContent.whatsOn) { item in
                    whatsOnRow(item)
                    Hairline()
                }
                Color.clear.frame(height: 24)
            }
        }
        .scrollIndicators(.hidden)
    }

    private var todayLine: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: chinese ? ChineseScript.dateLocaleIdentifier : "en_GB")
        formatter.dateFormat = chinese ? zh("M月d日 EEEE") : "EEEE d MMMM"
        return formatter.string(from: Date())
    }

    /// X "What's happening" style: small category line, bold title, where and when, thumbnail on the right.
    private func whatsOnRow(_ item: WhatsOn) -> some View {
        let place = catalog.first { $0.id == item.placeID }
        return Button { askAbout(item) } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.topic.title(chinese: chinese))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    Text(item.title(chinese: chinese))
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        Label(item.area(chinese: chinese), systemImage: "mappin")
                        Label(item.when(chinese: chinese), systemImage: "clock")
                    }
                    .labelStyle(CompactLabel())
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .padding(.top, 1)
                }
                Spacer(minLength: 8)
                if let place {
                    PlacePhoto(id: place.id, latitude: place.latitude, longitude: place.longitude, symbol: item.topic.symbol)
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.separator, lineWidth: 1))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
        .accessibilityElement(children: .combine)
        .accessibilityHint(chinese ? zh("請 AI 規劃一條包括此處的路線") : "Asks the AI for a route that includes this")
    }

    private func askAbout(_ item: WhatsOn) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let place = catalog.first { $0.id == item.placeID }
        onAsk(whatsOnPrompt(item, place: place))
    }

    private func whatsOnPrompt(_ item: WhatsOn, place: CatalogPlace?) -> String {
        let name = place.map { chinese ? zh($0.nameZh) : $0.nameEn } ?? item.title(chinese: chinese)
        return chinese
            ? zh("我想去\(item.title(chinese: true))（\(name)，\(item.area(chinese: true))，\(item.when(chinese: true))），請幫我規劃一條順路的路線。")
            : "I want to catch \(item.title(chinese: false)) at \(name), \(item.area(chinese: false)) (\(item.when(chinese: false))). Plan a route around it."
    }

    // MARK: Nearby

    private enum NearbyState: Equatable { case idle, locating, located, fallback }

    private struct NearbyPlace: Identifiable {
        var place: CatalogPlace
        var meters: Double
        var id: String { place.id }
        var walkMinutes: Int { max(1, Int((meters * 1.3 / 75).rounded())) }
    }

    private var filteredNearby: [NearbyPlace] {
        guard let nearbyFilter else { return nearby }
        return nearby.filter { $0.place.category == nearbyFilter }
    }

    private var nearbyCategories: [String] {
        nearby.map(\.place.category).reduce(into: [String]()) { result, category in
            if !result.contains(category) { result.append(category) }
        }
    }

    private var nearbyList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                nearbyHeader
                if !nearbyCategories.isEmpty {
                    nearbyFilters
                        .padding(.bottom, 14)
                }
                let places = filteredNearby
                if let first = places.first {
                    nearbyHero(first)
                        .padding(.horizontal, 16)
                    if places.count > 1 {
                        XSectionTitle(chinese ? zh("更多附近地點") : "More nearby")
                            .padding(.horizontal, 16)
                            .padding(.top, 24)
                            .padding(.bottom, 10)
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], alignment: .leading, spacing: 18) {
                    ForEach(places.dropFirst()) { item in
                        nearbyTile(item)
                    }
                }
                .padding(.horizontal, 16)
                if !places.isEmpty {
                    LandsDCredit(style: .full, onImage: false)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 20)
                }
                Color.clear.frame(height: 24)
            }
        }
        .scrollIndicators(.hidden)
        .task {
            if nearbyState == .idle { await loadNearby() }
        }
    }

    private var nearbyHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                XSectionTitle(chinese ? zh("你附近") : "Around you")
                Text(nearbySubtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            if nearbyState == .locating {
                ProgressView().frame(width: 44, height: 44)
            } else {
                XIconButton("location", label: chinese ? zh("重新定位") : "Locate again") {
                    Task { await loadNearby() }
                }
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var nearbyFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                XChip(chinese ? zh("全部") : "All", selected: nearbyFilter == nil) { selectFilter(nil) }
                ForEach(nearbyCategories, id: \.self) { category in
                    XChip(
                        CatalogCategory.title(category, chinese: chinese),
                        symbol: CatalogCategory.symbol(category),
                        selected: nearbyFilter == category
                    ) { selectFilter(category) }
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func selectFilter(_ value: String?) {
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.smooth(duration: 0.25)) { nearbyFilter = value }
    }

    private var nearbySubtitle: String {
        switch nearbyState {
        case .idle, .locating: chinese ? zh("正在尋找你的位置…") : "Finding where you are…"
        case .located: chinese ? zh("由近至遠") : "Closest first"
        case .fallback: chinese ? zh("未能定位，暫時以中環為起點") : "Location is off, so this starts from Central"
        }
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
        return result
    }

    private func detailRow(_ item: NearbyPlace) -> some View {
        HStack(spacing: 10) {
            ForEach(details(item), id: \.self) { detail in
                Label(detail.text, systemImage: detail.symbol)
            }
        }
        .labelStyle(CompactLabel())
        .lineLimit(1)
    }

    private func photoFrame(radius: CGFloat) -> some Shape {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    private func nearbyHero(_ item: NearbyPlace) -> some View {
        Button { showOnMap(item) } label: {
            VStack(alignment: .leading, spacing: 10) {
                AerialPhoto(id: item.place.id, latitude: item.place.latitude, longitude: item.place.longitude, credit: .full)
                    .frame(height: 210)
                    .frame(maxWidth: .infinity)
                    .clipShape(photoFrame(radius: 16))
                    .overlay(photoFrame(radius: 16).stroke(Theme.separator, lineWidth: 1))
                VStack(alignment: .leading, spacing: 4) {
                    Text(chinese ? zh("離你最近") : "Closest to you")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.brandText)
                    Text(placeName(item))
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        CategoryLabel(
                            title: CatalogCategory.title(item.place.category, chinese: chinese),
                            symbol: CatalogCategory.symbol(item.place.category),
                            tint: CatalogCategory.tint(item.place.category)
                        )
                        detailRow(item)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
        .accessibilityElement(children: .combine)
        .accessibilityHint(chinese ? zh("在地圖上顯示詳情") : "Shows details on the map")
    }

    private func nearbyTile(_ item: NearbyPlace) -> some View {
        Button { showOnMap(item) } label: {
            VStack(alignment: .leading, spacing: 8) {
                AerialPhoto(id: item.place.id, latitude: item.place.latitude, longitude: item.place.longitude)
                    .frame(height: 124)
                    .frame(maxWidth: .infinity)
                    .clipShape(photoFrame(radius: 14))
                    .overlay(photoFrame(radius: 14).stroke(Theme.separator, lineWidth: 1))
                VStack(alignment: .leading, spacing: 3) {
                    Text(placeName(item))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(CatalogCategory.title(item.place.category, chinese: chinese))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    detailRow(item)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
        .accessibilityElement(children: .combine)
        .accessibilityHint(chinese ? zh("在地圖上顯示詳情") : "Shows details on the map")
    }

    private func showOnMap(_ item: NearbyPlace) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onShowPlace(item.place, details(item))
    }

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
        nearby = catalog
            .map { place in
                NearbyPlace(place: place, meters: GeoMath.distanceMeters(
                    fromLat: origin.coordinate.latitude,
                    fromLon: origin.coordinate.longitude,
                    toLat: place.latitude,
                    toLon: place.longitude
                ))
            }
            .sorted { $0.meters < $1.meters }
            .prefix(24)
            .map { $0 }
        if let nearbyFilter, !nearby.contains(where: { $0.place.category == nearbyFilter }) {
            self.nearbyFilter = nil
        }
        nearbyState = usable == nil ? .fallback : .located
    }

    private func toggle(_ set: inout Set<String>, _ id: String) {
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
    }
}
