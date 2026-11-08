import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// Home card colours: a light grey header band over an off-white body, so cards stand apart from the white page.
/// Only the small icon accent follows the topic or category.
struct CardTone {
    var head = CardTone.headColor
    var body = CardTone.bodyColor
    var accent: Color

    private init(accent: (UInt32, UInt32)) {
        self.accent = Color(uiColor: Theme.uiColor(light: accent.0, dark: accent.1))
    }

    private static let headColor = Color(uiColor: Theme.uiColor(light: 0xF3F3F3, dark: 0x202327))
    private static let bodyColor = Color(uiColor: Theme.uiColor(light: 0xFAFAFA, dark: 0x16181C))
    static let stroke = Color(uiColor: Theme.uiColor(light: 0xEDEDED, dark: 0x2F3336))

    static let green = CardTone(accent: (0x1F8A5B, 0x5FD39A))
    static let yellow = CardTone(accent: (0xA86F00, 0xFFC94D))
    static let blue = CardTone(accent: (0x0B78C2, 0x5DBBF5))
    static let pink = CardTone(accent: (0xC2185B, 0xF57FAD))
    static let purple = CardTone(accent: (0x6A45C2, 0xB39DF5))
    static let orange = CardTone(accent: (0xC25E00, 0xFFA65C))

    static let card = bodyColor
    /// Well for chips and buttons sitting on a card.
    static let well = Color(uiColor: Theme.uiColor(light: 0xFFFFFF, dark: 0x000000))

    static func topic(_ topic: CommunityTopic) -> CardTone {
        switch topic {
        case .hiking: .green
        case .food: .orange
        case .photo: .yellow
        case .family: .pink
        case .rainy: .blue
        case .night: .purple
        case .islands: .blue
        }
    }

    static func category(_ category: String) -> CardTone {
        switch category {
        case "views": .blue
        case "history": .orange
        case "hidden_gems": .purple
        case "photo_spots": .yellow
        case "food_markets": .orange
        case "nature": .green
        case "family", "shopping": .pink
        default: .blue
        }
    }
}

enum HomeShape {
    static let card: CGFloat = 26
    static let tile: CGFloat = 22
    static let inner: CGFloat = 18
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

/// A shared route as a rounded two-tone card: author band on top, route and actions below.
struct RouteCard: View {
    var author: String
    var tint: Color?
    var time: String
    var community: String
    var topic: CommunityTopic
    var text: String
    var plan: Itinerary
    var chinese: Bool
    var likes: Int
    var saves: Int
    var remixes: Int
    var liked: Bool
    var saved: Bool
    var onOpen: () -> Void
    var onLike: () -> Void
    var onSave: () -> Void
    var onRemix: () -> Void

    private var tone: CardTone { .topic(topic) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.title)
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(action: onOpen) { preview }
                    .buttonStyle(XPress())
                    .accessibilityLabel("\(plan.title). \(RouteText.routeLine(plan, chinese: chinese))")
                    .accessibilityHint(chinese ? zh("在地圖上開啟路線") : "Opens the route on the map")
                actions
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tone.body)
        }
        .clipShape(RoundedRectangle(cornerRadius: HomeShape.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HomeShape.card, style: .continuous).stroke(CardTone.stroke, lineWidth: 1))
    }

    private var header: some View {
        HStack(spacing: 10) {
            XAvatar(size: 38, initial: author, tint: tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(author)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("\(community) · \(time)")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                Image(systemName: topic.symbol)
                Text(topic.title(chinese: chinese))
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(tone.accent)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(CardTone.well, in: Capsule())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(tone.head)
    }

    private var preview: some View {
        RouteSketch(points: RouteText.points(plan))
            .frame(height: 150)
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 6) {
                    Image(systemName: "mappin.and.ellipse")
                    Text("\(RouteText.stopsCount(plan, chinese: chinese)) · \(RouteText.meta(plan, chinese: chinese))")
                        .lineLimit(1)
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(10)
            }
            .clipShape(RoundedRectangle(cornerRadius: HomeShape.inner, style: .continuous))
    }

    private var actions: some View {
        HStack(spacing: 8) {
            pill(symbol: liked ? "heart.fill" : "heart", text: CommunityContent.compact(likes + (liked ? 1 : 0)),
                 active: liked, tint: Theme.danger, label: chinese ? zh("讚好") : "Like", perform: onLike)
            pill(symbol: saved ? "bookmark.fill" : "bookmark", text: CommunityContent.compact(saves + (saved ? 1 : 0)),
                 active: saved, tint: Theme.brand,
                 label: saved ? (chinese ? zh("已加到我的路線") : "Saved to My Routes") : (chinese ? zh("加到我的路線") : "Save to My Routes"),
                 perform: onSave)
            pill(symbol: "slider.horizontal.3", text: chinese ? zh("改編") : "Remix", active: false, tint: tone.accent,
                 label: chinese ? zh("複製到我的路線並編輯") : "Copy to My Routes and edit", perform: onRemix)
            Spacer(minLength: 0)
            ShareLink(item: RouteText.shareText(plan, chinese: chinese)) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(CardTone.well, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .accessibilityLabel(chinese ? zh("分享") : "Share")
        }
    }

    private func pill(symbol: String, text: String, active: Bool, tint: Color, label: String, perform: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            perform()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                Text(text).font(.footnote.weight(.bold).monospacedDigit())
            }
            .foregroundStyle(active ? tint : Theme.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(CardTone.well, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(XPress())
        .accessibilityLabel(label)
        .accessibilityValue(text)
    }
}

/// Square card tile: icon bubble top-left, optional badge top-right, title at the bottom.
struct PlaceTile: View {
    var tone: CardTone
    var symbol: String
    var title: String
    var subtitle: String
    var badge: String?
    var height: CGFloat = 156

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tone.accent)
                    .frame(width: 40, height: 40)
                    .background(CardTone.well, in: Circle())
                Spacer(minLength: 4)
                if let badge {
                    Text(badge)
                        .font(.caption2.weight(.heavy).monospacedDigit())
                        .foregroundStyle(tone.accent)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(CardTone.well, in: Capsule())
                }
            }
            Spacer(minLength: 10)
            Text(title)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .background(alignment: .bottomTrailing) {
            ZStack(alignment: .bottomTrailing) {
                tone.body
                Image(systemName: symbol)
                    .font(.system(size: 64, weight: .bold))
                    .foregroundStyle(tone.head.opacity(0.6))
                    .offset(x: 16, y: 16)
                    .accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: HomeShape.tile, style: .continuous).stroke(CardTone.stroke, lineWidth: 1))
    }
}
