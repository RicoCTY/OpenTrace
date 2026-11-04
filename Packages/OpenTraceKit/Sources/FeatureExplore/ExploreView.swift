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
    var onSelectPin: (String) -> Void
    var onClearShortcut: () -> Void
    var activeShortcut: AmenityKind?
    @Binding var query: String
    var onSearch: (String) -> Void
    var topInset: CGFloat
    var exploredFraction: Double
    @State private var detent = PanelDetent.peek
    @State private var footprint = false
    @State private var planningMTR = false
    @State private var keyboardUp = false
    @State private var locateToken = 0
    @State private var districtMarks: [DistrictMark] = FootprintStory.load(chinese: Locale.current.language.languageCode == .chinese).marks
    @State private var shareImage: UIImage?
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
        onSelectPin: @escaping (String) -> Void = { _ in },
        onClearShortcut: @escaping () -> Void = {},
        activeShortcut: AmenityKind? = nil,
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
        self.onSelectPin = onSelectPin
        self.onClearShortcut = onClearShortcut
        self.activeShortcut = activeShortcut
        self.topInset = topInset
        self.exploredFraction = exploredFraction
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            MapCanvas(
                state: $mapState,
                pins: footprint ? [] : pins,
                route: route,
                focusToken: mapState.focusToken,
                bottomInset: height,
                locateToken: locateToken,
                showsFootprint: footprint,
                footprintRevision: mapState.visitedCells.count,
                onSelect: { id in
                    if let id { onSelectPin(id) }
                }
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
                Group {
                    if footprint {
                        FootprintBoard(marks: districtMarks, fraction: shownFraction, chinese: asksInChinese, onShare: shareFootprint)
                    } else {
                        mapPanel
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(height: height)
        }
        .overlay(alignment: .bottomTrailing) {
            locateButton
                .padding(.trailing, 16)
                .padding(.bottom, height + 16)
        }
        .onAppear {
            mapState.panelHeight = height
        }
        .onChange(of: height) { _, new in
            mapState.panelHeight = new
        }
        .onChange(of: activeShortcut) { _, kind in
            if kind != nil { planningMTR = false }
        }
        .onChange(of: pins.count) { _, count in
            guard count > 0, detent == .peek, !footprint else { return }
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
                detent = .half
            }
        }
        .task {
            let chinese = asksInChinese
            let loaded = await Task.detached(priority: .userInitiated) {
                FootprintStory.load(chinese: chinese)
            }.value
            districtMarks = loaded.marks
            mapState.visitedCells = loaded.cells
        }
        .sheet(isPresented: sharePresented) {
            ActivityShare(items: shareItems)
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
                hint: asksInChinese ? "只亮起走過的地方" : "Brightens only where you have walked",
                value: "\(FootprintStory.percent(shownFraction))%"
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
            if on { detent = .half }
        }
    }

    private var shownFraction: Double {
        let measured = FootprintStory.fraction(of: districtMarks)
        return districtMarks.isEmpty ? exploredFraction : measured
    }

    private var mapPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            CapsuleSearchField(text: $query, placeholder: asksInChinese ? "搜尋地方" : "Search a place", onSubmit: {
                dismissKeyboard()
                onSearch(query)
            })
            if !searchNotice.isEmpty {
                Text(searchNotice)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.danger)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    exploreChip(asksInChinese ? "廁所" : "Toilet", symbol: "toilet", selected: activeShortcut == .toilet) { dismissKeyboard(); onShortcut(.toilet) }
                    exploreChip(asksInChinese ? "降溫" : "Cool down", symbol: "snowflake", selected: activeShortcut == .airConditioned) { dismissKeyboard(); onShortcut(.airConditioned) }
                    exploreChip(asksInChinese ? "座位" : "Sit down", symbol: "chair.lounge", selected: activeShortcut == .seating) { dismissKeyboard(); onShortcut(.seating) }
                    exploreChip(asksInChinese ? "地鐵" : "MTR", symbol: "train.side.front.car", selected: planningMTR) {
                        dismissKeyboard()
                        if planningMTR {
                            planningMTR = false
                        } else {
                            onClearShortcut()
                            planningMTR = true
                            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .half }
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            if planningMTR {
                MTRPlanner(chinese: asksInChinese, selectedPin: pins.first { $0.selected })
            } else if !pins.isEmpty {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(pins) { pin in
                            placeRow(pin)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            } else if !amenities.isEmpty {
                AmenityList(amenities: amenities)
            }
        }
    }

    private var sharePresented: Binding<Bool> {
        Binding(get: { shareImage != nil }, set: { if !$0 { shareImage = nil } })
    }

    private var shareItems: [Any] {
        guard let shareImage else { return [] }
        let percent = FootprintStory.percent(shownFraction)
        let line = asksInChinese ? "我探索了香港的 \(percent)%" : "I've explored \(percent)% of Hong Kong"
        return [shareImage, line]
    }

    private func shareFootprint() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        dismissKeyboard()
        let poster = FootprintPoster(marks: districtMarks, fraction: shownFraction, chinese: asksInChinese)
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 3
        guard let image = renderer.uiImage else { return }
        shareImage = image
    }

    private func exploreChip(_ title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Theme.brand : Theme.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(selected ? Theme.brandSubtle : Theme.background, in: Capsule())
        }
        .buttonStyle(ExplorePress())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func placeRow(_ pin: MapPin) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismissKeyboard()
            onSelectPin(pin.id)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: pin.selected ? "mappin.circle.fill" : "mappin.circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.brand)
                    .accessibilityHidden(true)
                Text(pin.title)
                    .font(.subheadline.weight(pin.selected ? .semibold : .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(pin.selected ? Theme.brandSubtle : Theme.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pin.title)
        .accessibilityAddTraits(pin.selected ? .isSelected : [])
    }

    private var locateButton: some View {
        Button(action: locate) {
            Image(systemName: "location.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.brand)
                .frame(width: 40, height: 40)
                .background(Theme.surface, in: Circle())
                .softShadow()
        }
        .buttonStyle(ExplorePress())
        .accessibilityLabel(asksInChinese ? "我的位置" : "My location")
    }

    private func locate() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        dismissKeyboard()
        locateToken += 1
        onWalk()
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private var height: CGFloat {
        switch detent {
        case .peek: 268
        case .half: 420
        case .full: 640
        }
    }

private struct ExplorePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(duration: 0.22), value: configuration.isPressed)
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
