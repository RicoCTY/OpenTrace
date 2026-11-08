import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

struct GuideProfileScreen: View {
    var guideID: UUID
    var onOpenPlan: (Itinerary) -> Void

    @Environment(\.locale) private var locale
    @Environment(ContentStore.self) private var content
    @State private var loading = true

    private var chinese: Bool { locale.prefersChinese }
    private var guide: GuideProfile? { content.guides.first { $0.id == guideID } }
    private var routes: [RemoteRoute] { content.routes(byGuide: guideID) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                banner
                if let guide {
                    header(guide)
                        .padding(.horizontal, 16)
                }
                Text(chinese ? zh("分享的路線") : "Shared routes")
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
                    .padding(.bottom, 10)
                LazyVStack(spacing: 18) {
                    if routes.isEmpty, loading {
                        RouteCardSkeleton()
                    }
                    ForEach(routes) { route in
                        postCard(route)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Theme.background)
        .refreshable { await reload() }
        .task { await reload() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let guide {
                    ShareLink(item: "\(guide.displayName) (@\(guide.handle ?? "")) · OpenTrace") {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel(chinese ? zh("分享個人檔案") : "Share profile")
                }
            }
        }
    }

    private func reload() async {
        await content.refreshRoutes(byGuide: guideID)
        loading = false
    }

    private var banner: some View {
        let tint = guide?.tint ?? Theme.brand
        return LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .frame(height: 150)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: routes.first?.topic.symbol ?? "figure.walk")
                    .font(.system(size: 110, weight: .bold))
                    .foregroundStyle(.white.opacity(0.18))
                    .offset(x: 16, y: 20)
                    .accessibilityHidden(true)
            }
            .clipped()
    }

    private func header(_ guide: GuideProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom) {
                XAvatar(size: 84, initial: guide.displayName, tint: guide.tint)
                    .overlay(Circle().stroke(Theme.background, lineWidth: 4))
                Spacer()
                Group {
                    if guide.following {
                        OutlineButton(chinese ? zh("追蹤中") : "Following") { toggleFollow() }
                    } else {
                        InkButton(chinese ? zh("追蹤") : "Follow", size: .compact, fullWidth: false) { toggleFollow() }
                    }
                }
                .padding(.bottom, 4)
            }
            .offset(y: -42)
            .padding(.bottom, -42)
            VStack(alignment: .leading, spacing: 2) {
                Text(guide.displayName)
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                if let handle = guide.handle {
                    Text("@\(handle)")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Text(guide.bio(chinese: chinese))
                .font(.body)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                stat(guide.routeCount, chinese ? zh("條路線") : "Routes")
                stat(guide.followerCount, chinese ? zh("位追蹤者") : "Followers")
                stat(guide.likeCount, chinese ? zh("個讚好") : "Likes")
            }
        }
    }

    private func toggleFollow() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task { await content.toggleFollow(guideID) }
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

    private func postCard(_ route: RemoteRoute) -> some View {
        let plan = route.plan(chinese: chinese)
        return RouteCard(
            author: route.author.displayName,
            tint: route.author.tint,
            time: RelativeTime.short(route.publishedAt ?? Date(), chinese: chinese),
            topic: route.topic,
            text: route.text(chinese: chinese),
            plan: plan,
            chinese: chinese,
            likes: route.likeCount,
            saves: route.saveCount,
            liked: route.liked,
            saved: route.saved,
            onOpen: { onOpenPlan(plan) },
            onLike: { Task { await content.toggleLike(route.id) } },
            onSave: { Task { await content.toggleSave(route.id) } }
        )
    }
}
