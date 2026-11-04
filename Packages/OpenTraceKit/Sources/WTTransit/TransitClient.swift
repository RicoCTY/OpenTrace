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

public enum TransitETA {
    /// Prefer Apple's transit ETA when it disagrees with ours by more than 30%.
    public static func displayMinutes(ours: Int, apple: Int?) -> Int {
        guard let apple, ours > 0 else { return apple ?? ours }
        let delta = abs(Double(apple - ours)) / Double(ours)
        return delta > 0.30 ? apple : ours
    }
}
