import Foundation
import os

/// Downloads from Hong Kong's open data services (DATA.GOV.HK, MTR, KMB) for every transit feature.
///
/// Live feeds are kept for a few seconds and identical requests share one download.
/// Directory files are stored in Caches, refreshed after their age limit, and the stale copy is used when offline.
/// Busy (429) and server errors are retried with a growing pause; cancelled tasks stop retrying.
public actor OpenDataClient {
    public static let shared = OpenDataClient()

    private let session: URLSession
    private var liveCache: [URL: (fetched: Date, data: Data)] = [:]
    private var inFlight: [URL: Task<Data?, Never>] = [:]
    private let log = Logger(subsystem: "OpenTrace", category: "OpenData")

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 90
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = ["Accept": "application/json, text/csv;q=0.9, */*;q=0.5"]
        session = URLSession(configuration: configuration)
    }

    /// A live feed such as next-train times. Answers younger than `maxAge` seconds are reused.
    public func live(_ url: URL, maxAge: TimeInterval = 20) async -> Data? {
        if let hit = liveCache[url], Date().timeIntervalSince(hit.fetched) < maxAge { return hit.data }
        let data = await shared(url, attempts: 2)
        if let data { liveCache[url] = (Date(), data) }
        return data
    }

    /// A directory file such as the station list or the fare table, kept on disk under `name`.
    public func file(_ url: URL, name: String, maxAge: TimeInterval) async -> Data? {
        let stored = Self.cacheFolder.appending(path: name)
        let age = (try? stored.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            .map { Date().timeIntervalSince($0) } ?? .infinity
        if age < maxAge, let cached = try? Data(contentsOf: stored) { return cached }
        if let fresh = await shared(url, attempts: 3) {
            try? fresh.write(to: stored, options: .atomic)
            return fresh
        }
        let stale = try? Data(contentsOf: stored)
        if stale != nil { log.notice("Using stale \(name, privacy: .public); refresh failed") }
        return stale
    }

    /// One download per URL at a time; later callers wait for the first.
    private func shared(_ url: URL, attempts: Int) async -> Data? {
        if let running = inFlight[url] { return await running.value }
        let task = Task { await self.download(url, attempts: attempts) }
        inFlight[url] = task
        let data = await task.value
        inFlight[url] = nil
        return data
    }

    private func download(_ url: URL, attempts: Int) async -> Data? {
        for attempt in 0..<attempts {
            if attempt > 0 {
                // The open data gateways refuse bursts, so back off before trying again.
                try? await Task.sleep(for: .seconds(Double(attempt) * 2))
            }
            if Task.isCancelled { return nil }
            do {
                let (data, response) = try await session.data(from: url)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if (200..<300).contains(status) { return data }
                log.error("\(url.host() ?? "", privacy: .public) answered \(status) for \(url.lastPathComponent, privacy: .public)")
                if status != 429, status < 500 { return nil }
            } catch {
                if (error as? URLError)?.code == .cancelled { return nil }
                log.error("\(url.lastPathComponent, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        return nil
    }

    private static let cacheFolder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
}

/// The next departure from a stop, read from a live feed.
public struct Departure: Sendable, Equatable {
    public var minutes: Int
    /// The operator only has the timetable for it, not a live position.
    public var scheduled: Bool
    /// The line is running late (MTR's delay flag).
    public var delayed: Bool

    public init(minutes: Int, scheduled: Bool = false, delayed: Bool = false) {
        self.minutes = minutes
        self.scheduled = scheduled
        self.delayed = delayed
    }
}

/// MTR's Next Train API on DATA.GOV.HK.
public enum MTRNextTrain {
    /// The next train at `station` on `line` that runs on to `to`.
    public static func departure(line: MTRLine, station: String, to: String) async -> Departure? {
        var components = URLComponents(string: "https://rt.data.gov.hk/v1/transport/mtr/getSchedule.php")!
        components.queryItems = [
            URLQueryItem(name: "line", value: line.rawValue),
            URLQueryItem(name: "sta", value: station),
        ]
        guard let url = components.url,
              let data = await OpenDataClient.shared.live(url),
              let schedule = try? JSONDecoder().decode(Schedule.self, from: data),
              schedule.status == 1,
              let board = schedule.data?["\(line.rawValue)-\(station)"] else { return nil }
        for trains in [board.UP, board.DOWN].compactMap({ $0 }) {
            guard let first = trains.first(where: { $0.valid != "N" }),
                  MTRRouter.heads(line: line, from: station, to: to, terminus: first.dest),
                  let minutes = Int(first.ttnt) else { continue }
            return Departure(minutes: minutes, delayed: schedule.isdelay == "Y")
        }
        return nil
    }

    private struct Schedule: Decodable {
        var status: Int
        var isdelay: String?
        var data: [String: Board]?
    }

    private struct Board: Decodable {
        var UP: [Train]?
        var DOWN: [Train]?
    }

    private struct Train: Decodable {
        var dest: String
        var ttnt: String
        var valid: String?
    }
}
