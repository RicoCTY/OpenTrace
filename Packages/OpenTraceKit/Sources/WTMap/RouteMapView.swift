import MapKit
import SwiftUI
import WTCore

/// A live route map the reader can pan and pinch, with the same walking line and stop dots as `RouteMapImage`.
public struct RouteMapView: View {
    let points: [Coordinate]
    let modes: [String]
    let aspect: CGFloat

    @State private var position: MapCameraPosition
    @State private var walked: [CLLocationCoordinate2D] = []

    public init(points: [Coordinate], modes: [String] = [], aspect: CGFloat = 4.0 / 3.0) {
        self.points = points
        self.modes = modes
        self.aspect = aspect
        _position = State(initialValue: points.isEmpty
            ? .automatic
            : .region(RouteMapImageStore.region(fitting: points, aspect: aspect)))
    }

    private static let blue = Color(red: 29.0 / 255, green: 155.0 / 255, blue: 240.0 / 255)

    public var body: some View {
        Map(position: $position, interactionModes: [.pan, .zoom]) {
            if walked.count > 1 {
                MapPolyline(coordinates: walked)
                    .stroke(Self.blue.opacity(0.95), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)) {
                    Circle()
                        .fill(.white)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().fill(Self.blue).padding(2.5))
                        .overlay(Circle().fill(.white).padding(5.5))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .environment(\.colorScheme, .light)
        .task(id: points.map { "\($0.latitude),\($0.longitude)" }.joined(separator: ";") + modes.joined(separator: ",")) {
            walked = await RoadRoute.path(points, modes: modes)
        }
    }
}
