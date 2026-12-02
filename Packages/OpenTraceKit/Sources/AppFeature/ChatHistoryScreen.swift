import SwiftUI
import UIKit
import WTDesignSystem
import WTCore

struct ChatHistoryScreen: View {
    var conversations: [ChatRecord]
    var onOpen: (ChatRecord) -> Void
    var onPin: (ChatRecord) -> Void
    var onDelete: (ChatRecord) -> Void
    var onNew: () -> Void
    /// When set, a leading chevron closes the page. The history page slides in from the left, so it closes back that way.
    var onClose: (() -> Void)? = nil

    @Environment(\.locale) private var locale
    @State private var query = ""
    @State private var pendingDelete: ChatRecord?

    private var chinese: Bool { locale.prefersChinese }

    private var filtered: [ChatRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return conversations }
        return conversations.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        VStack(spacing: 0) {
            XSearchBar(text: $query, placeholder: chinese ? zh("搜尋對話") : "Search chats")
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(Theme.background)
            ScrollView {
                historyList
            }
            .scrollDismissesKeyboard(.immediately)
            .shrinksTabBar()
        }
        .xNavigation(chinese ? zh("對話紀錄") : "Chat History")
        .toolbar {
            if let onClose {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onClose) {
                        Image(systemName: "chevron.left")
                    }
                    .tint(Theme.textPrimary)
                    .accessibilityLabel(chinese ? zh("返回") : "Back")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onNew) {
                    Image(systemName: "square.and.pencil")
                }
                .tint(Theme.textPrimary)
                .accessibilityLabel(chinese ? zh("新對話") : "New chat")
            }
        }
        .alert(
            Text(chinese ? zh("刪除對話？") : "Delete conversation?"),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { record in
            Button(chinese ? zh("取消") : "Cancel", role: .cancel) {}
            Button(chinese ? zh("刪除") : "Delete", role: .destructive) { onDelete(record) }
        } message: { record in
            Text(chinese ? zh("「\(record.title)」將被刪除，刪除後無法復原。") : "“\(record.title)” will be removed. This can't be undone.")
        }
    }

    private var historyList: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if conversations.isEmpty {
                EmptyState(
                    chinese ? zh("尚未有對話") : "No chats yet",
                    message: chinese ? zh("向 AI 查詢路線，對話會保存在這裡。") : "Ask the AI for a route and your chats stay here.",
                    symbol: "bubble.left.and.bubble.right",
                    actionTitle: chinese ? zh("開始新對話") : "Start a chat",
                    action: onNew
                )
            } else if filtered.isEmpty {
                EmptyState(
                    chinese ? zh("找不到相關對話") : "No matching chats",
                    message: chinese ? zh("試試其他關鍵字。") : "Try a different search term.",
                    symbol: "magnifyingglass"
                )
            } else {
                let pinned = filtered.filter(\.pinned)
                let recent = filtered.filter { !$0.pinned }
                if !pinned.isEmpty {
                    section(chinese ? zh("置頂") : "Pinned", pinned)
                }
                if !recent.isEmpty {
                    section(chinese ? zh("對話") : "Conversations", recent)
                }
            }
        }
        .padding(.bottom, 24)
    }

    private func section(_ title: String, _ records: [ChatRecord]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            XSectionTitle(title, style: .muted)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 4)
            ForEach(records) { record in
                row(record)
            }
        }
    }

    private func row(_ record: ChatRecord) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onOpen(record)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(record.title)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(RelativeTime.short(record.updatedAt, chinese: chinese))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(XPress())
        .contextMenu {
            Button {
                onPin(record)
            } label: {
                Label(record.pinned ? (chinese ? zh("取消置頂") : "Unpin") : (chinese ? zh("置頂") : "Pin"),
                      systemImage: record.pinned ? "pin.slash" : "pin")
            }
            Button(role: .destructive) {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                pendingDelete = record
            } label: {
                Label(chinese ? zh("刪除對話") : "Delete Conversation", systemImage: "trash")
            }
        }
        .accessibilityHint(chinese ? zh("長按可以置頂或刪除") : "Long press to pin or delete")
    }
}
