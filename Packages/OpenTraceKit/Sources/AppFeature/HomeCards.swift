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

/// A shared route: who posted it, a real map of the route, a short note and plain actions.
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

    private let shape = RoundedRectangle(cornerRadius: HomeShape.card, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 12)
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 0) {
                    map
                    VStack(alignment: .leading, spacing: 4) {
                        Text(plan.title)
                            .font(.headline)
                            .foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(text)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(XPress())
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(plan.title). \(RouteText.routeLine(plan, chinese: chinese))")
            .accessibilityHint(chinese ? zh("在地圖上開啟路線") : "Opens the route on the map")
            actions
                .padding(.horizontal, 6)
                .padding(.top, 4)
                .padding(.bottom, 4)
        }
        .background(Theme.surfaceElevated, in: shape)
        .homeCardShadow()
    }

    private var header: some View {
        HStack(spacing: 10) {
            XAvatar(size: 38, initial: author, tint: tint)
            VStack(alignment: .leading, spacing: 1) {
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
            Text(time)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var map: some View {
        RouteMapImage(id: plan.id.uuidString, points: RouteText.points(plan))
            .frame(height: 188)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 10) {
                    Label(RouteText.stopsCount(plan, chinese: chinese), systemImage: "mappin.and.ellipse")
                    Label(RouteText.duration(plan.durationMin, chinese: chinese), systemImage: "clock")
                }
                .labelStyle(CompactLabel())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(.black.opacity(0.55), in: Capsule())
                .padding(10)
            }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            action(symbol: liked ? "heart.fill" : "heart", count: likes + (liked ? 1 : 0), active: liked, tint: Theme.danger,
                   label: chinese ? zh("讚好") : "Like", perform: onLike)
            action(symbol: saved ? "bookmark.fill" : "bookmark", count: saves + (saved ? 1 : 0), active: saved, tint: Theme.brand,
                   label: saved ? (chinese ? zh("已加到我的路線") : "Saved to My Routes") : (chinese ? zh("加到我的路線") : "Save to My Routes"),
                   perform: onSave)
            Spacer(minLength: 0)
            ShareLink(item: RouteText.shareText(plan, chinese: chinese)) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(chinese ? zh("分享") : "Share")
        }
    }

    private func action(symbol: String, count: Int, active: Bool, tint: Color, label: String, perform: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            perform()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 17))
                Text(CommunityContent.compact(count)).font(.footnote.monospacedDigit())
            }
            .foregroundStyle(active ? tint : Theme.textSecondary)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue("\(count)")
    }
}

/// Placeholder in the shape of a route card while the feed loads.
struct RouteCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Skeleton(cornerRadius: 19).frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonLine(width: 120, height: 12)
                    SkeletonLine(width: 70, height: 10)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)
            Skeleton(cornerRadius: 0).frame(height: 188)
            VStack(alignment: .leading, spacing: 8) {
                SkeletonLine(width: 200, height: 16)
                SkeletonLine(height: 12)
                SkeletonLine(width: 240, height: 12)
            }
            .padding(16)
        }
        .background(Theme.surfaceElevated, in: RoundedRectangle(cornerRadius: HomeShape.card, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: HomeShape.card, style: .continuous))
        .homeCardShadow()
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
