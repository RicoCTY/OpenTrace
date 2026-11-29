import FeatureExplore
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap

/// A profile laid out like Instagram. Your own page can change the icon and name.
/// Another person's page uses the same layout, with Follow instead of Edit profile.
struct ProfileScreen: View {
    /// Set when this page is someone else's profile.
    var personID: UUID? = nil
    var routes: [SavedRoute] = []
    var onOpenPlan: (Itinerary) -> Void
    /// Opens a shared route the way Home does, as a post.
    var onOpenNote: (UUID) -> Void = { _ in }
    var onOpenAuthor: (UUID) -> Void = { _ in }
    var onEdit: () -> Void = {}
    var onPlan: () -> Void = {}
    /// Set on the profile tab. Settings sits on the top left; saved posts sits on the top right.
    var onSettings: (() -> Void)? = nil
    var onSavedPosts: (() -> Void)? = nil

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
    @State private var loadingPerson = false
    @State private var localPhoto: UIImage?
    @State private var followSheet: FollowListTab?
    @State private var pendingDelete: DeleteTarget?
    /// Slides the handle and settings bar away while the profile scrolls down.
    @State private var barChrome = HomeChrome()

    private struct DeleteTarget: Identifiable {
        var id: UUID
        var title: String
        var shared: Bool
    }

    private let titleBarHeight: CGFloat = 52
    private var showsTitleBar: Bool { onSettings != nil || onSavedPosts != nil }

    private var chinese: Bool { locale.prefersChinese }
    private var isSelf: Bool { personID == nil }
    private var shownName: String {
        if isSelf { return LocalProfile.shownName(name, chinese: chinese) }
        let stored = person?.displayName ?? theirRemote.first?.author.displayName ?? ""
        return LocalProfile.shownName(stored, chinese: chinese)
    }
    private var navName: String {
        let raw = isSelf ? LocalProfile.shownHandle(handle) : "@\(person?.handle ?? theirRemote.first?.author.handle ?? "guest")"
        return String(raw.drop(while: { $0 == "@" }))
    }
    private var shownBio: String {
        if isSelf { return bio }
        return person?.bio(chinese: chinese) ?? ""
    }
    private var tintHex: String {
        if isSelf { return avatarTint.isEmpty ? (content.profile?.avatarTint ?? "") : avatarTint }
        return person?.avatarTint ?? theirRemote.first?.author.avatarTint ?? ""
    }
    private var ownPhotoURL: URL? {
        let raw = content.profile?.avatarURL ?? storedAvatarURL
        guard !raw.isEmpty else { return nil }
        return URL(string: raw)
    }
    private var ownRemote: [RemoteRoute] { content.myRoutes.filter { $0.mine == true } }
    private var theirRemote: [RemoteRoute] {
        guard let personID else { return [] }
        return content.routes(byGuide: personID)
    }
    private var shownRemote: [RemoteRoute] {
        if !isSelf { return theirRemote }
        if tab == 0 { return ownRemote.filter(\.isShared) }
        return ownRemote
    }
    /// Plans still on this device that the server has not confirmed.
    private var pendingPlans: [Itinerary] {
        guard isSelf, tab == 1 else { return [] }
        let known = Set(ownRemote.map(\.id))
        return routes.filter { $0.mine && !known.contains($0.id) }.map(\.plan)
    }
    private var followsThem: Bool {
        guard let personID else { return false }
        return content.isFollowing(personID)
    }
    private var routeCount: Int {
        if isSelf { return ownRemote.count + pendingPlans.count }
        return theirRemote.count
    }

    var body: some View {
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
                } else {
                    Hairline()
                        .padding(.top, 16)
                }
                routeGrid
            }
            .padding(.bottom, 24)
            .offset(y: showsTitleBar ? -barChrome.progress * titleBarHeight : 0)
        }
        .scrollIndicators(.hidden)
        .safeAreaPadding(.top, showsTitleBar ? titleBarHeight : 0)
        .shrinksTabBar()
        .tracksHomeChrome(barChrome, active: showsTitleBar, distance: titleBarHeight)
        .overlay(alignment: .top) {
            if showsTitleBar {
                titleBar
                    .background(Theme.surface)
                    .offset(y: -barChrome.progress * titleBarHeight)
                    .frame(height: titleBarHeight, alignment: .top)
                    .clipped()
                    .allowsHitTesting(barChrome.progress < 0.5)
                    .accessibilityHidden(barChrome.progress >= 1)
            }
        }
        // Keep the status bar solid once the header slides away.
        .overlay(alignment: .top) {
            if showsTitleBar {
                Color.clear
                    .frame(height: 0)
                    .background(Theme.surface.ignoresSafeArea(edges: .top))
                    .allowsHitTesting(false)
            }
        }
        .background(Theme.surface)
        .onChange(of: tab) { _, _ in barChrome.reveal() }
        .task(id: personID) { await load() }
        .onAppear { if isSelf { localPhoto = LocalAvatar.image() } }
        .onChange(of: avatarRevision) { _, _ in if isSelf { localPhoto = LocalAvatar.image() } }
        .sheet(item: $followSheet, onDismiss: {
            Task { await refreshCounts() }
        }) { initial in
            FollowListSheet(
                targetID: personID,
                title: navName,
                initial: initial,
                onOpenAuthor: { id in
                    followSheet = nil
                    onOpenAuthor(id)
                }
            )
            .presentationCornerRadius(32)
            .presentationBackground(Theme.surface)
        }
        .alert(
            Text(chinese ? zh("刪除這條路線？") : "Delete this route?"),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { target in
            Button(chinese ? zh("取消") : "Cancel", role: .cancel) {}
            Button(chinese ? zh("刪除") : "Delete", role: .destructive) {
                Task { await content.delete(target.id) }
            }
        } message: { target in
            if target.shared {
                Text(chinese
                    ? zh("「\(target.title)」將會從我的路線及主頁移除，刪除後無法復原。")
                    : "“\(target.title)” will be removed from My routes and Home. This can't be undone.")
            } else {
                Text(chinese
                    ? zh("「\(target.title)」將會從我的路線中移除，刪除後無法復原。")
                    : "“\(target.title)” will be removed from My routes. This can't be undone.")
            }
        }
        .navigationTitle(showsTitleBar ? "" : navName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbarBackground(Theme.surface, for: .navigationBar)
    }

    /// Settings on the left, username centred, saved posts on the right.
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
                if let onSettings {
                    GlassCircleButton(
                        symbol: "gearshape",
                        label: chinese ? zh("設定") : "Settings"
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onSettings()
                    }
                } else {
                    Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                if let onSavedPosts {
                    GlassCircleButton(
                        symbol: "bookmark",
                        label: chinese ? zh("已收藏貼文") : "Saved posts"
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onSavedPosts()
                    }
                } else {
                    Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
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
                    stat(routeCount, chinese ? zh("路線") : "Routes")
                    stat(followers, chinese ? zh("追蹤者") : "Followers") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        followSheet = .followers
                    }
                    stat(following, chinese ? zh("追蹤中") : "Following") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        followSheet = .following
                    }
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
                .frame(height: 36)
                .background(Theme.fill, in: Capsule())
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
                .foregroundStyle(followsThem ? Theme.textPrimary : Theme.onBrand)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(followsThem ? Theme.fill : Theme.brand, in: Capsule())
        }
        .buttonStyle(XPress())
    }

    @ViewBuilder
    private func stat(_ count: Int, _ label: String, action: (() -> Void)? = nil) -> some View {
        if let action {
            Button(action: action) {
                statColumn(value: CommunityContent.compact(count), label: label)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            statColumn(value: CommunityContent.compact(count), label: label)
        }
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

    private var gridIsEmpty: Bool { shownRemote.isEmpty && pendingPlans.isEmpty }

    @ViewBuilder
    private var routeGrid: some View {
        if !isSelf, loadingPerson, theirRemote.isEmpty {
            noteColumns(placeholders: true)
                .padding(.horizontal, 8)
                .padding(.top, isSelf ? 8 : 14)
        } else if gridIsEmpty {
            emptyState
        } else {
            noteColumns(placeholders: false)
                .padding(.horizontal, 8)
                .padding(.top, isSelf ? 8 : 14)
        }
    }

    private enum ColumnTile: Identifiable {
        case remote(RemoteRoute)
        case plan(Itinerary)
        var id: UUID {
            switch self {
            case .remote(let route): route.id
            case .plan(let plan): plan.id
            }
        }
    }

    private var columnTiles: [ColumnTile] {
        shownRemote.map { .remote($0) } + pendingPlans.map { .plan($0) }
    }

    /// Two columns, the same rhythm as Home's For you.
    private func noteColumns(placeholders: Bool) -> some View {
        let tiles = columnTiles
        let left = tiles.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
        let right = tiles.enumerated().filter { !$0.offset.isMultiple(of: 2) }.map(\.element)
        return HStack(alignment: .top, spacing: 8) {
            column(left, placeholders: placeholders, tall: true)
            column(right, placeholders: placeholders, tall: false)
        }
    }

    private func column(_ tiles: [ColumnTile], placeholders: Bool, tall: Bool) -> some View {
        LazyVStack(spacing: 14) {
            if placeholders {
                ForEach(0..<3, id: \.self) { index in
                    NoteTileSkeleton(tall: tall ? index.isMultiple(of: 2) : !index.isMultiple(of: 2))
                }
            } else {
                ForEach(tiles) { tile in
                    switch tile {
                    case .remote(let route): routeTile(route)
                    case .plan(let plan): planTile(plan)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private func routeTile(_ route: RemoteRoute) -> some View {
        let plan = route.plan(chinese: chinese)
        let title = route.title(chinese: chinese)
        return ProfileRouteTile(
            title: title,
            meta: RouteText.meta(plan, chinese: chinese),
            likes: route.likeCount + (route.liked ? 1 : 0),
            liked: route.liked,
            ratio: Self.tileRatio(route.id),
            cover: route,
            plan: plan,
            onOpen: { open(route) },
            onLike: { Task { await content.toggleLike(route.id) } },
            onDelete: isSelf ? {
                pendingDelete = DeleteTarget(id: route.id, title: title, shared: route.isShared)
            } : nil
        )
    }

    private func planTile(_ plan: Itinerary) -> some View {
        let title = plan.localizedTitle(chinese: chinese)
        return ProfileRouteTile(
            title: title,
            meta: RouteText.meta(plan, chinese: chinese),
            likes: nil,
            liked: false,
            ratio: Self.tileRatio(plan.id),
            cover: nil,
            plan: plan,
            onOpen: {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onOpenPlan(plan)
            },
            onLike: {},
            onDelete: isSelf ? {
                pendingDelete = DeleteTarget(id: plan.id, title: title, shared: false)
            } : nil
        )
    }

    private func open(_ route: RemoteRoute) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if route.isShared || !isSelf {
            onOpenNote(route.id)
        } else {
            onOpenPlan(route.plan(chinese: chinese))
        }
    }

    private static func tileRatio(_ id: UUID) -> CGFloat {
        let choices: [CGFloat] = [0.75, 1, 0.82, 1.15]
        return choices[abs(id.hashValue) % choices.count]
    }

    private var emptyState: some View {
        EmptyState(
            tab == 0 || !isSelf
                ? (chinese ? zh("尚未分享路線") : "No shared routes")
                : (chinese ? zh("尚未有路線") : "No routes yet"),
            message: !isSelf
                ? (chinese ? zh("這個人尚未分享路線。") : "This person hasn't shared a route yet.")
                : (tab == 0
                    ? (chinese ? zh("上傳到社群的路線會顯示在這裡。") : "Routes you upload to the community show up here.")
                    : (chinese ? zh("你規劃的路線會留在這裡。") : "Routes you plan stay here.")),
            symbol: tab == 0 || !isSelf ? "square.and.arrow.up" : "point.topleft.down.to.point.bottomright.curvepath",
            actionTitle: isSelf && tab == 1 ? (chinese ? zh("規劃路線") : "Plan a route") : nil,
            action: isSelf && tab == 1 ? onPlan : nil
        )
    }

    private func refreshCounts() async {
        let loaded = await content.followCounts(for: personID)
        followers = loaded.followers
        following = loaded.following
    }

    private func load() async {
        if let personID {
            loadingPerson = true
            async let profile = content.publicProfile(personID)
            async let counts = content.followCounts(for: personID)
            await content.refreshRoutes(byGuide: personID)
            person = await profile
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

/// A profile route card in the same shape as a Home For you tile: picture, title, then the route facts.
private struct ProfileRouteTile: View {
    var title: String
    var meta: String
    var likes: Int?
    var liked: Bool
    var ratio: CGFloat
    var cover: RemoteRoute?
    var plan: Itinerary
    var onOpen: () -> Void
    var onLike: () -> Void
    var onDelete: (() -> Void)? = nil

    @Environment(\.locale) private var locale
    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .aspectRatio(ratio, contentMode: .fit)
                    .overlay { picture }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }
            .contentShape(Rectangle())
            .onTapGesture { onOpen() }
            .onLongPressGesture(minimumDuration: 0.45) {
                guard let onDelete else { return }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onDelete()
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: chinese ? zh("刪除") : "Delete") { onDelete?() }
            HStack(spacing: 6) {
                Text(meta)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let likes {
                    Button(action: onLike) {
                        HStack(spacing: 3) {
                            Image(systemName: liked ? "heart.fill" : "heart")
                                .font(.system(size: 14, weight: .regular))
                                .foregroundStyle(liked ? Theme.danger : Theme.textSecondary)
                                .contentTransition(.symbolEffect(.replace))
                            Text(CommunityContent.compact(likes))
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .monospacedDigit()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(chinese ? zh("讚好") : "Like")
                }
            }
            .padding(.horizontal, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var picture: some View {
        if let cover, let photo = cover.cover {
            let stop = cover.stops.first
            let name = [stop?.nameEn, stop?.nameZh, title].compactMap { $0 }.first { !$0.isEmpty } ?? title
            PlacePhoto(
                key: "note-\(cover.id.uuidString)",
                name: name,
                latitude: stop?.latitude ?? 0,
                longitude: stop?.longitude ?? 0,
                known: photo,
                exact: true
            )
        } else {
            RouteMapImage(id: plan.id.uuidString, points: RouteText.points(plan), modes: plan.legs.map(\.mode))
        }
    }
}

private enum FollowListTab: Int, Identifiable {
    case followers = 0
    case following = 1
    var id: Int { rawValue }
}

/// Followers and Following list for a profile, laid out like Instagram's follow sheet.
private struct FollowListSheet: View {
    var targetID: UUID?
    var title: String
    var initial: FollowListTab
    var onOpenAuthor: (UUID) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(ContentStore.self) private var content
    @Environment(SessionStore.self) private var session
    @State private var tab: Int
    @State private var followers: [UserProfile] = []
    @State private var following: [UserProfile] = []
    @State private var loading = true

    init(targetID: UUID?, title: String, initial: FollowListTab, onOpenAuthor: @escaping (UUID) -> Void) {
        self.targetID = targetID
        self.title = title
        self.initial = initial
        self.onOpenAuthor = onOpenAuthor
        _tab = State(initialValue: initial.rawValue)
    }

    private var chinese: Bool { locale.prefersChinese }
    private var shown: [UserProfile] { tab == 0 ? followers : following }

    var body: some View {
        VStack(spacing: 0) {
            XHeader {
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
            } center: {
                XHeaderTitle(title)
            } trailing: {
                XIconButton("xmark", label: chinese ? zh("關閉") : "Close", size: 17) {
                    dismiss()
                }
            }
            XTopTabs(
                items: chinese ? [zh("追蹤者"), zh("追蹤中")] : ["Followers", "Following"],
                selection: $tab
            )
            if loading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shown.isEmpty {
                EmptyState(
                    tab == 0
                        ? (chinese ? zh("尚未有追蹤者") : "No followers yet")
                        : (chinese ? zh("尚未追蹤任何人") : "Not following anyone yet"),
                    symbol: "person.2"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(shown, id: \.id) { person in
                            personRow(person)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
            }
        }
        .background(Theme.surface)
        .task { await reload() }
    }

    private func personRow(_ person: UserProfile) -> some View {
        let name = LocalProfile.shownName(person.displayName ?? "", chinese: chinese)
        let handle = LocalProfile.shownHandle(person.handle ?? "")
        let isMe = person.id == session.userID
        let follows = content.isFollowing(person.id)
        return HStack(spacing: 12) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onOpenAuthor(person.id)
            } label: {
                HStack(spacing: 12) {
                    XAvatar(size: 44, photoURL: person.photoURL)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Text(handle)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !isMe {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await content.toggleFollow(person.id) }
                } label: {
                    Text(follows ? (chinese ? zh("追蹤中") : "Following") : (chinese ? zh("追蹤") : "Follow"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(follows ? Theme.textPrimary : Theme.onBrand)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(follows ? Theme.fill : Theme.brand, in: Capsule())
                }
                .buttonStyle(XPress())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func reload() async {
        loading = true
        async let loadedFollowers = content.followProfiles(for: targetID, followers: true)
        async let loadedFollowing = content.followProfiles(for: targetID, followers: false)
        followers = await loadedFollowers
        following = await loadedFollowing
        loading = false
    }
}

/// Posts by other users that the signed-in person bookmarked.
struct SavedPostsScreen: View {
    var onOpenNote: (UUID) -> Void
    var onOpenAuthor: (UUID) -> Void

    @Environment(\.locale) private var locale
    @Environment(ContentStore.self) private var content

    private var chinese: Bool { locale.prefersChinese }
    private var posts: [RemoteRoute] { content.savedPosts }

    var body: some View {
        ScrollView {
            if posts.isEmpty {
                EmptyState(
                    chinese ? zh("尚未收藏貼文") : "No saved posts yet",
                    message: chinese ? zh("收藏其他人的路線貼文後，會顯示在這裡。") : "Bookmark other people's posts and they'll show up here.",
                    symbol: "bookmark"
                )
            } else {
                let left = posts.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
                let right = posts.enumerated().filter { !$0.offset.isMultiple(of: 2) }.map(\.element)
                HStack(alignment: .top, spacing: 8) {
                    LazyVStack(spacing: 14) {
                        ForEach(left) { route in
                            tile(route)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .clipped()
                    LazyVStack(spacing: 14) {
                        ForEach(right) { route in
                            tile(route)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .clipped()
                }
                .padding(.horizontal, 8)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .refreshable { await content.refreshMyRoutes() }
        .task { if posts.isEmpty { await content.refreshMyRoutes() } }
        .shrinksTabBar()
        .navigationTitle(chinese ? zh("已收藏貼文") : "Saved posts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbarBackground(Theme.surface, for: .navigationBar)
        .background(Theme.surface.ignoresSafeArea())
    }

    private func tile(_ route: RemoteRoute) -> some View {
        NoteTile(
            route: route,
            chinese: chinese,
            onOpen: {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onOpenNote(route.id)
            },
            onOpenAuthor: { onOpenAuthor(route.author.id) },
            onLike: { Task { await content.toggleLike(route.id) } }
        )
    }
}
