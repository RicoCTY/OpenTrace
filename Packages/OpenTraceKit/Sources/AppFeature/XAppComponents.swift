import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// Instagram's liquid-glass tab bar: one capsule of glass, five icons, a grey pill behind the
/// selected one. Tapping a tab glides the pill over to it. Dragging along the bar carries the
/// grey pill under the finger; letting go settles it on the nearest tab and opens that page.
/// While a list scrolls down the whole capsule shrinks; it never leaves the screen.
struct XTabBar: View {
    static let height: CGFloat = 62
    /// Gap between the capsule and the screen's bottom edge. The capsule sits over the
    /// home-indicator area, lower than the safe-area line.
    static let bottomGap: CGFloat = 20
    private static let sideMargin: CGFloat = 24
    private static let inset: CGFloat = 6
    private static let compactScale: CGFloat = 0.84

    var selected: AppTab
    /// 0 is the full bar, 1 is the shrunken bar.
    var compact: CGFloat = 0
    var onSelect: (AppTab) -> Void

    /// Finger position once it has started dragging along the bar. The pill centres on it.
    @State private var dragX: CGFloat?
    /// Tab the resting pill sits on. Matches `selected`, but on a tap or drag release it moves
    /// first so the pill starts gliding the moment the finger lifts.
    @State private var restingIndex: Int
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(LocalProfile.nameKey) private var profileName = ""
    @AppStorage(LocalProfile.avatarTintKey) private var avatarTint = ""
    @AppStorage(LocalProfile.avatarURLKey) private var avatarURL = ""
    @AppStorage(LocalProfile.avatarRevisionKey) private var avatarRevision = 0
    @State private var avatarPhoto: UIImage?

    private let tabs = AppTab.allCases
    private var dragging: Bool { dragX != nil }

    init(selected: AppTab, compact: CGFloat = 0, onSelect: @escaping (AppTab) -> Void) {
        self.selected = selected
        self.compact = compact
        self.onSelect = onSelect
        _restingIndex = State(initialValue: AppTab.allCases.firstIndex(of: selected) ?? 0)
    }

    var body: some View {
        GeometryReader { geo in
            let slot = (geo.size.width - Self.inset * 2) / CGFloat(tabs.count)
            let lit = dragX.map { index(at: $0, slot: slot) } ?? restingIndex
            ZStack(alignment: .leading) {
                pill(slot: slot, height: geo.size.height)
                HStack(spacing: 0) {
                    ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                        icon(tab, selected: index == lit)
                            .frame(width: slot, height: geo.size.height)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(tab.title(chinese: locale.prefersChinese))
                            .accessibilityAddTraits(tab == selected ? [.isSelected, .isButton] : .isButton)
                            .accessibilityAction { choose(tab) }
                    }
                }
                .padding(.horizontal, Self.inset)
            }
            .contentShape(Capsule())
            .gesture(press(slot: slot))
            .sensoryFeedback(.selection, trigger: lit)
        }
        .frame(height: Self.height)
        .modifier(TabBarGlass())
        .scaleEffect(1 - (1 - Self.compactScale) * min(1, max(0, compact)), anchor: .bottom)
        .padding(.horizontal, Self.sideMargin)
        .onChange(of: selected) { _, tab in
            let index = tabs.firstIndex(of: tab) ?? 0
            guard index != restingIndex else { return }
            withAnimation(reduceMotion ? nil : Self.settle) { restingIndex = index }
        }
    }

    /// Pill tracking the finger: close behind it, no wobble.
    private static let follow = Animation.interactiveSpring(response: 0.16, dampingFraction: 0.9)
    /// Pill gliding onto a tab after a tap or a drag: eases in and stops, no overshoot.
    static let settle = Animation.smooth(duration: 0.3)

    /// One slot wide and inset by the same gap on every side, so its curve runs parallel to the
    /// bar's. While dragging it centres on the finger and swells slightly.
    private func pill(slot: CGFloat, height: CGFloat) -> some View {
        let width = slot
        let center = dragX.map { clampedCenter($0, slot: slot) } ?? Self.inset + slot * (CGFloat(restingIndex) + 0.5)
        return Capsule()
            .fill(Self.pillFill)
            .frame(width: width, height: height - Self.inset * 2)
            .scaleEffect(dragging ? 1.05 : 1)
            .offset(x: center - width / 2)
            .allowsHitTesting(false)
    }

    private func index(at x: CGFloat, slot: CGFloat) -> Int {
        min(tabs.count - 1, max(0, Int((x - Self.inset) / slot)))
    }

    private func clampedCenter(_ x: CGFloat, slot: CGFloat) -> CGFloat {
        min(Self.inset + slot * (CGFloat(tabs.count) - 0.5), max(Self.inset + slot * 0.5, x))
    }

    private func press(slot: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard dragging || abs(value.translation.width) > 8 else { return }
                withAnimation(reduceMotion ? nil : Self.follow) { dragX = value.location.x }
            }
            .onEnded { value in
                let target = index(at: value.location.x, slot: slot)
                withAnimation(reduceMotion ? nil : Self.settle) {
                    dragX = nil
                    restingIndex = target
                }
                choose(tabs[target])
            }
    }

    private func youAvatar(selected: Bool) -> some View {
        XAvatar(
            size: selected ? 25 : 28,
            photo: avatarPhoto,
            photoURL: avatarPhoto == nil ? URL(string: avatarURL) : nil
        )
        .onAppear { avatarPhoto = LocalAvatar.image() }
        .onChange(of: avatarRevision) { _, _ in avatarPhoto = LocalAvatar.image() }
    }

    private func choose(_ tab: AppTab) {
        onSelect(tab)
    }

    /// Home's light grey, nearly opaque: it reads the same on every page whatever sits behind the glass,
    /// with only a hint of the frosted content coming through.
    private static let pillFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0.24, alpha: 0.92)
            : UIColor(white: 0.925, alpha: 0.92)
    })
    @ViewBuilder
    private func icon(_ tab: AppTab, selected: Bool) -> some View {
        switch tab {
        case .ask:
            AppLogoMark(size: 27, monochrome: !selected)
        case .you:
            // Selected: the photo shrinks inside a thin black ring, as on Instagram.
            youAvatar(selected: selected)
                .padding(selected ? 2.5 : 1)
                .overlay {
                    if selected {
                        Circle().strokeBorder(Theme.textPrimary, lineWidth: 1.5)
                    }
                }
        default:
            Image(systemName: glyph(tab, selected: selected))
                .font(.system(size: 23, weight: selected ? .semibold : .regular))
                .foregroundStyle(Theme.textPrimary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 30, height: 30)
        }
    }

    private func glyph(_ tab: AppTab, selected: Bool) -> String {
        switch tab {
        case .home: selected ? "house.fill" : "house"
        case .map: selected ? "map.fill" : "map"
        case .routes: selected ? "bookmark.fill" : "bookmark"
        case .ask, .you: "circle"
        }
    }
}

private struct TabBarGlass: ViewModifier {
    /// Frosted white on light pages, as on Instagram: whiter than plain glass, but the colours
    /// behind still blur through. Plain dark glass on dark pages.
    private static let tint = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 0, alpha: 0.2)
            : UIColor(white: 1, alpha: 0.6)
    })

    /// Not `.interactive()`: its white press glow sits on top of the grey pill and washes it out.
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(Self.tint), in: Capsule())
        } else {
            content
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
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
        if plan.isBilingual { return localeChinese }
        return containsChinese(plan.title + plan.summary) || localeChinese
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
        "\(plan.localizedTitle(chinese: chinese))\n\(routeLine(plan, chinese: chinese))\n\(meta(plan, chinese: chinese)) · OpenTrace"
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
                Text(plan.localizedTitle(chinese: chinese))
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
