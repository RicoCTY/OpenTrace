import CoreLocation
import FeatureAmenities
import MapKit
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem
import WTMap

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

/// A place or event the map sheet can suggest before someone picks a shortcut.
public struct MapSpot: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var meta: String
    public var symbol: String
    public var photoName: String
    public var photoKey: String
    public var photo: PhotoRef?
    public var link: URL?
    public var latitude: Double
    public var longitude: Double

    public init(id: String, title: String, subtitle: String, meta: String = "", symbol: String, photoName: String, photoKey: String, photo: PhotoRef? = nil, link: URL? = nil, latitude: Double, longitude: Double) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.meta = meta
        self.symbol = symbol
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
    var footprintRequest: Int
    var place: ExplorePlace?
    var onPlanPlace: (ExplorePlace) -> Void
    var onClosePlace: () -> Void
    var onOpenMenu: () -> Void
    var onShowRestaurants: () -> Void
    var restaurantsActive: Bool
    var spots: [MapSpot]
    var events: [MapSpot]
    var onOpenSpot: (MapSpot) -> Void
    @State private var detent = PanelDetent.peek
    @State private var footprint = false
    /// Walking line from the user to the selected place, and its length and time.
    @State private var placeRoute: [CLLocationCoordinate2D] = []
    @State private var placeWalk: (meters: Int, minutes: Int)?
    @FocusState private var searchFocused: Bool
    @State private var planningMTR = false
    @State private var keyboardUp = false
    @State private var locateToken = 0
    @State private var hereName = ""
    @State private var didCenterOnUser = false
    @State private var sheetAtTop = true
    /// How far the finger has pulled the sheet. Positive lowers it.
    @State private var sheetDrag: CGFloat = 0
    @State private var sheetDragActive = false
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
        footprintRequest: Int = 0,
        place: ExplorePlace? = nil,
        onPlanPlace: @escaping (ExplorePlace) -> Void = { _ in },
        onClosePlace: @escaping () -> Void = {},
        onOpenMenu: @escaping () -> Void = {},
        onShowRestaurants: @escaping () -> Void = {},
        restaurantsActive: Bool = false,
        spots: [MapSpot] = [],
        events: [MapSpot] = [],
        onOpenSpot: @escaping (MapSpot) -> Void = { _ in }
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
        self.footprintRequest = footprintRequest
        self.place = place
        self.onPlanPlace = onPlanPlace
        self.onClosePlace = onClosePlace
        self.onOpenMenu = onOpenMenu
        self.onShowRestaurants = onShowRestaurants
        self.restaurantsActive = restaurantsActive
        self.spots = spots
        self.events = events
        self.onOpenSpot = onOpenSpot
    }

    public var body: some View {
        GeometryReader { geo in
            let restingHeight = sheetHeight(in: geo.size.height)
            let panelHeight = draggedHeight(resting: restingHeight, total: geo.size.height)
            ZStack(alignment: .bottom) {
            MapCanvas(
                state: $mapState,
                pins: footprint ? [] : pins,
                route: footprint ? [] : (route.isEmpty ? placeRoute : route),
                focusToken: mapState.focusToken,
                bottomInset: restingHeight,
                locateToken: locateToken,
                showsFootprint: footprint,
                footprintRevision: mapState.visitedCells.count,
                onSelect: { id in
                    if let id { onSelectPin(id) }
                },
                onUserZoom: collapseForZoom
            )
            .ignoresSafeArea()
            if keyboardUp {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture(perform: dismissKeyboard)
                    .accessibilityLabel(asksInChinese ? zh("關閉鍵盤") : "Dismiss keyboard")
                    .accessibilityAddTraits(.isButton)
            }
            VStack(spacing: 10) {
                if let warning {
                    Label(warning.name, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(warning.blocksOutdoor ? Color.black : Theme.warningFill, in: Capsule())
                        .foregroundStyle(warning.blocksOutdoor ? Color.white : Color.black)
                }
                if let placeWalk, place != nil, !footprint {
                    walkLabel(placeWalk)
                }
                Spacer()
            }
            .padding(.top, topInset + 8)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .opacity(detent == .full ? 0 : 1)
            BottomPanel(detent: $detent, dragOnlyHandle: detent == .full, ownsDrag: true, onHandleTap: toggleSheet) {
                VStack(alignment: .leading, spacing: 12) {
                    sheetHeader
                    Group {
                        if footprint {
                            FootprintBoard(marks: districtMarks, fraction: shownFraction, chinese: asksInChinese, onShare: shareFootprint, canScroll: detent == .full && sheetDrag <= 0, onAtTop: { sheetAtTop = $0 })
                        } else {
                            mapPanel
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(height: panelHeight, alignment: .top)
            .clipped()
            // The sheet runs on down to the screen edge, so the glass tab bar sits on it, not on the map.
            .background(alignment: .bottom) {
                Theme.surface
                    .frame(height: 240)
                    .offset(y: 240)
                    .allowsHitTesting(false)
            }
            .simultaneousGesture(sheetDragGesture(total: geo.size.height))
        }
        .overlay(alignment: .bottomTrailing) {
            locateButton
            .padding(.trailing, 16)
            .padding(.bottom, panelHeight + 16)
            .opacity(detent == .full ? 0 : 1)
            .allowsHitTesting(detent != .full)
            .accessibilityHidden(detent == .full)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: detent)
        .onAppear {
            mapState.panelHeight = panelHeight
            guard !didCenterOnUser else { return }
            didCenterOnUser = true
            locateToken = 1
        }
        .onChange(of: panelHeight) { _, new in
            mapState.panelHeight = new
        }
        .onChange(of: activeShortcut) { _, kind in
            if kind != nil {
                planningMTR = false
                footprint = false
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .half }
            } else if !restaurantsActive, place == nil {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .peek }
            }
        }
        .onChange(of: restaurantsActive) { _, active in
            if active {
                planningMTR = false
                footprint = false
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .half }
            } else if activeShortcut == nil, place == nil {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .peek }
            }
        }
        .onChange(of: place?.id) { _, id in
            if id == nil {
                guard activeShortcut == nil, !restaurantsActive, !planningMTR else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .peek }
                return
            }
            planningMTR = false
            footprint = false
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .half }
        }
        .task(id: locationKey) { await resolveHere() }
        .task(id: place?.id) { await loadWalk(to: place) }
        .onChange(of: searchFocused) { _, focused in
            guard focused, detent == .peek else { return }
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .half }
        }
        .onChange(of: footprintRequest) { _, _ in
            selectFootprint(true)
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
    }

    private var asksInChinese: Bool {
        locale.language.languageCode == .chinese
    }

    /// The sheet's top row: "Where to?" while browsing, or the title of what is open with a way back.
    @ViewBuilder
    private var sheetHeader: some View {
        if browsing {
            HStack(spacing: 10) {
                searchField
                if !weatherText.isEmpty {
                    WeatherPill(weatherText, warning: warning != nil)
                }
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                Text(panelTitle)
                    .font(Theme.sheetTitle)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(minHeight: 44, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button(action: closeCurrent) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(Theme.fill, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(ExplorePress())
                .accessibilityLabel(asksInChinese ? zh("關閉") : "Close")
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: toggleSheet)
        }
    }

    /// Nothing is selected, filtered or open, so the sheet offers search and suggestions.
    private var browsing: Bool {
        place == nil && !footprint && !planningMTR && !restaurantsActive && activeShortcut == nil && pins.isEmpty
    }

    private func closeCurrent() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        dismissKeyboard()
        if footprint {
            selectFootprint(false)
        } else if planningMTR {
            planningMTR = false
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .peek }
        } else if place != nil, restaurantsActive || activeShortcut != nil {
            onClosePlace()
        } else {
            query = ""
            onClearShortcut()
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .peek }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            TextField(asksInChinese ? zh("想去哪裡？") : "Where to?", text: $query)
                .font(.body.weight(.medium))
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit {
                    dismissKeyboard()
                    onSearch(query)
                }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(asksInChinese ? zh("清除") : "Clear")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// Black label floating over the map, like a trip time on a ride app.
    private func walkLabel(_ walk: (meters: Int, minutes: Int)) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "figure.walk")
            Text(walkText(walk))
                .monospacedDigit()
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(Color.black, in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
        .accessibilityElement(children: .combine)
    }

    private func walkText(_ walk: (meters: Int, minutes: Int)) -> String {
        let distance = walk.meters >= 1_000 ? String(format: "%.1f km", Double(walk.meters) / 1_000) : "\(walk.meters) m"
        return asksInChinese ? zh("步行 \(walk.minutes) 分鐘 · \(distance)") : "\(walk.minutes) min walk · \(distance)"
    }

    /// Asks Apple Maps for a walking line from the user to the place, so the map shows how to get there.
    private func loadWalk(to place: ExplorePlace?) async {
        placeRoute = []
        placeWalk = nil
        guard let place, let origin = mapState.userCoordinate else { return }
        let destination = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        let straight = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
            .distance(from: CLLocation(latitude: destination.latitude, longitude: destination.longitude))
        guard straight > 40 else { return }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = .walking
        guard let found = try? await MKDirections(request: request).calculate().routes.first,
              !Task.isCancelled, self.place?.id == place.id else { return }
        var points = Array(repeating: CLLocationCoordinate2D(), count: found.polyline.pointCount)
        found.polyline.getCoordinates(&points, range: NSRange(location: 0, length: found.polyline.pointCount))
        placeRoute = points
        placeWalk = (Int(found.distance.rounded()), max(1, Int((found.expectedTravelTime / 60).rounded())))
        mapState.show(mapState.region)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !searchNotice.isEmpty {
                    Text(searchNotice)
                        .font(.subheadline)
                        .foregroundStyle(Theme.danger)
                }
                if let place, !planningMTR {
                    placeDetail(place)
                } else if planningMTR {
                    MTRPlanner(chinese: asksInChinese, selectedPin: pins.first { $0.selected })
                } else if showingResults {
                    quickActions
                    resultList
                } else {
                    quickActions
                    suggestions
                }
            }
            .padding(.bottom, 12)
        }
        .scrollDisabled(detent != .full || sheetDrag > 0)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentOffset.y + geo.contentInsets.top <= 1
        } action: { _, atTop in
            sheetAtTop = atTop
        }
    }

    /// The sheet follows the finger, then rests at the short bar, halfway, or fully open.
    private func sheetDragGesture(total: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                let dy = value.translation.height
                if abs(value.translation.width) > abs(dy), !sheetDragActive { return }
                if detent == .full, !sheetAtTop, !sheetDragActive { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    sheetDragActive = true
                    sheetDrag = dy
                }
            }
            .onEnded { value in
                guard sheetDragActive else { return }
                let resting = sheetHeight(in: total)
                let projected = min(total, max(Self.shortSheet, resting - value.predictedEndTranslation.height))
                let stops: [(PanelDetent, CGFloat)] = [(.peek, Self.shortSheet), (.half, Self.halfSheet), (.full, total)]
                let next = stops.min { abs($0.1 - projected) < abs($1.1 - projected) }?.0 ?? detent
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
                    detent = next
                    sheetDrag = 0
                    sheetDragActive = false
                }
            }
    }

    private func draggedHeight(resting: CGFloat, total: CGFloat) -> CGFloat {
        min(total, max(Self.shortSheet, resting - sheetDrag))
    }

    private func toggleSheet() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let next: PanelDetent = switch detent {
        case .peek: .half
        case .half: .full
        case .full: .half
        }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = next }
    }

    private func collapseForZoom() {
        guard detent != .peek else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .peek }
    }

    private var showingResults: Bool {
        restaurantsActive || activeShortcut != nil || !pins.isEmpty
    }

    private var panelTitle: String {
        if let place, !planningMTR { return place.title }
        if restaurantsActive { return asksInChinese ? zh("餐廳") : "Restaurants" }
        if activeShortcut == .toilet { return asksInChinese ? zh("5 公里內的廁所") : "Toilets within 5 km" }
        if activeShortcut == .airConditioned { return asksInChinese ? zh("空調") : "Air-con" }
        if activeShortcut == .seating { return asksInChinese ? zh("座位") : "Seats" }
        if activeShortcut == .shelter { return asksInChinese ? zh("避暑") : "Shelter" }
        if planningMTR { return asksInChinese ? zh("港鐵") : "MTR" }
        if !pins.isEmpty { return asksInChinese ? zh("搜尋結果") : "Results" }
        if !hereName.isEmpty { return hereName }
        if !areaLabel.isEmpty, !areaLabel.contains("·") { return areaLabel }
        return asksInChinese ? zh("香港") : "Hong Kong"
    }

    private var featuredSpot: MapSpot? { spots.first ?? events.first }

    private var railPlaces: [MapSpot] {
        spots.isEmpty ? [] : Array(spots.dropFirst())
    }

    private var railEvents: [MapSpot] {
        guard !events.isEmpty else { return [] }
        return spots.isEmpty ? Array(events.dropFirst()) : events
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let featuredSpot {
                featuredCard(featuredSpot)
                seeMore
            }
            if !railPlaces.isEmpty {
                spotRail(asksInChinese ? zh("附近地方") : "Places around you", spots: railPlaces)
            }
            if !railEvents.isEmpty {
                spotRail(asksInChinese ? zh("附近活動") : "Happening nearby", spots: railEvents)
            }
            if featuredSpot == nil {
                Text(asksInChinese ? zh("附近的地方和活動會顯示在這裡") : "Places and events nearby will show up here")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private func featuredCard(_ spot: MapSpot) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismissKeyboard()
            onOpenSpot(spot)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                PlacePhoto(key: spot.photoKey, name: spot.photoName, latitude: spot.latitude, longitude: spot.longitude, known: spot.photo)
                    .frame(maxWidth: .infinity)
                    .frame(height: 196)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(spot.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Text([spot.subtitle, spot.meta].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spot.title)
    }

    private var seeMore: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .full }
        } label: {
            HStack(spacing: 4) {
                Text(asksInChinese ? zh("查看更多") : "See more")
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(Theme.fill, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func spotRail(_ title: String, spots: [MapSpot]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(spots) { spot in
                        spotCard(spot)
                    }
                }
            }
            .scrollClipDisabled()
            .scrollDisabled(false)
        }
    }

    private func spotCard(_ spot: MapSpot) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismissKeyboard()
            onOpenSpot(spot)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                PlacePhoto(key: spot.photoKey, name: spot.photoName, latitude: spot.latitude, longitude: spot.longitude, known: spot.photo)
                    .frame(width: 196, height: 118)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(spot.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text([spot.subtitle, spot.meta].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(8)
            .frame(width: 212, alignment: .leading)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spot.title)
    }

    private var resultList: some View {
        VStack(spacing: 0) {
            if pins.isEmpty, searchNotice.isEmpty {
                Text(asksInChinese ? zh("地圖上暫時沒有結果") : "Nothing on the map yet")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(pins) { pin in
                placeRow(pin)
            }
        }
    }

    /// Shortcut chips inside the sheet, under "Where to?".
    private var quickActions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                mapChip(asksInChinese ? zh("餐廳") : "Restaurants", symbol: "fork.knife", selected: restaurantsActive) {
                    planningMTR = false
                    onShowRestaurants()
                }
                mapChip(asksInChinese ? zh("廁所") : "Toilets", symbol: "toilet", selected: activeShortcut == .toilet) {
                    onShortcut(.toilet)
                }
                mapChip(asksInChinese ? zh("空調") : "Air-con", symbol: "snowflake", selected: activeShortcut == .airConditioned) {
                    onShortcut(.airConditioned)
                }
                mapChip(asksInChinese ? zh("座位") : "Seats", symbol: "chair.lounge", selected: activeShortcut == .seating) {
                    onShortcut(.seating)
                }
                mapChip(asksInChinese ? zh("足跡") : "Footprint", symbol: "shoeprints.fill", selected: footprint) {
                    selectFootprint(true)
                }
                mapChip(asksInChinese ? zh("港鐵") : "MTR", symbol: "tram.fill", selected: planningMTR) {
                    if planningMTR {
                        planningMTR = false
                    } else {
                        onClearShortcut()
                        planningMTR = true
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { detent = .full }
                    }
                }
            }
        }
        .scrollClipDisabled()
    }

    private func mapChip(_ title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismissKeyboard()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Theme.onInk : Theme.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(selected ? Theme.ink : Theme.fill, in: Capsule())
        }
        .buttonStyle(ExplorePress())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var locationKey: String {
        guard let coordinate = mapState.userCoordinate else { return "" }
        return String(format: "%.3f,%.3f", coordinate.latitude, coordinate.longitude)
    }

    private func resolveHere() async {
        guard let coordinate = mapState.userCoordinate else { return }
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return }
        let name = mark.subLocality ?? mark.locality ?? mark.name ?? ""
        if !name.isEmpty { hereName = name }
    }

    /// The selected place: what it is, how far, one main action and a quieter way out to Maps.
    private func placeDetail(_ place: ExplorePlace) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(place.category, systemImage: place.symbol)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    if let placeWalk {
                        Text(walkText(placeWalk))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                    }
                    ForEach(place.details, id: \.self) { detail in
                        Label(detail.text, systemImage: detail.symbol)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                PlacePhoto(key: place.photoKey, name: place.photoName, latitude: place.latitude, longitude: place.longitude, known: place.photo, large: true)
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            InkButton(asksInChinese ? zh("規劃步行路線") : "Plan a walk here", symbol: "figure.walk") {
                onPlanPlace(place)
            }
            HStack(spacing: 10) {
                OutlineButton(asksInChinese ? zh("在地圖 App 導航") : "Directions in Maps", symbol: "arrow.triangle.turn.up.right.diamond", fullWidth: true) {
                    openDirections(place)
                }
                if let link = place.link {
                    OutlineButton(asksInChinese ? zh("活動詳情") : "Details", symbol: "safari", fullWidth: true) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        openURL(link)
                    }
                }
            }
        }
        .padding(.bottom, 8)
    }

    private func openDirections(_ place: ExplorePlace) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)))
        item.name = place.title
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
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

    private func placeRow(_ pin: WTMap.MapPin) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismissKeyboard()
            onSelectPin(pin.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: pin.symbol.isEmpty ? "mappin" : pin.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                Text(pin.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .overlay(alignment: .bottom) { Hairline() }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pin.title)
        .accessibilityAddTraits(pin.selected ? .isSelected : [])
    }

    private var locateButton: some View {
        Button(action: locate) {
            Image(systemName: "location.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, height: 44)
                .background(Theme.surface, in: Circle())
                .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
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

    /// Tall enough for the handle and "Where to?".
    private static let shortSheet: CGFloat = 104
    private static let halfSheet: CGFloat = 330

    /// Collapsed bar, the short open sheet, then a sheet that covers the search row.
    private func sheetHeight(in total: CGFloat) -> CGFloat {
        switch detent {
        case .peek: Self.shortSheet
        case .half: Self.halfSheet
        case .full: total
        }
    }
}

private struct ExplorePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(duration: 0.22), value: configuration.isPressed)
    }
}
