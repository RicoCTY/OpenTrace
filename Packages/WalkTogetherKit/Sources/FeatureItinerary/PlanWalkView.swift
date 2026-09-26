import SwiftUI
import WTCore
import WTDesignSystem

public struct PlanWalkView: View {
    @State var request: PlanRequest
    var remaining: Int
    var needsConsent: Bool
    var onConsent: (Bool) -> Void
    var onGenerate: (PlanRequest) -> Void
    @Environment(\.dismiss) private var dismiss
    public init(start: Coordinate, remaining: Int, needsConsent: Bool, onConsent: @escaping (Bool) -> Void, onGenerate: @escaping (PlanRequest) -> Void) {
        _request = State(initialValue: PlanRequest(latitude: start.latitude, longitude: start.longitude))
        self.remaining = remaining
        self.needsConsent = needsConsent
        self.onConsent = onConsent
        self.onGenerate = onGenerate
    }
    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    RouteInputBox(start: "Current location", end: "Optional end")
                    ChipBar(items: ["1h", "2h", "4h"], selection: durationBinding)
                    Text("\(remaining) free plans left").font(.subheadline).foregroundStyle(Theme.textSecondary)
                    if needsConsent { consent }
                    PrimaryButton(needsConsent ? "Use classic plan" : "Plan my walk") {
                        var next = request
                        next.classicOnly = needsConsent
                        onGenerate(next)
                    }
                }
                .padding()
            }
            .navigationTitle("Plan a walk")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
    private var durationBinding: Binding<String> {
        Binding(get: { "\(request.durationHours)h" }, set: { request.durationHours = Int($0.dropLast()) ?? 2 })
    }
    private var consent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Azure OpenAI").font(.headline)
            Text("Your start point, rounded to about 100 metres, plus your preferences and optional note are sent to Microsoft Azure OpenAI to write the plan. They are not used to train models.")
                .font(.subheadline).foregroundStyle(Theme.textSecondary)
            HStack {
                SecondaryCapsuleButton("Not now") { onConsent(false) }
                Button("Agree") { onConsent(true) }.font(.headline).foregroundStyle(Theme.brandText)
            }
        }
        .padding()
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
    }
}

public struct ItineraryTimeline: View {
    let itinerary: Itinerary
    public init(_ itinerary: Itinerary) { self.itinerary = itinerary }
    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LargeTitleHeader(itinerary.title, subtitle: itinerary.summary)
            ForEach(Array(itinerary.stops.enumerated()), id: \.element.id) { index, stop in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(index + 1). \(stop.nameEn) \(stop.nameZh)").font(.headline)
                    Text(stop.why).font(.subheadline).foregroundStyle(Theme.textSecondary)
                    Text(stop.tip).font(.subheadline)
                    if index < itinerary.legs.count {
                        Text(itinerary.legs[index].instruction).font(.subheadline).foregroundStyle(Theme.brandText)
                    }
                }
            }
            ForEach(itinerary.safetyNotes, id: \.self) { note in
                Text(note).font(.subheadline).foregroundStyle(Theme.warningText)
            }
        }
    }
}
