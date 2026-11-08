import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

struct MyRoutesScreen: View {
    var routes: [SavedRoute]
    var onOpenMenu: () -> Void
    var onOpen: (Itinerary) -> Void
    var onToggleShare: (SavedRoute) -> Void
    var onDelete: (SavedRoute) -> Void
    var onNewRoute: () -> Void
    var onExplore: () -> Void

    @Environment(\.locale) private var locale
    @State private var tab = 0
    @State private var pendingDelete: SavedRoute?

    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        VStack(spacing: 0) {
            XHeader {
                AvatarButton(action: onOpenMenu)
            } center: {
                XHeaderTitle(chinese ? zh("我的路線") : "My Routes")
            } trailing: {
                XIconButton("plus", label: chinese ? zh("用 AI 規劃新路線") : "Plan a new route", action: onNewRoute)
            }
            XTopTabs(items: chinese ? [zh("已儲存"), zh("已分享")] : ["Saved", "Shared"], selection: $tab)
            TabView(selection: $tab) {
                list(routes, empty: savedEmpty).tag(0)
                list(routes.filter { $0.sharedAt != nil }, empty: sharedEmpty).tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(Theme.background)
        .alert(
            Text(chinese ? zh("移除路線？") : "Remove route?"),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { route in
            Button(chinese ? zh("取消") : "Cancel", role: .cancel) {}
            Button(chinese ? zh("移除") : "Remove", role: .destructive) { onDelete(route) }
        } message: { route in
            Text(chinese ? zh("「\(route.plan.title)」將從我的路線中移除。") : "“\(route.plan.title)” will be removed from My Routes.")
        }
    }

    @ViewBuilder
    private func list(_ items: [SavedRoute], empty: some View) -> some View {
        if items.isEmpty {
            empty
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { route in
                        row(route)
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func row(_ route: SavedRoute) -> some View {
        let plan = route.plan
        let routeChinese = RouteText.usesChinese(plan, localeChinese: chinese)
        return HStack(alignment: .top, spacing: 12) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onOpen(plan)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    RouteSketch(points: RouteText.points(plan), compact: true)
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(plan.title)
                                .font(.body.weight(.bold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            if route.sharedAt != nil {
                                Image(systemName: "person.2.fill")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.brand)
                                    .accessibilityLabel(chinese ? zh("已分享") : "Shared")
                            }
                        }
                        Text("\(RouteText.stopsCount(plan, chinese: routeChinese)) · \(RouteText.meta(plan, chinese: routeChinese))")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        Text(RouteText.routeLine(plan, chinese: routeChinese))
                            .font(.footnote)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(RelativeTime.short(route.savedAt, chinese: chinese))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(XPress())
            .accessibilityLabel("\(plan.title). \(RouteText.routeLine(plan, chinese: routeChinese))")
            .accessibilityHint(chinese ? zh("在地圖上開啟") : "Opens on the map")

            Menu {
                Button {
                    onOpen(plan)
                } label: {
                    Label(chinese ? zh("在地圖上查看") : "View on map", systemImage: "map")
                }
                Button {
                    onToggleShare(route)
                } label: {
                    Label(route.sharedAt == nil ? (chinese ? zh("分享到社群") : "Share to Communities") : (chinese ? zh("停止分享") : "Stop sharing"),
                          systemImage: route.sharedAt == nil ? "person.2" : "person.2.slash")
                }
                ShareLink(item: RouteText.shareText(plan, chinese: routeChinese)) {
                    Label(chinese ? zh("傳送路線") : "Send route", systemImage: "square.and.arrow.up")
                }
                Divider()
                Button(role: .destructive) {
                    pendingDelete = route
                } label: {
                    Label(chinese ? zh("移除") : "Remove", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(chinese ? zh("更多") : "More")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var savedEmpty: some View {
        emptyState(
            title: chinese ? zh("尚未有路線") : "No routes yet",
            message: chinese
                ? zh("與 AI 規劃的路線，以及你在主頁儲存的社群路線，都會保存在這裡。")
                : "Routes you plan with the AI and community routes you save from Home are kept here.",
            primary: chinese ? zh("用 AI 規劃路線") : "Plan with AI",
            onPrimary: onNewRoute
        )
    }

    private var sharedEmpty: some View {
        emptyState(
            title: chinese ? zh("分享你的第一條路線") : "Share your first route",
            message: chinese
                ? zh("在已儲存的路線點按「⋯」，選擇「分享到社群」，其他人便可跟隨你的路線。")
                : "Tap ⋯ on a saved route and choose Share to Communities so others can walk it too.",
            primary: chinese ? zh("查看社群路線") : "See community routes",
            onPrimary: onExplore
        )
    }

    private func emptyState(title: String, message: String, primary: String, onPrimary: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 28, weight: .heavy))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            InkButton(primary, size: .compact, fullWidth: false, action: onPrimary)
                .padding(.top, 10)
        }
        .padding(.horizontal, 32)
        .padding(.top, 40)
    }
}
