import CoreLocation
import FeatureAmenities
import SwiftUI
import UIKit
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
    var topInset: CGFloat
    var exploredFraction: Double
    @State private var detent = PanelDetent.peek
    @State private var footprint = false
    @State private var keyboardUp = false
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        onShortcut: @escaping (AmenityKind) -> Void,
        topInset: CGFloat = 0,
        exploredFraction: Double = 0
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
        self.topInset = topInset
        self.exploredFraction = exploredFraction
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            MapCanvas(
                state: $mapState,
                pins: pins,
                route: route,
                focusToken: mapState.focusToken,
                bottomInset: height,
                showsFootprint: footprint
            )
            .ignoresSafeArea()
            .overlay(alignment: .top) { topBlur }
            if keyboardUp {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture(perform: dismissKeyboard)
                    .accessibilityLabel(asksInChinese ? "關閉鍵盤" : "Dismiss keyboard")
                    .accessibilityAddTraits(.isButton)
            }
            VStack {
                HStack {
                    modeSwitch
                    Spacer()
                    if !weatherText.isEmpty {
                        Text(weatherText)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Theme.surface, in: Capsule())
                            .foregroundStyle(Theme.textPrimary)
                            .softShadow()
                            .accessibilityLabel(weatherText)
                    }
                }
                .frame(height: 40)
                .padding(.top, topInset + 6)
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
                    CapsuleSearchField(text: $query, placeholder: "Where to explore?", onSubmit: {
                        dismissKeyboard()
                        onSearch(query)
                    })
                    if !searchNotice.isEmpty {
                        Text(searchNotice)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.danger)
                    }
                    if detent == .peek {
                        HStack(alignment: .top, spacing: 0) {
                            ShortcutCircle("Start walking", symbol: "figure.walk", action: { dismissKeyboard(); onWalk() })
                            ShortcutCircle("Toilet", symbol: "toilet") { dismissKeyboard(); onShortcut(.toilet) }
                            ShortcutCircle("Cool down", symbol: "snowflake") { dismissKeyboard(); onShortcut(.airConditioned) }
                            ShortcutCircle("Sit down", symbol: "chair.lounge") { dismissKeyboard(); onShortcut(.seating) }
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
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardUp = frame.minY < UIScreen.main.bounds.height - 1
        }
    }

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    private var modeSwitch: some View {
        let slide = reduceMotion ? nil : Animation.smooth(duration: 0.42)
        return HStack(spacing: 0) {
            modeSegment(asksInChinese ? "地圖" : "Map", selected: !footprint, hint: asksInChinese ? "顯示原本地圖" : "Shows the map") {
                selectFootprint(false)
            }
            modeSegment(
                asksInChinese ? "足跡" : "Footprint",
                selected: footprint,
                hint: asksInChinese ? "只亮起行過嘅地方" : "Brightens only where you have walked",
                value: "\(Int((exploredFraction * 100).rounded()))%"
            ) {
                selectFootprint(true)
            }
        }
        .frame(width: asksInChinese ? 148 : 196, height: 36)
        .background {
            GeometryReader { geo in
                let inset: CGFloat = 3
                let width = (geo.size.width - inset * 2) / 2
                Capsule()
                    .fill(Theme.brand)
                    .frame(width: width, height: geo.size.height - inset * 2)
                    .offset(x: inset + (footprint ? width : 0), y: inset)
                    .animation(slide, value: footprint)
            }
        }
        .background(Theme.surface, in: Capsule())
        .clipShape(Capsule())
        .softShadow()
        .animation(slide, value: footprint)
        .accessibilityElement(children: .contain)
    }

    private func modeSegment(_ title: String, selected: Bool, hint: String, value: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .foregroundStyle(selected ? Theme.onBrand : Theme.textSecondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "")
        .accessibilityHint(hint)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func selectFootprint(_ on: Bool) {
        guard footprint != on else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        dismissKeyboard()
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.42)) {
            footprint = on
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private var height: CGFloat {
        switch detent {
        case .peek: 230
        case .half: 420
        case .full: 640
        }
    }

    /// Map stays visible through the status bar, softened so the chips and clock stay readable.
    private var topBlur: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .frame(maxWidth: .infinity)
            .frame(height: 132)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black.opacity(0.72), location: 0.58),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
