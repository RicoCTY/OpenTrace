import CoreLocation
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

struct FeedScreen: View {
    var weatherText: String
    var warning: WeatherWarning?
    var savedRouteIDs: Set<UUID>
    var onOpenMenu: () -> Void
    var onOpenPlan: (Itinerary) -> Void
    var onSaveRoute: (Itinerary) -> Void
    var onAsk: (String) -> Void
    var onCompose: () -> Void
    var onOpenCommunities: () -> Void

    @Environment(\.locale) private var locale
    @State private var tab = 0
    private let catalog = PlaceCatalog.shared
    @State private var liked: Set<String> = []
    @State private var following: Set<String> = []
    @State private var nearby: [NearbyPlace] = []
    @State private var nearbyState = NearbyState.idle
    @State private var locator = OneShotLocation()

    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        VStack(spacing: 0) {
            XHeader {
                AvatarButton(action: onOpenMenu)
            } center: {
                AppLogoMark(size: 28)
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
        .overlay(alignment: .bottomTrailing) {
            XFab(label: chinese ? zh("用 AI 規劃新路線") : "Plan a new route with AI", action: onCompose)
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

    // MARK: For you

    private var forYou: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let warning {
                    warningBanner(warning)
                }
                ForEach(Array(CommunityContent.posts.enumerated()), id: \.element.id) { index, post in
                    postRow(post)
                    if index == 1 { whatsOnModule }
                    if index == 3 { guidesModule }
                }
                Color.clear.frame(height: 88)
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func postRow(_ post: RoutePost) -> some View {
        if let base = CommunityContent.itinerary(for: post, catalog: catalog) {
            let plan = CommunityContent.localized(base, post: post, chinese: chinese)
            let guide = CommunityContent.guide(post.guideID)
            RoutePostRow(
                author: guide.name,
                handle: guide.handle,
                tint: Color(hex: guide.tint),
                verified: guide.verified,
                time: chinese ? zh("\(post.hoursAgo)小時") : "\(post.hoursAgo)h",
                community: CommunityContent.group(post.topic).name(chinese: chinese),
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
                onRemix: { onAsk(remixPrompt(plan)) }
            )
        }
    }

    private func remixPrompt(_ plan: Itinerary) -> String {
        let line = RouteText.routeLine(plan, chinese: chinese)
        return chinese
            ? zh("請幫我改編這條路線「\(plan.title)」：\(line)。")
            : "Remix this route “\(plan.title)”: \(line). "
    }

    private var whatsOnModule: some View {
        VStack(alignment: .leading, spacing: 0) {
            XSectionTitle(chinese ? zh("今日好去處") : "What's on today")
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 4)
            ForEach(CommunityContent.whatsOn.prefix(3)) { item in
                whatsOnRow(item)
            }
            Button {
                withAnimation(.smooth(duration: 0.28)) { tab = 2 }
            } label: {
                Text(chinese ? zh("顯示更多") : "Show more")
                    .font(.subheadline)
                    .foregroundStyle(Theme.brandText)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var guidesModule: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                XSectionTitle(chinese ? zh("值得追蹤的導賞員") : "Guides to follow")
                Button(chinese ? zh("社群") : "Communities", action: onOpenCommunities)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.brandText)
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(CommunityContent.guides) { guide in
                        guideCard(guide)
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func guideCard(_ guide: Guide) -> some View {
        let follows = following.contains(guide.id)
        return VStack(alignment: .leading, spacing: 0) {
            Color(hex: guide.tint).opacity(0.85)
                .frame(height: 54)
                .overlay(Theme.brandGradient.opacity(0.25))
            VStack(alignment: .leading, spacing: 4) {
                XAvatar(size: 56, initial: guide.name, tint: Color(hex: guide.tint))
                    .overlay(Circle().stroke(Theme.surface, lineWidth: 3))
                    .offset(y: -28)
                    .padding(.bottom, -28)
                HStack(spacing: 4) {
                    Text(guide.name).font(.subheadline.weight(.bold)).lineLimit(1)
                    if guide.verified {
                        Image(systemName: "checkmark.seal.fill").font(.caption).foregroundStyle(Theme.brand)
                    }
                }
                .foregroundStyle(Theme.textPrimary)
                Text("@\(guide.handle)").font(.footnote).foregroundStyle(Theme.textSecondary).lineLimit(1)
                Text(guide.bio(chinese: chinese))
                    .font(.footnote)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2, reservesSpace: true)
                    .padding(.top, 2)
                Group {
                    if follows {
                        OutlineButton(chinese ? zh("追蹤中") : "Following", fullWidth: true) { toggle(&following, guide.id) }
                    } else {
                        InkButton(chinese ? zh("追蹤") : "Follow", size: .compact) { toggle(&following, guide.id) }
                    }
                }
                .padding(.top, 6)
            }
            .padding(12)
        }
        .frame(width: 180)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.separator, lineWidth: 1))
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
        .background(Theme.warningFill.opacity(0.14))
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityElement(children: .combine)
    }

    // MARK: What's on

    private var whatsOnList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    XSectionTitle(chinese ? zh("今日") : "Today")
                    Text(todayLine).font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 4)
                ForEach(CommunityContent.whatsOn) { item in
                    whatsOnRow(item)
                }
                Color.clear.frame(height: 88)
            }
        }
        .scrollIndicators(.hidden)
    }

    private var todayLine: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: chinese ? ChineseScript.dateLocaleIdentifier : "en_GB")
        formatter.dateFormat = chinese ? zh("M月d日 EEEE") : "EEE d MMM"
        let date = formatter.string(from: Date())
        return weatherText.isEmpty ? date : "\(date) · \(weatherText)"
    }

    private func whatsOnRow(_ item: WhatsOn) -> some View {
        let place = catalog.first { $0.id == item.placeID }
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onAsk(whatsOnPrompt(item, place: place))
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title(chinese: chinese))
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        Image(systemName: item.topic.symbol).font(.caption)
                        Text("\(item.when(chinese: chinese)) · \(item.topic.title(chinese: chinese))")
                            .font(.footnote)
                            .lineLimit(1)
                    }
                    .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 8)
                Text(chinese ? zh("規劃") : "Plan")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.brandText)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Theme.brandSubtle, in: Capsule())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
        .accessibilityHint(chinese ? zh("請 AI 規劃一條包括此處的路線") : "Asks the AI for a route that includes this")
    }

    private func whatsOnPrompt(_ item: WhatsOn, place: CatalogPlace?) -> String {
        let name = place.map { chinese ? zh($0.nameZh) : $0.nameEn } ?? item.title(chinese: chinese)
        return chinese
            ? zh("我想去\(item.title(chinese: true))（\(name)，\(item.when(chinese: true))），請幫我規劃一條順路的路線。")
            : "I want to catch \(item.title(chinese: false)) at \(name) (\(item.when(chinese: false))). Plan a route around it."
    }

    // MARK: Nearby

    private enum NearbyState: Equatable { case idle, locating, located, fallback }

    private struct NearbyPlace: Identifiable {
        var place: CatalogPlace
        var meters: Double
        var id: String { place.id }
    }

    private var nearbyList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        XSectionTitle(chinese ? zh("你附近") : "Around you")
                        Text(nearbySubtitle)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    if nearbyState == .locating {
                        ProgressView()
                    } else {
                        XIconButton("location", label: chinese ? zh("重新定位") : "Locate again") {
                            Task { await loadNearby() }
                        }
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, 6)
                .padding(.top, 14)
                .padding(.bottom, 6)
                ForEach(nearby) { item in
                    nearbyRow(item)
                }
                Color.clear.frame(height: 88)
            }
        }
        .scrollIndicators(.hidden)
        .task {
            if nearbyState == .idle { await loadNearby() }
        }
    }

    private var nearbySubtitle: String {
        switch nearbyState {
        case .idle, .locating: chinese ? zh("正在尋找你的位置…") : "Finding where you are…"
        case .located: chinese ? zh("按距離排列") : "Sorted by distance"
        case .fallback: chinese ? zh("未能定位，暫時以中環為起點") : "Location is off, so this starts from Central"
        }
    }

    private func nearbyRow(_ item: NearbyPlace) -> some View {
        let name = chinese ? zh(item.place.nameZh) : item.place.nameEn
        let walk = Int((item.meters * 1.3 / 75).rounded())
        let distance = RouteText.distance(Int(item.meters), chinese: chinese)
        let travel = walk > 45
            ? (chinese ? zh("建議乘車") : "Better by MTR")
            : (chinese ? zh("步行 \(max(1, walk)) 分鐘") : "\(max(1, walk)) min walk")
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onAsk(chinese ? zh("我在附近，想從這裡步行到\(name)，沿途有甚麼值得一去的地方？") : "Plan a walk from where I am to \(name), with good stops on the way.")
        } label: {
            HStack(spacing: 12) {
                Image(systemName: CatalogCategory.symbol(item.place.category))
                    .font(.system(size: 18))
                    .foregroundStyle(CatalogCategory.tint(item.place.category))
                    .frame(width: 48, height: 48)
                    .background(CatalogCategory.tint(item.place.category).opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    CategoryLabel(
                        title: CatalogCategory.title(item.place.category, chinese: chinese),
                        symbol: CatalogCategory.symbol(item.place.category),
                        tint: CatalogCategory.tint(item.place.category)
                    )
                    Text(name)
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text("\(distance) · \(travel)")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
        .accessibilityElement(children: .combine)
        .accessibilityHint(chinese ? zh("請 AI 規劃前往路線") : "Asks the AI for a walk there")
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
        nearbyState = usable == nil ? .fallback : .located
    }

    private func toggle(_ set: inout Set<String>, _ id: String) {
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
    }
}
