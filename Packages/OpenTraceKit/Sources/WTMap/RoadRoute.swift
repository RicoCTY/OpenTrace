import MapKit
import WTCore

/// A route line that follows the real streets between stops instead of joining them straight.
/// Walking hops use walking directions. MTR and bus hops use road directions, the nearest street
/// path MapKit can give. Results are kept for the session, so the same route is asked for once.
@MainActor
public enum RoadRoute {
    private static var cache: [String: [CLLocationCoordinate2D]] = [:]

    /// `modes[i]` is the travel mode from stop i to stop i + 1. Missing hops are walked.
    /// A hop MapKit cannot route falls back to a straight join, so the line never breaks.
    public static func path(_ points: [Coordinate], modes: [String] = []) async -> [CLLocationCoordinate2D] {
        let stops = points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        guard stops.count > 1 else { return stops }
        let key = zip(stops.indices, stops).map { index, stop in
            let mode = index < modes.count ? modes[index] : "walk"
            return String(format: "%.5f,%.5f,%@", stop.latitude, stop.longitude, mode)
        }.joined(separator: ";")
        if let cached = cache[key] { return cached }
        let legs = await withTaskGroup(of: (Int, [CLLocationCoordinate2D]).self) { group in
            for index in 0..<(stops.count - 1) {
                let mode = index < modes.count ? modes[index] : "walk"
                let start = stops[index]
                let end = stops[index + 1]
                group.addTask { (index, await leg(from: start, to: end, mode: mode)) }
            }
            var found: [Int: [CLLocationCoordinate2D]] = [:]
            for await (index, leg) in group { found[index] = leg }
            return found
        }
        var path: [CLLocationCoordinate2D] = []
        for index in 0..<(stops.count - 1) {
            let leg = legs[index] ?? [stops[index], stops[index + 1]]
            path.append(contentsOf: path.isEmpty ? leg[...] : leg.dropFirst())
        }
        cache[key] = path
        return path
    }

    private nonisolated static func leg(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D, mode: String) async -> [CLLocationCoordinate2D] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end))
        request.transportType = mode == "walk" ? .walking : .automobile
        if let route = try? await MKDirections(request: request).calculate().routes.first {
            let count = route.polyline.pointCount
            var coordinates = Array(repeating: CLLocationCoordinate2D(), count: count)
            route.polyline.getCoordinates(&coordinates, range: NSRange(location: 0, length: count))
            if !coordinates.isEmpty { return [start] + coordinates + [end] }
        }
        return [start, end]
    }
}
