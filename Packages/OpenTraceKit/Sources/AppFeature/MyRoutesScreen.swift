import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

struct MyRoutesScreen: View {
    var routes: [SavedRoute]
    var onOpenMenu: () -> Void
    var onOpen: (Itinerary) -> Void
    var onUpload: (Itinerary, [String]) async -> ContentStore.UploadOutcome
    var onRemoveFromCommunity: (SavedRoute) -> Void
    var onDelete: (SavedRoute) -> Void
    var onNewRoute: () -> Void
    var onExplore: () -> Void
    var showsHeader = true

    @Environment(\.locale) private var locale
    @State private var tab = 0
    @State private var pendingDelete: SavedRoute?
    @State private var uploadRequest: Itinerary?
    @State private var uploadingID: UUID?
    @State private var toast: String?

    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader {
                XHeader {
                    AvatarButton(action: onOpenMenu)
                } center: {
                    XHeaderTitle(chinese ? zh("路線") : "Routes")
                } trailing: {
                    XIconButton("plus", label: chinese ? zh("用 AI 規劃新路線") : "Plan a new route", action: onNewRoute)
                }
            }
            XTopTabs(items: chinese ? [zh("已儲存"), zh("已上傳")] : ["Saved", "Uploaded"], selection: $tab)
            TabView(selection: $tab) {
                list(routes, empty: savedEmpty).tag(0)
                list(routes.filter { $0.sharedAt != nil }, empty: sharedEmpty).tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(Theme.surface)
        .overlay(alignment: .bottom) {
            if let toast {
                UploadToast(text: toast)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.25), value: toast)
        .uploadComposer($uploadRequest, chinese: chinese, onUpload: upload)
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
            .shrinksTabBar()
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

            if route.mine {
                if route.upload == .none {
                    uploadButton(route)
                } else {
                    UploadStatusLabel(status: route.upload, chinese: chinese)
                        .padding(.top, 6)
                }
            }

            Menu {
                Button {
                    onOpen(plan)
                } label: {
                    Label(chinese ? zh("在地圖上查看") : "View on map", systemImage: "map")
                }
                if route.mine {
                    if route.sharedAt == nil {
                        Button {
                            uploadRequest = plan
                        } label: {
                            Label(chinese ? zh("上傳到社群") : "Upload to community", systemImage: "square.and.arrow.up.on.square")
                        }
                    } else {
                        Button {
                            onRemoveFromCommunity(route)
                        } label: {
                            Label(chinese ? zh("從社群移除") : "Remove from community", systemImage: "eye.slash")
                        }
                    }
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

    private func uploadButton(_ route: SavedRoute) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            uploadRequest = route.plan
        } label: {
            ZStack {
                Text(chinese ? zh("上傳") : "Upload")
                    .opacity(uploadingID == route.id ? 0 : 1)
                if uploadingID == route.id {
                    ProgressView().controlSize(.small).tint(Theme.onInk)
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.onInk)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Theme.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(XPress())
        .disabled(uploadingID != nil)
        .padding(.top, 2)
        .accessibilityLabel(chinese ? zh("上傳到社群") : "Upload to community")
    }

    private func upload(_ plan: Itinerary, tags: [String]) {
        uploadingID = plan.id
        Task {
            let outcome = await onUpload(plan, tags)
            uploadingID = nil
            if case .failed = outcome {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            show(outcome.message(chinese: chinese))
        }
    }

    private func show(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if toast == text { toast = nil }
        }
    }

    private var savedEmpty: some View {
        emptyState(
            title: chinese ? zh("尚未有路線") : "No routes yet",
            message: chinese
                ? zh("與 AI 規劃的路線，以及你在主頁儲存的路線，都會保存在這裡。")
                : "Routes you plan with the AI and routes you save from Home are kept here.",
            primary: chinese ? zh("用 AI 規劃路線") : "Plan with AI",
            onPrimary: onNewRoute
        )
    }

    private var sharedEmpty: some View {
        emptyState(
            title: chinese ? zh("上傳你的第一條路線") : "Upload your first route",
            message: chinese
                ? zh("在已儲存的路線點按「上傳」，其他人便會在主頁看到並跟隨你的路線。")
                : "Tap Upload on a saved route and other people will see it on Home and can walk it too.",
            primary: chinese ? zh("在主頁探索路線") : "Explore routes on Home",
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
