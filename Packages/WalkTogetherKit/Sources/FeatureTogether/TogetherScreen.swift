import SwiftUI
import WTCore
import WTDesignSystem

public struct TogetherScreen: View {
    var groups: [GroupSummary]
    var onCreate: (String) -> Void
    @State private var kind = "couple"
    public init(groups: [GroupSummary] = [], onCreate: @escaping (String) -> Void = { _ in }) {
        self.groups = groups
        self.onCreate = onCreate
    }
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LargeTitleHeader("Together")
                PromoCard(title: "Invite your partner", subtitle: "Share explored blocks, never your live location.", symbol: "person.2")
                ChipBar(items: ["couple", "family", "friends"], selection: $kind)
                PrimaryButton("Create group") { onCreate(kind) }
                ForEach(groups) { group in
                    ListRow(group.name, subtitle: "\(group.members.count) people", symbol: "person.2", trailing: "\(Int(group.exploredFraction * 100))%")
                }
                Text("Only ~150 m blocks and the day are shared. Not your path, and not where you are right now.")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
            }
            .padding()
        }
        .background(Theme.background)
    }
}
