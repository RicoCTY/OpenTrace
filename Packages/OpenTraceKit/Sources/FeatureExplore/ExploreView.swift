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
    @State private var placeContact = PlaceContact()
    /// MTR and bus rides to the open place, and which way to go the user picked (nil follows the fastest).
    @State private var transitOptions: [TravelOption] = []
    @State private var transitLoading = false
    @State private var travelChoice: String?
    /// "See more" lists every nearby place and event in the sheet.
    @State private var showingAll = false
    /// Natural heights of the sheet's title row and content, so the sheet can fit what it shows.
    @State private var headerHeight: CGFloat = 44
    @State private var contentHeight: CGFloat = 0
    @State private var tapGate = SheetTapGate()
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
                route: footprint ? [] : (route.isEmpty ? placePath : route),
                focusToken: mapState.focusToken,
                topInset: place == nil ? Self.topControlsHeight : 60,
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
                if place == nil {
                    searchField
                        .padding(.horizontal, 12)
                    quickActions
                        .contentMargins(.horizontal, 12, for: .scrollContent)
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
                    if let place, !footprint, let option = chosenOption(for: place) {
                        tripLabel(option)
                    }
                }
                .allowsHitTesting(false)
                Spacer()
            }
            .padding(.top, topInset + 8)
            .frame(maxWidth: .infinity)
            .opacity(detent == .full ? 0 : 1)
            .allowsHitTesting(detent != .full)
            .accessibilityHidden(detent == .full)
            BottomPanel(detent: $detent, dragOnlyHandle: detent == .full, ownsDrag: true, onHandleTap: toggleSheet) {
                VStack(alignment: .leading, spacing: 12) {
                    sheetHeader
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                    mapPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .environment(\.sheetTapGate, tapGate)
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
            VStack(spacing: 10) {
                if place == nil {
                    footprintButton
                }
                locateButton
            }
            .padding(.trailing, 16)
            .padding(.bottom, panelHeight + 16)
            .opacity(detent == .full || keyboardUp ? 0 : 1)
            .allowsHitTesting(detent != .full && !keyboardUp)
            .accessibilityHidden(detent == .full || keyboardUp)
        }
        .ignoresSafeArea(.keyboard)
        .animation(sheetAnimation, value: detent)
        .animation(sheetAnimation, value: contentHeight)
        .onAppear {
            mapState.panelHeight = panelHeight
            if let place { open(place) }
            guard !didCenterOnUser else { return }
            didCenterOnUser = true
            locateToken = 1
        }
        .onChange(of: panelHeight) { _, new in
            mapState.panelHeight = new
        }
        .onChange(of: activeShortcut) { _, kind in
            if kind != nil {
                showingAll = false
                footprint = false
                withAnimation(sheetAnimation) { detent = .half }
            } else if !restaurantsActive, place == nil {
                withAnimation(sheetAnimation) { detent = .peek }
            }
        }
        .onChange(of: restaurantsActive) { _, active in
            if active {
                showingAll = false
                footprint = false
                withAnimation(sheetAnimation) { detent = .half }
            } else if activeShortcut == nil, place == nil {
                withAnimation(sheetAnimation) { detent = .peek }
            }
        }
        .onChange(of: place?.id) { _, id in
            if id == nil {
                guard activeShortcut == nil, !restaurantsActive, !showingAll else { return }
                withAnimation(sheetAnimation) { detent = .peek }
                return
            }
            footprint = false
            if let place { open(place) }
        }
        .task(id: locationKey) { await resolveHere() }
        .task(id: place?.id) { await loadWalk(to: place) }
        .task(id: place?.id) { await loadContact(for: place) }
        .task(id: place?.id) { await loadTransit(to: place) }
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
            mapState.footprintAreas = loaded.areas
        }
        .task(priority: .utility) { await TravelPlanner.warmUp() }
        .task(id: place?.id) { await keepLiveTimesFresh() }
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

    /// The sheet's top row: where the user is while browsing, or the title of what is open with a way back.
    private var sheetHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if browsing {
                    Label(asksInChinese ? zh("目前位置") : "Current location", systemImage: "location.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                Text(panelTitle)
                    .font(Theme.sheetTitle)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(minHeight: 44, alignment: .leading)
            Spacer(minLength: 8)
            if browsing {
                if !weatherText.isEmpty {
                    WeatherPill(weatherText, warning: warning != nil)
                }
            } else {
                Button(action: closeCurrent) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(Theme.fill, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(SheetTap())
                .accessibilityLabel(asksInChinese ? zh("關閉") : "Close")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: toggleSheet)
    }

    /// Nothing is selected, filtered or open, so the sheet offers search and suggestions.
    private var browsing: Bool {
        place == nil && !footprint && !showingAll && !restaurantsActive && activeShortcut == nil && pins.isEmpty
    }

    /// Half sheet with the map zoomed in close, so the pin sits in the open map above the sheet.
    private func open(_ place: ExplorePlace) {
        withAnimation(sheetAnimation) { detent = .half }
        mapState.show(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
            latitudinalMeters: 450,
            longitudinalMeters: 450
        ), overRoute: true)
    }

    private func closeCurrent() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        dismissKeyboard()
        if footprint {
            selectFootprint(false)
        } else if showingAll, place == nil {
            showingAll = false
            withAnimation(sheetAnimation) { detent = .half }
        } else if place != nil, restaurantsActive || activeShortcut != nil {
            onClosePlace()
        } else {
            query = ""
            onClearShortcut()
            withAnimation(sheetAnimation) { detent = .peek }
        }
    }

    /// Home's capsule search, on white so it reads over the map.
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            TextField(asksInChinese ? zh("想去哪裡？") : "Where to?", text: $query)
                .font(.body)
                .submitLabel(.search)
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
        .frame(height: 46)
        .background(Theme.surface, in: Capsule())
        .shadow(color: .black.opacity(0.14), radius: 8, y: 2)
    }

    /// Black label floating over the map, like a trip time on a ride app.
    private func tripLabel(_ option: TravelOption) -> some View {
        let (symbol, text): (String, String) = switch option.mode {
        case .walk(let meters):
            ("figure.walk", walkText((meters, option.minutes)))
        case .mtr:
            ("tram.fill", asksInChinese ? zh("港鐵約 \(option.minutes) 分鐘") : "\(option.minutes) min by MTR")
        case .bus(let ride):
            ("bus.fill", asksInChinese ? zh("九巴 \(ride.route) 約 \(option.minutes) 分鐘") : "\(option.minutes) min on KMB \(ride.route)")
        }
        return HStack(spacing: 6) {
            Image(systemName: symbol)
            Text(text)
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
        let distance = distanceText(walk.meters)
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
    }

    private func selectFootprint(_ on: Bool) {
        guard footprint != on else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        dismissKeyboard()
        withAnimation(sheetAnimation) {
            footprint = on
            if on { detent = .half }
        }
        if on { mapState.show(footprintRegion, overRoute: true) }
    }

    /// Fits everything walked so far, or all of Hong Kong before the first walk.
    private var footprintRegion: MKCoordinateRegion {
        let boxes = mapState.visitedCells.map(Geohash.bounds)
        guard let minLat = boxes.map(\.minLat).min(), let maxLat = boxes.map(\.maxLat).max(),
              let minLon = boxes.map(\.minLon).min(), let maxLon = boxes.map(\.maxLon).max() else { return MapState.hongKong }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(latitudeDelta: max(0.02, (maxLat - minLat) * 1.4), longitudeDelta: max(0.02, (maxLon - minLon) * 1.4))
        )
    }

    /// Frames one district and lowers the sheet so the map shows it.
    private func showDistrict(_ mark: DistrictMark) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard let area = mapState.footprintAreas.first(where: { $0.id == mark.id }) else { return }
        let points = area.rings.flatMap { $0 }
        guard let minLat = points.map(\.latitude).min(), let maxLat = points.map(\.latitude).max(),
              let minLon = points.map(\.longitude).min(), let maxLon = points.map(\.longitude).max() else { return }
        withAnimation(sheetAnimation) { detent = .peek }
        mapState.show(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(latitudeDelta: (maxLat - minLat) * 1.15, longitudeDelta: (maxLon - minLon) * 1.15)
        ), overRoute: true)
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
                Group {
                    if footprint {
                        FootprintBoard(marks: districtMarks, fraction: shownFraction, chinese: asksInChinese, onShare: shareFootprint, onSelectDistrict: showDistrict)
                    } else if let place {
                        placeDetail(place)
                    } else if showingAll {
                        allSpotsList
                    } else if showingResults {
                        resultList
                    } else {
                        suggestions
                    }
                }
                .id(sheetContentKey)
                .transition(.opacity.combined(with: .offset(y: 10)))
            }
            .padding(.bottom, 12)
            .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: sheetContentKey)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollDisabled(sheetDrag > 0 || (detent != .full && place == nil))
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
                if detent == .full || place != nil, !sheetAtTop, !sheetDragActive { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                tapGate.dragging = true
                withTransaction(transaction) {
                    sheetDragActive = true
                    sheetDrag = dy
                }
            }
            .onEnded { value in
                tapGate.dragEnded()
                guard sheetDragActive else { return }
                let resting = sheetHeight(in: total)
                let projected = min(maxSheet(total), max(Self.shortSheet, resting - value.predictedEndTranslation.height))
                var stops: [(PanelDetent, CGFloat)] = [(.peek, Self.shortSheet), (.half, fittedHeight(total))]
                if place == nil { stops.append((.full, total)) }
                let next = stops.min { abs($0.1 - projected) < abs($1.1 - projected) }?.0 ?? detent
                if next != detent { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7) }
                withAnimation(sheetAnimation) {
                    detent = next
                    sheetDrag = 0
                    sheetDragActive = false
                }
            }
    }

    /// Follows the finger, and past the top or bottom stop gives way less and less, like a system sheet.
    private func draggedHeight(resting: CGFloat, total: CGFloat) -> CGFloat {
        let raw = resting - sheetDrag
        let top = maxSheet(total)
        if raw > top { return min(total, top + Self.rubberBand(raw - top)) }
        if raw < Self.shortSheet { return Self.shortSheet - Self.rubberBand(Self.shortSheet - raw) }
        return raw
    }

    private static func rubberBand(_ overshoot: CGFloat) -> CGFloat {
        let limit: CGFloat = 60
        return limit * (1 - 1 / (overshoot / limit * 0.55 + 1))
    }

    private var sheetAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.86)
    }

    /// Changes whenever the sheet switches what it shows, so the content cross-fades instead of jumping.
    private var sheetContentKey: String {
        if footprint { return "footprint" }
        if let place { return "place-\(place.id)" }
        if showingAll { return "all" }
        if restaurantsActive { return "restaurants" }
        if let activeShortcut { return "shortcut-\(activeShortcut.rawValue)" }
        if !pins.isEmpty { return "results" }
        return "browse"
    }

    /// A place has little to show, so its sheet stops at the height its details need.
    private func maxSheet(_ total: CGFloat) -> CGFloat {
        place == nil ? total : fittedHeight(total)
    }

    /// The open sheet is as tall as what it shows, from the short bar up to most of the screen.
    private func fittedHeight(_ total: CGFloat) -> CGFloat {
        guard contentHeight > 0 else { return Self.halfSheet }
        // Handle row and its spacing, the title row, the gap under it, and the sheet's bottom padding.
        let natural = 36 + headerHeight + 12 + contentHeight + 12
        return min(max(natural, Self.shortSheet + 60), total * Self.maxFitted)
    }

    private func toggleSheet() {
        guard tapGate.allowsTap else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let next: PanelDetent = switch detent {
        case .peek: .half
        case .half: place == nil ? .full : .peek
        case .full: .half
        }
        withAnimation(sheetAnimation) { detent = next }
    }

    private func collapseForZoom() {
        guard detent != .peek else { return }
        withAnimation(sheetAnimation) { detent = .peek }
    }

    private var showingResults: Bool {
        restaurantsActive || activeShortcut != nil || !pins.isEmpty
    }

    private var panelTitle: String {
        if footprint { return asksInChinese ? zh("我的足跡") : "My footprint" }
        if let place { return place.title }
        if restaurantsActive { return asksInChinese ? zh("餐廳") : "Restaurants" }
        if activeShortcut == .toilet { return asksInChinese ? zh("5 公里內的廁所") : "Toilets within 5 km" }
        if activeShortcut == .airConditioned { return asksInChinese ? zh("空調") : "Air-con" }
        if activeShortcut == .seating { return asksInChinese ? zh("座位") : "Seats" }
        if activeShortcut == .shelter { return asksInChinese ? zh("避暑") : "Shelter" }
        if showingAll { return asksInChinese ? zh("附近") : "Nearby" }
        if !pins.isEmpty { return asksInChinese ? zh("搜尋結果") : "Results" }
        if !hereName.isEmpty { return hereName }
        if !areaLabel.isEmpty, !areaLabel.contains("·") { return areaLabel }
        return asksInChinese ? zh("香港") : "Hong Kong"
    }

    private var featuredSpot: MapSpot? { spots.first ?? events.first }

    private var railPlaces: [MapSpot] {
        Array(spots.dropFirst().prefix(Self.railLength))
    }

    private var railEvents: [MapSpot] {
        Array((spots.isEmpty ? events.dropFirst() : events[...]).prefix(Self.railLength))
    }

    /// Rails stay short; "See more" lists the rest.
    private static let railLength = 8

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
        .buttonStyle(SheetTap())
        .accessibilityLabel(spot.title)
    }

    private var seeMore: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(sheetAnimation) {
                showingAll = true
                detent = .full
            }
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
        .buttonStyle(SheetTap())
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
        .buttonStyle(SheetTap())
        .accessibilityLabel(spot.title)
    }

    /// Every nearby place, then every nearby event, as rows.
    private var allSpotsList: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !spots.isEmpty {
                spotList(asksInChinese ? zh("附近地方") : "Places around you", spots: spots)
            }
            if !events.isEmpty {
                spotList(asksInChinese ? zh("附近活動") : "Happening nearby", spots: events)
            }
        }
    }

    private func spotList(_ title: String, spots: [MapSpot]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(spots) { spot in
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showingAll = false
                    onOpenSpot(spot)
                } label: {
                    HStack(spacing: 12) {
                        PlacePhoto(key: spot.photoKey, name: spot.photoName, latitude: spot.latitude, longitude: spot.longitude, known: spot.photo)
                            .frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(spot.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text([spot.subtitle, spot.meta].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SheetTap())
                .accessibilityLabel(spot.title)
            }
        }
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

    /// Shortcut chips floating under the search bar; each one puts its places on the map.
    private var quickActions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                mapChip(asksInChinese ? zh("餐廳") : "Restaurants", symbol: "fork.knife", selected: restaurantsActive) {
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
            // Home's filter tabs: semibold text, light blue capsule when picked; white so they read over the map.
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.brandText)
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(selected ? Theme.brandText : Theme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(selected ? Theme.brandSubtle : Theme.surface, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            .contentShape(Capsule())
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

    /// The selected place, short enough for the half sheet: what it is, how far, its address and phone.
    private func placeDetail(_ place: ExplorePlace) -> some View {
        let rows = place.details.filter { !Self.distanceSymbols.contains($0.symbol) && $0.symbol != "mappin.and.ellipse" }
        let knownAddress = place.details.first { $0.symbol == "mappin.and.ellipse" }?.text ?? ""
        let contact = placeContact.id == place.id ? placeContact : nil
        let address = knownAddress.isEmpty ? contact?.address ?? "" : knownAddress
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(place.category, systemImage: place.symbol)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    if let walk = shownWalk(to: place) {
                        Text(asksInChinese ? zh("距離 \(distanceText(walk.meters))") : "\(distanceText(walk.meters)) away")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
                PlacePhoto(key: place.photoKey, name: place.photoName, latitude: place.latitude, longitude: place.longitude, known: place.photo)
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 0) {
                if !address.isEmpty {
                    infoRow(address, symbol: "mappin.and.ellipse")
                } else if contact == nil {
                    infoRow(asksInChinese ? zh("正在查找地址…") : "Finding the address…", symbol: "mappin.and.ellipse", secondary: true)
                } else {
                    infoRow(asksInChinese ? zh("未有地址") : "No address listed", symbol: "mappin.and.ellipse", secondary: true)
                }
                if let phone = contact?.phone, !phone.isEmpty {
                    Hairline()
                    linkRow(phone, symbol: "phone.fill", url: URL(string: "tel:" + phone.filter { $0.isNumber || $0 == "+" }))
                }
                ForEach(rows, id: \.self) { detail in
                    Hairline()
                    infoRow(detail.text, symbol: detail.symbol)
                }
                if let link = place.link {
                    Hairline()
                    linkRow(link.host() ?? link.absoluteString, symbol: "safari", url: link)
                }
            }
            .padding(.horizontal, 14)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            let options = travelOptions(for: place)
            if !options.isEmpty {
                TravelOptionsBlock(
                    options: options,
                    selectedID: chosenOption(for: place)?.id ?? "",
                    loading: transitLoading,
                    chinese: asksInChinese,
                    onSelect: chooseTravel
                )
            }
        }
        .padding(.bottom, 8)
    }

    /// Walking, plus any MTR or bus ride that saves a few minutes over it, fastest first.
    private func travelOptions(for place: ExplorePlace) -> [TravelOption] {
        guard let walk = shownWalk(to: place) else { return [] }
        let walking = TravelOption(mode: .walk(meters: walk.meters), minutes: walk.minutes)
        let quicker = transitOptions.filter { $0.minutes + 3 < walk.minutes }
        return ([walking] + quicker).sorted { $0.minutes < $1.minutes }
    }

    private func chosenOption(for place: ExplorePlace) -> TravelOption? {
        let options = travelOptions(for: place)
        return options.first { $0.id == travelChoice } ?? options.first
    }

    /// The line drawn to the open place: Apple's street route on foot, the stations by MTR, none for a bus.
    private var placePath: [CLLocationCoordinate2D] {
        guard let place, let origin = mapState.userCoordinate, let option = chosenOption(for: place) else { return placeRoute }
        if case .walk = option.mode { return placeRoute }
        return option.path(from: origin, to: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude))
    }

    private func chooseTravel(_ option: TravelOption) {
        travelChoice = option.id
        mapState.show(mapState.region)
    }

    /// Next-train and next-bus times go stale fast, so they refresh every 30 seconds while the place is open.
    private func keepLiveTimesFresh() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, place != nil, !transitOptions.isEmpty else { continue }
            let refreshed = await TravelPlanner.refreshLive(transitOptions)
            guard !Task.isCancelled else { return }
            transitOptions = refreshed
        }
    }

    private func loadTransit(to place: ExplorePlace?) async {
        transitOptions = []
        travelChoice = nil
        transitLoading = false
        guard let place, let origin = mapState.userCoordinate else { return }
        let destination = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        let meters = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
            .distance(from: CLLocation(latitude: destination.latitude, longitude: destination.longitude))
        guard meters > TravelPlanner.walkOnlyMeters else { return }
        transitLoading = true
        let found = await TravelPlanner.transit(from: origin, to: destination)
        guard !Task.isCancelled, self.place?.id == place.id else { return }
        transitOptions = found
        transitLoading = false
    }

    /// Walking and distance details are shown under the category, so the rows skip them.
    private static let distanceSymbols: Set<String> = ["figure.walk", "location"]

    /// The Apple Maps walk once it arrives; until then a straight-line guess from where the user is.
    private func shownWalk(to place: ExplorePlace) -> (meters: Int, minutes: Int)? {
        if let placeWalk { return placeWalk }
        guard let origin = mapState.userCoordinate else { return nil }
        let meters = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
            .distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude))
        return (Int(meters.rounded()), max(1, Int((meters * 1.3 / 75).rounded())))
    }

    private func distanceText(_ meters: Int) -> String {
        meters >= 1_000 ? String(format: "%.1f km", Double(meters) / 1_000) : "\(meters) m"
    }

    private func infoRow(_ text: String, symbol: String, secondary: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(secondary ? Theme.textSecondary : Theme.textPrimary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func linkRow(_ text: String, symbol: String, url: URL?) -> some View {
        if let url {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                openURL(url)
            } label: {
                HStack(spacing: 8) {
                    infoRow(text, symbol: symbol)
                        .foregroundStyle(Theme.brandText)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(SheetTap())
        } else {
            infoRow(text, symbol: symbol)
        }
    }

    /// Looks the place up in Apple Maps for its phone number and street address.
    private func loadContact(for place: ExplorePlace?) async {
        guard let place else { return }
        if let known = Self.contacts[place.id] {
            placeContact = known
            return
        }
        let target = CLLocation(latitude: place.latitude, longitude: place.longitude)
        var contact = PlaceContact(id: place.id)
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = place.photoName.isEmpty ? place.title : place.photoName
        request.region = MKCoordinateRegion(center: target.coordinate, latitudinalMeters: 1_000, longitudinalMeters: 1_000)
        request.resultTypes = .pointOfInterest
        let items = (try? await MKLocalSearch(request: request).start().mapItems) ?? []
        let match = items
            .compactMap { item in item.placemark.location.map { (item, $0.distance(from: target)) } }
            .filter { $0.1 < 250 }
            .min { $0.1 < $1.1 }?.0
        if let match {
            contact.address = Self.address(of: match.placemark)
            contact.phone = match.phoneNumber ?? ""
        }
        if contact.address.isEmpty, let mark = try? await CLGeocoder().reverseGeocodeLocation(target).first {
            contact.address = Self.address(of: mark)
        }
        guard !Task.isCancelled, self.place?.id == place.id else { return }
        if !contact.address.isEmpty || !contact.phone.isEmpty { Self.contacts[place.id] = contact }
        placeContact = contact
    }

    /// Apple Maps lookups already made this session, so reopening a place shows its phone at once.
    @MainActor private static var contacts: [String: PlaceContact] = [:]

    private static func address(of mark: CLPlacemark) -> String {
        let street = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
        return [street, mark.subLocality ?? mark.locality ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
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
        .buttonStyle(SheetTap())
        .accessibilityLabel(pin.title)
        .accessibilityAddTraits(pin.selected ? .isSelected : [])
    }

    private var locateButton: some View {
        Button(action: locate) {
            mapButtonFace("location.fill", on: false)
        }
        .buttonStyle(ExplorePress())
        .accessibilityLabel(asksInChinese ? zh("我的位置") : "My location")
    }

    /// Shows or hides the explored-areas layer.
    private var footprintButton: some View {
        Button { selectFootprint(!footprint) } label: {
            mapButtonFace("shoeprints.fill", on: footprint)
        }
        .buttonStyle(ExplorePress())
        .accessibilityLabel(asksInChinese ? zh("足跡") : "Footprint")
        .accessibilityAddTraits(footprint ? .isSelected : [])
    }

    private func mapButtonFace(_ symbol: String, on: Bool) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(on ? Theme.brandText : Theme.textPrimary)
            .frame(width: 44, height: 44)
            .background(on ? Theme.brandSubtle : Theme.surface, in: Circle())
            .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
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

    /// Tall enough for the handle and the location title.
    private static let shortSheet: CGFloat = 104
    /// Search bar, gap and chip row, kept clear when the map fits pins or a route.
    private static let topControlsHeight: CGFloat = 8 + 46 + 10 + 38 + 12
    private static let halfSheet: CGFloat = 330
    /// The tallest a fitted sheet gets, so some map always shows above it.
    private static let maxFitted: CGFloat = 0.62

    /// Collapsed bar, the short open sheet, then a sheet that covers the search row.
    private func sheetHeight(in total: CGFloat) -> CGFloat {
        switch detent {
        case .peek: Self.shortSheet
        case .half: fittedHeight(total)
        case .full: total
        }
    }
}

private struct PlaceContact: Equatable {
    var id = ""
    var address = ""
    var phone = ""
}

private struct ExplorePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(duration: 0.22), value: configuration.isPressed)
    }
}
