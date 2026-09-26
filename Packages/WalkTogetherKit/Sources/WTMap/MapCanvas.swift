import MapKit
import SwiftUI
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
    public var focusToken = 0
    public init(region: MKCoordinateRegion = MapState.hongKong) {
        self.region = region
    }

    public func show(_ region: MKCoordinateRegion) {
        self.region = region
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
    var onSelect: (String?) -> Void

    public init(state: Binding<MapState>, pins: [MapPin], onSelect: @escaping (String?) -> Void = { _ in }) {
        _state = state
        self.pins = pins
        self.onSelect = onSelect
    }

    public func makeCoordinator() -> MapCoordinator { MapCoordinator(state: state, onSelect: onSelect) }

    public func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.showsUserLocation = true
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
        map.layoutMargins = UIEdgeInsets(top: 80, left: 12, bottom: state.panelHeight, right: 12)
        return map
    }

    public func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.state = state
        context.coordinator.onSelect = onSelect
        map.layoutMargins.bottom = state.panelHeight
        if context.coordinator.appliedFocus != state.focusToken {
            context.coordinator.appliedFocus = state.focusToken
            map.setRegion(state.region, animated: true)
        }
        let existing = map.annotations.compactMap { $0 as? PinAnnotation }
        let ids = Set(pins.map(\.id))
        for annotation in existing where !ids.contains(annotation.pinID) {
            map.removeAnnotation(annotation)
        }
        let existingIDs = Set(existing.map(\.pinID))
        for pin in pins where !existingIDs.contains(pin.id) {
            map.addAnnotation(PinAnnotation(pin: pin))
        }
        if map.overlays.isEmpty {
            map.addOverlay(FogOverlay(visited: state.visitedCells), level: .aboveRoads)
        } else if let fog = map.overlays.first as? FogOverlay {
            fog.visited = state.visitedCells
            map.renderer(for: fog)?.setNeedsDisplay()
        }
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

public final class MapCoordinator: NSObject, MKMapViewDelegate {
    var state: MapState
    var onSelect: (String?) -> Void
    var appliedFocus: Int
    private var regionWork: DispatchWorkItem?
    init(state: MapState, onSelect: @escaping (String?) -> Void) {
        self.state = state
        self.onSelect = onSelect
        appliedFocus = state.focusToken
    }
    public func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
        regionWork?.cancel()
        let region = mapView.region
        let work = DispatchWorkItem { [weak self] in self?.state.region = region }
        regionWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }
    public func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        if annotation is MKUserLocation { return nil }
        if annotation is MKClusterAnnotation {
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "cluster") as? MKMarkerAnnotationView
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: "cluster")
            view.annotation = annotation
            view.markerTintColor = UIColor(red: 0.10, green: 0.36, blue: 1, alpha: 1)
            view.glyphTintColor = .white
            return view
        }
        guard let pin = annotation as? PinAnnotation else { return nil }
        let view = mapView.dequeueReusableAnnotationView(withIdentifier: "pin") ?? MKAnnotationView(annotation: pin, reuseIdentifier: "pin")
        view.annotation = pin
        view.clusteringIdentifier = "amenity"
        view.canShowCallout = true
        view.accessibilityLabel = pin.titleText
        let circle = UIView(frame: CGRect(x: 0, y: 0, width: 32, height: 32))
        circle.backgroundColor = pin.selected ? UIColor(red: 0.10, green: 0.36, blue: 1, alpha: 1) : .white
        circle.layer.cornerRadius = 16
        circle.layer.borderWidth = 1.5
        circle.layer.borderColor = UIColor.black.cgColor
        let image = UIImage(systemName: pin.symbol)?.withTintColor(pin.selected ? .white : UIColor(red: 0.10, green: 0.36, blue: 1, alpha: 1), renderingMode: .alwaysOriginal)
        let icon = UIImageView(image: image)
        icon.frame = CGRect(x: 6, y: 6, width: 20, height: 20)
        circle.subviews.forEach { $0.removeFromSuperview() }
        circle.addSubview(icon)
        view.frame = circle.frame
        view.addSubview(circle)
        return view
    }
    public func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
        if let pin = view.annotation as? PinAnnotation { onSelect(pin.pinID) }
    }
    public func mapView(_ mapView: MKMapView, didDeselect view: MKAnnotationView) { onSelect(nil) }
    public func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let fog = overlay as? FogOverlay { return FogOverlayRenderer(overlay: fog) }
        if let area = overlay as? AreaOverlay { return AreaChoroplethRenderer(overlay: area) }
        return MKOverlayRenderer(overlay: overlay)
    }
}

final class FogOverlay: NSObject, MKOverlay {
    var visited: Set<String>
    init(visited: Set<String>) { self.visited = visited }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: 22.33, longitude: 114.16) }
    var boundingMapRect: MKMapRect { MKMapRect.world }
}

final class FogOverlayRenderer: MKOverlayRenderer {
    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let fog = overlay as? FogOverlay else { return }
        let cellPoints = 150.0 * Double(zoomScale)
        if cellPoints < 3 { return }
        context.setFillColor(UIColor(white: 0.45, alpha: 0.45).cgColor)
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
        context.setStrokeColor(UIColor(red: 0.10, green: 0.36, blue: 1, alpha: 0.9).cgColor)
        context.setLineWidth(1 / zoomScale)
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
