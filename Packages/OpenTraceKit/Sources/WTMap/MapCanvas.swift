import MapKit
import SwiftUI
import UIKit
import WTCore

@Observable
public final class MapState {
    public var region: MKCoordinateRegion
    public var selectedID: String?
    public var showToilets = false
    public var showSeating = false
    public var showCooling = false
    public var visitedCells: Set<String> = []
    /// District outlines and how much of each has been walked, drawn while the footprint is showing.
    public var footprintAreas: [FootprintArea] = []
    public var panelHeight: CGFloat = 220
    public var userCoordinate: CLLocationCoordinate2D?
    public var focusToken = 0
    /// When a route is drawn the camera fits the whole line, unless this focus asked for a specific region.
    public var regionOverridesRoute = false
    public init(region: MKCoordinateRegion = MapState.hongKong) {
        self.region = region
    }

    public func show(_ region: MKCoordinateRegion, overRoute: Bool = false) {
        self.region = region
        regionOverridesRoute = overRoute
        focusToken += 1
    }
    public static let hongKong = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 22.33, longitude: 114.16),
        span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.4)
    )
}

/// One district for the footprint layer: its outline rings and the share of it walked so far.
public struct FootprintArea: Sendable, Equatable {
    public var id: String
    public var rings: [[CLLocationCoordinate2D]]
    public var fraction: Double

    public init(id: String, rings: [[CLLocationCoordinate2D]], fraction: Double) {
        self.id = id
        self.rings = rings
        self.fraction = fraction
    }

    public static func == (lhs: FootprintArea, rhs: FootprintArea) -> Bool {
        lhs.id == rhs.id && lhs.fraction == rhs.fraction && lhs.rings.count == rhs.rings.count
    }
}

public struct MapPin: Identifiable, Sendable, Equatable {
    public var id: String
    public var coordinate: CLLocationCoordinate2D
    public var title: String
    public var symbol: String
    public var selected: Bool
    public init(id: String, latitude: Double, longitude: Double, title: String, symbol: String, selected: Bool = false) {
        self.id = id
        self.coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        self.title = title
        self.symbol = symbol
        self.selected = selected
    }
    public static func == (lhs: MapPin, rhs: MapPin) -> Bool {
        lhs.id == rhs.id && lhs.selected == rhs.selected && lhs.title == rhs.title
    }
}

public struct MapCanvas: UIViewRepresentable {
    @Binding var state: MapState
    var pins: [MapPin]
    var route: [CLLocationCoordinate2D]
    var focusToken: Int
    var topInset: CGFloat
    var bottomInset: CGFloat
    var locateToken: Int
    var showsFootprint: Bool
    var footprintRevision: Int
    var onSelect: (String?) -> Void
    var onBackgroundTap: @MainActor () -> Void
    var onUserZoom: () -> Void

    public init(
        state: Binding<MapState>,
        pins: [MapPin],
        route: [CLLocationCoordinate2D] = [],
        focusToken: Int = 0,
        topInset: CGFloat = 72,
        bottomInset: CGFloat = 88,
        locateToken: Int = 0,
        showsFootprint: Bool = false,
        footprintRevision: Int = 0,
        onSelect: @escaping (String?) -> Void = { _ in },
        onBackgroundTap: @escaping @MainActor () -> Void = {},
        onUserZoom: @escaping () -> Void = {}
    ) {
        _state = state
        self.pins = pins
        self.route = route
        self.focusToken = focusToken
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.locateToken = locateToken
        self.showsFootprint = showsFootprint
        self.footprintRevision = footprintRevision
        self.onSelect = onSelect
        self.onBackgroundTap = onBackgroundTap
        self.onUserZoom = onUserZoom
    }

    public func makeCoordinator() -> MapCoordinator {
        MapCoordinator(state: state, focusToken: focusToken, locateToken: locateToken, onSelect: onSelect, onBackgroundTap: onBackgroundTap, onUserZoom: onUserZoom)
    }

    public func makeUIView(context: Context) -> MKMapView {
        // Non-zero initial frame prevents CAMetalLayer from logging a 0x0 drawable before first layout.
        let map = MKMapView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        map.delegate = context.coordinator
        map.showsCompass = false
        map.overrideUserInterfaceStyle = .light
        map.pointOfInterestFilter = .excludingAll
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        // The configuration carries its own filter and would bring Apple's places back over ours.
        config.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = config
        let boundary = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 22.33, longitude: 114.16),
            span: MKCoordinateSpan(latitudeDelta: 1.2, longitudeDelta: 1.4)
        )
        // Build the boundary from MKMapRect instead of coordinateRegion to avoid an iOS MapKit bug
        // that swaps lat/lon when converting a coordinateRegion camera boundary to tile points.
        map.cameraBoundary = MKMapView.CameraBoundary(mapRect: Self.mapRect(boundary))
        map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 200, maxCenterCoordinateDistance: 80_000)
        if CLLocationCoordinate2DIsValid(state.region.center) {
            map.setRegion(state.region, animated: false)
        }
        map.layoutMargins = UIEdgeInsets(top: topInset, left: 12, bottom: bottomInset, right: 12)
        context.coordinator.startHeading(on: map)
        return map
    }

    public static func dismantleUIView(_ map: MKMapView, coordinator: MapCoordinator) {
        coordinator.stop()
        map.delegate = nil
    }

    public func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.state = state
        context.coordinator.onSelect = onSelect
        context.coordinator.onBackgroundTap = onBackgroundTap
        context.coordinator.onUserZoom = onUserZoom
        let margins = UIEdgeInsets(top: topInset, left: 12, bottom: bottomInset, right: 12)
        if map.layoutMargins != margins {
            map.layoutMargins = margins
        }
        if context.coordinator.appliedLocate != locateToken {
            context.coordinator.appliedLocate = locateToken
            if locateToken > 0 {
                context.coordinator.ensureLocationAuthorized(on: map)
                if !context.coordinator.recenter(map) {
                    context.coordinator.pendingLocate = true
                }
            }
        }
        if context.coordinator.appliedFocus != focusToken, map.bounds.width > 0, map.bounds.height > 0 {
            context.coordinator.appliedFocus = focusToken
            focus(map, animated: true)
        }
        syncPins(on: map)
        context.coordinator.syncFog(on: map, shows: showsFootprint, visited: state.visitedCells, areas: state.footprintAreas, revision: footprintRevision)
        syncRoute(on: map)
    }

    private func focus(_ map: MKMapView, animated: Bool) {
        guard map.bounds.width > 0, map.bounds.height > 0 else { return }
        if route.count >= 2, !state.regionOverridesRoute {
            var coordinates = route.filter(CLLocationCoordinate2DIsValid)
            guard coordinates.count >= 2 else { return }
            let line = MKPolyline(coordinates: &coordinates, count: coordinates.count)
            // MKMapView already insets the fit by layoutMargins (the panel height), so this is only breathing room.
            let padding = UIEdgeInsets(top: 24, left: 28, bottom: 48, right: 28)
            map.setVisibleMapRect(line.boundingMapRect, edgePadding: padding, animated: animated)
        } else if CLLocationCoordinate2DIsValid(state.region.center) {
            // A map rect, unlike a region, is fitted inside layoutMargins, so the sheet never covers the middle.
            map.setVisibleMapRect(Self.mapRect(state.region), edgePadding: .zero, animated: animated)
        }
    }

    private static func mapRect(_ region: MKCoordinateRegion) -> MKMapRect {
        let span = region.span
        let north = min(85.0, max(-85.0, region.center.latitude + span.latitudeDelta / 2))
        let south = min(85.0, max(-85.0, region.center.latitude - span.latitudeDelta / 2))
        let west = min(180.0, max(-180.0, region.center.longitude - span.longitudeDelta / 2))
        let east = min(180.0, max(-180.0, region.center.longitude + span.longitudeDelta / 2))
        let corner = MKMapPoint(CLLocationCoordinate2D(latitude: north, longitude: west))
        let opposite = MKMapPoint(CLLocationCoordinate2D(latitude: south, longitude: east))
        return MKMapRect(x: min(corner.x, opposite.x), y: min(corner.y, opposite.y), width: abs(opposite.x - corner.x), height: abs(opposite.y - corner.y))
    }

    private func syncPins(on map: MKMapView) {
        let wanted = Dictionary(pins.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for annotation in map.annotations.compactMap({ $0 as? PinAnnotation }) {
            guard let pin = wanted[annotation.pinID], annotation.symbol == pin.symbol, annotation.titleText == pin.title, annotation.selected == pin.selected else {
                map.removeAnnotation(annotation)
                continue
            }
        }
        let remaining = Set(map.annotations.compactMap { ($0 as? PinAnnotation)?.pinID })
        for pin in pins where !remaining.contains(pin.id) {
            map.addAnnotation(PinAnnotation(pin: pin))
        }
    }

    private func syncRoute(on map: MKMapView) {
        let existing = map.overlays.compactMap { $0 as? MKPolyline }
        if existing.count == 1, let line = existing.first, Self.sameRoute(line, route) {
            return
        }
        if !existing.isEmpty {
            map.removeOverlays(existing)
        }
        guard route.count >= 2 else { return }
        var coordinates = route
        map.addOverlay(MKPolyline(coordinates: &coordinates, count: coordinates.count), level: .aboveRoads)
    }

    private static func sameRoute(_ line: MKPolyline, _ route: [CLLocationCoordinate2D]) -> Bool {
        guard line.pointCount == route.count else { return false }
        var coordinates = Array(repeating: CLLocationCoordinate2D(latitude: 0, longitude: 0), count: line.pointCount)
        line.getCoordinates(&coordinates, range: NSRange(location: 0, length: line.pointCount))
        for (current, wanted) in zip(coordinates, route) {
            if abs(current.latitude - wanted.latitude) > 0.00001 || abs(current.longitude - wanted.longitude) > 0.00001 {
                return false
            }
        }
        return true
    }
}

final class PinAnnotation: NSObject, MKAnnotation {
    let pinID: String
    let titleText: String
    let symbol: String
    var selected: Bool
    dynamic var coordinate: CLLocationCoordinate2D
    init(pin: MapPin) {
        pinID = pin.id
        titleText = pin.title
        symbol = pin.symbol
        selected = pin.selected
        coordinate = pin.coordinate
    }
}

public final class MapCoordinator: NSObject, MKMapViewDelegate, CLLocationManagerDelegate {
    var state: MapState
    private let headingManager = CLLocationManager()
    private var heading: CLLocationDirection?
    private weak var headingMap: MKMapView?
    var onSelect: (String?) -> Void
    var onBackgroundTap: @MainActor () -> Void
    var onUserZoom: () -> Void
    var appliedFocus: Int
    var appliedLocate: Int
    var pendingLocate = false
    private var regionWork: DispatchWorkItem?
    private var appliedFootprint: Bool?
    private var fogLink: CADisplayLink?
    private var fogTicker: FogTicker?
    private weak var fogMap: MKMapView?
    private var fogFrom: CGFloat = 0
    private var fogTo: CGFloat = 0
    private var fogStart: CFTimeInterval = 0
    private var userDriven = false
    private var spanAtGesture: Double = 0
    init(state: MapState, focusToken: Int, locateToken: Int, onSelect: @escaping (String?) -> Void, onBackgroundTap: @escaping @MainActor () -> Void, onUserZoom: @escaping () -> Void = {}) {
        self.state = state
        self.onSelect = onSelect
        self.onBackgroundTap = onBackgroundTap
        self.onUserZoom = onUserZoom
        appliedFocus = focusToken
        appliedLocate = locateToken
    }

    func startHeading(on map: MKMapView) {
        headingMap = map
        headingManager.delegate = self
        applyLocationAuthorization(headingManager.authorizationStatus, on: map)
        guard CLLocationManager.headingAvailable() else { return }
        headingManager.headingFilter = 2
        headingManager.startUpdatingHeading()
    }

    func ensureLocationAuthorized(on map: MKMapView) {
        let status = headingManager.authorizationStatus
        applyLocationAuthorization(status, on: map)
        if status == .notDetermined {
            headingManager.requestWhenInUseAuthorization()
        }
    }

    func stop() {
        headingManager.stopUpdatingHeading()
        headingManager.delegate = nil
        fogLink?.invalidate()
        fogLink = nil
        regionWork?.cancel()
        regionWork = nil
    }

    private func applyLocationAuthorization(_ status: CLAuthorizationStatus, on map: MKMapView) {
        let authorized = status == .authorizedWhenInUse || status == .authorizedAlways
        if map.showsUserLocation != authorized {
            map.showsUserLocation = authorized
        }
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self, let map = self.headingMap else { return }
            self.applyLocationAuthorization(status, on: map)
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let degrees = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor [weak self] in
            self?.heading = degrees
            self?.updateHeadingView()
        }
    }

    nonisolated public func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { false }

    /// Points the arrow the way the phone faces, relative to how far the map itself is rotated.
    private func updateHeadingView() {
        guard let map = headingMap, let view = map.view(for: map.userLocation) as? UserHeadingView else { return }
        view.setHeading(heading.map { $0 - map.camera.heading })
    }

    func syncFog(on map: MKMapView, shows: Bool, visited: Set<String>, areas: [FootprintArea], revision: Int) {
        _ = revision
        let fog = map.overlays.compactMap { $0 as? FogOverlay }.first
        let changed = fog?.update(visited: visited, areas: areas) ?? false
        guard appliedFootprint != shows else {
            if changed, let fog { map.renderer(for: fog)?.setNeedsDisplay() }
            return
        }
        appliedFootprint = shows
        if shows {
            let overlay = fog ?? {
                let created = FogOverlay(visited: visited, areas: areas)
                created.strength = 0
                map.addOverlay(created, level: .aboveLabels)
                return created
            }()
            animateFog(on: map, overlay: overlay, to: 1)
        } else if let fog {
            animateFog(on: map, overlay: fog, to: 0)
        }
    }

    private func animateFog(on map: MKMapView, overlay: FogOverlay, to target: CGFloat) {
        fogLink?.invalidate()
        fogMap = map
        if UIAccessibility.isReduceMotionEnabled {
            overlay.strength = target
            map.renderer(for: overlay)?.setNeedsDisplay()
            if target == 0 { map.removeOverlay(overlay) }
            return
        }
        fogFrom = overlay.strength
        fogTo = target
        fogStart = CACurrentMediaTime()
        let ticker = FogTicker()
        ticker.owner = self
        fogTicker = ticker
        let link = CADisplayLink(target: ticker, selector: #selector(FogTicker.tick))
        ticker.link = link
        link.add(to: .main, forMode: .common)
        fogLink = link
    }

    fileprivate func stepFog() {
        guard let map = fogMap else {
            fogLink?.invalidate()
            return
        }
        let raw = min(1, (CACurrentMediaTime() - fogStart) / 0.55)
        let t = raw < 0.5 ? 4 * raw * raw * raw : 1 - pow(-2 * raw + 2, 3) / 2
        let strength = fogFrom + (fogTo - fogFrom) * t
        guard let fog = map.overlays.compactMap({ $0 as? FogOverlay }).first else {
            fogLink?.invalidate()
            return
        }
        fog.strength = strength
        map.renderer(for: fog)?.setNeedsDisplay()
        guard raw >= 1 else { return }
        fogLink?.invalidate()
        fogLink = nil
        if fogTo == 0 { map.removeOverlay(fog) }
    }

    private static func userIsGesturing(_ mapView: MKMapView) -> Bool {
        let views = mapView.subviews + [mapView]
        return views.contains { view in
            view.gestureRecognizers?.contains { gesture in
                gesture.state == .began || gesture.state == .changed || gesture.state == .ended
            } ?? false
        }
    }

    func recenter(_ map: MKMapView) -> Bool {
        guard let fix = map.userLocation.location, fix.horizontalAccuracy >= 0, fix.horizontalAccuracy < 20_000 else { return false }
        let span = 0.018
        let center = CLLocationCoordinate2D(latitude: fix.coordinate.latitude - span * 0.18, longitude: fix.coordinate.longitude)
        map.setRegion(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)), animated: true)
        return true
    }
    public func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
        userDriven = Self.userIsGesturing(mapView)
        spanAtGesture = mapView.region.span.latitudeDelta
    }

    public func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
        let span = mapView.region.span.latitudeDelta
        let zoomed = userDriven && spanAtGesture > 0 && abs(span - spanAtGesture) / spanAtGesture > 0.12
        userDriven = false
        if zoomed { onUserZoom() }
        updateHeadingView()
        regionWork?.cancel()
        let region = mapView.region
        let work = DispatchWorkItem { [weak self] in self?.state.region = region }
        regionWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }
    public func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        if annotation is MKUserLocation {
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "user") as? UserHeadingView
                ?? UserHeadingView(annotation: annotation, reuseIdentifier: "user")
            view.annotation = annotation
            view.canShowCallout = false
            view.setHeading(heading.map { $0 - mapView.camera.heading })
            return view
        }
        if annotation is MKClusterAnnotation {
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "cluster") as? MKMarkerAnnotationView
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: "cluster")
            view.annotation = annotation
            view.markerTintColor = MapMarkers.brand(mapView.traitCollection)
            view.glyphTintColor = .white
            return view
        }
        guard let pin = annotation as? PinAnnotation else { return nil }
        let view = mapView.dequeueReusableAnnotationView(withIdentifier: "pin") ?? MKAnnotationView(annotation: pin, reuseIdentifier: "pin")
        view.annotation = pin
        view.clusteringIdentifier = nil
        view.canShowCallout = false
        view.accessibilityLabel = pin.titleText
        view.subviews.forEach { $0.removeFromSuperview() }
        let marker = MapMarkers.marker(symbol: pin.symbol, title: pin.titleText, selected: pin.selected, traits: mapView.traitCollection)
        view.image = marker.image
        view.centerOffset = marker.offset
        view.displayPriority = pin.selected ? .required : .defaultHigh
        view.zPriority = pin.selected ? .max : .defaultUnselected
        return view
    }
    public func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
        if let coordinate = userLocation.location?.coordinate {
            state.userCoordinate = coordinate
        }
        guard pendingLocate else { return }
        if recenter(mapView) { pendingLocate = false }
    }
    public func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
        if let pin = view.annotation as? PinAnnotation { onSelect(pin.pinID) }
    }
    public func mapView(_ mapView: MKMapView, didDeselect view: MKAnnotationView) { onSelect(nil) }
    public func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let fog = overlay as? FogOverlay { return FogOverlayRenderer(overlay: fog) }
        if let area = overlay as? AreaOverlay { return AreaChoroplethRenderer(overlay: area) }
        if let line = overlay as? MKPolyline {
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = UIColor(red: 29.0 / 255, green: 155.0 / 255, blue: 240.0 / 255, alpha: 0.95)
            renderer.lineWidth = 5
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }
        return MKOverlayRenderer(overlay: overlay)
    }
}

private enum MapMarkers {
    static func brand(_ traits: UITraitCollection) -> UIColor {
        UIColor(red: 29.0 / 255, green: 155.0 / 255, blue: 240.0 / 255, alpha: 1).resolvedColor(with: traits)
    }

    private static let ink = UIColor(red: 15 / 255, green: 20 / 255, blue: 25 / 255, alpha: 1)
    /// Room around the drawing for the drop shadow.
    private static let pad: CGFloat = 4

    /// A blue dot with the place name beside it, or a tall pin with the name under it once selected.
    static func marker(symbol: String, title: String, selected: Bool, traits: UITraitCollection) -> (image: UIImage, offset: CGPoint) {
        selected ? balloon(symbol: symbol, title: title, traits: traits) : dot(symbol: symbol, title: title, traits: traits)
    }

    /// The dot's centre sits on the coordinate.
    private static func dot(symbol: String, title: String, traits: UITraitCollection) -> (image: UIImage, offset: CGPoint) {
        let tint = brand(traits)
        let diameter: CGFloat = 26
        let font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        let label = trimmed(title)
        let textWidth: CGFloat = label.isEmpty ? 0 : min(120, ceil((label as NSString).size(withAttributes: [.font: font]).width))
        let gap: CGFloat = label.isEmpty ? 0 : 5
        let width = pad + diameter + gap + textWidth + pad
        let height = diameter + pad * 2
        let image = render(CGSize(width: width, height: height), traits: traits) { context in
            let circle = CGRect(x: pad, y: pad, width: diameter, height: diameter)
            drawDisc(circle, tint: tint, ring: 2, context: context)
            drawGlyph(symbol, in: circle, side: 13)
            guard !label.isEmpty else { return }
            let textRect = CGRect(x: pad + diameter + gap, y: (height - font.lineHeight) / 2, width: textWidth, height: font.lineHeight)
            drawName(label, in: textRect, font: font, color: ink)
        }
        let circleCenter = pad + diameter / 2
        return (image, CGPoint(x: circleCenter - width / 2, y: 0))
    }

    /// A teardrop whose tip sits on the coordinate, with the name in bold below it.
    private static func balloon(symbol: String, title: String, traits: UITraitCollection) -> (image: UIImage, offset: CGPoint) {
        let tint = brand(traits)
        let radius: CGFloat = 21
        let tail: CGFloat = 11
        let font = UIFont.systemFont(ofSize: 13, weight: .bold)
        let label = trimmed(title)
        let textWidth: CGFloat = label.isEmpty ? 0 : min(160, ceil((label as NSString).size(withAttributes: [.font: font]).width))
        let width = max(radius * 2, textWidth) + pad * 2
        let tipY = pad + radius * 2 + tail
        let height = tipY + (label.isEmpty ? pad : 3 + font.lineHeight + pad)
        let image = render(CGSize(width: width, height: height), traits: traits) { context in
            let center = CGPoint(x: width / 2, y: pad + radius)
            let tip = CGPoint(x: center.x, y: tipY)
            let spread = acos(radius / (radius + tail))
            let path = UIBezierPath()
            path.move(to: tip)
            path.addLine(to: CGPoint(x: center.x + radius * cos(.pi / 2 + spread), y: center.y + radius * sin(.pi / 2 + spread)))
            path.addArc(withCenter: center, radius: radius, startAngle: .pi / 2 + spread, endAngle: .pi / 2 - spread, clockwise: true)
            path.close()
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: UIColor.black.withAlphaComponent(0.3).cgColor)
            UIColor.white.setFill()
            path.fill()
            context.restoreGState()
            let inner = UIBezierPath(arcCenter: center, radius: radius - 3, startAngle: 0, endAngle: .pi * 2, clockwise: true)
            tint.setFill()
            inner.fill()
            drawGlyph(symbol, in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), side: 18)
            guard !label.isEmpty else { return }
            let textRect = CGRect(x: (width - textWidth) / 2, y: tipY + 3, width: textWidth, height: font.lineHeight)
            drawName(label, in: textRect, font: font, color: ink)
        }
        return (image, CGPoint(x: 0, y: height / 2 - tipY))
    }

    private static func render(_ size: CGSize, traits: UITraitCollection, draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat(for: traits)
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }
    }

    private static func drawDisc(_ rect: CGRect, tint: UIColor, ring: CGFloat, context: CGContext) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.28).cgColor)
        UIColor.white.setFill()
        UIBezierPath(ovalIn: rect).fill()
        context.restoreGState()
        tint.setFill()
        UIBezierPath(ovalIn: rect.insetBy(dx: ring, dy: ring)).fill()
    }

    /// Draws the symbol at its own aspect ratio, centred in the circle.
    private static func drawGlyph(_ symbol: String, in circle: CGRect, side: CGFloat) {
        guard let glyph = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: side, weight: .bold))?
            .withTintColor(.white, renderingMode: .alwaysOriginal) else { return }
        let scale = min(side / glyph.size.width, side / glyph.size.height, 1)
        let size = CGSize(width: glyph.size.width * scale, height: glyph.size.height * scale)
        glyph.draw(in: CGRect(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2, width: size.width, height: size.height))
    }

    /// Dark text with a white halo, so it reads over roads and parks.
    private static func drawName(_ label: String, in rect: CGRect, font: UIFont, color: UIColor) {
        let halo: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.white,
            .strokeColor: UIColor.white,
            .strokeWidth: -7,
        ]
        (label as NSString).draw(in: rect, withAttributes: halo)
        (label as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color])
    }

    private static func trimmed(_ title: String) -> String {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 22 else { return text }
        return String(text.prefix(21)) + "…"
    }
}

@MainActor
final class FogTicker: NSObject {
    weak var owner: MapCoordinator?
    weak var link: CADisplayLink?
    @objc func tick() {
        guard let owner else {
            link?.invalidate()
            return
        }
        owner.stepFog()
    }
}

/// The footprint layer. Its data is replaced as a whole on the main thread and read by the renderer's tile threads.
final class FogOverlay: NSObject, MKOverlay {
    struct District {
        var rings: [[MKMapPoint]]
        var bounds: MKMapRect
        var fraction: Double
    }

    struct Snapshot {
        var cells: [MKMapRect] = []
        var districts: [District] = []
    }

    private let lock = NSLock()
    private var current = Snapshot()
    private var signature = ""
    var strength: CGFloat

    init(visited: Set<String>, areas: [FootprintArea], strength: CGFloat = 0) {
        self.strength = strength
        super.init()
        update(visited: visited, areas: areas)
    }

    var snapshot: Snapshot {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    /// Returns whether anything changed, so the map only redraws the layer when it must.
    @discardableResult
    func update(visited: Set<String>, areas: [FootprintArea]) -> Bool {
        let key = "\(visited.count)|" + areas.map { "\($0.id):\($0.fraction)" }.joined(separator: ",")
        guard key != signature else { return false }
        signature = key
        let cells = visited.map { hash -> MKMapRect in
            let bounds = Geohash.bounds(hash)
            let topLeft = MKMapPoint(CLLocationCoordinate2D(latitude: bounds.maxLat, longitude: bounds.minLon))
            let bottomRight = MKMapPoint(CLLocationCoordinate2D(latitude: bounds.minLat, longitude: bounds.maxLon))
            return MKMapRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
        }
        let districts = areas.map { area -> District in
            let rings = area.rings.map { $0.map(MKMapPoint.init) }
            let bounds = rings.flatMap { $0 }.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1, size: MKMapSize(width: 0, height: 0))) }
            return District(rings: rings, bounds: bounds, fraction: area.fraction)
        }
        lock.lock()
        current = Snapshot(cells: cells, districts: districts)
        lock.unlock()
        return true
    }

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: 22.33, longitude: 114.16) }
    var boundingMapRect: MKMapRect { MKMapRect.world }
}

/// A light haze over the unexplored city, walked cells in clear blue, and walked districts tinted by progress.
/// The map stays light: the haze is white, never a dark wash.
final class FogOverlayRenderer: MKOverlayRenderer {
    private static let brand = UIColor(red: 29.0 / 255, green: 155.0 / 255, blue: 240.0 / 255, alpha: 1)

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let fog = overlay as? FogOverlay, zoomScale > 0 else { return }
        let strength = fog.strength
        guard strength > 0.001 else { return }
        let snapshot = fog.snapshot
        let visibleCells = snapshot.cells.filter { $0.intersects(mapRect) }

        context.setFillColor(UIColor(white: 1, alpha: 0.6 * strength).cgColor)
        context.fill(rect(for: mapRect))
        context.setBlendMode(.clear)
        for cell in visibleCells { context.fill(rect(for: cell)) }
        context.setBlendMode(.normal)

        for district in snapshot.districts where district.bounds.intersects(mapRect) {
            let path = CGMutablePath()
            for ring in district.rings where ring.count > 2 {
                path.addLines(between: ring.map { point(for: $0) })
                path.closeSubpath()
            }
            guard district.fraction > 0 else { continue }
            // Even a little walking shows; a fully walked district is a clear blue.
            let alpha = (0.08 + 0.22 * min(1, district.fraction * 4)) * strength
            context.addPath(path)
            context.setFillColor(Self.brand.withAlphaComponent(alpha).cgColor)
            context.fillPath()
        }

        context.setFillColor(Self.brand.withAlphaComponent(0.42 * strength).cgColor)
        for cell in visibleCells { context.fill(rect(for: cell)) }
    }
}

public final class AreaOverlay: NSObject, MKOverlay {
    public var polygons: [(fraction: Double, coordinates: [CLLocationCoordinate2D])] = []
    public var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: 22.33, longitude: 114.16) }
    public var boundingMapRect: MKMapRect { MKMapRect.world }
    public override init() { super.init() }
}

final class AreaChoroplethRenderer: MKOverlayRenderer {
    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let area = overlay as? AreaOverlay else { return }
        for polygon in area.polygons {
            guard polygon.coordinates.count > 2 else { continue }
            let path = CGMutablePath()
            for (index, coordinate) in polygon.coordinates.enumerated() {
                let point = point(for: MKMapPoint(coordinate))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            let alpha = 0.25 + 0.55 * polygon.fraction
            context.setFillColor(UIColor(red: 0.10, green: 0.36, blue: 1, alpha: alpha).cgColor)
            context.addPath(path)
            context.fillPath()
        }
    }
}

/// The blue location dot with a direction arrow and a soft beam, turned by the compass heading.
final class UserHeadingView: MKAnnotationView {
    private let beam = CAGradientLayer()
    private let beamMask = CAShapeLayer()
    private let rotator = CALayer()
    private let halo = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let dot = CAShapeLayer()
    private let arrow = CAShapeLayer()
    private static let side: CGFloat = 92

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        centerOffset = .zero
        displayPriority = .required
        backgroundColor = .clear
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var brand: UIColor { UIColor(red: 29.0 / 255, green: 155.0 / 255, blue: 240.0 / 255, alpha: 1) }

    private func build() {
        let center = CGPoint(x: Self.side / 2, y: Self.side / 2)
        rotator.frame = bounds
        layer.addSublayer(rotator)

        let radius = Self.side / 2
        let wedge = UIBezierPath()
        wedge.move(to: center)
        wedge.addArc(withCenter: center, radius: radius, startAngle: -.pi / 2 - .pi / 5, endAngle: -.pi / 2 + .pi / 5, clockwise: true)
        wedge.close()
        beamMask.path = wedge.cgPath
        beam.frame = bounds
        beam.type = .radial
        beam.startPoint = CGPoint(x: 0.5, y: 0.5)
        beam.endPoint = CGPoint(x: 1, y: 1)
        beam.colors = [brand.withAlphaComponent(0.45).cgColor, brand.withAlphaComponent(0).cgColor]
        beam.mask = beamMask
        rotator.addSublayer(beam)

        halo.path = UIBezierPath(arcCenter: center, radius: 16, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
        halo.fillColor = brand.withAlphaComponent(0.16).cgColor
        layer.insertSublayer(halo, below: rotator)

        let tip = UIBezierPath()
        tip.move(to: CGPoint(x: center.x, y: center.y - 17))
        tip.addLine(to: CGPoint(x: center.x - 6, y: center.y - 9))
        tip.addLine(to: CGPoint(x: center.x + 6, y: center.y - 9))
        tip.close()
        arrow.path = tip.cgPath
        arrow.fillColor = brand.cgColor
        arrow.strokeColor = UIColor.white.cgColor
        arrow.lineWidth = 1.5
        arrow.lineJoin = .round
        rotator.addSublayer(arrow)

        ring.path = UIBezierPath(arcCenter: center, radius: 9.5, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
        ring.fillColor = UIColor.white.cgColor
        ring.shadowColor = UIColor.black.cgColor
        ring.shadowOpacity = 0.25
        ring.shadowRadius = 3
        ring.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(ring)

        dot.path = UIBezierPath(arcCenter: center, radius: 7, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
        dot.fillColor = brand.cgColor
        layer.addSublayer(dot)
        setHeading(nil)
    }

    /// Degrees clockwise from the top of the screen; nil hides the beam and arrow.
    func setHeading(_ degrees: CLLocationDirection?) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.2)
        rotator.opacity = degrees == nil ? 0 : 1
        if let degrees {
            rotator.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(degrees) * .pi / 180))
        }
        CATransaction.commit()
        accessibilityLabel = "Your location"
    }
}
