import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// Routes tab: places saved from a pasted link. The plus button opens the paste sheet.
struct MyRoutesScreen: View {
    var links: [SavedLink]
    var pendingLinks: [PendingLink]
    var linkNotice: String
    var onAddLink: (String) -> Void
    var onShowLink: (SavedLink) -> Void
    var onPlanLink: (SavedLink) -> Void
    var onDeleteLink: (SavedLink) -> Void
    @Binding var pasteSheet: Bool

    @Environment(\.locale) private var locale

    private var chinese: Bool { locale.prefersChinese }
    private var isEmpty: Bool { pendingLinks.isEmpty && links.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            XHeader {
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
            } center: {
                XHeaderTitle(chinese ? zh("路線") : "Routes")
            } trailing: {
                XIconButton("plus", label: chinese ? zh("加入連結") : "Add a link") { pasteSheet = true }
            }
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
                    LazyVStack(spacing: 0) {
                        ForEach(pendingLinks) { item in
                            PendingLinkRow(item: item)
                        }
                        ForEach(links) { link in
                            SavedLinkRow(
                                link: link,
                                onOpen: {
                                    if link.pinned { onShowLink(link) } else { onPlanLink(link) }
                                },
                                onShowOnMap: { onShowLink(link) },
                                onPlan: { onPlanLink(link) },
                                onDelete: { onDeleteLink(link) }
                            )
                        }
                    }
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
                .shrinksTabBar()
            }
        }
        .background(Theme.surface)
        .sheet(isPresented: $pasteSheet) {
            AddLinkSheet(chinese: chinese) { text in
                pasteSheet = false
                onAddLink(text)
            }
            .presentationDetents([.height(360)])
            .presentationCornerRadius(32)
            .presentationBackground(Theme.surfaceElevated)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chinese ? zh("尚未有地點") : "No places yet")
                .font(.system(size: 28, weight: .heavy))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(chinese
                ? zh("貼上連結，AI 會搜尋資料並儲存在這裡。")
                : "Paste a link and the AI looks it up and saves it here.")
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
