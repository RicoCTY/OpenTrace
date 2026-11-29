import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap

/// Saved places: links from Instagram, RedNote and elsewhere, looked up and kept here.
struct MyRoutesScreen: View {
    var links: [SavedLink]
    var pendingLinks: [PendingLink]
    var linkNotice: String
    var onAddLink: (String) -> Void
    var onShowLink: (SavedLink) -> Void
    var onDeleteLink: (SavedLink) -> Void
    @Binding var pasteSheet: Bool

    @Environment(\.locale) private var locale
    @State private var query = ""
    @State private var selectedKind: PlaceKind?
    @State private var pendingDelete: SavedLink?

    private var chinese: Bool { locale.prefersChinese }
    private var isEmpty: Bool { pendingLinks.isEmpty && links.isEmpty }

    private var shown: [SavedLink] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return links.filter { link in
            if let selectedKind, link.kind != selectedKind { return false }
            if !term.isEmpty, !matches(link, term) { return false }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            XHeader {
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
            } center: {
                XHeaderTitle(chinese ? zh("收藏地點") : "Saved places")
            } trailing: {
                GlassCircleButton(symbol: "plus", label: chinese ? zh("加入連結") : "Add a link") { pasteSheet = true }
            }
            searchBar
            tagBar
            if !linkNotice.isEmpty {
                Text(linkNotice)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            if isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    LazyVStack(spacing: 28) {
                        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, selectedKind == nil {
                            ForEach(pendingLinks) { item in
                                pendingCard(item)
                            }
                        }
                        ForEach(shown) { link in
                            placeCard(link)
                        }
                        if shown.isEmpty {
                            Text(chinese ? zh("找不到符合的收藏地點。") : "No saved places match that.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 12)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollIndicators(.hidden)
                .shrinksTabBar()
            }
        }
        .task(id: links.map(\.id)) {
            PlacePhoto.prefetch(links.compactMap { link in
                guard let latitude = link.latitude, let longitude = link.longitude else { return nil }
                return (key: link.id.uuidString, name: link.placeName, latitude: latitude, longitude: longitude, known: nil)
            })
        }
        .background(Theme.surface)
        .sheet(isPresented: $pasteSheet) {
            AddLinkSheet(chinese: chinese) { text in
                pasteSheet = false
                onAddLink(text)
            }
            .presentationCornerRadius(32)
            .presentationBackground(Theme.surfaceElevated)
        }
        .alert(
            Text(chinese ? zh("移除這個地點？") : "Remove this place?"),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { link in
            Button(chinese ? zh("取消") : "Cancel", role: .cancel) {}
            Button(chinese ? zh("移除") : "Remove", role: .destructive) { onDeleteLink(link) }
        } message: { link in
            Text(chinese
                ? zh("「\(link.placeName)」將從收藏地點中移除。")
                : "“\(link.placeName)” will be removed from Saved places.")
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            TextField(chinese ? zh("搜尋名稱、地點、來源或標籤") : "Search name, place, source or tag", text: $query)
                .font(.body)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(chinese ? zh("清除") : "Clear")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(Theme.fill, in: Capsule())
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private var tagBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                XChip(chinese ? zh("全部") : "All", selected: selectedKind == nil) {
                    selectKind(nil)
                }
                ForEach(PlaceKind.allCases, id: \.self) { kind in
                    XChip(kind.title(chinese: chinese), symbol: kind.symbol, selected: selectedKind == kind) {
                        selectKind(selectedKind == kind ? nil : kind)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .padding(.bottom, 12)
    }

    private func selectKind(_ kind: PlaceKind?) {
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.smooth(duration: 0.2)) { selectedKind = kind }
    }

    private func pendingCard(_ item: PendingLink) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView()
            Text(chinese ? zh("AI 正在搜尋資料…") : "AI is looking this up…")
                .font(.body.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.text)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func placeCard(_ link: SavedLink) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let latitude = link.latitude, let longitude = link.longitude {
                PlacePhoto(key: link.id.uuidString, name: link.placeName, latitude: latitude, longitude: longitude)
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(link.placeName)
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                tag(link.kind)
                Label(placeLine(link), systemImage: link.pinned ? "mappin" : "mappin.slash")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Image(systemName: link.platform.symbol)
                    Text(link.platform.name(chinese: chinese))
                    Spacer(minLength: 8)
                    Text(RelativeTime.short(link.savedAt, chinese: chinese))
                }
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onShowLink(link)
        }
        .onLongPressGesture(minimumDuration: 0.45) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            pendingDelete = link
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cardLabel(link))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(chinese ? zh("點按在地圖上開啟，長按可以移除") : "Opens it on the map. Long press to remove")
        .accessibilityAction(named: chinese ? zh("移除") : "Remove") { pendingDelete = link }
    }

    private func tag(_ kind: PlaceKind) -> some View {
        Text(kind.title(chinese: chinese))
            .font(.caption.weight(.semibold))
            .foregroundStyle(kind.tint)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(kind.tint.opacity(0.14), in: Capsule())
            .accessibilityLabel(chinese ? zh("標籤 \(kind.title(chinese: true))") : "Tag \(kind.title(chinese: false))")
    }

    private func placeLine(_ link: SavedLink) -> String {
        if link.pinned, !link.area.isEmpty { return link.area }
        return chinese ? zh("未找到地點") : "Place not found"
    }

    private func cardLabel(_ link: SavedLink) -> String {
        [
            link.placeName,
            placeLine(link),
            link.platform.name(chinese: chinese),
            link.kind.title(chinese: chinese),
            RelativeTime.short(link.savedAt, chinese: chinese)
        ].joined(separator: ", ")
    }

    private func matches(_ link: SavedLink, _ term: String) -> Bool {
        let fields = [
            link.placeName,
            link.area,
            link.summary,
            link.postTitle,
            link.kind.title(chinese: true),
            link.kind.title(chinese: false),
            link.platform.name(chinese: true),
            link.platform.name(chinese: false)
        ]
        return fields.contains { $0.localizedStandardContains(term) }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chinese ? zh("尚未有收藏地點") : "No saved places yet")
                .font(.system(size: 28, weight: .heavy))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(chinese
                ? zh("貼上 Instagram、小紅書或其他連結。AI 會找出地點，並儲存在這裡。")
                : "Paste an Instagram, RedNote or other link. The AI finds the place and saves it here.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            InkButton(chinese ? zh("加入連結") : "Add a link", size: .compact, fullWidth: false) { pasteSheet = true }
                .padding(.top, 10)
        }
        .padding(.horizontal, 32)
        .padding(.top, 40)
    }
}
