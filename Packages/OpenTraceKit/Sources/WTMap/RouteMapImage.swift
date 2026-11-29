import MapKit
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// A real map picture. The line follows the walking streets in a thin blue stroke.
public struct RouteMapImage: View {
    let id: String
    let points: [Coordinate]
    let modes: [String]

    @State private var image: UIImage?

    /// `modes` holds one travel mode per hop ("walk", "mtr" or "bus"). Missing hops are walked.
    public init(id: String, points: [Coordinate], modes: [String] = []) {
        self.id = id
        self.points = points
        self.modes = modes
    }

    private var key: String { "\(id)-\(modes.joined(separator: ","))-road-blue-light" }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                if image == nil { Skeleton(cornerRadius: 0) }
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .task(id: key) {
                if let cached = RouteMapImageStore.shared.cached(key) {
                    image = cached
                    return
                }
                image = nil
                let loaded = await RouteMapImageStore.shared.image(key: key, points: points, modes: modes, size: geo.size, style: .light)
                withAnimation(.easeOut(duration: 0.25)) { image = loaded }
            }
        }
        .accessibilityHidden(true)
    }
}

@MainActor
final class RouteMapImageStore {
    static let shared = RouteMapImageStore()

    private var images: [String: UIImage] = [:]

    func cached(_ key: String) -> UIImage? { images[key] }

    func image(key: String, points: [Coordinate], modes: [String] = [], size: CGSize, style: UIUserInterfaceStyle) async -> UIImage? {
        guard size.width > 1, size.height > 1, !points.isEmpty else { return nil }
        let walked = await RoadRoute.path(points, modes: modes)
        guard !walked.isEmpty else { return nil }
        let options = MKMapSnapshotter.Options()
        options.region = Self.region(fitting: walked.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude) }, aspect: size.width / size.height)
        options.size = size
        options.traitCollection = UITraitCollection(userInterfaceStyle: style)
        options.pointOfInterestFilter = .excludingAll
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }
        let image = Self.draw(walked, stops: points, on: snapshot)
        images[key] = image
        return image
    }

    /// A thin brand-blue walking line, with a ringed blue dot at every stop.
    private static func draw(_ route: [CLLocationCoordinate2D], stops: [Coordinate], on snapshot: MKMapSnapshotter.Snapshot) -> UIImage {
        let base = snapshot.image
        let projected = route.map { snapshot.point(for: $0) }
        let stopPoints = stops.map {
            snapshot.point(for: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude))
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = base.scale
        let blue = UIColor(red: 29.0 / 255, green: 155.0 / 255, blue: 240.0 / 255, alpha: 1)
        return UIGraphicsImageRenderer(size: base.size, format: format).image { _ in
            base.draw(at: .zero)
            if projected.count > 1 {
                let path = UIBezierPath()
                path.move(to: projected[0])
                for point in projected.dropFirst() { path.addLine(to: point) }
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                blue.withAlphaComponent(0.95).setStroke()
                path.lineWidth = 3
                path.stroke()
            }
            let ring = UIColor.white
            for point in stopPoints {
                let side: CGFloat = 16
                let outer = CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
                ring.setFill()
                UIBezierPath(ovalIn: outer).fill()
                let disc = outer.insetBy(dx: 2.5, dy: 2.5)
                blue.setFill()
                UIBezierPath(ovalIn: disc).fill()
                let core = outer.insetBy(dx: 5.5, dy: 5.5)
                ring.setFill()
                UIBezierPath(ovalIn: core).fill()
            }
        }
    }

    static func region(fitting points: [Coordinate], aspect: CGFloat) -> MKCoordinateRegion {
        let lats = points.map(\.latitude)
        let lons = points.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        let cosLat = max(0.2, cos(center.latitude * .pi / 180))
        var latSpan = max(0.006, (lats.max()! - lats.min()!) * 1.7)
        var lonSpan = max(0.006, (lons.max()! - lons.min()!) * 1.4)
        if lonSpan * cosLat / latSpan < aspect {
            lonSpan = latSpan * aspect / cosLat
        } else {
            latSpan = lonSpan * cosLat / aspect
        }
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latSpan, longitudeDelta: lonSpan))
    }
}
