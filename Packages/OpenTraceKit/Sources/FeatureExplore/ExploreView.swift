import CoreLocation
import FeatureAmenities
import MapKit
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap

public enum ExploreLayer: Hashable, Sendable {
    case saved, routes
}

public struct ExploreRoute: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var subtitle: String
    public var points: [Coordinate]

    public init(id: UUID, title: String, subtitle: String, points: [Coordinate]) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.points = points
    }
}

/// A single place opened from Home, shown with a photo and actions in the bottom panel.
public struct ExplorePlace: Identifiable, Equatable, Sendable {
    public struct Detail: Hashable, Sendable {
        public var symbol: String
        public var text: String
        public init(symbol: String, text: String) {
            self.symbol = symbol
            self.text = text
        }
    }

    public var id: String
    public var title: String
    public var category: String
    public var symbol: String
    public var details: [Detail]
    /// English name used to find a photo of the place.
    public var photoName: String
    /// Photo cache key; events at one venue share it.
    public var photoKey: String
    public var photo: PhotoRef?
    public var link: URL?
    public var latitude: Double
    public var longitude: Double

    public init(id: String, title: String, category: String, symbol: String, details: [Detail] = [], photoName: String, photoKey: String, photo: PhotoRef? = nil, link: URL? = nil, latitude: Double, longitude: Double) {
        self.id = id
        self.title = title
        self.category = category
        self.symbol = symbol
        self.details = details
        self.photoName = photoName
        self.photoKey = photoKey
        self.photo = photo
        self.link = link
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct ExploreView: View {
    @Binding var mapState: MapState
    var weatherText: String
    var warning: WeatherWarning?
    var areaLabel: String
    var pins: [WTMap.MapPin]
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
    var layer: ExploreLayer?
    var onLayer: (ExploreLayer) -> Void
    var routes: [ExploreRoute]
    var selectedRouteID: UUID?
    var onSelectRoute: (ExploreRoute) -> Void
    var footprintRequest: Int
    var place: ExplorePlace?
    var onPlanPlace: (ExplorePlace) -> Void
    var onClosePlace: () -> Void
    @State private var detent = PanelDetent.peek
    @State private var footprint = false
    @State private var planningMTR = false
    @State private var keyboardUp = false
    @State private var locateToken = 0
    @State private var districtMarks: [DistrictMark] = FootprintStory.load(chinese: Locale.current.language.languageCode == .chinese).marks
    @State private var shareImage: UIImage?
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    public init(
        mapState: Binding<MapState>,
        weatherText: String,
        warning: WeatherWarning?,
        areaLabel: String,
        pins: [WTMap.MapPin],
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
        exploredFraction: Double = 0,
        layer: ExploreLayer? = nil,
        onLayer: @escaping (ExploreLayer) -> Void = { _ in },
        routes: [ExploreRoute] = [],
        selectedRouteID: UUID? = nil,
        onSelectRoute: @escaping (ExploreRoute) -> Void = { _ in },
        footprintRequest: Int = 0,
        place: ExplorePlace? = nil,
        onPlanPlace: @escaping (ExplorePlace) -> Void = { _ in },
        onClosePlace: @escaping () -> Void = {}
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
        self.layer = layer
        self.onLayer = onLayer
        self.routes = routes
        self.selectedRouteID = selectedRouteID
        self.onSelectRoute = onSelectRoute
        self.footprintRequest = footprintRequest
        self.place = place
        self.onPlanPlace = onPlanPlace
        self.onClosePlace = onClosePlace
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
                    .accessibilityLabel(asksInChinese ? zh("關閉鍵盤") : "Dismiss keyboard")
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
                            .background(Theme.surfaceElevated, in: Capsule())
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
            if layer != nil || !pins.isEmpty { detent = .half }
            mapState.panelHeight = height
        }
        .onChange(of: height) { _, new in
            mapState.panelHeight = new
        }
        .onChange(of: activeShortcut) { _, kind in
            if kind != nil { planningMTR = false }
        }
        .onChange(of: layer) { _, new in
            guard new != nil else { return }
            planningMTR = false
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .half }
        }
        .onChange(of: place?.id) { _, id in
            guard id != nil, !footprint else { return }
            planningMTR = false
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .half }
        }
        .onChange(of: footprintRequest) { _, _ in
            selectFootprint(true)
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
            modeSegment(asksInChinese ? zh("地圖") : "Map", selected: !footprint, hint: asksInChinese ? zh("顯示原本地圖") : "Shows the map") {
                selectFootprint(false)
            }
            modeSegment(
                asksInChinese ? zh("足跡") : "Footprint",
                selected: footprint,
                hint: asksInChinese ? zh("只亮起走過的地方") : "Brightens only where you have walked",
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
        .background(Theme.surfaceElevated, in: Capsule())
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
            CapsuleSearchField(text: $query, placeholder: asksInChinese ? zh("搜尋地方") : "Search a place", onSubmit: {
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
                    exploreChip(asksInChinese ? zh("廁所") : "Toilet", symbol: "toilet", selected: activeShortcut == .toilet) { dismissKeyboard(); onShortcut(.toilet) }
                    exploreChip(asksInChinese ? zh("空調") : "Air-con", symbol: "snowflake", selected: activeShortcut == .airConditioned) { dismissKeyboard(); onShortcut(.airConditioned) }
                    exploreChip(asksInChinese ? zh("座位") : "Seats", symbol: "chair.lounge", selected: activeShortcut == .seating) { dismissKeyboard(); onShortcut(.seating) }
                    exploreChip(asksInChinese ? zh("港鐵") : "MTR", symbol: "tram.fill", selected: planningMTR) {
                        dismissKeyboard()
                        if planningMTR {
                            planningMTR = false
                        } else {
                            onClearShortcut()
                            planningMTR = true
                            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .half }
                        }
                    }
                    Rectangle()
                        .fill(Theme.separator)
                        .frame(width: 1, height: 22)
                        .accessibilityHidden(true)
                    exploreChip(asksInChinese ? zh("收藏") : "Saved", symbol: "bookmark", selected: layer == .saved) { dismissKeyboard(); onLayer(.saved) }
                    exploreChip(asksInChinese ? zh("我的路線") : "My routes", symbol: "point.topleft.down.to.point.bottomright.curvepath", selected: layer == .routes) { dismissKeyboard(); onLayer(.routes) }
                }
                .padding(.vertical, 1)
            }
            .scrollBounceBehavior(.basedOnSize)
            if let place, !planningMTR {
                ScrollView {
                    placeDetail(place)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            } else if planningMTR {
                MTRPlanner(chinese: asksInChinese, selectedPin: pins.first { $0.selected })
            } else if layer == .routes {
                routeList
            } else if layer == .saved && pins.isEmpty {
                layerNote(asksInChinese
                    ? zh("在「收藏」貼上 IG、小紅書或 YouTube 連結，AI 找到的地點會標示在這裡。")
                    : "Paste an IG, RedNote or YouTube link in Saves. Places the AI finds are pinned here.")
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

    @ViewBuilder
    private var routeList: some View {
        if routes.isEmpty {
            layerNote(asksInChinese
                ? zh("與 AI 規劃或在主頁儲存的路線，會在這裡顯示於地圖上。")
                : "Routes you plan with the AI or save from Home are drawn on the map from here.")
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(routes) { route in
                        let selected = route.id == selectedRouteID
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onSelectRoute(route)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Theme.brand)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(route.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Text(route.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                if selected {
                                    Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.brand)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(selected ? Theme.brandSubtle : Theme.fill.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func placeDetail(_ place: ExplorePlace) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PlacePhoto(key: place.photoKey, name: place.photoName, latitude: place.latitude, longitude: place.longitude, known: place.photo, large: true)
                .frame(height: 124)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button(action: onClosePlace) {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 30, height: 30)
                            .background(.regularMaterial, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(ExplorePress())
                    .accessibilityLabel(asksInChinese ? zh("關閉") : "Close")
                }
            VStack(alignment: .leading, spacing: 3) {
                Label(place.category, systemImage: place.symbol)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.brandText)
                Text(place.title)
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if !place.details.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(place.details, id: \.self) { detail in
                            Label(detail.text, systemImage: detail.symbol)
                                .lineLimit(2)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.top, 2)
                }
            }
            HStack(spacing: 10) {
                InkButton(asksInChinese ? zh("導航") : "Directions", symbol: "arrow.triangle.turn.up.right.diamond", size: .compact) {
                    openDirections(place)
                }
                if let link = place.link {
                    OutlineButton(asksInChinese ? zh("活動詳情") : "Details", symbol: "safari", fullWidth: true) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        openURL(link)
                    }
                }
            }
            Button {
                onPlanPlace(place)
            } label: {
                Label(asksInChinese ? zh("用 AI 規劃順路路線") : "Plan a walk with AI", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.brandText)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(.bottom, 8)
    }

    private func openDirections(_ place: ExplorePlace) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)))
        item.name = place.title
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }

    private func layerNote(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sharePresented: Binding<Bool> {
        Binding(get: { shareImage != nil }, set: { if !$0 { shareImage = nil } })
    }

    private var shareItems: [Any] {
        guard let shareImage else { return [] }
        let percent = FootprintStory.percent(shownFraction)
        let line = asksInChinese ? zh("我探索了香港的 \(percent)%") : "I've explored \(percent)% of Hong Kong"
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
            .foregroundStyle(selected ? Theme.onBrand : Theme.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(selected ? Theme.brand : Color.clear, in: Capsule())
            .overlay(Capsule().stroke(selected ? Color.clear : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(ExplorePress())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func placeRow(_ pin: WTMap.MapPin) -> some View {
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
            .background(pin.selected ? Theme.brandSubtle : Theme.fill.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                .background(Theme.surfaceElevated, in: Circle())
                .softShadow()
        }
        .buttonStyle(ExplorePress())
        .accessibilityLabel(asksInChinese ? zh("我的位置") : "My location")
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
        case .peek: 156
        case .half: 400
        case .full: 600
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
