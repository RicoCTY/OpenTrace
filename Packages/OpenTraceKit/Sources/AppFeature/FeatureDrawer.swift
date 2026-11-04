import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

struct FeatureDrawer: View {
    var selected: AppPage
    var recentPlans: [Itinerary]
    var profileName: String
    var onNewPlan: () -> Void
    var onSelect: (AppPage) -> Void
    var onOpenPlan: (Itinerary) -> Void
    var onClose: () -> Void

    @Environment(\.locale) private var locale

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            actions
                .padding(.top, 18)
            currentChat
            recentHeader
            recentList
            profile
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.surface)
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("OpenTrace")
                .font(.title2.bold())
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 8)
            menuButton(label: asksInChinese ? "關閉選單" : "Close menu", action: onClose)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 2) {
            actionRow(symbol: "bubble.left", title: asksInChinese ? "新對話" : "New plan", selected: false, action: onNewPlan)
            actionRow(symbol: "map", title: asksInChinese ? "探索" : "Explore", selected: selected == .explore) { onSelect(.explore) }
            actionRow(symbol: "point.topleft.down.to.point.bottomright.curvepath", title: asksInChinese ? "路線" : "Routes", selected: selected == .routes) { onSelect(.routes) }
        }
        .padding(.horizontal, 12)
    }

    private var currentChat: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(asksInChinese ? "主對話" : "Current")
            actionRow(
                symbol: "text.bubble",
                title: asksInChinese ? "行程對話" : "Plan chat",
                selected: selected == .home,
                action: { onSelect(.home) }
            )
            .padding(.horizontal, 12)
        }
        .padding(.top, 22)
    }

    private var recentHeader: some View {
        sectionTitle(asksInChinese ? "最近" : "Recent")
            .padding(.top, 16)
            .padding(.bottom, 8)
    }

    private var recentList: some View {
        ScrollView {
            if recentPlans.isEmpty {
                Text(asksInChinese ? "你排的行程會出現喺呢度。" : "Plans you make show up here.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 22)
                    .padding(.top, 4)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(recentPlans) { plan in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onOpenPlan(plan)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "bubble.left")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.brand)
                                    .frame(width: 28, height: 28)
                                    .background(Theme.brandSubtle, in: Circle())
                                Text(plan.title)
                                    .font(.body)
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var profile: some View {
        Button {
            onSelect(.account)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "person.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.brand)
                    .frame(width: 36, height: 36)
                    .background(Theme.brandSubtle, in: Circle())
                Text(shownName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shownName)
        .accessibilityHint(asksInChinese ? "打開帳戶" : "Opens account")
    }

    private var shownName: String {
        if asksInChinese, profileName == "Guest" { return "訪客" }
        return profileName
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 22)
            .accessibilityAddTraits(.isHeader)
    }

    private func actionRow(symbol: String, title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 24, height: 24)
                Text(title)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.brandSubtle)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func menuButton(label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "line.3.horizontal")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 40, height: 40)
                .background(Color.primary.opacity(0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

enum AppPage: Hashable {
    case home, explore, routes, account
}
