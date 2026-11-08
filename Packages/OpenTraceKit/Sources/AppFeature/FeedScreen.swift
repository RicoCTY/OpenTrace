import CoreLocation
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
    var onShowPlace: (CatalogPlace, String?) -> Void
    var onRemix: (Itinerary) -> Void
    var onOpenGuide: (String) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var diceSpin = 0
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
                nearbyGrid.tag(1)
                whatsOnList.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .fontDesign(.rounded)
        }
        .background(Theme.background)
        .overlay(alignment: .bottomTrailing) {
            diceButton
                .padding(.trailing, 16)
                .padding(.bottom, 16)
        }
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

    private var diceButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.35)) { diceSpin += 1 }
            guard let place = catalog.randomElement() else { return }
            Task {
                if !reduceMotion { try? await Task.sleep(for: .milliseconds(380)) }
                onShowPlace(place, nil)
            }
        } label: {
            Image(systemName: "dice.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Theme.onBrand)
                .rotationEffect(.degrees(Double(diceSpin) * 360))
                .frame(width: 58, height: 58)
                .background(Theme.brandGradient, in: Circle())
                .shadow(color: Theme.brand.opacity(0.35), radius: 12, y: 6)
        }
        .buttonStyle(XPress())
        .accessibilityLabel(chinese ? zh("隨機地點") : "Surprise me")
        .accessibilityHint(chinese ? zh("在地圖上顯示一個隨機推介的地方") : "Shows a random place on the map")
    }

    // MARK: For you

    private var forYou: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if let warning {
                    warningBanner(warning)
                }
                ForEach(Array(CommunityContent.posts.enumerated()), id: \.element.id) { index, post in
                    postCard(post)
                    if index == 1 { whatsOnModule }
                    if index == 3 { guidesModule }
                }
                Color.clear.frame(height: 80)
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
                community: CommunityContent.group(post.topic).name(chinese: chinese),
                topic: post.topic,
                text: post.text(chinese: chinese),
                plan: plan,
                chinese: chinese,
                likes: post.likes,
                saves: post.saves,
                remixes: post.remixes,
                liked: liked.contains(post.id),
                saved: savedRouteIDs.contains(plan.id),
                onOpen: { onOpenPlan(plan) },
                onLike: { toggle(&liked, post.id) },
                onSave: { onSaveRoute(plan) },
                onRemix: { onRemix(plan) }
            )
        }
    }

    private var whatsOnModule: some View {
        VStack(alignment: .leading, spacing: 6) {
            HomeSectionHeader(
                title: chinese ? zh("今日好去處") : "What's on today",
                actionTitle: chinese ? zh("全部") : "See all",
                action: { withAnimation(Motion.spring) { tab = 2 } }
            )
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(CommunityContent.whatsOn) { item in
                        whatsOnPhotoCard(item)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.vertical, 4)
    }

    private func whatsOnPhotoCard(_ item: WhatsOn) -> some View {
        let place = catalog.first { $0.id == item.placeID }
        let shape = RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous)
        return Button { askAbout(item) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if let place {
                        PlacePhoto(id: place.id, latitude: place.latitude, longitude: place.longitude, symbol: item.topic.symbol)
                    } else {
                        Theme.brandSubtle
                    }
                }
                .frame(height: 132)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 4) {
                        Image(systemName: item.topic.symbol)
                        Text(item.topic.title(chinese: chinese))
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(.regularMaterial, in: Capsule())
                    .padding(10)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title(chinese: chinese))
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    detailLine("mappin.and.ellipse", item.area(chinese: chinese))
                    detailLine("clock", item.when(chinese: chinese))
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 236)
            .background(CardTone.card)
            .clipShape(shape)
            .overlay(shape.stroke(CardTone.stroke, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(XPress())
        .accessibilityElement(children: .combine)
        .accessibilityHint(chinese ? zh("請 AI 規劃一條包括此處的路線") : "Asks the AI for a route that includes this")
    }

    private func detailLine(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.caption2.weight(.bold)).frame(width: 14)
            Text(text).lineLimit(1)
        }
        .font(.caption)
        .foregroundStyle(Theme.textSecondary)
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
                .font(.subheadline.weight(.heavy))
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
        .background(CardTone.card, in: RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous).stroke(CardTone.stroke, lineWidth: 1))
    }

    private func warningBanner(_ warning: WeatherWarning) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(warning.blocksOutdoor ? Theme.danger : Theme.warningText)
                .frame(width: 40, height: 40)
                .background(CardTone.well, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(warning.name).font(.subheadline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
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
            LazyVStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(chinese ? zh("今日") : "Today")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(todayLine).font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
                .padding(.horizontal, 4)
                ForEach(CommunityContent.whatsOn) { item in
                    whatsOnCard(item)
                }
                Color.clear.frame(height: 80)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
        .scrollIndicators(.hidden)
    }

    private var todayLine: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: chinese ? ChineseScript.dateLocaleIdentifier : "en_GB")
        formatter.dateFormat = chinese ? zh("M月d日 EEEE") : "EEE d MMM"
        return formatter.string(from: Date())
    }

    private func whatsOnCard(_ item: WhatsOn) -> some View {
        let tone = CardTone.topic(item.topic)
        return Button { askAbout(item) } label: {
            HStack(spacing: 12) {
                Image(systemName: item.topic.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tone.accent)
                    .frame(width: 52, height: 52)
                    .background(tone.head, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title(chinese: chinese))
                        .font(.body.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text("\(item.when(chinese: chinese)) · \(item.area(chinese: chinese))")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(chinese ? zh("規劃") : "Plan")
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(Theme.onInk)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(Theme.ink, in: Capsule())
            }
            .padding(12)
            .background(tone.body, in: RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous).stroke(CardTone.stroke, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous))
        }
        .buttonStyle(XPress())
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

    private var nearbyGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                nearbyHeader
                if !nearbyCategories.isEmpty { nearbyFilters }
                let places = filteredNearby
                if let first = places.first {
                    nearbyHero(first)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(places.dropFirst()) { item in
                        nearbyTile(item)
                    }
                }
                Color.clear.frame(height: 80)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .animation(Motion.spring, value: nearbyFilter)
        }
        .scrollIndicators(.hidden)
        .task {
            if nearbyState == .idle { await loadNearby() }
        }
    }

    private var nearbyHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(chinese ? zh("你附近") : "Around you")
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(nearbySubtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button {
                Task { await loadNearby() }
            } label: {
                ZStack {
                    if nearbyState == .locating {
                        ProgressView()
                    } else {
                        Image(systemName: "location.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.brand)
                    }
                }
                .frame(width: 44, height: 44)
                .background(CardTone.card, in: Circle())
            }
            .buttonStyle(XPress())
            .disabled(nearbyState == .locating)
            .accessibilityLabel(chinese ? zh("重新定位") : "Locate again")
        }
        .padding(.leading, 4)
    }

    private var nearbyFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: chinese ? zh("全部") : "All", symbol: "square.grid.2x2.fill", value: nil)
                ForEach(nearbyCategories, id: \.self) { category in
                    filterChip(
                        title: CatalogCategory.title(category, chinese: chinese),
                        symbol: CatalogCategory.symbol(category),
                        value: category
                    )
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.horizontal, -16)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func filterChip(title: String, symbol: String, value: String?) -> some View {
        let selected = nearbyFilter == value
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            nearbyFilter = value
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.caption.weight(.bold))
                Text(title).font(.footnote.weight(.bold)).lineLimit(1)
            }
            .foregroundStyle(selected ? Theme.onInk : Theme.textSecondary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(selected ? Theme.ink : CardTone.card, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }

    private var nearbySubtitle: String {
        switch nearbyState {
        case .idle, .locating: chinese ? zh("正在尋找你的位置…") : "Finding where you are…"
        case .located: chinese ? zh("由近至遠") : "Closest first"
        case .fallback: chinese ? zh("未能定位，暫時以中環為起點") : "Location is off, so this starts from Central"
        }
    }

    private func travelText(_ item: NearbyPlace) -> String {
        item.walkMinutes > 45
            ? (chinese ? zh("建議乘車") : "Better by MTR")
            : (chinese ? zh("步行 \(item.walkMinutes) 分鐘") : "\(item.walkMinutes) min walk")
    }

    private func placeName(_ item: NearbyPlace) -> String {
        chinese ? zh(item.place.nameZh) : item.place.nameEn
    }

    private func nearbyHero(_ item: NearbyPlace) -> some View {
        let tone = CardTone.category(item.place.category)
        let symbol = CatalogCategory.symbol(item.place.category)
        return Button { showOnMap(item) } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: "location.north.fill").font(.caption2.weight(.heavy))
                    Text(chinese ? zh("離你最近") : "Closest to you")
                }
                .font(.caption.weight(.heavy))
                .foregroundStyle(tone.accent)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(CardTone.well, in: Capsule())
                Spacer(minLength: 18)
                Text(CatalogCategory.title(item.place.category, chinese: chinese))
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(tone.accent)
                Text(placeName(item))
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .bottom) {
                    Text("\(travelText(item)) · \(RouteText.distance(Int(item.meters), chinese: chinese))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(Theme.onInk)
                        .frame(width: 44, height: 44)
                        .background(Theme.ink, in: Circle())
                }
                .padding(.top, 6)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
            .background {
                ZStack(alignment: .topTrailing) {
                    tone.head
                    Image(systemName: symbol)
                        .font(.system(size: 120, weight: .bold))
                        .foregroundStyle(tone.body.opacity(0.7))
                        .rotationEffect(.degrees(-12))
                        .offset(x: 24, y: -12)
                        .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: HomeShape.card, style: .continuous))
        }
        .buttonStyle(XPress())
        .accessibilityElement(children: .combine)
        .accessibilityHint(chinese ? zh("在地圖上顯示詳情") : "Shows details on the map")
    }

    private func nearbyTile(_ item: NearbyPlace) -> some View {
        let badge = item.walkMinutes > 45 ? nil : (chinese ? zh("\(item.walkMinutes) 分鐘") : "\(item.walkMinutes) min")
        return Button { showOnMap(item) } label: {
            PlaceTile(
                tone: .category(item.place.category),
                symbol: CatalogCategory.symbol(item.place.category),
                title: placeName(item),
                subtitle: "\(CatalogCategory.title(item.place.category, chinese: chinese)) · \(RouteText.distance(Int(item.meters), chinese: chinese))",
                badge: badge
            )
        }
        .buttonStyle(XPress())
        .accessibilityElement(children: .combine)
        .accessibilityHint(chinese ? zh("在地圖上顯示詳情") : "Shows details on the map")
    }

    private func showOnMap(_ item: NearbyPlace) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onShowPlace(item.place, "\(travelText(item)) · \(RouteText.distance(Int(item.meters), chinese: chinese))")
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
