import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// X's bottom bar: five icons, no labels, filled when selected. The centre slot is the OpenTrace logo.
struct XTabBar: View {
    var selected: AppTab
    var onSelect: (AppTab) -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: 0) {
                ForEach(AppTab.allCases) { tab in
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onSelect(tab)
                    } label: {
                        icon(tab, selected: tab == selected)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.title(chinese: locale.prefersChinese))
                    .accessibilityAddTraits(tab == selected ? [.isSelected, .isButton] : .isButton)
                }
            }
        }
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
    }

    @ViewBuilder
    private func icon(_ tab: AppTab, selected: Bool) -> some View {
        switch tab {
        case .ask:
            AppLogoMark(size: 30, monochrome: !selected)
                .padding(4)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.brandSubtle)
                    }
                }
        default:
            Image(systemName: selected ? symbol(tab) + ".fill" : symbol(tab))
                .font(.system(size: 22, weight: selected ? .semibold : .regular))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 30, height: 30)
        }
    }

    private func symbol(_ tab: AppTab) -> String {
        switch tab {
        case .home: "house"
        case .map: "map"
        case .ask: ""
        case .routes: "point.topleft.down.to.point.bottomright.curvepath"
        case .you: "person"
        }
    }
}

struct AppLogoMark: View {
    var size: CGFloat
    var monochrome = false
    var tint: Color = Theme.textPrimary

    var body: some View {
        Image("AppLogo", bundle: .main)
            .resizable()
            .renderingMode(monochrome ? .template : .original)
            .scaledToFit()
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct AvatarButton: View {
    var size: CGFloat = 32
    var action: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        Button(action: action) {
            XAvatar(size: size)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
        .accessibilityLabel(locale.prefersChinese ? zh("我的") : "You")
        .accessibilityHint(locale.prefersChinese ? zh("帳戶、收藏及設定") : "Account, saved places and settings")
    }
}

enum RouteText {
    static func usesChinese(_ plan: Itinerary, localeChinese: Bool) -> Bool {
        containsChinese(plan.title + plan.summary) || localeChinese
    }

    static func containsChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }

    static func stopName(_ stop: ItineraryStop, chinese: Bool) -> String {
        let preferred = chinese ? zh(stop.nameZh) : stop.nameEn
        if !preferred.isEmpty { return preferred }
        let fallback = chinese ? stop.nameEn : zh(stop.nameZh)
        return fallback.isEmpty ? stop.id : fallback
    }

    static func routeLine(_ plan: Itinerary, chinese: Bool) -> String {
        plan.stops.map { stopName($0, chinese: chinese) }.joined(separator: " → ")
    }

    static func meta(_ plan: Itinerary, chinese: Bool) -> String {
        let time = duration(plan.durationMin, chinese: chinese)
        let modes = plan.legs.map(\.mode).reduce(into: [String]()) { result, mode in
            if !result.contains(mode) { result.append(mode) }
        }
        let modeText = modes.map { modeName($0, chinese: chinese) }.joined(separator: chinese ? "＋" : " + ")
        return modeText.isEmpty ? time : "\(time) · \(modeText)"
    }

    static func stopsCount(_ plan: Itinerary, chinese: Bool) -> String {
        chinese ? zh("\(plan.stops.count) 個站") : "\(plan.stops.count) stops"
    }

    static func duration(_ minutes: Int, chinese: Bool) -> String {
        let hours = minutes / 60
        let remainder = minutes % 60
        if chinese {
            if hours > 0, remainder > 0 { return zh("\(hours)小時\(remainder)分鐘") }
            if hours > 0 { return zh("\(hours)小時") }
            return zh("\(remainder)分鐘")
        }
        if hours > 0, remainder > 0 { return "\(hours)h \(remainder)m" }
        if hours > 0 { return "\(hours)h" }
        return "\(remainder) min"
    }

    static func distance(_ meters: Int, chinese: Bool) -> String {
        if meters >= 1_000 {
            return String(format: "%.1f km", Double(meters) / 1_000)
        }
        return "\(meters) m"
    }

    static func modeName(_ mode: String, chinese: Bool) -> String {
        switch mode {
        case "mtr": chinese ? zh("港鐵") : "MTR"
        case "bus": chinese ? zh("巴士") : "Bus"
        default: chinese ? zh("步行") : "Walk"
        }
    }

    static func modeSymbol(_ mode: String) -> String {
        switch mode {
        case "mtr": "tram.fill"
        case "bus": "bus"
        default: "figure.walk"
        }
    }

    static func points(_ plan: Itinerary) -> [Coordinate] {
        plan.stops.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude) }
    }

    static func shareText(_ plan: Itinerary, chinese: Bool) -> String {
        "\(plan.title)\n\(routeLine(plan, chinese: chinese))\n\(meta(plan, chinese: chinese)) · OpenTrace"
    }
}

/// The route preview card that sits inside a post, like a link card on X.
struct RouteAttachment: View {
    var plan: Itinerary
    var chinese: Bool
    var height: CGFloat = 148

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RouteSketch(points: RouteText.points(plan))
                .frame(height: height)
            Hairline()
            VStack(alignment: .leading, spacing: 3) {
                Text(plan.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("\(RouteText.stopsCount(plan, chinese: chinese)) · \(RouteText.meta(plan, chinese: chinese))")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.separator, lineWidth: 1))
    }
}

/// Coloured category label used on place rows, as in the itinerary reference.
struct CategoryLabel: View {
    var title: String
    var symbol: String
    var tint: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.caption2.weight(.semibold))
            Text(title).font(.caption.weight(.semibold))
        }
        .foregroundStyle(tint)
    }
}

enum CatalogCategory {
    static func title(_ category: String, chinese: Bool) -> String {
        switch category {
        case "views": chinese ? zh("景觀") : "Views"
        case "history": chinese ? zh("歷史") : "History"
        case "hidden_gems": chinese ? zh("秘境") : "Hidden gem"
        case "photo_spots": chinese ? zh("打卡") : "Photo spot"
        case "food_markets": chinese ? zh("美食市集") : "Food & markets"
        case "nature": chinese ? zh("大自然") : "Nature"
        case "family": chinese ? zh("親子") : "Family"
        case "shopping": chinese ? zh("購物") : "Shopping"
        case "restaurant": chinese ? zh("餐廳") : "Restaurants"
        default: chinese ? zh("地方") : "Place"
        }
    }

    static func symbol(_ category: String) -> String {
        switch category {
        case "views": "binoculars"
        case "history": "building.columns"
        case "hidden_gems": "sparkles"
        case "photo_spots": "camera"
        case "food_markets": "fork.knife"
        case "nature": "leaf"
        case "family": "figure.2.and.child.holdinghands"
        case "shopping": "bag"
        case "restaurant": "fork.knife"
        default: "mappin"
        }
    }

    static func tint(_ category: String) -> Color {
        switch category {
        case "views": Color(hex: 0x1D9BF0)
        case "history": Color(hex: 0x8D6E63)
        case "hidden_gems": Color(hex: 0x7E57C2)
        case "photo_spots": Color(hex: 0x4CAF50)
        case "food_markets": Color(hex: 0xE8830C)
        case "nature": Color(hex: 0x2E9D6A)
        case "family": Color(hex: 0xD62976)
        case "shopping": Color(hex: 0xC2185B)
        case "restaurant": Color(hex: 0xE8830C)
        default: Theme.textSecondary
        }
    }
}
