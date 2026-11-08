import MapKit
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// A real map picture with the route and numbered stops drawn on it, with a skeleton while it renders.
public struct RouteMapImage: View {
    let id: String
    let points: [Coordinate]

    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?

    public init(id: String, points: [Coordinate]) {
        self.id = id
        self.points = points
    }

    private var key: String { "\(id)-\(colorScheme == .dark ? "dark" : "light")" }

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
                let style: UIUserInterfaceStyle = colorScheme == .dark ? .dark : .light
                let loaded = await RouteMapImageStore.shared.image(key: key, points: points, size: geo.size, style: style)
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

    func image(key: String, points: [Coordinate], size: CGSize, style: UIUserInterfaceStyle) async -> UIImage? {
        guard size.width > 1, size.height > 1, !points.isEmpty else { return nil }
        let options = MKMapSnapshotter.Options()
        options.region = Self.region(fitting: points, aspect: size.width / size.height)
        options.size = size
        options.traitCollection = UITraitCollection(userInterfaceStyle: style)
        options.pointOfInterestFilter = .excludingAll
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }
        let image = Self.draw(points, on: snapshot)
        images[key] = image
        return image
    }

    private static func draw(_ points: [Coordinate], on snapshot: MKMapSnapshotter.Snapshot) -> UIImage {
        let base = snapshot.image
        let projected = points.map {
            snapshot.point(for: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude))
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = base.scale
        return UIGraphicsImageRenderer(size: base.size, format: format).image { context in
            base.draw(at: .zero)
            let cg = context.cgContext
            if projected.count > 1 {
                let path = UIBezierPath()
                path.move(to: projected[0])
                for point in projected.dropFirst() { path.addLine(to: point) }
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                UIColor.white.setStroke()
                path.lineWidth = 7
                path.stroke()
                UIColor(red: 0x1D / 255, green: 0x9B / 255, blue: 0xF0 / 255, alpha: 1).setStroke()
                path.lineWidth = 4
                path.stroke()
            }
            let side: CGFloat = 22
            for (index, point) in projected.enumerated() {
                let rect = CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
                cg.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.25).cgColor)
                UIColor.white.setFill()
                UIBezierPath(ovalIn: rect).fill()
                cg.setShadow(offset: .zero, blur: 0, color: nil)
                UIColor(red: 0x1D / 255, green: 0x9B / 255, blue: 0xF0 / 255, alpha: 1).setFill()
                UIBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2)).fill()
                let label = "\(index + 1)" as NSString
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 11, weight: .bold),
                    .foregroundColor: UIColor.white,
                ]
                let textSize = label.size(withAttributes: attributes)
                label.draw(at: CGPoint(x: point.x - textSize.width / 2, y: point.y - textSize.height / 2), withAttributes: attributes)
            }
        }
    }

    private static func region(fitting points: [Coordinate], aspect: CGFloat) -> MKCoordinateRegion {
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
