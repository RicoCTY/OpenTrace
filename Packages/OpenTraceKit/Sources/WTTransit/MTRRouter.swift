import CoreLocation
import Foundation
import WTCore

public struct MTRStation: Sendable, Equatable, Identifiable {
    public var id: String
    public var nameEn: String
    public var nameZh: String
    public var latitude: Double
    public var longitude: Double
    public var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

public struct MTRRide: Sendable, Equatable, Identifiable {
    public var id: String
    public var line: MTRLine
    public var from: MTRStation
    public var to: MTRStation
    public var stops: Int
    public var minutes: Int
}

public struct MTRJourney: Sendable, Equatable {
    public var origin: MTRStation
    public var destination: MTRStation
    public var rides: [MTRRide]
    public var accessMinutes: Int
    public var egressMinutes: Int
    public var minutes: Int
    public var interchanges: Int { max(0, rides.count - 1) }
}

public enum MTRRouter {
    public static func journey(from origin: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D) -> MTRJourney? {
        let start = nearest(origin)
        let end = nearest(destination)
        guard let path = route(from: start.station.id, to: end.station.id) else { return nil }
        let rides = rides(along: path.nodes)
        return MTRJourney(
            origin: start.station,
            destination: end.station,
            rides: rides,
            accessMinutes: start.minutes,
            egressMinutes: end.minutes,
            minutes: path.cost + start.minutes + end.minutes
        )
    }

    public static func station(_ id: String) -> MTRStation? { stationsByID[id] }

    /// The closest station and roughly how many minutes it is on foot.
    public static func nearestStation(to coordinate: CLLocationCoordinate2D) -> (station: MTRStation, walkMinutes: Int) {
        let found = nearest(coordinate)
        return (found.station, found.minutes)
    }

    /// Whether a train bound for `terminus` on `line` runs from `from` towards `to`.
    public static func heads(line: MTRLine, from: String, to: String, terminus: String) -> Bool {
        guard let order = rideLines.first(where: { $0.0 == line })?.1,
              let start = order.firstIndex(of: from), let end = order.firstIndex(of: to) else { return false }
        // Branch termini sit past the station their branch leaves from.
        let stand = ["LHP": "TKO", "LMC": "SHS"][terminus] ?? terminus
        guard let last = order.firstIndex(of: stand) else { return false }
        return end > start ? last >= end : last <= end
    }

    private struct Node: Hashable {
        var station: String
        var line: MTRLine?
    }

    private struct Link {
        var to: String
        var line: MTRLine?
        var minutes: Int
    }

    private static func route(from start: String, to end: String) -> (nodes: [(Node, MTRLine?)], cost: Int)? {
        if start == end { return ([(Node(station: start, line: nil), nil)], 0) }
        let begin = Node(station: start, line: nil)
        var dist: [Node: Int] = [begin: 0]
        var prev: [Node: (Node, MTRLine?)] = [:]
        var heap: [(Int, Node)] = [(0, begin)]
        var best: (Int, Node)?
        while !heap.isEmpty {
            heap.sort { $0.0 < $1.0 }
            let (cost, node) = heap.removeFirst()
            if dist[node] != cost { continue }
            if node.station == end {
                if best == nil || cost < best!.0 { best = (cost, node) }
                continue
            }
            if let best, cost >= best.0 { continue }
            for link in links[node.station] ?? [] {
                let change = (node.line != nil && link.line != nil && node.line != link.line) ? 5 : 0
                let next = Node(station: link.to, line: link.line)
                let nextCost = cost + link.minutes + change
                if nextCost < dist[next] ?? .max {
                    dist[next] = nextCost
                    prev[next] = (node, link.line)
                    heap.append((nextCost, next))
                }
            }
        }
        guard let best else { return nil }
        var chain: [(Node, MTRLine?)] = []
        var cursor: Node? = best.1
        while let node = cursor {
            if let earlier = prev[node] {
                chain.append((node, earlier.1))
                cursor = earlier.0
            } else {
                chain.append((node, nil))
                break
            }
        }
        return (chain.reversed(), best.0)
    }

    private static func rides(along chain: [(Node, MTRLine?)]) -> [MTRRide] {
        let hops = chain
        var results: [MTRRide] = []
        var index = 0
        while index < hops.count - 1 {
            guard let line = hops[index + 1].1 else {
                index += 1
                continue
            }
            var end = index + 1
            while end + 1 < hops.count, hops[end + 1].1 == line { end += 1 }
            let from = hops[index].0.station
            let to = hops[end].0.station
            let stops = end - index
            if let origin = stationsByID[from], let destination = stationsByID[to] {
                results.append(MTRRide(id: "\(line.rawValue)-\(from)-\(to)", line: line, from: origin, to: destination, stops: stops, minutes: stops * 2))
            }
            index = end
        }
        return results
    }

    private static func nearest(_ coordinate: CLLocationCoordinate2D) -> (station: MTRStation, minutes: Int) {
        var best = stations[0]
        var bestMinutes = Int.max
        for station in stations {
            let minutes = walkMinutes(from: coordinate, to: station.coordinate)
            if minutes < bestMinutes {
                best = station
                bestMinutes = minutes
            }
        }
        return (best, bestMinutes)
    }

    private static func walkMinutes(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> Int {
        let lat = (from.latitude - to.latitude) * 111_000
        let lon = (from.longitude - to.longitude) * 111_000 * cos(from.latitude * .pi / 180)
        let meters = hypot(lat, lon)
        return max(1, Int((meters / 75).rounded()))
    }

    private static let stations: [MTRStation] = [
        s("CEN", "Central", "中環", 22.2819, 114.1583), s("ADM", "Admiralty", "金鐘", 22.2794, 114.1646),
        s("WAC", "Wan Chai", "灣仔", 22.2774, 114.1731), s("CAB", "Causeway Bay", "銅鑼灣", 22.2804, 114.1850),
        s("TIH", "Tin Hau", "天后", 22.2824, 114.1920), s("FOH", "Fortress Hill", "炮台山", 22.2880, 114.1934),
        s("NOP", "North Point", "北角", 22.2913, 114.2003), s("QUB", "Quarry Bay", "鰂魚涌", 22.2878, 114.2097),
        s("TAK", "Tai Koo", "太古", 22.2847, 114.2164), s("SWH", "Sai Wan Ho", "西灣河", 22.2819, 114.2222),
        s("SKW", "Shau Kei Wan", "筲箕灣", 22.2792, 114.2286), s("HFC", "Heng Fa Chuen", "杏花邨", 22.2767, 114.2397),
        s("CHW", "Chai Wan", "柴灣", 22.2646, 114.2373), s("KET", "Kennedy Town", "堅尼地城", 22.2813, 114.1288),
        s("HKU", "HKU", "香港大學", 22.2840, 114.1351), s("SYP", "Sai Ying Pun", "西營盤", 22.2856, 114.1424),
        s("SHW", "Sheung Wan", "上環", 22.2865, 114.1518),
        s("TST", "Tsim Sha Tsui", "尖沙咀", 22.2975, 114.1722), s("JOR", "Jordan", "佐敦", 22.3047, 114.1716),
        s("YMT", "Yau Ma Tei", "油麻地", 22.3130, 114.1706), s("MOK", "Mong Kok", "旺角", 22.3193, 114.1694),
        s("PRE", "Prince Edward", "太子", 22.3246, 114.1683), s("SSP", "Sham Shui Po", "深水埗", 22.3307, 114.1622),
        s("CSW", "Cheung Sha Wan", "長沙灣", 22.3354, 114.1564), s("LCK", "Lai Chi Kok", "荔枝角", 22.3372, 114.1481),
        s("MEF", "Mei Foo", "美孚", 22.3378, 114.1378), s("LAK", "Lai King", "荔景", 22.3485, 114.1262),
        s("KWF", "Kwai Fong", "葵芳", 22.3567, 114.1278), s("KWH", "Kwai Hing", "葵興", 22.3630, 114.1312),
        s("TWH", "Tai Wo Hau", "大窩口", 22.3707, 114.1251), s("TSW", "Tsuen Wan", "荃灣", 22.3736, 114.1178),
        s("WHA", "Whampoa", "黃埔", 22.3051, 114.1896), s("HOM", "Ho Man Tin", "何文田", 22.3094, 114.1827),
        s("SKM", "Shek Kip Mei", "石硤尾", 22.3318, 114.1688), s("KOT", "Kowloon Tong", "九龍塘", 22.3369, 114.1762),
        s("LOF", "Lok Fu", "樂富", 22.3380, 114.1870), s("WTS", "Wong Tai Sin", "黃大仙", 22.3417, 114.1935),
        s("DIH", "Diamond Hill", "鑽石山", 22.3400, 114.2017), s("CHH", "Choi Hung", "彩虹", 22.3348, 114.2090),
        s("KOB", "Kowloon Bay", "九龍灣", 22.3233, 114.2140), s("NTK", "Ngau Tau Kok", "牛頭角", 22.3154, 114.2191),
        s("KWT", "Kwun Tong", "觀塘", 22.3121, 114.2264), s("LAT", "Lam Tin", "藍田", 22.3069, 114.2328),
        s("YAT", "Yau Tong", "油塘", 22.2980, 114.2372), s("TIK", "Tiu Keng Leng", "調景嶺", 22.3040, 114.2525),
        s("TKO", "Tseung Kwan O", "將軍澳", 22.3074, 114.2600), s("HAH", "Hang Hau", "坑口", 22.3155, 114.2644),
        s("POA", "Po Lam", "寶琳", 22.3225, 114.2578), s("LHP", "LOHAS Park", "康城", 22.2954, 114.2692),
        s("HOK", "Hong Kong", "香港", 22.2847, 114.1581), s("KOW", "Kowloon", "九龍", 22.3046, 114.1615),
        s("OLY", "Olympic", "奧運", 22.3178, 114.1602), s("NAC", "Nam Cheong", "南昌", 22.3267, 114.1536),
        s("TSY", "Tsing Yi", "青衣", 22.3585, 114.1074), s("SUN", "Sunny Bay", "欣澳", 22.3317, 114.0288),
        s("TUC", "Tung Chung", "東涌", 22.2893, 113.9414), s("AIR", "Airport", "機場", 22.3158, 113.9365),
        s("AWE", "AsiaWorld-Expo", "博覽館", 22.3214, 113.9410),
        s("ETS", "East Tsim Sha Tsui", "尖東", 22.2950, 114.1742), s("HUH", "Hung Hom", "紅磡", 22.3031, 114.1816),
        s("MKK", "Mong Kok East", "旺角東", 22.3222, 114.1726), s("EXC", "Exhibition Centre", "會展", 22.2816, 114.1753),
        s("TAW", "Tai Wai", "大圍", 22.3728, 114.1786), s("SHT", "Sha Tin", "沙田", 22.3825, 114.1878),
        s("FOT", "Fo Tan", "火炭", 22.3952, 114.1981), s("UNI", "University", "大學", 22.4134, 114.2100),
        s("TAP", "Tai Po Market", "大埔墟", 22.4446, 114.1706), s("TWO", "Tai Wo", "太和", 22.4510, 114.1613),
        s("FAN", "Fanling", "粉嶺", 22.4920, 114.1387), s("SHS", "Sheung Shui", "上水", 22.5014, 114.1280),
        s("LOW", "Lo Wu", "羅湖", 22.5284, 114.1133), s("LMC", "Lok Ma Chau", "落馬洲", 22.5144, 114.0656),
        s("WKS", "Wu Kai Sha", "烏溪沙", 22.4292, 114.2438), s("MOS", "Ma On Shan", "馬鞍山", 22.4248, 114.2317),
        s("HEO", "Heng On", "恆安", 22.4175, 114.2258), s("TSH", "Tai Shui Hang", "大水坑", 22.4084, 114.2227),
        s("SHM", "Shek Mun", "石門", 22.3878, 114.2084), s("CIO", "City One", "第一城", 22.3829, 114.2035),
        s("STW", "Sha Tin Wai", "沙田圍", 22.3772, 114.1950), s("CKT", "Che Kung Temple", "車公廟", 22.3747, 114.1860),
        s("HIK", "Hin Keng", "顯徑", 22.3639, 114.1711), s("KAT", "Kai Tak", "啟德", 22.3307, 114.1994),
        s("SUW", "Sung Wong Toi", "宋皇臺", 22.3258, 114.1914), s("TKW", "To Kwa Wan", "土瓜灣", 22.3172, 114.1876),
        s("AUS", "Austin", "柯士甸", 22.3047, 114.1663), s("TWW", "Tsuen Wan West", "荃灣西", 22.3684, 114.1098),
        s("KSR", "Kam Sheung Road", "錦上路", 22.4347, 114.0635), s("YUL", "Yuen Long", "元朗", 22.4461, 114.0347),
        s("LOP", "Long Ping", "朗屏", 22.4476, 114.0254), s("TIS", "Tin Shui Wai", "天水圍", 22.4482, 114.0047),
        s("SIH", "Siu Hong", "兆康", 22.4120, 113.9788), s("TUM", "Tuen Mun", "屯門", 22.3950, 113.9731),
        s("OCP", "Ocean Park", "海洋公園", 22.2486, 114.1742), s("WCH", "Wong Chuk Hang", "黃竹坑", 22.2480, 114.1681),
        s("LET", "Lei Tung", "利東", 22.2420, 114.1561), s("SOH", "South Horizons", "海怡半島", 22.2425, 114.1490),
        s("DIS", "Disneyland Resort", "迪士尼", 22.3153, 114.0452),
    ]

    private static let stationsByID = Dictionary(uniqueKeysWithValues: stations.map { ($0.id, $0) })

    private static let rideLines: [(MTRLine, [String])] = [
        (.ISL, ["KET", "HKU", "SYP", "SHW", "CEN", "ADM", "WAC", "CAB", "TIH", "FOH", "NOP", "QUB", "TAK", "SWH", "SKW", "HFC", "CHW"]),
        (.TWL, ["CEN", "ADM", "TST", "JOR", "YMT", "MOK", "PRE", "SSP", "CSW", "LCK", "MEF", "LAK", "KWF", "KWH", "TWH", "TSW"]),
        (.KTL, ["WHA", "HOM", "YMT", "MOK", "PRE", "SKM", "KOT", "LOF", "WTS", "DIH", "CHH", "KOB", "NTK", "KWT", "LAT", "YAT", "TIK"]),
        (.TKO, ["NOP", "QUB", "YAT", "TIK", "TKO", "HAH", "POA"]),
        (.TCL, ["HOK", "KOW", "OLY", "NAC", "LAK", "TSY", "SUN", "TUC"]),
        (.AEL, ["HOK", "KOW", "TSY", "AIR", "AWE"]),
        (.EAL, ["ADM", "EXC", "HUH", "MKK", "KOT", "TAW", "SHT", "FOT", "UNI", "TAP", "TWO", "FAN", "SHS", "LOW"]),
        (.TML, ["WKS", "MOS", "HEO", "TSH", "SHM", "CIO", "STW", "CKT", "TAW", "HIK", "DIH", "KAT", "SUW", "TKW", "HOM", "HUH", "ETS", "AUS", "NAC", "MEF", "TWW", "KSR", "YUL", "LOP", "TIS", "SIH", "TUM"]),
        (.SIL, ["ADM", "OCP", "WCH", "LET", "SOH"]),
        (.DRL, ["SUN", "DIS"]),
    ]

    private static let links: [String: [Link]] = {
        var map: [String: [Link]] = [:]
        func add(_ from: String, _ to: String, _ line: MTRLine?, _ minutes: Int) {
            map[from, default: []].append(Link(to: to, line: line, minutes: minutes))
            map[to, default: []].append(Link(to: from, line: line, minutes: minutes))
        }
        for (line, ids) in rideLines {
            for pair in zip(ids, ids.dropFirst()) { add(pair.0, pair.1, line, 2) }
        }
        add("TKO", "LHP", .TKO, 3)
        add("SHS", "LMC", .EAL, 4)
        add("CEN", "HOK", nil, 5)
        add("TST", "ETS", nil, 4)
        add("JOR", "AUS", nil, 5)
        return map
    }()

    private static func s(_ id: String, _ en: String, _ zh: String, _ lat: Double, _ lon: Double) -> MTRStation {
        MTRStation(id: id, nameEn: en, nameZh: zh, latitude: lat, longitude: lon)
    }
}
