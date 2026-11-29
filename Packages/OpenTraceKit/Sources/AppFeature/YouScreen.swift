import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// The account tab: who you are, shortcuts to your places and footprint, your uploads, then settings.
struct YouScreen: View {
    var uploads: [SavedRoute]
    var placeCount: Int
    var onOpen: (AppRoute) -> Void
    var onFootprint: () -> Void
    var onOpenPlan: (Itinerary) -> Void
    var onUploadFirst: () -> Void

    @Environment(\.locale) private var locale
    @AppStorage(LocalProfile.nameKey) private var name = ""
    @AppStorage(LocalProfile.handleKey) private var handle = ""
    @AppStorage(AppearanceMode.storageKey) private var appearance = AppearanceMode.system.rawValue

    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                tiles
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                sectionDivider
                uploadsSection
                sectionDivider
                settingsSection
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .shrinksTabBar()
        .background(Theme.surface)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(LocalProfile.shownName(name, chinese: chinese))
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Text(LocalProfile.shownHandle(handle))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
            Button { onOpen(.account) } label: {
                XAvatar(size: 64)
            }
            .buttonStyle(XPress())
            .accessibilityLabel(chinese ? zh("編輯帳戶") : "Edit account")
        }
    }

    private var tiles: some View {
        HStack(spacing: 10) {
            tile(symbol: "bookmark.fill", title: chinese ? zh("收藏地點") : "Saved places", value: "\(placeCount)") { onOpen(.saves) }
            tile(symbol: "shoeprints.fill", title: chinese ? zh("足跡") : "Footprint", value: nil, action: onFootprint)
            tile(symbol: "person.crop.circle", title: chinese ? zh("個人檔案") : "Profile", value: nil) { onOpen(.profile) }
        }
    }

    private func tile(symbol: String, title: String, value: String?, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .frame(height: 24)
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 84)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if let value {
                    Text(value)
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .padding(8)
                }
            }
        }
        .buttonStyle(XPress())
        .accessibilityElement(children: .combine)
    }

    private var sectionDivider: some View {
        Theme.background
            .frame(height: 8)
            .padding(.vertical, 20)
            .accessibilityHidden(true)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(Theme.sheetTitle)
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 20)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var uploadsSection: some View {
        sectionTitle(chinese ? zh("你上傳的路線") : "Your uploads")
        if uploads.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(chinese
                    ? zh("打開一條路線，點按「上傳到社群」，其他人便會在主頁看到。")
                    : "Open a route and tap Upload to community. Other people will see it on Home.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                InkButton(chinese ? zh("用 AI 規劃路線") : "Plan with AI", size: .compact, fullWidth: false, action: onUploadFirst)
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
        } else {
            ForEach(uploads.prefix(3)) { route in
                uploadRow(route)
            }
            if uploads.count > 3 {
                XSettingsRow(chinese ? zh("查看全部 \(uploads.count) 條") : "See all \(uploads.count)", symbol: nil) { onOpen(.profile) }
            }
        }
    }

    private func uploadRow(_ route: SavedRoute) -> some View {
        let routeChinese = RouteText.usesChinese(route.plan, localeChinese: chinese)
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onOpenPlan(route.plan)
        } label: {
            HStack(spacing: 14) {
                RouteSketch(points: RouteText.points(route.plan), compact: true)
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(route.plan.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(RouteText.meta(route.plan, chinese: routeChinese))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                UploadStatusLabel(status: route.upload, chinese: chinese)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
    }

    @ViewBuilder
    private var settingsSection: some View {
        let mode = AppearanceMode(rawValue: appearance) ?? .system
        sectionTitle(chinese ? zh("設定") : "Settings")
        XSettingsRow(chinese ? zh("帳戶") : "Account", symbol: "person", subtitle: chinese ? zh("名稱、帳戶名稱及簡介") : "Name, handle and bio") { onOpen(.account) }
        XSettingsRow(chinese ? zh("外觀") : "Appearance", symbol: "circle.lefthalf.filled", value: mode.title(chinese: chinese)) { onOpen(.appearance) }
        XSettingsRow(chinese ? zh("私隱與安全") : "Privacy and safety", symbol: "checkmark.shield", subtitle: chinese ? zh("足跡、位置及分享") : "Footprint, location and sharing") { onOpen(.privacy) }
        XSettingsRow(chinese ? zh("儲存空間與資料") : "Storage and data", symbol: "externaldrive") { onOpen(.storage) }
        XSettingsRow(chinese ? zh("所有設定") : "All settings", symbol: "gearshape") { onOpen(.settings) }
        XSettingsRow(chinese ? zh("幫助與關於") : "Help and about", symbol: "questionmark.circle") { onOpen(.about) }
    }
}

/// Where an uploaded route stands: live on Home, waiting for review, or private.
struct UploadStatusLabel: View {
    var status: SavedRoute.Upload
    var chinese: Bool

    var body: some View {
        switch status {
        case .live:
            label(chinese ? zh("已分享") : "Shared", symbol: "checkmark.circle.fill", tint: Theme.success)
        case .review:
            label(chinese ? zh("審核中") : "In review", symbol: "clock.fill", tint: Theme.warningText)
        case .none:
            EmptyView()
        }
    }

    private func label(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(tint.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
