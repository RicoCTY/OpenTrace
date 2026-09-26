import SwiftUI
import WTCore
import WTDesignSystem

public struct PlanCalendarView: View {
    var plans: [Itinerary]
    @State private var month: Date
    @State private var selected: Date
    @State private var opened: Itinerary?

    private let calendar = Calendar.current

    public init(plans: [Itinerary], month: Date = Date(), selected: Date = Date()) {
        self.plans = plans
        _month = State(initialValue: month)
        _selected = State(initialValue: selected)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LargeTitleHeader("Plan", subtitle: "Days you have already marked")
                monthHeader
                weekdayHeader
                dayGrid
                SectionHeader(selected.formatted(date: .complete, time: .omitted))
                if selectedPlans.isEmpty {
                    EmptyState("No plan this day", message: "Marked days show a dot on the calendar.")
                } else {
                    ForEach(selectedPlans) { plan in
                        ListRow(plan.title, subtitle: plan.summary, symbol: "figure.walk", trailing: "\(plan.durationMin) min", showChevron: true) {
                            opened = plan
                        }
                    }
                }
            }
            .padding()
        }
        .background(Theme.background)
        .sheet(item: $opened) { plan in
            NavigationStack {
                ScrollView { ItineraryTimeline(plan).padding() }
                    .navigationTitle(plan.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { opened = nil }
                        }
                    }
            }
        }
    }

    private var monthHeader: some View {
        HStack {
            Text(month.formatted(.dateTime.month(.wide).year()))
                .font(.title2.bold())
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            monthButton("chevron.left", label: "Previous month") { shiftMonth(by: -1) }
            monthButton("chevron.right", label: "Next month") { shiftMonth(by: 1) }
        }
    }

    private func monthButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(Theme.surface, in: Circle())
                .foregroundStyle(Theme.textPrimary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(orderedWeekdaySymbols, id: \.self) { symbol in
                Text(symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var dayGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(days) { day in
                if day.inMonth {
                    dayButton(day.date)
                } else {
                    Color.clear.frame(minHeight: 44)
                }
            }
        }
    }

    private func dayButton(_ date: Date) -> some View {
        let marked = hasPlan(on: date)
        let isSelected = calendar.isDate(date, inSameDayAs: selected)
        let isToday = calendar.isDateInToday(date)
        return Button {
            selected = date
        } label: {
            VStack(spacing: 4) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.body.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isSelected ? Theme.onBrand : (isToday ? Theme.brandText : Theme.textPrimary))
                Circle()
                    .fill(marked ? (isSelected ? Theme.onBrand : Theme.brand) : Color.clear)
                    .frame(width: 6, height: 6)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isSelected ? Theme.brand : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
        .accessibilityValue(marked ? "Plan marked" : "No plan")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var selectedPlans: [Itinerary] {
        plans.filter { calendar.isDate($0.createdAt, inSameDayAs: selected) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    private func hasPlan(on date: Date) -> Bool {
        plans.contains { calendar.isDate($0.createdAt, inSameDayAs: date) }
    }

    private var orderedWeekdaySymbols: [String] {
        let symbols = calendar.veryShortWeekdaySymbols
        let start = calendar.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }

    private var days: [CalendarDay] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let dayCount = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let firstWeekday = calendar.component(.weekday, from: interval.start)
        let leading = (firstWeekday - calendar.firstWeekday + 7) % 7
        var items: [CalendarDay] = (0..<leading).map { CalendarDay(id: "pad-\($0)", date: interval.start, inMonth: false) }
        for offset in 0..<dayCount {
            if let date = calendar.date(byAdding: .day, value: offset, to: interval.start) {
                items.append(CalendarDay(id: "\(offset)", date: date, inMonth: true))
            }
        }
        return items
    }

    private func shiftMonth(by value: Int) {
        guard let next = calendar.date(byAdding: .month, value: value, to: month) else { return }
        month = next
    }
}

private struct CalendarDay: Identifiable {
    let id: String
    let date: Date
    let inMonth: Bool
}
