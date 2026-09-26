import CoreLocation
import Foundation
import WTCore
import WTPersistence

public struct WalkSnapshot: Sendable, Equatable {
    public var isWalking: Bool
    public var startedAt: Date?
    public var distanceMeters: Double
    public var newCells: Int
    public var areaName: String?
    public var exploredFraction: Double
    public init(isWalking: Bool = false, startedAt: Date? = nil, distanceMeters: Double = 0, newCells: Int = 0, areaName: String? = nil, exploredFraction: Double = 0) {
        self.isWalking = isWalking
        self.startedAt = startedAt
        self.distanceMeters = distanceMeters
        self.newCells = newCells
        self.areaName = areaName
        self.exploredFraction = exploredFraction
    }
}

public actor WalkSessionService {
    private let database: AppDatabase
    private var filter = LocationFilter()
    private var serviceSession: CLServiceSession?
    private var backgroundSession: CLBackgroundActivitySession?
    private var task: Task<Void, Never>?
    private var snapshot = WalkSnapshot()
    private var lastFix: TrackFix?
    private var accepted: [TrackFix] = []
    private let onChange: @Sendable (WalkSnapshot) -> Void

    public init(database: AppDatabase, onChange: @escaping @Sendable (WalkSnapshot) -> Void = { _ in }) {
        self.database = database
        self.onChange = onChange
    }

    public func current() -> WalkSnapshot { snapshot }

    public func start() {
        guard task == nil else { return }
        serviceSession = CLServiceSession(authorization: .whenInUse, fullAccuracyPurposeKey: "WalkTracking")
        backgroundSession = CLBackgroundActivitySession()
        snapshot = WalkSnapshot(isWalking: true, startedAt: Date())
        onChange(snapshot)
        task = Task { [weak self] in
            guard let self else { return }
            let updates = CLLocationUpdate.liveUpdates(.fitness)
            do {
                for try await update in updates {
                    if Task.isCancelled { break }
                    await self.consume(update)
                }
            } catch {
                Log.error("walk updates ended: \(error.localizedDescription)")
            }
        }
    }

    public func stop() async -> WalkSnapshot {
        task?.cancel()
        task = nil
        backgroundSession?.invalidate()
        backgroundSession = nil
        serviceSession?.invalidate()
        serviceSession = nil
        let cells = CellRasterizer.cells(along: accepted)
        let day = Self.dayString(Date())
        let inserted = (try? database.recordCells(cells, day: day)) ?? 0
        snapshot.isWalking = false
        snapshot.newCells = inserted
        onChange(snapshot)
        accepted.removeAll()
        lastFix = nil
        filter = LocationFilter()
        return snapshot
    }

    /// Recreate sessions after a background relaunch while a walk is in progress.
    public func recoverIfNeeded() {
        guard snapshot.isWalking, task == nil else { return }
        start()
    }

    private func consume(_ update: CLLocationUpdate) {
        if update.stationary { return }
        guard let location = update.location else { return }
        let sample = LocationSample(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            horizontalAccuracy: location.horizontalAccuracy,
            speed: location.speed,
            timestamp: location.timestamp,
            isSimulated: location.sourceInformation?.isSimulatedBySoftware == true
        )
        guard filter.accept(sample) else { return }
        let fix = TrackFix(latitude: sample.latitude, longitude: sample.longitude, timestamp: sample.timestamp)
        if let last = lastFix {
            snapshot.distanceMeters += GeoMath.distanceMeters(fromLat: last.latitude, fromLon: last.longitude, toLat: fix.latitude, toLon: fix.longitude)
        }
        lastFix = fix
        accepted.append(fix)
        let cells = CellRasterizer.cells(along: accepted)
        let day = Self.dayString(Date())
        snapshot.newCells = (try? database.recordCells(cells, day: day)) ?? snapshot.newCells
        onChange(snapshot)
    }

    private static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Asia/Hong_Kong")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

public struct AreaLocator: Sendable {
    public struct Polygon: Sendable {
        public var id: String
        public var nameEn: String
        public var nameZh: String
        public var kind: String
        public var ring: [(latitude: Double, longitude: Double)]
        public var box: (minLat: Double, maxLat: Double, minLon: Double, maxLon: Double)
    }

    public var polygons: [Polygon]

    public init(polygons: [Polygon] = []) {
        self.polygons = polygons
    }

    public func locate(latitude: Double, longitude: Double) -> Polygon? {
        polygons.first { polygon in
            latitude >= polygon.box.minLat && latitude <= polygon.box.maxLat && longitude >= polygon.box.minLon && longitude <= polygon.box.maxLon
                && GeoMath.pointInPolygon(latitude: latitude, longitude: longitude, ring: polygon.ring)
        }
    }
}
