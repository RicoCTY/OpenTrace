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
    var topic: CommunityTopic
    var text: String
    var plan: Itinerary
    var chinese: Bool
    var likes: Int
    var saves: Int
    var liked: Bool
    var saved: Bool
    var onOpen: () -> Void
    var onLike: () -> Void
    var onSave: () -> Void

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
            XAvatar(size: 32, initial: author, tint: tint)
            VStack(alignment: .leading, spacing: 0) {
                Text(author)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(topic.title(chinese: chinese))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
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
            .clipped()
    }

    private var actions: some View {
        HStack(spacing: 0) {
            Button(action: tapLike) {
                HStack(spacing: 6) {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .foregroundStyle(liked ? Theme.danger : Theme.textPrimary)
                    Text(CommunityContent.compact(likeCount))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                }
                .font(.system(size: 23))
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(chinese ? zh("讚好") : "Like")
            .accessibilityValue("\(likeCount)")
            iconButton("bubble.right", label: chinese ? zh("開啟路線") : "Open route", action: onOpen)
            ShareLink(item: RouteText.shareText(plan, chinese: chinese)) {
                Image(systemName: "paperplane")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(chinese ? zh("分享") : "Share")
            Spacer(minLength: 0)
            iconButton(
                saved ? "bookmark.fill" : "bookmark",
                label: saved ? (chinese ? zh("已加到我的路線") : "Saved to My Routes") : (chinese ? zh("加到我的路線") : "Save to My Routes"),
                value: "\(saves + (saved ? 1 : 0))",
                action: onSave
            )
        }
        .padding(.horizontal, 2)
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
            Text(metaLine)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var metaLine: String {
        [RouteText.stopsCount(plan, chinese: chinese), RouteText.duration(plan.durationMin, chinese: chinese), time]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private func tapLike() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onLike()
    }

    private func iconButton(_ symbol: String, label: String, value: String? = nil, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? "")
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
