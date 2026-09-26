import SwiftUI
import WTCore
import WTDesignSystem

public struct ModerationQueue: View {
    var items: [ModerationItem]
    var onApprove: (UUID) -> Void
    var onHide: (UUID) -> Void
    public init(items: [ModerationItem] = [], onApprove: @escaping (UUID) -> Void = { _ in }, onHide: @escaping (UUID) -> Void = { _ in }) {
        self.items = items
        self.onApprove = onApprove
        self.onHide = onHide
    }
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                LargeTitleHeader("Moderation")
                if items.isEmpty { EmptyState("Queue is clear", message: "Reported routes show up here.") }
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(item.title).font(.headline)
                        Text(item.body).font(.subheadline).foregroundStyle(Theme.textSecondary)
                        HStack {
                            SecondaryCapsuleButton("Approve") { onApprove(item.id) }
                            SecondaryCapsuleButton("Hide") { onHide(item.id) }
                        }
                    }
                    .padding()
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding()
        }
    }
}
