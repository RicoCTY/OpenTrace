import FeatureExplore
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// A profile laid out like Instagram. Your own page can change the icon and name.
/// Another person's page uses the same layout, with Follow instead of Edit profile.
struct ProfileScreen: View {
    /// Set when this page is someone else's profile.
    var personID: UUID? = nil
    var routes: [SavedRoute] = []
    var onOpenPlan: (Itinerary) -> Void
    var onEdit: () -> Void = {}
    var onPlan: () -> Void = {}
    /// Set on the profile tab. The gear stays on the profile until it is tapped.
    var onSettings: (() -> Void)? = nil

    @Environment(\.locale) private var locale
    @Environment(ContentStore.self) private var content
    @AppStorage(LocalProfile.nameKey) private var name = ""
    @AppStorage(LocalProfile.handleKey) private var handle = ""
    @AppStorage(LocalProfile.bioKey) private var bio = ""
    @AppStorage(LocalProfile.showFootprintKey) private var showFootprint = true
    @AppStorage(LocalProfile.avatarTintKey) private var avatarTint = ""
    @AppStorage(LocalProfile.avatarURLKey) private var storedAvatarURL = ""
    @AppStorage(LocalProfile.avatarRevisionKey) private var avatarRevision = 0
    @State private var tab = 0
    @State private var explored: Double?
    @State private var followers = 0
    @State private var following = 0
    @State private var person: UserProfile?
    @State private var personRoutes: [RemoteRoute] = []
    @State private var loadingPerson = false
    @State private var localPhoto: UIImage?

    private var chinese: Bool { locale.prefersChinese }
    private var isSelf: Bool { personID == nil }
    private var shownName: String {
        if isSelf { return LocalProfile.shownName(name, chinese: chinese) }
        let stored = person?.displayName ?? personRoutes.first?.author.displayName ?? ""
        return LocalProfile.shownName(stored, chinese: chinese)
    }
    private var navName: String {
        let raw = isSelf ? LocalProfile.shownHandle(handle) : "@\(person?.handle ?? personRoutes.first?.author.handle ?? "guest")"
        return String(raw.drop(while: { $0 == "@" }))
    }
    private var shownBio: String {
        if isSelf { return bio }
        return person?.bio(chinese: chinese) ?? ""
    }
    private var tintHex: String {
        if isSelf { return avatarTint.isEmpty ? (content.profile?.avatarTint ?? "") : avatarTint }
        return person?.avatarTint ?? personRoutes.first?.author.avatarTint ?? ""
    }
    private var ownPhotoURL: URL? {
        let raw = content.profile?.avatarURL ?? storedAvatarURL
        guard !raw.isEmpty else { return nil }
        return URL(string: raw)
    }
    private var sharedRoutes: [SavedRoute] { routes.filter { $0.sharedAt != nil } }
    private var myRoutes: [SavedRoute] { routes.filter(\.mine) }
    private var theirRoutes: [SavedRoute] {
        personRoutes.map { route in
            SavedRoute(
                id: route.id,
                plan: route.plan(chinese: chinese),
                savedAt: route.publishedAt ?? route.updatedAt ?? Date(),
                sharedAt: route.publishedAt,
                mine: false
            )
        }
    }
    private var shown: [SavedRoute] {
        if !isSelf { return theirRoutes }
        return tab == 0 ? sharedRoutes : myRoutes
    }
    private var followsThem: Bool {
        guard let personID else { return false }
        return content.isFollowing(personID)
    }

    var body: some View {
        VStack(spacing: 0) {
            if onSettings != nil {
                titleBar
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    identity
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                    actionButton
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                    if isSelf {
                        XTopTabs(
                            items: chinese ? [zh("分享路線"), zh("我的路線")] : ["Shared routes", "My routes"],
                            selection: $tab
                        )
                        .padding(.top, 12)
                    }
                    routeGrid
                }
            }
            .shrinksTabBar()
        }
        .background(Theme.surface)
        .task(id: personID) { await load() }
        .onAppear { if isSelf { localPhoto = LocalAvatar.image() } }
        .onChange(of: avatarRevision) { _, _ in if isSelf { localPhoto = LocalAvatar.image() } }
        .navigationTitle(onSettings == nil ? navName : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbarBackground(Theme.surface, for: .navigationBar)
    }

    /// Username centred, settings on the right, as on Instagram's own profile.
    private var titleBar: some View {
        ZStack {
            Text(navName)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 64)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
                Spacer(minLength: 0)
                if let onSettings {
                    GlassCircleButton(
                        symbol: "gearshape",
                        label: chinese ? zh("設定") : "Settings"
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onSettings()
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 52)
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 16) {
                avatar
                HStack(spacing: 0) {
                    stat(followers, chinese ? zh("追蹤者") : "Followers")
                    stat(following, chinese ? zh("追蹤中") : "Following")
                }
            }
            HStack(spacing: 8) {
                Text(shownName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                if isSelf, showFootprint {
                    exploredTag
                }
            }
            if !shownBio.isEmpty {
                Text(shownBio)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var avatar: some View {
        let mark = XAvatar(
            size: 86,
            initial: tintHex.isEmpty ? nil : shownName,
            tint: Color(hexString: tintHex),
            photo: isSelf ? localPhoto : nil,
            photoURL: isSelf ? (localPhoto == nil ? ownPhotoURL : nil) : person?.photoURL
        )
        .accessibilityLabel(shownName)
        if isSelf {
            Button(action: onEdit) {
                mark.overlay(alignment: .bottomTrailing) {
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 22))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Theme.surface, Theme.textPrimary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(chinese ? zh("更改頭像和名稱") : "Change icon and name")
        } else {
            mark
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        if isSelf {
            editButton
        } else {
            followButton
        }
    }

    private var editButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onEdit()
        } label: {
            Text(chinese ? zh("編輯個人檔案") : "Edit profile")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(XPress())
    }

    private var followButton: some View {
        Button {
            guard let personID else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task {
                await content.toggleFollow(personID)
                let counts = await content.followCounts(for: personID)
                followers = counts.followers
                following = counts.following
            }
        } label: {
            Text(followsThem ? (chinese ? zh("追蹤中") : "Following") : (chinese ? zh("追蹤") : "Follow"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(followsThem ? Theme.textPrimary : Theme.onInk)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(followsThem ? Theme.fill : Theme.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(XPress())
    }

    private func stat(_ count: Int, _ label: String) -> some View {
        statColumn(value: CommunityContent.compact(count), label: label)
    }

    @ViewBuilder
    private var exploredTag: some View {
        if let explored {
            let percent = Int((explored * 100).rounded())
            HStack(spacing: 4) {
                Image(systemName: "shoeprints.fill").font(.caption2)
                Text("\(tierName(explored)) · \(percent)%").font(.caption.weight(.bold))
            }
            .foregroundStyle(Theme.brandText)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(chinese ? zh("已探索香港 \(percent)%") : "Explored \(percent) percent of Hong Kong")
        }
    }

    private func tierName(_ fraction: Double) -> String {
        switch AppRemoteConfig.bundled.tierName(for: fraction) {
        case "Legend": chinese ? zh("傳奇") : "Legend"
        case "Local": chinese ? zh("本地通") : "Local"
        case "Explorer": chinese ? zh("探索者") : "Explorer"
        case "Visited": chinese ? zh("起步中") : "Visited"
        default: chinese ? zh("新手") : "New"
        }
    }

    private func statColumn(value: String, label: String) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var routeGrid: some View {
        if !isSelf, loadingPerson, personRoutes.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
        } else if shown.isEmpty {
            emptyState
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 3), spacing: 1) {
                ForEach(shown) { route in
                    routeCell(route)
                }
            }
            .padding(.top, 1)
        }
    }

    private func routeCell(_ route: SavedRoute) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onOpenPlan(route.plan)
        } label: {
            RouteSketch(points: RouteText.points(route.plan), numbered: false, compact: true)
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .bottomLeading) {
                    Text(route.plan.title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.surface.opacity(0.88))
                }
                .clipped()
        }
        .buttonStyle(XPress())
        .accessibilityLabel(route.plan.title)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: tab == 0 || !isSelf ? "square.and.arrow.up" : "point.topleft.down.to.point.bottomright.curvepath")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.textSecondary)
                .accessibilityHidden(true)
            Text(tab == 0 || !isSelf
                ? (chinese ? zh("尚未分享路線") : "No shared routes")
                : (chinese ? zh("尚未有路線") : "No routes yet"))
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
            Text(!isSelf
                ? (chinese ? zh("這個人尚未分享路線。") : "This person hasn't shared a route yet.")
                : (tab == 0
                    ? (chinese ? zh("上傳到社群的路線會顯示在這裡。") : "Routes you upload to the community show up here.")
                    : (chinese ? zh("你規劃的路線會留在這裡。") : "Routes you plan stay here.")))
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            if isSelf, tab == 1 {
                InkButton(chinese ? zh("規劃路線") : "Plan a route", size: .compact, fullWidth: false, action: onPlan)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.vertical, 48)
    }

    private func load() async {
        if let personID {
            loadingPerson = true
            async let profile = content.publicProfile(personID)
            async let counts = content.followCounts(for: personID)
            await content.refreshRoutes(byGuide: personID)
            person = await profile
            personRoutes = content.routes(byGuide: personID)
            let loaded = await counts
            followers = loaded.followers
            following = loaded.following
            loadingPerson = false
            return
        }
        async let fraction = Task.detached(priority: .userInitiated) {
            FootprintSummary.exploredFraction()
        }.value
        async let counts = content.followCounts()
        explored = await fraction
        let loaded = await counts
        followers = loaded.followers
        following = loaded.following
    }
}
