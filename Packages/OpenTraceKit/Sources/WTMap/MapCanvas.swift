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
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.showsCompass = false
        map.pointOfInterestFilter = .excludingAll
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        map.preferredConfiguration = config
        let boundary = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 22.33, longitude: 114.16),
            span: MKCoordinateSpan(latitudeDelta: 1.2, longitudeDelta: 1.4)
        )
        map.cameraBoundary = MKMapView.CameraBoundary(coordinateRegion: boundary)
        map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 200, maxCenterCoordinateDistance: 80_000)
        map.setRegion(state.region, animated: false)
        map.layoutMargins = UIEdgeInsets(top: 128, left: 12, bottom: bottomInset, right: 12)
        context.coordinator.startHeading(on: map)
        return map
    }

    public func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.state = state
        context.coordinator.onSelect = onSelect
        context.coordinator.onBackgroundTap = onBackgroundTap
        context.coordinator.onUserZoom = onUserZoom
        map.layoutMargins = UIEdgeInsets(top: 128, left: 12, bottom: bottomInset, right: 12)
        if context.coordinator.appliedLocate != locateToken {
            context.coordinator.appliedLocate = locateToken
            if locateToken > 0, !context.coordinator.recenter(map) {
                context.coordinator.pendingLocate = true
            }
        }
        if context.coordinator.appliedFocus != focusToken {
            context.coordinator.appliedFocus = focusToken
            focus(map, animated: true)
        }
        syncPins(on: map)
        context.coordinator.syncFog(on: map, shows: showsFootprint, visited: state.visitedCells, revision: footprintRevision)
        syncRoute(on: map)
    }

    private func focus(_ map: MKMapView, animated: Bool) {
        if route.count >= 2, !state.regionOverridesRoute {
            var coordinates = route
            let line = MKPolyline(coordinates: &coordinates, count: coordinates.count)
            // MKMapView already insets the fit by layoutMargins (the panel height), so this is only breathing room.
            let padding = UIEdgeInsets(top: 24, left: 28, bottom: 48, right: 28)
            map.setVisibleMapRect(line.boundingMapRect, edgePadding: padding, animated: animated)
        } else {
            map.setRegion(state.region, animated: animated)
        }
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
        guard CLLocationManager.headingAvailable() else { return }
        headingManager.delegate = self
        headingManager.headingFilter = 2
        headingManager.startUpdatingHeading()
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let degrees = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        MainActor.assumeIsolated {
            heading = degrees
            updateHeadingView()
        }
    }

    nonisolated public func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { false }

    /// Points the arrow the way the phone faces, relative to how far the map itself is rotated.
    private func updateHeadingView() {
        guard let map = headingMap, let view = map.view(for: map.userLocation) as? UserHeadingView else { return }
        view.setHeading(heading.map { $0 - map.camera.heading })
    }

    func syncFog(on map: MKMapView, shows: Bool, visited: Set<String>, revision: Int) {
        _ = revision
        let fog = map.overlays.compactMap { $0 as? FogOverlay }.first
        fog?.visited = visited
        guard appliedFootprint != shows else {
            if let fog { map.renderer(for: fog)?.setNeedsDisplay() }
            return
        }
        appliedFootprint = shows
        if shows {
            let overlay = fog ?? {
                let created = FogOverlay(visited: visited)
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

    /// A small symbol with the place name beside it. The offset keeps the symbol on the coordinate.
    static func marker(symbol: String, title: String, selected: Bool, traits: UITraitCollection) -> (image: UIImage, offset: CGPoint) {
        let dark = traits.userInterfaceStyle == .dark
        let brand = brand(traits)
        let fill = selected ? brand : (dark ? UIColor(white: 0.1, alpha: 1) : .white)
        let glyph = selected ? UIColor.white : (dark ? UIColor(white: 0.93, alpha: 1) : UIColor(red: 15 / 255, green: 20 / 255, blue: 25 / 255, alpha: 1))
        let border = selected ? brand : (dark ? UIColor(white: 0.35, alpha: 1) : UIColor(red: 207 / 255, green: 217 / 255, blue: 222 / 255, alpha: 1))
        let nameColor = selected ? brand : (dark ? UIColor(white: 0.93, alpha: 1) : UIColor(red: 15 / 255, green: 20 / 255, blue: 25 / 255, alpha: 1))
        let halo = dark ? UIColor.black : UIColor.white
        let diameter: CGFloat = selected ? 22 : 18
        let font = UIFont.systemFont(ofSize: 11, weight: .semibold)
        let label = trimmed(title)
        let textWidth: CGFloat = label.isEmpty ? 0 : min(120, ceil((label as NSString).size(withAttributes: [.font: font]).width))
        let gap: CGFloat = label.isEmpty ? 0 : 4
        let pad: CGFloat = 2
        let width = pad + diameter + gap + textWidth + pad
        let height = diameter + pad * 2
        let format = UIGraphicsImageRendererFormat(for: traits)
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            let rect = CGRect(x: pad, y: pad, width: diameter, height: diameter).insetBy(dx: 0.5, dy: 0.5)
            let path = UIBezierPath(ovalIn: rect)
            fill.setFill()
            path.fill()
            border.setStroke()
            path.lineWidth = 1
            path.stroke()
            let iconSide = diameter * 0.52
            let iconRect = CGRect(
                x: pad + (diameter - iconSide) / 2,
                y: pad + (diameter - iconSide) / 2,
                width: iconSide,
                height: iconSide
            )
            UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: iconSide, weight: .bold))?
                .withTintColor(glyph, renderingMode: .alwaysOriginal)
                .draw(in: iconRect)
            guard !label.isEmpty else { return }
            let textRect = CGRect(x: pad + diameter + gap, y: (height - font.lineHeight) / 2, width: textWidth, height: font.lineHeight)
            let haloText: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: halo,
                .strokeColor: halo,
                .strokeWidth: -6,
            ]
            (label as NSString).draw(in: textRect, withAttributes: haloText)
            let name: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: nameColor]
            (label as NSString).draw(in: textRect, withAttributes: name)
        }
        let circleCenter = pad + diameter / 2
        return (image, CGPoint(x: circleCenter - width / 2, y: 0))
    }

    private static func trimmed(_ title: String) -> String {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 22 else { return text }
        return String(text.prefix(21)) + "…"
    }
}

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

final class FogOverlay: NSObject, MKOverlay {
    var visited: Set<String>
    var strength: CGFloat
    init(visited: Set<String>, strength: CGFloat = 0) {
        self.visited = visited
        self.strength = strength
    }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: 22.33, longitude: 114.16) }
    var boundingMapRect: MKMapRect { MKMapRect.world }
}

final class FogOverlayRenderer: MKOverlayRenderer {
    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let fog = overlay as? FogOverlay else { return }
        let alpha = 0.62 * fog.strength
        guard alpha > 0.001, zoomScale > 0 else { return }
        context.setFillColor(UIColor(white: 0.12, alpha: alpha).cgColor)
        context.fill(rect(for: mapRect))
        context.setBlendMode(.clear)
        for hash in fog.visited {
            let bounds = Geohash.bounds(hash)
            let topLeft = MKMapPoint(CLLocationCoordinate2D(latitude: bounds.maxLat, longitude: bounds.minLon))
            let bottomRight = MKMapPoint(CLLocationCoordinate2D(latitude: bounds.minLat, longitude: bounds.maxLon))
            let cell = MKMapRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
            guard cell.intersects(mapRect) else { continue }
            context.fill(rect(for: cell))
        }
        context.setBlendMode(.normal)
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
