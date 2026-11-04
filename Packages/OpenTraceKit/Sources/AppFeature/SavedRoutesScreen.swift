import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

struct SavedRoutesScreen: View {
    var routes: [SavedRoute]
    var onOpen: (Itinerary) -> Void

    @Environment(\.locale) private var locale

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(asksInChinese ? "已儲存路線" : "Saved routes")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if routes.isEmpty {
                    Text(asksInChinese ? "聊天做好嘅路線會儲存喺呢度。" : "Routes made in chat are kept here.")
                        .font(.body)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(routes) { route in
                        routeCard(route.plan)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.background)
    }

    private func routeCard(_ plan: Itinerary) -> some View {
        let chinese = HomeScreen.usesChinese(plan, localeChinese: asksInChinese)
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onOpen(plan)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(plan.title)
                        .font(.headline)
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "map")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.brand)
                        .accessibilityHidden(true)
                }
                Text(HomeScreen.meta(plan, chinese: chinese))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                Text(HomeScreen.routeLine(plan, chinese: chinese))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(chinese ? "在地圖查看" : "See on map")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.brandText)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .softShadow()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(plan.title). \(HomeScreen.routeLine(plan, chinese: chinese))")
        .accessibilityHint(chinese ? "在地圖打開這條路線" : "Opens this route on the map")
    }
}
