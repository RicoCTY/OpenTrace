import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap

enum HomeShape {
    static let card: CGFloat = 26
    static let tile: CGFloat = 22
}

/// Section title with an optional trailing link, used between home cards.
struct HomeSectionHeader: View {
    var title: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text(actionTitle)
                        Image(systemName: "chevron.right").font(.caption.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.brandText)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A home post laid out like an Instagram feed post: name, full-width picture, icon row, caption.
struct RouteCard: View {
    var author: String
    var tint: Color?
    var time: String
    var text: String
    var plan: Itinerary
    var chinese: Bool
    var likes: Int
    var saves: Int
    var liked: Bool
    var saved: Bool
    var following: Bool
    var showsFollow: Bool
    var onOpen: () -> Void
    var onOpenAuthor: () -> Void
    var onLike: () -> Void
    var onSave: () -> Void
    var onFollow: () -> Void

    private var likeCount: Int { likes + (liked ? 1 : 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Button(action: onOpen) {
                map
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(plan.localizedTitle(chinese: chinese)). \(RouteText.routeLine(plan, chinese: chinese))")
            .accessibilityHint(chinese ? zh("在地圖上開啟路線") : "Opens the route on the map")
            actions
            caption
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
        .background(Theme.surface)
        .padding(.horizontal, -16)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: onOpenAuthor) {
                XAvatar(size: 32, initial: author, tint: tint)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(author)
            .accessibilityHint(chinese ? zh("打開個人檔案") : "Opens the profile")
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(author)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if showsFollow {
                        followButton
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var map: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                RouteMapImage(id: plan.id.uuidString, points: RouteText.points(plan), modes: plan.legs.map(\.mode))
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 8) {
                    Label(RouteText.duration(plan.durationMin, chinese: chinese), systemImage: "clock")
                }
                .labelStyle(CompactLabel())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.black.opacity(0.55), in: Capsule())
                .padding(12)
                .allowsHitTesting(false)
            }
            .clipped()
    }

    private var actions: some View {
        HStack(spacing: 4) {
            Button(action: tapLike) {
                HStack(spacing: 2) {
                    actionMark(liked ? "heart.fill" : "heart", active: liked, tint: Theme.danger, token: liked, saved: false)
                    Text(CommunityContent.compact(likeCount))
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(chinese ? zh("讚好") : "Like")
            .accessibilityValue("\(likeCount)")
            Spacer(minLength: 0)
            Button(action: tapSave) {
                actionMark(saved ? "bookmark.fill" : "bookmark", active: saved, tint: Theme.textPrimary, token: saved, saved: true)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(saved ? (chinese ? zh("已加到我的路線") : "Saved to My Routes") : (chinese ? zh("加到我的路線") : "Save to My Routes"))
            .accessibilityValue("\(saves + (saved ? 1 : 0))")
        }
        .padding(.horizontal, 8)
    }

    private func actionMark(_ symbol: String, active: Bool, tint: Color, token: Bool, saved: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 22, weight: .regular))
            .foregroundStyle(active ? tint : Theme.textPrimary)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.bounce, options: .speed(1.5), value: saved ? false : token)
            .scaleEffect(saved && token ? 1.06 : 1)
            .animation(.spring(duration: 0.32, bounce: 0.18), value: token)
            .frame(width: 28, height: 28)
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 4) {
            (Text(author).fontWeight(.semibold) + Text(" \(plan.localizedTitle(chinese: chinese))"))
                .font(.subheadline)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if !text.isEmpty {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !time.isEmpty {
                Text(time)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var followButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onFollow()
        } label: {
            Text(following ? (chinese ? zh("追蹤中") : "Following") : (chinese ? zh("追蹤") : "Follow"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(following ? Theme.textPrimary : Theme.onBrand)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(following ? Theme.fill : Theme.brand, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(following ? (chinese ? zh("追蹤中") : "Following") : (chinese ? zh("追蹤") : "Follow"))
    }

    private func tapLike() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onLike()
    }

    private func tapSave() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onSave()
    }
}

/// Placeholder in the shape of a feed post while the feed loads.
struct RouteCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Skeleton(cornerRadius: 16).frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonLine(width: 120, height: 12)
                    SkeletonLine(width: 70, height: 10)
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { Skeleton(cornerRadius: 0) }
                .clipped()
            VStack(alignment: .leading, spacing: 8) {
                SkeletonLine(width: 160, height: 14)
                SkeletonLine(height: 12)
                SkeletonLine(width: 120, height: 10)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
        }
        .background(Theme.surface)
        .padding(.horizontal, -16)
        .accessibilityHidden(true)
    }
}

/// A RedNote card: a place photo, a short caption, then the author and the like count.
struct NoteTile: View {
    var route: RemoteRoute
    var chinese: Bool
    var onOpen: () -> Void
    var onOpenAuthor: () -> Void
    var onLike: () -> Void

    private var ratio: CGFloat {
        let choices: [CGFloat] = [0.75, 1, 0.82, 1.15]
        return choices[abs(route.id.hashValue) % choices.count]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 8) {
                    Color.clear
                        .aspectRatio(ratio, contentMode: .fit)
                        .overlay { cover }
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text(route.title(chinese: chinese))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(alignment: .center, spacing: 6) {
                Button(action: onOpenAuthor) {
                    XAvatar(size: 18, initial: route.author.displayName, tint: route.author.tint)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(route.author.displayName)
                Text(route.author.displayName)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button(action: onLike) {
                    HStack(spacing: 3) {
                        Image(systemName: route.liked ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(route.liked ? Theme.danger : Theme.textSecondary)
                            .contentTransition(.symbolEffect(.replace))
                            .symbolEffect(.bounce, value: route.liked)
                            .scaleEffect(route.liked ? 1.12 : 1)
                            .animation(.spring(duration: 0.28, bounce: 0.45), value: route.liked)
                        Text(CommunityContent.compact(route.likeCount + (route.liked ? 1 : 0)))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .padding(.vertical, 4)
                    .padding(.leading, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(chinese ? zh("讚好") : "Like")
            }
            .padding(.horizontal, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .clipped()
    }

    @ViewBuilder
    private var cover: some View {
        if let photo = route.cover {
            let stop = route.stops.first
            let name = [stop?.nameEn, stop?.nameZh, route.title].compactMap { $0 }.first { !$0.isEmpty } ?? route.title
            PlacePhoto(
                key: "note-\(route.id.uuidString)",
                name: name,
                latitude: stop?.latitude ?? 0,
                longitude: stop?.longitude ?? 0,
                known: photo,
                exact: true
            )
        } else {
            Theme.fill
        }
    }
}

struct NoteTileSkeleton: View {
    var tall: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Skeleton(cornerRadius: 10).aspectRatio(tall ? 0.75 : 1, contentMode: .fit)
            SkeletonLine(height: 12)
                .padding(.horizontal, 8)
            SkeletonLine(width: 80, height: 12)
                .padding(.horizontal, 8)
            HStack(spacing: 6) {
                Skeleton(cornerRadius: 9).frame(width: 18, height: 18)
                SkeletonLine(width: 60, height: 10)
            }
            .padding(.horizontal, 8)
        }
        .accessibilityHidden(true)
    }
}

/// A post page: a fixed author bar, then the photo, caption, map and route details.
/// Like and save stay pinned at the bottom. The home tab bar is hidden while this is open.
struct NotePostScreen: View {
    var route: RemoteRoute
    var onOpenAuthor: (UUID) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(ContentStore.self) private var content
    @Environment(SessionStore.self) private var session
    @State private var savingRoute = false
    @State private var confirmingDelete = false

    private var chinese: Bool { locale.prefersChinese }
    private var live: RemoteRoute { content.route(id: route.id) ?? route }
    private var plan: Itinerary { live.plan(chinese: chinese) }
    private var isOwnPost: Bool { live.author.id == session.userID || live.ownerID == session.userID }
    private var showsFollow: Bool { !isOwnPost }
    private var hasSavedRoute: Bool { content.hasRouteCopy(of: live, chinese: chinese) }
    private var following: Bool { content.isFollowing(live.author.id) }
    private var totalMeters: Int { plan.legs.reduce(0) { $0 + $1.distanceMeters } }
    private var catalog: [CatalogPlace] { PlaceCatalog.shared }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    photo
                    caption
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                    map
                        .padding(.horizontal, 16)
                        .padding(.top, 16)
                    if !plan.summary.isEmpty || !plan.stops.isEmpty {
                        details
                            .padding(.top, 18)
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            actionBar
        }
        .background(Theme.surface.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .alert(
            Text(chinese ? zh("刪除這條路線？") : "Delete this route?"),
            isPresented: $confirmingDelete
        ) {
            Button(chinese ? zh("取消") : "Cancel", role: .cancel) {}
            Button(chinese ? zh("刪除") : "Delete", role: .destructive) {
                Task {
                    await content.delete(live.id)
                    dismiss()
                }
            }
        } message: {
            Text(chinese
                ? zh("「\(live.title(chinese: true))」將會從我的路線及主頁移除，刪除後無法復原。")
                : "“\(live.title(chinese: false))” will be removed from My routes and Home. This can't be undone.")
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(chinese ? zh("返回") : "Back")
            Button { onOpenAuthor(live.author.id) } label: {
                HStack(spacing: 8) {
                    XAvatar(size: 32, initial: live.author.displayName, tint: live.author.tint)
                    Text(live.author.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(live.author.displayName)
            Spacer(minLength: 8)
            if showsFollow {
                followButton
            } else if isOwnPost {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    confirmingDelete = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(XPress())
                .accessibilityLabel(chinese ? zh("刪除路線") : "Delete route")
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .padding(.vertical, 6)
        .background(Theme.surface)
    }

    private var followButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task { await content.toggleFollow(live.author.id) }
        } label: {
            Text(following ? (chinese ? zh("追蹤中") : "Following") : (chinese ? zh("追蹤") : "Follow"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(following ? Theme.textPrimary : Theme.onBrand)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(following ? Theme.fill : Theme.brand, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var photo: some View {
        Color.clear
            .aspectRatio(0.8, contentMode: .fit)
            .overlay { cover }
            .clipped()
    }

    @ViewBuilder
    private var cover: some View {
        if let photo = live.cover {
            let stop = live.stops.first
            let name = [stop?.nameEn, stop?.nameZh, live.title].compactMap { $0 }.first { !$0.isEmpty } ?? live.title
            PlacePhoto(
                key: "note-\(live.id.uuidString)",
                name: name,
                latitude: stop?.latitude ?? 0,
                longitude: stop?.longitude ?? 0,
                known: photo,
                large: true,
                exact: true
            )
        } else {
            Theme.fill
        }
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(live.title(chinese: chinese))
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if !live.text(chinese: chinese).isEmpty {
                Text(live.text(chinese: chinese))
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(RelativeTime.short(live.publishedAt ?? Date(), chinese: chinese))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var map: some View {
        let points = RouteText.points(plan)
        if !points.isEmpty {
            Color.clear
                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                .overlay {
                    RouteMapView(points: points, modes: plan.legs.map(\.mode), aspect: 4.0 / 3.0)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    /// The same route write-up as the AI suggestion: time, summary, then each stop.
    private var details: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Label(RouteText.duration(plan.durationMin, chinese: chinese), systemImage: "clock")
                if totalMeters > 0 {
                    Label(RouteText.distance(totalMeters, chinese: chinese), systemImage: "figure.walk")
                }
                if !plan.stops.isEmpty {
                    Label(RouteText.stopsCount(plan, chinese: chinese), systemImage: "mappin.and.ellipse")
                }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(Theme.textSecondary)
            .labelStyle(CompactLabel())
            overview
            if !plan.stops.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(chinese ? zh("站點") : "Stops")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    timeline
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private var overview: some View {
        let title = plan.localizedTitle(chinese: chinese)
        let summary = plan.localizedSummary(chinese: chinese)
        let notes = plan.localizedSafetyNotes(chinese: chinese)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(chinese ? zh("路線") : "Route")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                if !plan.stops.isEmpty {
                    Text(RouteText.routeLine(plan, chinese: chinese))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !summary.isEmpty, summary != title {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(RouteText.meta(plan, chinese: chinese))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.brandText)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.fill.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(chinese ? zh("出發前留意") : "Good to know")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                    ForEach(notes, id: \.self) { note in
                        Label(note, systemImage: "exclamationmark.circle")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.warningFill.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var timeline: some View {
        let times = schedule
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(plan.stops.enumerated()), id: \.element.id) { index, stop in
                stopRow(index: index, stop: stop, time: times[index], last: index == plan.stops.count - 1)
            }
        }
    }

    private func stopRow(index: Int, stop: ItineraryStop, time: (Date, Date), last: Bool) -> some View {
        let category = catalog.first { $0.id == stop.id }?.category
        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text("\(index + 1)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(Theme.onBrand)
                    .frame(width: 28, height: 28)
                    .background(Theme.brand, in: Circle())
                if !last {
                    Rectangle()
                        .fill(Theme.brand.opacity(0.25))
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 28)
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 6) {
                    if let category {
                        CategoryLabel(
                            title: CatalogCategory.title(category, chinese: chinese),
                            symbol: CatalogCategory.symbol(category),
                            tint: CatalogCategory.tint(category)
                        )
                    }
                    Text(RouteText.stopName(stop, chinese: chinese))
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(Self.clock.string(from: time.0)) – \(Self.clock.string(from: time.1))")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.textPrimary)
                        let summary = summary(for: stop)
                        if !summary.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(chinese ? zh("簡介") : "Summary")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(summary)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        let suggestion = suggestion(for: stop)
                        if !suggestion.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(chinese ? zh("建議") : "Suggestion")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                Label(suggestion, systemImage: "lightbulb")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.fill.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if index < plan.legs.count {
                    legRow(plan.legs[index])
                }
            }
            .padding(.bottom, last ? 0 : 6)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func legRow(_ leg: ItineraryLeg) -> some View {
        if let options = leg.options, !options.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label(
                    chinese
                        ? zh("約 \(RouteText.distance(leg.distanceMeters, chinese: true))，太遠不宜步行")
                        : "\(RouteText.distance(leg.distanceMeters, chinese: false)), too far to walk",
                    systemImage: "figure.walk.motion.trianglebadge.exclamationmark"
                )
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    HStack(spacing: 12) {
                        Image(systemName: RouteText.modeSymbol(option.mode))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(optionTint(option), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.localizedTitle(chinese: chinese))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(2)
                            Text(option.localizedDetail(chinese: chinese))
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        Text(RouteText.duration(option.minutes, chinese: chinese))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .padding(12)
                    .background(Theme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(index == 0 ? Theme.textPrimary : Theme.separator, lineWidth: index == 0 ? 2 : 1)
                    )
                }
            }
            .padding(.vertical, 10)
        } else {
            let parts = [
                leg.distanceMeters > 0 ? RouteText.distance(leg.distanceMeters, chinese: chinese) : nil,
                leg.minutes > 0 ? RouteText.duration(leg.minutes, chinese: chinese) : nil,
            ].compactMap { $0 }
            let mode = RouteText.modeName(leg.mode, chinese: chinese)
            let instruction = leg.localizedInstruction(chinese: chinese)
            let detail = instruction.isEmpty ? mode : instruction
            HStack(spacing: 6) {
                Image(systemName: RouteText.modeSymbol(leg.mode))
                Text(([detail] + parts).joined(separator: " · "))
                    .lineLimit(2)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.brandText)
            .padding(.vertical, 10)
        }
    }

    private func optionTint(_ option: TransitOption) -> Color {
        if let hex = option.lineColorHex, let value = UInt32(hex, radix: 16) { return Color(hex: value) }
        return option.mode == "bus" ? Color(hex: 0xE2231A) : Theme.ink
    }

    /// The stop's own note, or the place description when the route left it blank.
    private func summary(for stop: ItineraryStop) -> String {
        let why = stop.localizedWhy(chinese: chinese)
        if !why.isEmpty { return why }
        guard let place = catalog.first(where: { $0.id == stop.id }) else { return "" }
        if chinese, !place.blurbZh.isEmpty { return zh(place.blurbZh) }
        return place.blurbEn
    }

    /// The stop's own tip. A route with no written tip still suggests how long to stay.
    private func suggestion(for stop: ItineraryStop) -> String {
        let tip = stop.localizedTip(chinese: chinese)
        if !tip.isEmpty { return tip }
        guard stop.dwellMin > 0 else { return "" }
        return chinese ? zh("大約停留 \(stop.dwellMin) 分鐘。") : "Plan about \(stop.dwellMin) minutes here."
    }

    /// Suggested clock times from the next quarter hour, matching the AI route page.
    private var schedule: [(Date, Date)] {
        var cursor = Self.nextQuarterHour(after: Date())
        var result: [(Date, Date)] = []
        for (index, stop) in plan.stops.enumerated() {
            let leave = cursor.addingTimeInterval(Double(max(stop.dwellMin, 10)) * 60)
            result.append((cursor, leave))
            let travel = index < plan.legs.count ? plan.legs[index].minutes : 0
            cursor = leave.addingTimeInterval(Double(travel) * 60)
        }
        return result
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static func nextQuarterHour(after date: Date) -> Date {
        let calendar = Calendar.current
        let minute = calendar.component(.minute, from: date)
        let add = (15 - minute % 15) % 15
        let rounded = calendar.date(byAdding: .minute, value: add == 0 ? 15 : add, to: date) ?? date
        return calendar.date(bySetting: .second, value: 0, of: rounded) ?? rounded
    }

    private var actionBar: some View {
        HStack(spacing: 20) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Task { await content.toggleLike(live.id) }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: live.liked ? "heart.fill" : "heart")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(live.liked ? Theme.danger : Theme.textPrimary)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: live.liked)
                        .scaleEffect(live.liked ? 1.12 : 1)
                        .animation(.spring(duration: 0.28, bounce: 0.45), value: live.liked)
                    Text(CommunityContent.compact(live.likeCount))
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(chinese ? zh("讚好") : "Like")
            if !isOwnPost {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await content.toggleSave(live.id) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: live.saved ? "bookmark.fill" : "bookmark")
                            .font(.system(size: 18, weight: .regular))
                            .foregroundStyle(live.saved ? Theme.brand : Theme.textPrimary)
                            .contentTransition(.symbolEffect(.replace))
                            .scaleEffect(live.saved ? 1.06 : 1)
                            .animation(.spring(duration: 0.32, bounce: 0.18), value: live.saved)
                        Text(CommunityContent.compact(live.saveCount))
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(live.saved ? (chinese ? zh("取消收藏貼文") : "Unsave post") : (chinese ? zh("收藏貼文") : "Save post"))
            }
            Spacer(minLength: 8)
            if !isOwnPost, !plan.stops.isEmpty {
                saveRouteButton
            }
        }
        .foregroundStyle(Theme.textPrimary)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Theme.surface)
        .overlay(alignment: .top) { Hairline() }
    }

    /// Toggles saving a private copy of this post's route into the user's own "My routes" tab (separate from bookmarking the post).
    private var saveRouteButton: some View {
        let saved = hasSavedRoute
        return Button {
            guard !savingRoute else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            savingRoute = true
            Task {
                defer { savingRoute = false }
                if saved {
                    await content.removeRouteCopy(of: live, chinese: chinese)
                } else if await content.saveRouteCopy(from: live, chinese: chinese) != nil {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            }
        } label: {
            HStack(spacing: 5) {
                if savingRoute {
                    ProgressView()
                        .tint(saved ? Theme.textPrimary : Theme.onBrand)
                        .controlSize(.small)
                } else {
                    Image(systemName: saved ? "checkmark" : "plus")
                        .font(.caption.weight(.bold))
                    Text(saved
                        ? (chinese ? zh("已存到我的路線") : "Saved to routes")
                        : (chinese ? zh("存到我的路線") : "Save route"))
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(saved ? Theme.textPrimary : Theme.onBrand)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(saved ? Theme.fill : Theme.brand, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(XPress())
        .disabled(savingRoute)
        .accessibilityLabel(saved
            ? (chinese ? zh("從我的路線移除") : "Remove from My routes")
            : (chinese ? zh("將這條路線存到我的路線") : "Save this route to My routes"))
    }
}

/// Icon and text with a tight gap, for small stat labels.
struct CompactLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}

extension View {
    /// White home cards lift off the white page with a soft two-layer shadow instead of a grey fill.
    func homeCardShadow() -> some View {
        shadow(color: .black.opacity(0.06), radius: 14, y: 6)
            .shadow(color: .black.opacity(0.04), radius: 1.5, y: 0.5)
    }
}
