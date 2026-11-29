import SwiftUI
import WTCore
import WTDesignSystem

public struct RoutesScreen: View {
    @State private var tab = "Discover"
    var routes: [RouteSummary]
    public init(routes: [RouteSummary] = []) { self.routes = routes }
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LargeTitleHeader("Routes")
                ChipBar(items: ["Discover", "Following", "Saved"], selection: $tab)
                if routes.isEmpty {
                    EmptyState("No routes yet", message: "Publish a walk and it will show up here.", symbol: "point.topleft.down.to.point.bottomright.curvepath")
                } else {
                    ForEach(routes) { route in RouteCard(route) }
                }
            }
            .padding()
        }
        .background(Theme.background)
    }
}
