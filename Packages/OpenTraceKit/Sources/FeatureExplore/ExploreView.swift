import CoreLocation
import FeatureAmenities
import SwiftUI
import WTCore
import WTDesignSystem
import WTMap
import WTPersistence

public struct ExploreView: View {
    @Binding var mapState: MapState
    var weatherText: String
    var warning: WeatherWarning?
    var areaLabel: String
    var pins: [MapPin]
    var route: [CLLocationCoordinate2D]
    var amenities: [Amenity]
    var itinerary: Itinerary?
    var searchNotice: String
    var planToken: Int
    var onWalk: () -> Void
    var onShortcut: (AmenityKind) -> Void
    @Binding var query: String
    var onSearch: (String) -> Void
    @Environment(\.locale) private var locale
    @State private var detent = PanelDetent.peek

    public init(mapState: Binding<MapState>, weatherText: String, warning: WeatherWarning?, areaLabel: String, pins: [MapPin], route: [CLLocationCoordinate2D] = [], amenities: [Amenity], itinerary: Itinerary? = nil, searchNotice: String = "", planToken: Int = 0, query: Binding<String>, onSearch: @escaping (String) -> Void, onWalk: @escaping () -> Void, onShortcut: @escaping (AmenityKind) -> Void) {
        _mapState = mapState
        self.weatherText = weatherText
        self.warning = warning
        self.areaLabel = areaLabel
        self.pins = pins
        self.route = route
        self.amenities = amenities
        self.itinerary = itinerary
        self.searchNotice = searchNotice
        self.planToken = planToken
        _query = query
        self.onSearch = onSearch
        self.onWalk = onWalk
        self.onShortcut = onShortcut
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            MapCanvas(state: $mapState, pins: pins, route: route)
                .ignoresSafeArea()
            VStack {
                HStack {
                    HStack(spacing: 6) {
                        Circle().fill(Theme.brand).frame(width: 8, height: 8)
                        Text(areaLabel).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.surface, in: Capsule())
                    .foregroundStyle(Theme.textPrimary)
                    .softShadow()
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Text(weatherText)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Theme.surface, in: Capsule())
                        .foregroundStyle(Theme.textPrimary)
                        .softShadow()
                }
                .padding(.leading, 64)
                .padding(.trailing, 16)
                if let warning {
                    Text(warning.name).font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(8)
                        .background(warning.blocksOutdoor ? Color.black : Theme.warningFill)
                        .foregroundStyle(warning.blocksOutdoor ? Color.white : Color.black)
                }
                Spacer()
            }
            BottomPanel(detent: $detent) {
                VStack(alignment: .leading, spacing: 12) {
                    CapsuleSearchField(text: $query, placeholder: "Where to explore?", accessory: "2h", onSubmit: {
                        onSearch(query)
                    })
                    if !searchNotice.isEmpty {
                        Text(searchNotice)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.danger)
                    }
                    if let itinerary {
                        ScrollView {
                            planList(itinerary)
                        }
                    } else if detent == .peek {
                        HStack {
                            ShortcutCircle("Start walking", symbol: "figure.walk", action: onWalk)
                            ShortcutCircle("Toilet", symbol: "toilet") { onShortcut(.toilet) }
                            ShortcutCircle("Cool down", symbol: "snowflake") { onShortcut(.airConditioned) }
                            ShortcutCircle("Sit down", symbol: "chair.lounge") { onShortcut(.seating) }
                        }
                    } else {
                        PromoCard(title: areaLabel, subtitle: "Keep walking to colour the district.", fraction: 0.12)
                        AmenityList(amenities: amenities)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(height: height)
        }
        .onAppear {
            mapState.panelHeight = height
            if planToken > 0 { detent = .half }
        }
        .onChange(of: height) { _, new in
            mapState.panelHeight = new
        }
        .onChange(of: planToken) { _, token in
            if token > 0 { detent = .half }
        }
    }

    private var height: CGFloat {
        switch detent {
        case .peek: itinerary == nil ? 230 : 300
        case .half: itinerary == nil ? 420 : 520
        case .full: 640
        }
    }

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    private func planList(_ plan: Itinerary) -> some View {
        let chinese = usesChinese(plan)
        return VStack(alignment: .leading, spacing: 14) {
            Text(plan.title)
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text(meta(plan, chinese: chinese))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
            ForEach(Array(plan.stops.enumerated()), id: \.element.id) { index, stop in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(index + 1). \(chinese ? stop.nameZh : stop.nameEn)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    if !stop.why.isEmpty {
                        Text(stop.why)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !stop.tip.isEmpty {
                        Text(stop.tip)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if index < plan.legs.count {
                    legLine(plan.legs[index], chinese: chinese)
                }
            }
            if let note = plan.safetyNotes.first, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, 8)
    }

    private func legLine(_ leg: ItineraryLeg, chinese: Bool) -> some View {
        let mode = modeName(leg.mode, chinese: chinese)
        let detail = leg.instruction.isEmpty ? mode : "\(mode) · \(leg.instruction)"
        return Text(detail)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.brandText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func usesChinese(_ plan: Itinerary) -> Bool {
        let sample = plan.title + plan.summary
        if sample.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) { return true }
        return asksInChinese
    }

    private func meta(_ plan: Itinerary, chinese: Bool) -> String {
        let minutes = plan.durationMin
        let hours = minutes / 60
        let remainder = minutes % 60
        let time: String
        if chinese {
            if hours > 0, remainder > 0 { time = "\(hours)小時\(remainder)分鐘" }
            else if hours > 0 { time = "\(hours)小時" }
            else { time = "\(remainder)分鐘" }
        } else if hours > 0, remainder > 0 {
            time = "\(hours)h \(remainder)m"
        } else if hours > 0 {
            time = "\(hours)h"
        } else {
            time = "\(remainder) min"
        }
        let modes = plan.legs.map(\.mode).reduce(into: [String]()) { result, mode in
            if !result.contains(mode) { result.append(mode) }
        }
        let modeText = modes.map { modeName($0, chinese: chinese) }.joined(separator: chinese ? "＋" : " + ")
        return modeText.isEmpty ? time : "\(time) · \(modeText)"
    }

    private func modeName(_ mode: String, chinese: Bool) -> String {
        switch mode {
        case "mtr": chinese ? "港鐵" : "MTR"
        case "bus": chinese ? "巴士" : "Bus"
        default: chinese ? "步行" : "Walk"
        }
    }
}
