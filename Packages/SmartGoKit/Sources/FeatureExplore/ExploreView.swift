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
    var amenities: [Amenity]
    var onPlan: () -> Void
    var onWalk: () -> Void
    var onShortcut: (AmenityKind) -> Void
    @Binding var query: String
    var onSearch: (String) -> Void
    @State private var detent = PanelDetent.peek
    public init(mapState: Binding<MapState>, weatherText: String, warning: WeatherWarning?, areaLabel: String, pins: [MapPin], amenities: [Amenity], query: Binding<String>, onSearch: @escaping (String) -> Void, onPlan: @escaping () -> Void, onWalk: @escaping () -> Void, onShortcut: @escaping (AmenityKind) -> Void) {
        _mapState = mapState
        self.weatherText = weatherText
        self.warning = warning
        self.areaLabel = areaLabel
        self.pins = pins
        self.amenities = amenities
        _query = query
        self.onSearch = onSearch
        self.onPlan = onPlan
        self.onWalk = onWalk
        self.onShortcut = onShortcut
    }
    public var body: some View {
        ZStack(alignment: .bottom) {
            MapCanvas(state: $mapState, pins: pins)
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
                .padding(.horizontal)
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
                    if detent == .peek {
                        HStack {
                            ShortcutCircle("Plan a walk", symbol: "point.topleft.down.to.point.bottomright.curvepath", action: onPlan)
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
            }
            .frame(height: height)
        }
    }
    private var height: CGFloat {
        switch detent {
        case .peek: 230
        case .half: 420
        case .full: 640
        }
    }
}
