import FeatureExplore
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

struct ProfileScreen: View {
    var sharedRoutes: [SavedRoute]
    var links: [SavedLink]
    var onOpenPlan: (Itinerary) -> Void
    var onEdit: () -> Void
    var onPlan: () -> Void
    var onShowLink: (SavedLink) -> Void

    @Environment(\.locale) private var locale
    @AppStorage(LocalProfile.nameKey) private var name = ""
    @AppStorage(LocalProfile.handleKey) private var handle = ""
    @AppStorage(LocalProfile.bioKey) private var bio = ""
    @AppStorage(LocalProfile.joinedKey) private var joined: Double = 0
    @AppStorage(LocalProfile.showFootprintKey) private var showFootprint = true
    @State private var tab = 0
    @State private var explored: Double?

    private var chinese: Bool { locale.prefersChinese }
    private var shownName: String { LocalProfile.shownName(name, chinese: chinese) }
    private var shownHandle: String { LocalProfile.shownHandle(handle) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Theme.brandGradient
                    .frame(height: 150)
                    .overlay(alignment: .bottomTrailing) {
                        AppLogoMark(size: 120, monochrome: true, tint: .white.opacity(0.18))
                            .offset(x: 20, y: 24)
                    }
                    .clipped()
                header
                    .padding(.horizontal, 16)
                XTopTabs(items: chinese ? [zh("路線"), zh("地點")] : ["Routes", "Places"], selection: $tab)
                    .padding(.top, 12)
                if tab == 0 { routesTab } else { placesTab }
            }
        }
        .ignoresSafeArea(edges: .top)
        .shrinksTabBar()
        .background(Theme.background)
        .task {
            explored = await Task.detached(priority: .userInitiated) {
                FootprintSummary.exploredFraction()
            }.value
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: profileShareText) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel(chinese ? zh("分享個人檔案") : "Share profile")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            XAvatar(size: 84)
                .overlay(Circle().stroke(Theme.background, lineWidth: 4))
                .offset(y: -42)
                .padding(.bottom, -42)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(shownName)
                        .font(.title2.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                    if showFootprint, let explored {
                        HStack(spacing: 4) {
                            Image(systemName: "shoeprints.fill").font(.caption2)
                            Text("\(tierName(explored)) · \(Int((explored * 100).rounded()))%").font(.caption.weight(.bold))
                        }
                        .foregroundStyle(Theme.brandText)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(chinese ? zh("已探索香港 \(Int((explored * 100).rounded()))%") : "Explored \(Int((explored * 100).rounded())) percent of Hong Kong")
                    }
                }
                Text(shownHandle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            if !bio.isEmpty {
                Text(bio)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 4) {
                Image(systemName: "calendar")
                Text(LocalProfile.joinedLine(joined, chinese: chinese))
            }
            .font(.subheadline)
            .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 16) {
                stat(sharedRoutes.count, chinese ? zh("條分享路線") : "Shared routes")
                stat(links.count, chinese ? zh("個收藏地點") : "Saved places")
            }
            HStack(spacing: 10) {
                ShareLink(item: profileShareText) {
                    Text(chinese ? zh("分享個人檔案") : "Share Profile")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
                }
                OutlineButton(chinese ? zh("編輯個人檔案") : "Edit profile", fullWidth: true, action: onEdit)
            }
            .padding(.top, 4)
        }
    }

    private func tierName(_ fraction: Double) -> String {
        switch AppRemoteConfig.bundled.tierName(for: fraction) {
        case "Legend": chinese ? zh("傳奇") : "Legend"
        case "Local": chinese ? zh("本地通") : "Local"
        case "Explorer": chinese ? zh("探索者") : "Explorer"
        case "Visited": chinese ? zh("起步中") : "Visited"
        default: chinese ? zh("新手") : "New"
        }
    }

    private func stat(_ count: Int, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text("\(count)").font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            Text(label).font(.subheadline).foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var profileShareText: String {
        chinese ? zh("在 OpenTrace 跟隨 \(shownName)（\(shownHandle)）遊覽香港") : "Explore Hong Kong with \(shownName) (\(shownHandle)) on OpenTrace"
    }

    @ViewBuilder
    private var routesTab: some View {
        if sharedRoutes.isEmpty {
            emptyState(
                title: chinese ? zh("上傳你的第一條路線") : "Upload your first route",
                message: chinese ? zh("在「路線」點按「上傳」，路線便會在這裡及主頁顯示。") : "Tap Upload on any route in Routes and it shows up here and on Home.",
                action: chinese ? zh("規劃路線") : "Plan a route",
                perform: onPlan
            )
        } else {
            LazyVStack(spacing: 0) {
                ForEach(sharedRoutes) { route in
                    ownPost(route)
                }
            }
        }
    }

    private func ownPost(_ route: SavedRoute) -> some View {
        let routeChinese = RouteText.usesChinese(route.plan, localeChinese: chinese)
        return HStack(alignment: .top, spacing: 10) {
            XAvatar(size: 40)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(shownName).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                    Text("\(shownHandle) · \(RelativeTime.short(route.sharedAt ?? route.savedAt, chinese: chinese))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                if !route.plan.summary.isEmpty {
                    Text(route.plan.summary)
                        .font(.body)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(4)
                }
                Button { onOpenPlan(route.plan) } label: {
                    RouteAttachment(plan: route.plan, chinese: routeChinese, height: 130)
                }
                .buttonStyle(XPress())
            }
        }
        .padding(16)
        .overlay(alignment: .bottom) { Hairline() }
    }

    @ViewBuilder
    private var placesTab: some View {
        if links.isEmpty {
            emptyState(
                title: chinese ? zh("尚未有收藏地點") : "No saved places yet",
                message: chinese ? zh("在「收藏」貼上 IG、小紅書或 YouTube 連結，AI 會將地點標示在地圖上。") : "Paste an IG, RedNote or YouTube link in Saves and the AI pins it on your map.",
                action: nil,
                perform: {}
            )
        } else {
            LazyVStack(spacing: 0) {
                ForEach(links) { link in
                    Button { onShowLink(link) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: link.kind.symbol)
                                .foregroundStyle(link.kind.tint)
                                .frame(width: 40, height: 40)
                                .background(link.kind.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(link.placeName).font(.body.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                                Text([link.area, link.platform.name(chinese: chinese)].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            if link.pinned {
                                Image(systemName: "mappin.circle.fill").foregroundStyle(Theme.brand)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(XPress())
                    .overlay(alignment: .bottom) { Hairline() }
                }
            }
        }
    }

    private func emptyState(title: String, message: String, action: String?, perform: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 28, weight: .heavy))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let action {
                InkButton(action, size: .compact, fullWidth: false, action: perform)
                    .padding(.top, 8)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 36)
    }
}
