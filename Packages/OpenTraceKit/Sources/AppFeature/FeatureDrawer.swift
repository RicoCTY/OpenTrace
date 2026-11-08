import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

enum DrawerItem: Hashable {
    case profile, routes, communities, saves, footprint, ask, settings, help
}

/// X's side menu: who you are at the top, big bold destinations, then settings and help.
struct FeatureDrawer: View {
    var routeCount: Int
    var placeCount: Int
    var onSelect: (DrawerItem) -> Void

    @Environment(\.locale) private var locale
    @AppStorage(LocalProfile.nameKey) private var name = ""
    @AppStorage(LocalProfile.handleKey) private var handle = ""

    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    identity
                    VStack(alignment: .leading, spacing: 4) {
                        bigRow(.profile, symbol: "person", title: chinese ? zh("個人檔案") : "Profile")
                        bigRow(.routes, symbol: "point.topleft.down.to.point.bottomright.curvepath", title: chinese ? zh("我的路線") : "My Routes")
                        bigRow(.communities, symbol: "person.2", title: chinese ? zh("社群") : "Communities")
                        bigRow(.saves, symbol: "bookmark", title: chinese ? zh("收藏") : "Saves")
                        bigRow(.footprint, symbol: "shoeprints.fill", title: chinese ? zh("足跡") : "Footprint")
                    }
                    .padding(.top, 20)
                    Hairline()
                        .padding(.vertical, 16)
                    VStack(alignment: .leading, spacing: 0) {
                        Button { select(.ask) } label: {
                            HStack(spacing: 12) {
                                AppLogoMark(size: 24)
                                Text(chinese ? zh("問 OpenTrace AI") : "Ask OpenTrace AI")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(Theme.textPrimary)
                                NewBadge(chinese ? zh("新") : "New")
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(XPress())
                        smallRow(.settings, symbol: "gearshape", title: chinese ? zh("設定與私隱") : "Settings and privacy")
                        smallRow(.help, symbol: "questionmark.circle", title: chinese ? zh("幫助中心") : "Help Center")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.surface)
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Button { select(.profile) } label: {
                    XAvatar(size: 44)
                }
                .buttonStyle(XPress())
                .accessibilityLabel(chinese ? zh("個人檔案") : "Profile")
                Spacer()
                ShareLink(item: chinese ? zh("一起使用 OpenTrace，用 AI 規劃香港路線") : "Plan Hong Kong routes with AI on OpenTrace") {
                    Image(systemName: "person.badge.plus")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(chinese ? zh("邀請朋友") : "Invite friends")
            }
            Button { select(.profile) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalProfile.shownName(name, chinese: chinese))
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                    Text(LocalProfile.shownHandle(handle))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .buttonStyle(XPress())
            HStack(spacing: 14) {
                stat(routeCount, chinese ? zh("路線") : "Routes")
                stat(placeCount, chinese ? zh("收藏地點") : "Saved places")
            }
        }
    }

    private func stat(_ count: Int, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text("\(count)").font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            Text(label).font(.subheadline).foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func bigRow(_ item: DrawerItem, symbol: String, title: String) -> some View {
        Button { select(item) } label: {
            HStack(spacing: 18) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 28)
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
    }

    private func smallRow(_ item: DrawerItem, symbol: String, title: String) -> some View {
        Button { select(item) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 24)
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
    }

    private func select(_ item: DrawerItem) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onSelect(item)
    }
}
