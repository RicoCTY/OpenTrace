import CoreLocation
import Foundation
import WTCore

/// One KMB bus ride between a stop near the start and a stop near the end.
public struct BusRide: Sendable, Equatable {
    public var route: String
    public var fromEn: String
    public var fromZh: String
    public var toEn: String
    public var toZh: String
    /// Empty for circular routes, which end where they start.
    public var towardsEn: String
    public var towardsZh: String
    public var stops: Int
    public var walkToStopMeters: Int
    public var walkFromStopMeters: Int
    /// Walk to the stop, ride, walk from the stop.
    public var minutes: Int
}

/// KMB stops and the order each route serves them, from the Transport Department's open data
/// (data.etabus.gov.hk). Loaded once, kept in Caches, refreshed weekly.
public actor KMBDirectory {
    public static let shared = KMBDirectory()

    private struct Stop: Sendable {
        var nameEn: String
        var nameZh: String
        var coordinate: CLLocationCoordinate2D
    }

    private var stops: [String: Stop] = [:]
    /// Stop ids in riding order for each "route|bound|service_type".
    private var patterns: [String: [String]] = [:]
    /// Which patterns call at a stop, and where in the pattern.
    private var servedBy: [String: [(pattern: String, index: Int)]] = [:]
    private var loading: Task<Void, Never>?

    private static let base = URL(string: "https://data.etabus.gov.hk/v1/transport/kmb/")!
    private static let maxAge: TimeInterval = 7 * 86_400
    /// Farthest walk to or from a bus stop that still counts as "near".
    private static let stopReach: Double = 600

    public var isReady: Bool { !patterns.isEmpty }

    /// Loads the directory from the device cache, downloading it the first time or once it is a week old.
    public func prepare() async {
        if isReady { return }
        if let loading { return await loading.value }
        let task = Task { await self.load() }
        loading = task
        await task.value
        loading = nil
    }

    /// The quickest single KMB ride, if a route serves a stop near each end in that order.
    public func ride(from origin: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D) -> BusRide? {
        guard isReady else { return nil }
        let starts = nearby(origin)
        let ends = Dictionary(nearby(destination).map { ($0.id, $0.meters) }, uniquingKeysWith: min)
        guard !starts.isEmpty, !ends.isEmpty else { return nil }
        var best: (cost: Double, ride: BusRide)?
        for start in starts {
            for (pattern, index) in servedBy[start.id] ?? [] {
                guard let order = patterns[pattern], index + 1 < order.count else { continue }
                for later in (index + 1)..<order.count {
                    guard let walkOff = ends[order[later]] else { continue }
                    let count = later - index
                    let cost = (start.meters + walkOff) / 75 + Double(count) * 1.6
                    if best == nil || cost < best!.cost,
                       let from = stops[start.id], let to = stops[order[later]], let last = order.last.flatMap({ stops[$0] }) {
                        let route = pattern.split(separator: "|").first.map(String.init) ?? pattern
                        let circular = order.first.flatMap { stops[$0] }.map { start in
                            start.nameEn == last.nameEn
                                || CLLocation(latitude: start.coordinate.latitude, longitude: start.coordinate.longitude)
                                    .distance(from: CLLocation(latitude: last.coordinate.latitude, longitude: last.coordinate.longitude)) < 300
                        } ?? false
                        best = (cost, BusRide(
                            route: route,
                            fromEn: from.nameEn,
                            fromZh: from.nameZh,
                            toEn: to.nameEn,
                            toZh: to.nameZh,
                            towardsEn: circular ? "" : last.nameEn,
                            towardsZh: circular ? "" : last.nameZh,
                            stops: count,
                            walkToStopMeters: Int(start.meters),
                            walkFromStopMeters: Int(walkOff),
                            minutes: Int(cost.rounded()) + 5
                        ))
                    }
                    break
                }
            }
        }
        return best?.ride
    }

    private func nearby(_ point: CLLocationCoordinate2D) -> [(id: String, meters: Double)] {
        let here = CLLocation(latitude: point.latitude, longitude: point.longitude)
        let latSpan = Self.stopReach / 111_000
        return stops.compactMap { id, stop -> (id: String, meters: Double)? in
            guard abs(stop.coordinate.latitude - point.latitude) < latSpan else { return nil }
            let meters = here.distance(from: CLLocation(latitude: stop.coordinate.latitude, longitude: stop.coordinate.longitude))
            return meters <= Self.stopReach ? (id, meters) : nil
        }
        .sorted { $0.meters < $1.meters }
        .prefix(40)
        .map { $0 }
    }

    // MARK: Loading

    private struct StopRow: Decodable {
        var stop: String
        var name_en: String
        var name_tc: String
        var lat: String
        var long: String
    }

    private struct RouteStopRow: Decodable {
        var route: String
        var bound: String
        var service_type: String
        var seq: String
        var stop: String
    }

    private struct Envelope<Row: Decodable>: Decodable {
        var data: [Row]
    }

    private func load() async {
        guard let stopData = await fetch("stop"),
              let stopRows = try? JSONDecoder().decode(Envelope<StopRow>.self, from: stopData).data,
              let routeData = await fetch("route-stop"),
              let routeRows = try? JSONDecoder().decode(Envelope<RouteStopRow>.self, from: routeData).data else {
            return
        }
        var stops: [String: Stop] = [:]
        for row in stopRows {
            guard let lat = Double(row.lat), let lon = Double(row.long) else { continue }
            stops[row.stop] = Stop(
                nameEn: Self.tidy(row.name_en, english: true),
                nameZh: Self.tidy(row.name_tc, english: false),
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)
            )
        }
        var ordered: [String: [(Int, String)]] = [:]
        for row in routeRows {
            ordered["\(row.route)|\(row.bound)|\(row.service_type)", default: []].append((Int(row.seq) ?? 0, row.stop))
        }
        var patterns: [String: [String]] = [:]
        var servedBy: [String: [(pattern: String, index: Int)]] = [:]
        for (key, rows) in ordered {
            let order = rows.sorted { $0.0 < $1.0 }.map(\.1)
            patterns[key] = order
            for (index, stop) in order.enumerated() {
                servedBy[stop, default: []].append((key, index))
            }
        }
        self.stops = stops
        self.patterns = patterns
        self.servedBy = servedBy
    }

    /// Cached copy when it is fresh, otherwise the network, falling back to a stale copy.
    private func fetch(_ endpoint: String) async -> Data? {
        let file = Self.cacheFile(endpoint)
        let age = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            .map { Date().timeIntervalSince($0) } ?? .infinity
        if age < Self.maxAge, let cached = try? Data(contentsOf: file) { return cached }
        // The open data gateway refuses requests that arrive too close together.
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(3 * attempt)) }
            var request = URLRequest(url: Self.base.appending(path: endpoint))
            request.timeoutInterval = 60
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            try? data.write(to: file, options: .atomic)
            return data
        }
        return try? Data(contentsOf: file)
    }

    private static func cacheFile(_ endpoint: String) -> URL {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return folder.appending(path: "kmb-\(endpoint).json")
    }

    /// "STAR FERRY (TS902)" becomes "Star Ferry"; Chinese names lose the same code.
    private static func tidy(_ raw: String, english: Bool) -> String {
        let trimmed = raw.replacingOccurrences(of: #"\s*\([A-Z]{1,3}\d+\)$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard english else { return trimmed }
        return trimmed.split(separator: " ").map { word in
            acronyms.contains(String(word)) ? String(word) : word.lowercased().capitalized
        }.joined(separator: " ")
    }

    private static let acronyms: Set<String> = ["BBI", "PTI", "MTR", "HK", "KMB", "GPO", "IFC", "YMCA", "HKU", "CUHK"]
}
