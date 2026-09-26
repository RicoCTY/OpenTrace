import SwiftUI
import WTCore
import WTDesignSystem

struct HomeScreen: View {
    var plans: [Itinerary]
    var onOpenPlan: () -> Void

    private var calendar: Calendar { Calendar.current }
    private var todayPlans: [Itinerary] {
        plans.filter { calendar.isDateInToday($0.createdAt) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LargeTitleHeader("Home", subtitle: Date.now.formatted(date: .complete, time: .omitted))
                if todayPlans.isEmpty {
                    EmptyState("Nothing planned today", message: "Open Plan to see days you have already marked.")
                    PrimaryButton("Open plan") { onOpenPlan() }
                } else {
                    SectionHeader("Today")
                    ForEach(todayPlans) { plan in
                        ListRow(plan.title, subtitle: plan.summary, symbol: "calendar", trailing: "\(plan.durationMin) min", showChevron: false, action: onOpenPlan)
                    }
                }
            }
            .padding()
        }
        .background(Theme.background)
    }
}
