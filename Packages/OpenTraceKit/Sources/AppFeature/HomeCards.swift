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
            .accessibilityLabel("\(plan.title). \(RouteText.routeLine(plan, chinese: chinese))")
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
                RouteMapImage(id: plan.id.uuidString, points: RouteText.points(plan))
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
            (Text(author).fontWeight(.semibold) + Text(" \(plan.title)"))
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
                .foregroundStyle(following ? Theme.textPrimary : Theme.onInk)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(following ? Theme.fill : Theme.ink, in: Capsule())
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
        if let stop = route.stops.first {
            let name = stop.nameEn.isEmpty ? stop.nameZh : stop.nameEn
            PlacePhoto(key: "note-\(route.id.uuidString)", name: name, latitude: stop.latitude, longitude: stop.longitude)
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

/// A RedNote post without comments: the person and the caption, then the walking map.
struct NotePostScreen: View {
    var route: RemoteRoute
    var onOpenAuthor: (UUID) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(ContentStore.self) private var content
    @Environment(SessionStore.self) private var session

    private var chinese: Bool { locale.prefersChinese }
    private var live: RemoteRoute { content.route(id: route.id) ?? route }
    private var plan: Itinerary { live.plan(chinese: chinese) }
    private var showsFollow: Bool { live.author.id != session.userID && live.ownerID != session.userID }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(chinese ? zh("返回") : "Back")
                    Button { onOpenAuthor(live.author.id) } label: {
                        XAvatar(size: 36, initial: live.author.displayName, tint: live.author.tint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(live.author.displayName)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(live.author.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Text(RelativeTime.short(live.publishedAt ?? Date(), chinese: chinese))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 8)
                    if showsFollow {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            Task { await content.toggleFollow(live.author.id) }
                        } label: {
                            Text(content.isFollowing(live.author.id) ? (chinese ? zh("追蹤中") : "Following") : (chinese ? zh("追蹤") : "Follow"))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(content.isFollowing(live.author.id) ? Theme.textPrimary : Theme.onInk)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .background(content.isFollowing(live.author.id) ? Theme.fill : Theme.ink, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(live.title(chinese: chinese))
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !live.text(chinese: chinese).isEmpty {
                        Text(live.text(chinese: chinese))
                            .font(.body)
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Color.clear
                    .aspectRatio(0.9, contentMode: .fit)
                    .overlay {
                        RouteMapImage(id: plan.id.uuidString, points: RouteText.points(plan))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        Label(RouteText.duration(plan.durationMin, chinese: chinese), systemImage: "clock")
                            .labelStyle(CompactLabel())
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(12)
                    }
                HStack(spacing: 16) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        Task { await content.toggleLike(live.id) }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: live.liked ? "heart.fill" : "heart")
                                .foregroundStyle(live.liked ? Theme.danger : Theme.textPrimary)
                                .contentTransition(.symbolEffect(.replace))
                                .symbolEffect(.bounce, value: live.liked)
                                .scaleEffect(live.liked ? 1.12 : 1)
                                .animation(.spring(duration: 0.28, bounce: 0.45), value: live.liked)
                            Text(CommunityContent.compact(live.likeCount + (live.liked ? 1 : 0)))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                        }
                        .padding(.vertical, 8)
                        .padding(.trailing, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(chinese ? zh("讚好") : "Like")
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        Task { await content.toggleSave(live.id) }
                    } label: {
                        Image(systemName: live.saved ? "bookmark.fill" : "bookmark")
                            .foregroundStyle(Theme.textPrimary)
                            .scaleEffect(live.saved ? 1.06 : 1)
                            .animation(.spring(duration: 0.32, bounce: 0.18), value: live.saved)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(chinese ? zh("收藏") : "Save")
                }
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(Theme.textPrimary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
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
