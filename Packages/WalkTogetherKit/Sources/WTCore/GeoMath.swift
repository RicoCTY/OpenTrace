import Foundation

public enum HongKong: Sendable {
    public static let minLatitude = 22.15
    public static let maxLatitude = 22.58
    public static let minLongitude = 113.82
    public static let maxLongitude = 114.45

    public static func contains(latitude: Double, longitude: Double) -> Bool {
        latitude >= minLatitude && latitude <= maxLatitude && longitude >= minLongitude && longitude <= maxLongitude
    }

    /// Rounds a coordinate to about `meters` so itinerary starts are not a precise GPS trace.
    public static func rounded(latitude: Double, longitude: Double, meters: Double = 100) -> (latitude: Double, longitude: Double) {
        let latStep = meters / 111_320
        let cosLat = cos(latitude * .pi / 180)
        let lonStep = meters / (111_320 * max(cosLat, 0.2))
        let roundedLat = (latitude / latStep).rounded() * latStep
        let roundedLon = (longitude / lonStep).rounded() * lonStep
        return (roundedLat, roundedLon)
    }
}

public enum GeoMath: Sendable {
    public static func distanceMeters(fromLat: Double, fromLon: Double, toLat: Double, toLon: Double) -> Double {
        let earth = 6_371_000.0
        let lat1 = fromLat * .pi / 180
        let lat2 = toLat * .pi / 180
        let dLat = (toLat - fromLat) * .pi / 180
        let dLon = (toLon - fromLon) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earth * asin(min(1, sqrt(a)))
    }

    public static func interpolate(fromLat: Double, fromLon: Double, toLat: Double, toLon: Double, spacingMeters: Double) -> [(latitude: Double, longitude: Double)] {
        let distance = distanceMeters(fromLat: fromLat, fromLon: fromLon, toLat: toLat, toLon: toLon)
        guard distance > spacingMeters, spacingMeters > 0 else { return [] }
        let steps = Int(distance / spacingMeters)
        var points: [(Double, Double)] = []
        for step in 1..<steps {
            let t = Double(step) / Double(steps)
            points.append((fromLat + (toLat - fromLat) * t, fromLon + (toLon - fromLon) * t))
        }
        return points.map { (latitude: $0.0, longitude: $0.1) }
    }

    public static func pointInPolygon(latitude: Double, longitude: Double, ring: [(latitude: Double, longitude: Double)]) -> Bool {
        guard ring.count >= 3 else { return false }
        var inside = false
        var previous = ring[ring.count - 1]
        for current in ring {
            let intersects = ((current.longitude > longitude) != (previous.longitude > longitude))
                && (latitude < (previous.latitude - current.latitude) * (longitude - current.longitude) / (previous.longitude - current.longitude + 0.000_000_1) + current.latitude)
            if intersects { inside.toggle() }
            previous = current
        }
        return inside
    }

    public static func boundingBox(of ring: [(latitude: Double, longitude: Double)]) -> (minLat: Double, maxLat: Double, minLon: Double, maxLon: Double)? {
        guard let first = ring.first else { return nil }
        var box = (first.latitude, first.latitude, first.longitude, first.longitude)
        for point in ring {
            box.0 = min(box.0, point.latitude)
            box.1 = max(box.1, point.latitude)
            box.2 = min(box.2, point.longitude)
            box.3 = max(box.3, point.longitude)
        }
        return box
    }
}

public struct LocationSample: Sendable, Equatable {
    public var latitude: Double
    public var longitude: Double
    public var horizontalAccuracy: Double
    public var speed: Double
    public var timestamp: Date
    public var isSimulated: Bool

    public init(latitude: Double, longitude: Double, horizontalAccuracy: Double, speed: Double, timestamp: Date, isSimulated: Bool = false) {
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
        self.speed = speed
        self.timestamp = timestamp
        self.isSimulated = isSimulated
    }
}

public struct LocationFilter: Sendable {
    public var maxAccuracyMeters: Double
    public var maxSustainedSpeed: Double
    public var maxJumpMeters: Double
    public var maxJumpSeconds: TimeInterval
    private var lastAccepted: LocationSample?
    private var fastStreak = 0

    public init(maxAccuracyMeters: Double = 40, maxSustainedSpeed: Double = 3.5, maxJumpMeters: Double = 150, maxJumpSeconds: TimeInterval = 10) {
        self.maxAccuracyMeters = maxAccuracyMeters
        self.maxSustainedSpeed = maxSustainedSpeed
        self.maxJumpMeters = maxJumpMeters
        self.maxJumpSeconds = maxJumpSeconds
    }

    public mutating func accept(_ sample: LocationSample) -> Bool {
        if sample.isSimulated || sample.horizontalAccuracy < 0 || sample.horizontalAccuracy > maxAccuracyMeters {
            return false
        }
        if sample.speed >= 0, sample.speed > maxSustainedSpeed {
            fastStreak += 1
            if fastStreak >= 2 { return false }
        } else {
            fastStreak = 0
        }
        if let last = lastAccepted {
            let gap = sample.timestamp.timeIntervalSince(last.timestamp)
            let distance = GeoMath.distanceMeters(fromLat: last.latitude, fromLon: last.longitude, toLat: sample.latitude, toLon: sample.longitude)
            if gap >= 0, gap < maxJumpSeconds, distance > maxJumpMeters {
                return false
            }
        }
        lastAccepted = sample
        return true
    }
}

public struct TrackFix: Sendable, Equatable {
    public var latitude: Double
    public var longitude: Double
    public var timestamp: Date

    public init(latitude: Double, longitude: Double, timestamp: Date) {
        self.latitude = latitude
        self.longitude = longitude
        self.timestamp = timestamp
    }
}

public enum CellRasterizer: Sendable {
    public static func cells(
        along fixes: [TrackFix],
        spacingMeters: Double = 20,
        maxGapMeters: Double = 150,
        maxGapSeconds: TimeInterval = 60
    ) -> [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        func record(_ latitude: Double, _ longitude: Double) {
            let hash = Geohash.cellHash(latitude: latitude, longitude: longitude)
            if seen.insert(hash).inserted { ordered.append(hash) }
        }
        for (index, fix) in fixes.enumerated() {
            record(fix.latitude, fix.longitude)
            guard index + 1 < fixes.count else { continue }
            let next = fixes[index + 1]
            let gap = next.timestamp.timeIntervalSince(fix.timestamp)
            let distance = GeoMath.distanceMeters(fromLat: fix.latitude, fromLon: fix.longitude, toLat: next.latitude, toLon: next.longitude)
            guard gap >= 0, gap < maxGapSeconds, distance < maxGapMeters else { continue }
            for point in GeoMath.interpolate(fromLat: fix.latitude, fromLon: fix.longitude, toLat: next.latitude, toLon: next.longitude, spacingMeters: spacingMeters) {
                record(point.latitude, point.longitude)
            }
        }
        return ordered
    }
}
