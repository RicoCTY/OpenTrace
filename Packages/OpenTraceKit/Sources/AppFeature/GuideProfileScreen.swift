import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

struct GuideProfileScreen: View {
    var guideID: String
    var savedRouteIDs: Set<UUID>
    var onOpenPlan: (Itinerary) -> Void
    var onSaveRoute: (Itinerary) -> Void
    var onRemix: (Itinerary) -> Void

    @Environment(\.locale) private var locale
    @AppStorage(FollowedGuides.key) private var followingRaw = ""
    @State private var liked: Set<String> = []
    private let catalog = PlaceCatalog.shared

    private var chinese: Bool { locale.prefersChinese }
    private var guide: Guide { CommunityContent.guide(guideID) }
    private var posts: [RoutePost] { CommunityContent.posts(by: guideID) }
    private var follows: Bool { FollowedGuides.contains(followingRaw, guideID) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                banner
                header
                    .padding(.horizontal, 16)
                Text(chinese ? zh("分享的路線") : "Shared routes")
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
                    .padding(.bottom, 10)
                LazyVStack(spacing: 14) {
                    ForEach(posts) { post in
                        postCard(post)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .fontDesign(.rounded)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: "\(guide.name) (@\(guide.handle)) · OpenTrace") {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel(chinese ? zh("分享個人檔案") : "Share profile")
            }
        }
    }

    private var banner: some View {
        let tint = Color(hex: guide.tint)
        return LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .frame(height: 150)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: posts.first?.topic.symbol ?? "figure.walk")
                    .font(.system(size: 110, weight: .bold))
                    .foregroundStyle(.white.opacity(0.18))
                    .offset(x: 16, y: 20)
                    .accessibilityHidden(true)
            }
            .clipped()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom) {
                XAvatar(size: 84, initial: guide.name, tint: Color(hex: guide.tint))
                    .overlay(Circle().stroke(Theme.background, lineWidth: 4))
                Spacer()
                followButton
            }
            .offset(y: -42)
            .padding(.bottom, -42)
            VStack(alignment: .leading, spacing: 2) {
                Text(guide.name)
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                Text("@\(guide.handle)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            Text(guide.bio(chinese: chinese))
                .font(.body)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                stat(posts.count, chinese ? zh("條路線") : "Routes")
                stat(posts.reduce(0) { $0 + $1.likes }, chinese ? zh("個讚好") : "Likes")
                stat(posts.reduce(0) { $0 + $1.saves }, chinese ? zh("次儲存") : "Saves")
            }
            let topics = posts.map(\.topic).reduce(into: [CommunityTopic]()) { if !$0.contains($1) { $0.append($1) } }
            if !topics.isEmpty {
                HStack(spacing: 8) {
                    ForEach(topics) { topic in
                        HStack(spacing: 4) {
                            Image(systemName: topic.symbol)
                            Text(CommunityContent.group(topic).name(chinese: chinese))
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Theme.fill, in: Capsule())
                    }
                }
            }
        }
    }

    private var followButton: some View {
        Group {
            if follows {
                OutlineButton(chinese ? zh("追蹤中") : "Following", action: toggleFollow)
            } else {
                InkButton(chinese ? zh("追蹤") : "Follow", size: .compact, fullWidth: false, action: toggleFollow)
            }
        }
        .padding(.bottom, 4)
    }

    private func toggleFollow() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        followingRaw = FollowedGuides.toggled(followingRaw, guideID)
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(CommunityContent.compact(value))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func postCard(_ post: RoutePost) -> some View {
        if let base = CommunityContent.itinerary(for: post, catalog: catalog) {
            let plan = CommunityContent.localized(base, post: post, chinese: chinese)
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
                onLike: { if liked.contains(post.id) { liked.remove(post.id) } else { liked.insert(post.id) } },
                onSave: { onSaveRoute(plan) },
                onRemix: { onRemix(plan) }
            )
        }
    }
}
