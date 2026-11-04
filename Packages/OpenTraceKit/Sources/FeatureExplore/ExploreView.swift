import CoreLocation
import FeatureAmenities
import SwiftUI
import WTCore
import WTDesignSystem
import WTMap

public struct ExploreView: View {
    @Binding var mapState: MapState
    var weatherText: String
    var warning: WeatherWarning?
    var areaLabel: String
    var pins: [MapPin]
    var route: [CLLocationCoordinate2D]
    var amenities: [Amenity]
    var searchNotice: String
    var onWalk: () -> Void
    var onShortcut: (AmenityKind) -> Void
    @Binding var query: String
    var onSearch: (String) -> Void
    @State private var detent = PanelDetent.peek

    public init(
        mapState: Binding<MapState>,
        weatherText: String,
        warning: WeatherWarning?,
        areaLabel: String,
        pins: [MapPin],
        route: [CLLocationCoordinate2D] = [],
        amenities: [Amenity],
        searchNotice: String = "",
        query: Binding<String>,
        onSearch: @escaping (String) -> Void,
        onWalk: @escaping () -> Void,
        onShortcut: @escaping (AmenityKind) -> Void
    ) {
        _mapState = mapState
        self.weatherText = weatherText
        self.warning = warning
        self.areaLabel = areaLabel
        self.pins = pins
        self.route = route
        self.amenities = amenities
        self.searchNotice = searchNotice
        _query = query
        self.onSearch = onSearch
        self.onWalk = onWalk
        self.onShortcut = onShortcut
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            MapCanvas(
                state: $mapState,
                pins: pins,
                route: route,
                focusToken: mapState.focusToken,
                bottomInset: height
            )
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
                .frame(height: 40)
                .padding(.top, 6)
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
                    if detent == .peek {
                        HStack(alignment: .top, spacing: 0) {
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
        }
        .onChange(of: height) { _, new in
            mapState.panelHeight = new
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
