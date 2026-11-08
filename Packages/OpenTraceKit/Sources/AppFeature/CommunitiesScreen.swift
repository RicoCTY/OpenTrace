import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

struct CommunitiesScreen: View {
    var savedRouteIDs: Set<UUID>
    var onOpenPlan: (Itinerary) -> Void
    var onSaveRoute: (Itinerary) -> Void
    var onAsk: (String) -> Void

    @Environment(\.locale) private var locale
    @AppStorage("opentrace.communities.welcomed") private var welcomed = false
    @AppStorage("opentrace.communities.joined") private var joinedRaw = ""
    @State private var tab = 1
    @State private var topic: CommunityTopic?
    private let catalog = PlaceCatalog.shared
    @State private var liked: Set<String> = []
    @State private var welcomeShown = false

    private var chinese: Bool { locale.prefersChinese }

    private var joined: Set<String> {
        Set(joinedRaw.split(separator: ",").map(String.init))
    }

    var body: some View {
        VStack(spacing: 0) {
            XTopTabs(items: chinese ? [zh("主頁"), zh("探索")] : ["Home", "Explore"], selection: $tab)
            if tab == 0 { homeTab } else { exploreTab }
        }
        .xNavigation(chinese ? zh("社群") : "Communities")
        .task {
            if !welcomed { welcomeShown = true }
        }
        .sheet(isPresented: $welcomeShown, onDismiss: { welcomed = true }) {
            welcomeSheet
                .presentationDetents([.height(500)])
                .presentationCornerRadius(32)
                .presentationBackground(Theme.surfaceElevated)
        }
    }

    // MARK: Tabs

    private var homeTab: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if joined.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        XSectionTitle(chinese ? zh("加入社群") : "Join a Community")
                        Text(chinese ? zh("追蹤與你喜好相近的人，查看他們分享的路線。") : "Follow people who explore the way you do and see the routes they share.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(16)
                    ForEach(CommunityContent.groups) { group in
                        groupRow(group)
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(CommunityContent.groups.filter { joined.contains($0.id) }) { group in
                                XChip(group.name(chinese: chinese), symbol: group.topic.symbol, selected: false) {
                                    topic = group.topic
                                    tab = 1
                                }
                            }
                        }
                        .padding(16)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    Hairline()
                    ForEach(CommunityContent.posts.filter { joined.contains($0.topic.rawValue) }) { post in
                        postRow(post)
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }

    private var exploreTab: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        XChip(chinese ? zh("全部") : "All", selected: topic == nil) { topic = nil }
                        ForEach(CommunityTopic.allCases) { item in
                            XChip(item.title(chinese: chinese), symbol: item.symbol, selected: topic == item) {
                                topic = topic == item ? nil : item
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
                Hairline()
                if let topic {
                    groupRow(CommunityContent.group(topic))
                }
                ForEach(CommunityContent.posts.filter { topic == nil || $0.topic == topic }) { post in
                    postRow(post)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Rows

    private func groupRow(_ group: CommunityGroup) -> some View {
        let isMember = joined.contains(group.id)
        return HStack(spacing: 12) {
            Image(systemName: group.topic.symbol)
                .font(.system(size: 20))
                .foregroundStyle(Theme.onBrand)
                .frame(width: 52, height: 52)
                .background(Theme.brandGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name(chinese: chinese))
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                Text(chinese ? zh("\(CommunityContent.compact(group.members)) 位成員") : "\(CommunityContent.compact(group.members)) members")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                Text(group.about(chinese: chinese))
                    .font(.footnote)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if isMember {
                OutlineButton(chinese ? zh("已加入") : "Joined") { toggleJoin(group.id) }
            } else {
                InkButton(chinese ? zh("加入") : "Join", size: .compact, fullWidth: false) { toggleJoin(group.id) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Hairline() }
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
                onLike: {
                    if liked.contains(post.id) { liked.remove(post.id) } else { liked.insert(post.id) }
                },
                onSave: { onSaveRoute(plan) },
                onRemix: {
                    onAsk(chinese
                        ? zh("請幫我改編這條路線「\(plan.title)」：\(RouteText.routeLine(plan, chinese: true))。")
                        : "Remix this route “\(plan.title)”: \(RouteText.routeLine(plan, chinese: false)). ")
                }
            )
        }
    }

    private func toggleJoin(_ id: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        var set = joined
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        joinedRaw = set.sorted().joined(separator: ",")
    }

    private var welcomeSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(chinese ? zh("歡迎來到社群") : "Welcome to Communities")
                .font(.title2.weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
                .padding(.top, 28)
            Text(chinese ? zh("社群是設有管理員的討論區，大家在這裡分享香港路線。") : "Communities are moderated groups where people share their Hong Kong routes.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 20) {
                FeatureIntroRow(
                    symbol: "sparkles",
                    title: chinese ? zh("結識志同道合的人") : "Meet people who walk like you",
                    subtitle: chinese ? zh("遠足、美食、攝影、親子，總有一個適合你。") : "Hiking, food, photo walks or family days out."
                )
                FeatureIntroRow(
                    symbol: "point.topleft.down.to.point.bottomright.curvepath",
                    title: chinese ? zh("分享你的路線") : "Share your routes",
                    subtitle: chinese ? zh("分享的路線會顯示給社群成員和你的追蹤者。") : "Shared routes reach community members and your followers."
                )
                FeatureIntroRow(
                    symbol: "heart",
                    title: chinese ? zh("本地人的建議") : "Tips from locals",
                    subtitle: chinese ? zh("管理員和版主會確保討論實用、友善。") : "Admins and moderators keep conversations helpful."
                )
            }
            .padding(.top, 24)
            Spacer(minLength: 16)
            InkButton(chinese ? zh("看看") : "Check it out") {
                welcomed = true
                welcomeShown = false
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }
}
