import SwiftUI
import UIKit
import WTDesignSystem
import WTCore

struct SavesScreen: View {
    var links: [SavedLink]
    var pending: [PendingLink]
    var notice: String
    var onAdd: (String) -> Void
    var onShowOnMap: (SavedLink) -> Void
    var onPlan: (SavedLink) -> Void
    var onDelete: (SavedLink) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var filter: Filter = .all
    @State private var addSheet = false
    @FocusState private var fieldFocused: Bool

    private var chinese: Bool { locale.prefersChinese }

    private enum Filter: Hashable, CaseIterable {
        case all, food, cafe, places, unpinned

        func title(chinese: Bool) -> String {
            switch self {
            case .all: chinese ? zh("全部") : "All"
            case .food: PlaceKind.food.title(chinese: chinese)
            case .cafe: PlaceKind.cafe.title(chinese: chinese)
            case .places: PlaceKind.attraction.title(chinese: chinese)
            case .unpinned: chinese ? zh("未定位") : "Not pinned"
            }
        }

        func matches(_ link: SavedLink) -> Bool {
            switch self {
            case .all: true
            case .food: link.kind == .food
            case .cafe: link.kind == .cafe
            case .places: link.kind == .attraction || link.kind == .nature || link.kind == .shopping
            case .unpinned: !link.pinned
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            XHeader {
                XIconButton("chevron.left", label: chinese ? zh("返回") : "Back") { dismiss() }
            } center: {
                XHeaderTitle(chinese ? zh("收藏地點") : "Saved places")
            } trailing: {
                XIconButton("plus", label: chinese ? zh("加入連結") : "Add a link") { addSheet = true }
            }
            Hairline()
            if links.isEmpty && pending.isEmpty {
                XWelcome(
                    title: chinese ? zh("收藏在社交媒體\n看到的好去處") : "Save places you\nsee on social",
                    rows: welcomeRows,
                    primaryTitle: chinese ? zh("加入連結") : "Add a link",
                    secondaryTitle: notice.isEmpty ? (chinese ? zh("支援 IG、小紅書、YouTube 等平台") : "Works with IG, RedNote, YouTube and more") : notice,
                    onPrimary: { addSheet = true }
                )
            } else {
                list
            }
        }
        .background(Theme.background)
        .sheet(isPresented: $addSheet) {
            AddLinkSheet(chinese: chinese) { text in
                addSheet = false
                onAdd(text)
            }
            .presentationCornerRadius(32)
            .presentationBackground(Theme.surfaceElevated)
        }
    }

    private var welcomeRows: [XWelcome.Row] {
        [
            XWelcome.Row(
                symbol: "link",
                title: chinese ? zh("貼上任何連結") : "Paste any link",
                subtitle: chinese ? zh("Instagram、小紅書、YouTube、TikTok、OpenRice，或任何網頁。") : "Instagram, RedNote, YouTube, TikTok, OpenRice or any website."
            ),
            XWelcome.Row(
                symbol: "sparkles",
                title: chinese ? zh("AI 為你找出地點") : "AI finds the spot",
                subtitle: chinese ? zh("分析帖文內容，辨認店舖名稱、所在地區及特色。") : "It reads the post and works out the place, the area and what it's known for."
            ),
            XWelcome.Row(
                symbol: "mappin.and.ellipse",
                title: chinese ? zh("標示在你的地圖上") : "Pinned on your map",
                subtitle: chinese ? zh("下次經過時，可在地圖的「收藏」中找回。") : "Find it again under Saved on the Map tab next time you're nearby."
            ),
        ]
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            pasteBar
                .padding(.horizontal, 16)
                .padding(.top, 12)
            if !notice.isEmpty {
                Text(notice)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.danger)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Filter.allCases, id: \.self) { item in
                        XChip(item.title(chinese: chinese), selected: filter == item) { filter = item }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            Hairline()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(pending) { item in
                        PendingLinkRow(item: item)
                    }
                    let shown = links.filter(filter.matches)
                    ForEach(shown) { link in
                        SavedLinkRow(
                            link: link,
                            onOpen: {
                                if link.pinned { onShowOnMap(link) } else { onPlan(link) }
                            },
                            onShowOnMap: { onShowOnMap(link) },
                            onPlan: { onPlan(link) },
                            onDelete: { onDelete(link) }
                        )
                    }
                    if shown.isEmpty && pending.isEmpty {
                        EmptyState(
                            chinese ? zh("此分類尚未有收藏") : "Nothing saved here yet",
                            message: chinese ? zh("試試切換其他分類或加入新連結。") : "Try another tag or add a new link.",
                            symbol: "bookmark"
                        )
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .scrollIndicators(.hidden)
            .shrinksTabBar()
        }
    }

    private var pasteBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "link")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            TextField(chinese ? zh("貼上 IG、小紅書、YouTube 連結") : "Paste an IG, RedNote or YouTube link", text: $draft)
                .font(.body)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .submitLabel(.done)
                .focused($fieldFocused)
                .onSubmit(submit)
            if draft.isEmpty {
                PasteButton(payloadType: String.self) { strings in
                    guard let text = strings.first else { return }
                    Task { @MainActor in onAdd(text) }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .tint(Theme.brand)
                .controlSize(.small)
            } else {
                Button(action: submit) {
                    Image(systemName: "arrow.up")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.onBrand)
                        .frame(width: 30, height: 30)
                        .background(Theme.brand, in: Circle())
                }
                .buttonStyle(XPress())
                .accessibilityLabel(chinese ? zh("儲存") : "Save")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(height: 44)
        .background(Theme.fill, in: Capsule())
    }

    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        fieldFocused = false
        onAdd(text)
    }

}

/// Shown while a pasted link is being read.
struct PendingLinkRow: View {
    var item: PendingLink
    @Environment(\.locale) private var locale
    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.brandSubtle)
                .frame(width: 76, height: 76)
                .overlay(ProgressView())
            VStack(alignment: .leading, spacing: 4) {
                Text(chinese ? zh("AI 正在搜尋資料…") : "AI is looking this up…")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                Text(item.text)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityElement(children: .combine)
    }
}

/// One place saved from a pasted link.
struct SavedLinkRow: View {
    var link: SavedLink
    var onOpen: () -> Void
    var onShowOnMap: () -> Void
    var onPlan: () -> Void
    var onDelete: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    private var chinese: Bool { locale.prefersChinese }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onOpen()
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    thumbnail
                    VStack(alignment: .leading, spacing: 4) {
                        Text(link.placeName)
                            .font(.body.weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(metaLine)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        if !link.summary.isEmpty {
                            Text(link.summary)
                                .font(.footnote)
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        Text(RelativeTime.short(link.savedAt, chinese: chinese))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(XPress())
            .accessibilityLabel("\(link.placeName). \(metaLine)")
            .accessibilityHint(link.pinned ? (chinese ? zh("在地圖上顯示") : "Shows it on the map") : (chinese ? zh("請 AI 協助") : "Asks the AI about it"))

            Menu {
                if link.pinned {
                    Button(action: onShowOnMap) { Label(chinese ? zh("在地圖上查看") : "View on map", systemImage: "map") }
                }
                Button(action: onPlan) { Label(chinese ? zh("規劃前往此處的路線") : "Plan a route here", systemImage: "sparkles") }
                if let url = URL(string: link.url) {
                    Button { openURL(url) } label: {
                        Label(chinese ? zh("打開原帖") : "Open original post", systemImage: "arrow.up.right.square")
                    }
                }
                Divider()
                Button(role: .destructive, action: onDelete) { Label(chinese ? zh("移除") : "Remove", systemImage: "trash") }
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

    private var thumbnail: some View {
        RouteSketch(points: sketchPoints, compact: true)
            .overlay {
                if sketchPoints.isEmpty {
                    Image(systemName: link.kind.symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.brand)
                }
            }
            .frame(width: 76, height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
    }

    private var sketchPoints: [Coordinate] {
        guard let latitude = link.latitude, let longitude = link.longitude else { return [] }
        return [Coordinate(latitude: latitude, longitude: longitude)]
    }

    private var metaLine: String {
        let place = link.pinned ? link.area : (chinese ? zh("未找到地點") : "Place not found")
        return [link.kind.title(chinese: chinese), place, link.platform.name(chinese: chinese)]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

struct AddLinkSheet: View {
    var chinese: Bool
    var onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var sheetHeight: CGFloat = 280
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(chinese ? zh("加入連結") : "Add a link")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                XIconButton("xmark", label: chinese ? zh("關閉") : "Close") { dismiss() }
                    .padding(.trailing, -10)
            }
            .padding(.top, 20)
            .padding(.bottom, 8)
            Hairline()
            Text(chinese ? zh("貼上連結，AI 會找出地點並儲存下來。") : "Paste a link. AI finds the place and saves it.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 14)
            HStack(alignment: .center, spacing: 4) {
                TextField(chinese ? "https://…" : "https://…", text: $text, axis: .vertical)
                    .font(.body)
                    .lineLimit(2...4)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .padding(.leading, 14)
                    .padding(.vertical, 12)
                PasteButton(payloadType: String.self) { strings in
                    guard let first = strings.first else { return }
                    Task { @MainActor in text = first }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .tint(Theme.brand)
                .padding(.trailing, 8)
                .accessibilityLabel(chinese ? zh("貼上") : "Paste")
            }
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.top, 14)
            InkButton(chinese ? zh("儲存") : "Save") {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                onSave(trimmed)
            }
            .padding(.top, 10)
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured in
            let next = min(max(measured, 220), 320)
            guard abs(sheetHeight - next) > 1 else { return }
            sheetHeight = next
        }
        .presentationDetents([.height(sheetHeight)])
        .onAppear { focused = true }
    }
}
