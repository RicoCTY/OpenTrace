import Foundation
import WTCore

public enum MTRLine: String, Sendable, CaseIterable {
    case ISL, TWL, KTL, TKO, TCL, AEL, EAL, TML, SIL, DRL

    public var nameEn: String {
        switch self {
        case .ISL: "Island"
        case .TWL: "Tsuen Wan"
        case .KTL: "Kwun Tong"
        case .TKO: "Tseung Kwan O"
        case .TCL: "Tung Chung"
        case .AEL: "Airport Express"
        case .EAL: "East Rail"
        case .TML: "Tuen Ma"
        case .SIL: "South Island"
        case .DRL: "Disneyland Resort"
        }
    }

    public var nameZh: String {
        switch self {
        case .ISL: "港島綫"
        case .TWL: "荃灣綫"
        case .KTL: "觀塘綫"
        case .TKO: "將軍澳綫"
        case .TCL: "東涌綫"
        case .AEL: "機場快綫"
        case .EAL: "東鐵綫"
        case .TML: "屯馬綫"
        case .SIL: "南港島綫"
        case .DRL: "迪士尼綫"
        }
    }

    public var colorHex: String {
        switch self {
        case .ISL: "007DC5"
        case .TWL: "E2231A"
        case .KTL: "00A651"
        case .TKO: "6B208B"
        case .TCL: "F7941D"
        case .AEL: "00888A"
        case .EAL: "5EB6E4"
        case .TML: "923011"
        case .SIL: "B5BD00"
        case .DRL: "F173AC"
        }
    }
}

public struct Arrival: Sendable, Equatable {
    public var destination: String
    public var minutes: Int?
    public var scheduled: String
    public init(destination: String, minutes: Int?, scheduled: String) {
        self.destination = destination
        self.minutes = minutes
        self.scheduled = scheduled
    }
}

public struct TransitArrivalClient: Sendable {
    public init() {}

    public func mtrNextTrain(line: String, station: String) async -> [Arrival] {
        var components = URLComponents(string: "https://rt.data.gov.hk/v1/transport/mtr/getSchedule.php")!
        components.queryItems = [
            URLQueryItem(name: "line", value: line),
            URLQueryItem(name: "sta", value: station),
            URLQueryItem(name: "lang", value: "EN"),
        ]
        guard let url = components.url, let data = try? await URLSession.shared.data(from: url).0,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataRoot = json["data"] as? [String: Any] else {
            return [Arrival(destination: line, minutes: nil, scheduled: "Every few minutes")]
        }
        var arrivals: [Arrival] = []
        for (_, value) in dataRoot {
            guard let directions = value as? [String: Any] else { continue }
            for direction in directions.values {
                guard let trains = direction as? [[String: Any]] else { continue }
                for train in trains.prefix(2) {
                    let dest = train["dest"] as? String ?? ""
                    let ttnt = train["ttnt"] as? String
                    arrivals.append(Arrival(destination: dest, minutes: ttnt.flatMap(Int.init), scheduled: ttnt.map { "\($0) min" } ?? "Scheduled"))
                }
            }
        }
        return arrivals.isEmpty ? [Arrival(destination: station, minutes: nil, scheduled: "Check the platform")] : arrivals
    }
}

/// Adult Octopus fares between stations, from MTR's open data (opendata.mtr.com.hk).
/// Loaded once, kept in Caches, refreshed weekly.
public actor MTRFares {
    public static let shared = MTRFares()

    /// Station code ("CEN") to the numeric id the fare table uses.
    private var ids: [String: String] = [:]
    /// "fromID-toID" to the fare in dollars.
    private var fares: [String: Double] = [:]
    private var loading: Task<Void, Never>?

    private static let base = URL(string: "https://opendata.mtr.com.hk/data/")!
    private static let maxAge: TimeInterval = 7 * 86_400

    /// Loads the fare table early, so the first trip doesn't wait for it.
    public func warmUp() async {
        _ = await octopusFare(from: "CEN", to: "ADM")
    }

    public func octopusFare(from: String, to: String) async -> Double? {
        if fares.isEmpty {
            if let loading { await loading.value } else {
                let task = Task { await self.load() }
                loading = task
                await task.value
                loading = nil
            }
        }
        guard let start = ids[from], let end = ids[to] else { return nil }
        return fares["\(start)-\(end)"]
    }

    private func load() async {
        guard let stations = await fetch("mtr_lines_and_stations.csv"),
              let table = await fetch("mtr_lines_fares.csv") else { return }
        var ids: [String: String] = [:]
        for row in Self.rows(stations) where row.count >= 4 {
            ids[row[2]] = row[3]
        }
        var fares: [String: Double] = [:]
        for row in Self.rows(table) where row.count >= 5 {
            if let fare = Double(row[4]) { fares["\(row[1])-\(row[3])"] = fare }
        }
        self.ids = ids
        self.fares = fares
    }

    /// The files are plain quoted CSV with no commas inside fields; the header row is skipped.
    private static func rows(_ data: Data) -> [[String]] {
        let text = String(decoding: data, as: UTF8.self)
        return text.split(whereSeparator: \.isNewline).dropFirst().map { line in
            line.split(separator: ",", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" \u{FEFF}"))
            }
        }
    }

    private func fetch(_ name: String) async -> Data? {
        await OpenDataClient.shared.file(Self.base.appending(path: name), name: "mtr-\(name)", maxAge: Self.maxAge)
    }
}

public enum TransitETA {
    /// Prefer Apple's transit ETA when it disagrees with ours by more than 30%.
    public static func displayMinutes(ours: Int, apple: Int?) -> Int {
        guard let apple, ours > 0 else { return apple ?? ours }
        let delta = abs(Double(apple - ours)) / Double(ours)
        return delta > 0.30 ? apple : ours
    }
}
