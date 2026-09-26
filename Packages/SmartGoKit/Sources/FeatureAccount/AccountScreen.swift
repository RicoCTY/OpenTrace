import SwiftUI
import WTCore
import WTDesignSystem

public struct AccountScreen: View {
    var profile: Profile
    var explored: Double
    var onOpen: (String) -> Void
    public init(profile: Profile, explored: Double, onOpen: @escaping (String) -> Void = { _ in }) {
        self.profile = profile
        self.explored = explored
        self.onOpen = onOpen
    }
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(profile.displayName).font(.largeTitle.bold())
                        Text("\(Int((explored * 100).rounded()))% explored")
                            .font(.caption.bold())
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Theme.brandSubtle, in: Capsule())
                            .foregroundStyle(Theme.brandText)
                    }
                    Spacer()
                    Circle().fill(Theme.brandSubtle).frame(width: Theme.avatar, height: Theme.avatar)
                        .overlay(Image(systemName: "person.fill").font(.title))
                        .accessibilityLabel("Avatar")
                }
                TileGrid(tiles: [("Progress", "map"), ("AI plans", "sparkles"), ("Privacy", "lock"), ("Inbox", "envelope")], onSelect: onOpen)
                PromoCard(title: "Privacy checkup", subtitle: "See what a group can see.", fraction: profile.shareProgressByDefault ? 1 : 0.25)
                ListRow("Settings", symbol: "gearshape") { onOpen("Settings") }
                ListRow("Data sources", symbol: "doc.text") { onOpen("Sources") }
                ListRow("Help", symbol: "questionmark.circle") { onOpen("Help") }
                ListRow("Legal", symbol: "info.circle") { onOpen("Legal") }
                #if DEBUG
                ListRow("Component catalogue", symbol: "square.grid.2x2") { onOpen("Catalogue") }
                #endif
                Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                    .font(.caption).foregroundStyle(Theme.textSecondary)
            }
            .padding()
        }
        .background(Theme.background)
    }
}

public struct InboxScreen: View {
    var items: [InboxItem]
    @State private var filter = "All"
    public init(items: [InboxItem] = []) { self.items = items }
    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LargeTitleHeader("Inbox")
            ChipBar(items: ["All", "Invites", "Routes", "Updates"], selection: $filter)
            if visible.isEmpty { EmptyState("You're caught up", message: "Invites and route activity land here.") }
            ForEach(visible) { item in
                HStack {
                    VStack(alignment: .leading) {
                        Text(item.title).font(.headline)
                        Text(item.subtitle).font(.subheadline).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    if item.unread { UnreadDot() }
                }
            }
            Spacer()
        }
        .padding()
        .background(Theme.background)
    }
    private var visible: [InboxItem] {
        guard filter != "All" else { return items }
        return items.filter { $0.category.caseInsensitiveCompare(filter) == .orderedSame }
    }
}

public struct SettingsScreen: View {
    @Binding var showStats: Bool
    @Binding var shareByDefault: Bool
    var onExport: () -> Void
    var onDelete: () -> Void
    var onResetProgress: () -> Void
    public init(showStats: Binding<Bool>, shareByDefault: Binding<Bool>, onExport: @escaping () -> Void, onDelete: @escaping () -> Void, onResetProgress: @escaping () -> Void) {
        _showStats = showStats
        _shareByDefault = shareByDefault
        self.onExport = onExport
        self.onDelete = onDelete
        self.onResetProgress = onResetProgress
    }
    public var body: some View {
        Form {
            Toggle("Show exploration on profile", isOn: $showStats)
            Toggle("Share progress in new groups", isOn: $shareByDefault)
            Button("Export my data", action: onExport)
            Button("Reset progress", role: .destructive, action: onResetProgress)
            Button("Delete account", role: .destructive, action: onDelete)
        }
        .navigationTitle("Settings")
    }
}
