import SwiftUI
import WTCore
import WTDesignSystem
import WTPersistence

public struct ProgressScreen: View {
    let database: AppDatabase
    var config: AppRemoteConfig
    @State private var areas: [AreaRecord] = []
    @State private var total = 0
    public init(database: AppDatabase, config: AppRemoteConfig) {
        self.database = database
        self.config = config
    }
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LargeTitleHeader("Hong Kong", subtitle: "\(percent(totalFraction)) explored")
                PromoCard(title: config.tierName(for: totalFraction), subtitle: "\(total) blocks walked", fraction: totalFraction)
                SectionHeader("Districts")
                ForEach(areas.filter { $0.kind == "district" }) { area in
                    ListRow(area.bilingualName, subtitle: config.tierName(for: area.exploredFraction), trailing: percent(area.exploredFraction), showChevron: true)
                }
                if areas.isEmpty {
                    EmptyState("No districts yet", message: "The offline map bundle is still loading.", symbol: "map")
                }
            }
            .padding()
        }
        .background(Theme.background)
        .task { reload() }
    }
    private var totalFraction: Double {
        let cells = areas.filter { $0.kind == "district" }.reduce(0) { $0 + $1.cellCount }
        guard cells > 0 else { return 0 }
        return Double(total) / Double(cells)
    }
    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
    private func reload() {
        areas = (try? database.areas()) ?? []
        total = (try? database.visitedCount()) ?? 0
        areas = areas.map { area in
            var copy = area
            copy.exploredCells = (try? database.exploredCount(areaID: area.id)) ?? 0
            return copy
        }
    }
}
