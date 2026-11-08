import Foundation
import WTCore

/// One thing to do today, from the LCSD open data feed or the built-in highlights.
struct WhatsOnItem: Identifiable, Equatable, Sendable {
    var id: String
    var titleEn: String
    var titleZh: String
    var categoryEn: String
    var categoryZh: String
    var symbol: String
    var venueEn: String
    var venueZh: String
    var whenEn: String
    var whenZh: String
    var latitude: Double
    var longitude: Double
    /// English name used to find a photo of the venue.
    var photoName: String

    func title(chinese: Bool) -> String { chinese && !titleZh.isEmpty ? titleZh : titleEn }
    func category(chinese: Bool) -> String { chinese ? categoryZh : categoryEn }
    func venue(chinese: Bool) -> String { chinese && !venueZh.isEmpty ? venueZh : venueEn }
    func when(chinese: Bool) -> String { chinese && !whenZh.isEmpty ? whenZh : whenEn }

    static func highlights(catalog: [CatalogPlace]) -> [WhatsOnItem] {
        CommunityContent.whatsOn.compactMap { item in
            guard let place = catalog.first(where: { $0.id == item.placeID }) else { return nil }
            return WhatsOnItem(
                id: "highlight-\(item.id)",
                titleEn: item.titleEn,
                titleZh: item.titleZh,
                categoryEn: item.topic.title(chinese: false),
                categoryZh: item.topic.title(chinese: true),
                symbol: item.topic.symbol,
                venueEn: item.areaEn,
                venueZh: item.areaZh,
                whenEn: item.whenEn,
                whenZh: item.whenZh,
                latitude: place.latitude,
                longitude: place.longitude,
                photoName: place.nameEn
            )
        }
    }
}

/// Today's LCSD cultural programmes (DATA.GOV.HK "Cultural Programmes" dataset), joined with venue locations.
enum CityEvents {
    private static let base = "https://www.lcsd.gov.hk/datagovhk/event/"
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 4 << 20, diskCapacity: 40 << 20)
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    private struct Category {
        var en: String
        var zh: String
        var symbol: String
    }

    /// Performances worth going out for; classes, library talks and school schemes are left out.
    private static let categories: [String: Category] = [
        "inc4sc1": Category(en: "Music", zh: zh("音樂"), symbol: "music.note"),
        "inc4sc2": Category(en: "Chinese opera", zh: zh("戲曲"), symbol: "theatermasks"),
        "inc4sc3": Category(en: "Dance", zh: zh("舞蹈"), symbol: "figure.dance"),
        "inc4sc4": Category(en: "Exhibition", zh: zh("展覽"), symbol: "photo.artframe"),
        "inc4sc5": Category(en: "Film", zh: zh("電影"), symbol: "film"),
        "inc4sc6": Category(en: "Theatre", zh: zh("戲劇"), symbol: "theatermasks.fill"),
        "inc4sc7": Category(en: "Family", zh: zh("親子"), symbol: "figure.2.and.child.holdinghands"),
        "inc4sc8": Category(en: "Arts", zh: zh("藝術"), symbol: "paintpalette"),
        "inc4sc9": Category(en: "Concert", zh: zh("演唱會"), symbol: "music.mic"),
        "inc4sc10": Category(en: "Festival", zh: zh("藝術節"), symbol: "sparkles"),
        "inc4sc12": Category(en: "Variety show", zh: zh("綜藝"), symbol: "star"),
    ]

    static func today(limit: Int = 20) async -> [WhatsOnItem] {
        async let eventsData = fetch("events.xml")
        async let datesData = fetch("eventDates.xml")
        async let venuesData = fetch("venues.xml")
        guard let events = await eventsData, let dates = await datesData, let venues = await venuesData else { return [] }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong") ?? .current
        let now = Date()
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return [] }
        let todayKey = String(format: "%04d%02d%02d", year, month, day)
        let todayText = String(format: "%02d/%02d/%04d", day, month, year)

        let todayIDs = Set(RecordParser.records(dates, tag: "event")
            .filter { $0["indate"]?.contains(todayKey) == true }
            .compactMap { $0["id"]?.first })

        var places: [String: (en: String, zh: String, lat: Double, lon: Double)] = [:]
        for venue in RecordParser.records(venues, tag: "venue") {
            guard let id = venue["id"]?.first,
                  let lat = Double(venue["latitude"]?.first ?? ""),
                  let lon = Double(venue["longitude"]?.first ?? "") else { continue }
            places[id] = (venue["venuee"]?.first ?? "", venue["venuec"]?.first ?? "", lat, lon)
        }

        var seen = Set<String>()
        var timed: [(String, WhatsOnItem)] = []
        var allDay: [WhatsOnItem] = []
        for event in RecordParser.records(events, tag: "event") {
            guard let id = event["id"]?.first, todayIDs.contains(id),
                  let category = categories[event["cat2"]?.first ?? ""],
                  let venue = places[event["venueid"]?.first ?? ""] else { continue }
            let titleEn = clean(event["titlee"]?.first ?? "")
            let titleZh = clean(event["titlec"]?.first ?? "")
            guard !titleEn.isEmpty, !titleEn.hasPrefix("("), seen.insert(titleEn.lowercased()).inserted else { continue }
            let timeEn = todaysTime(event["predateE"]?.first ?? "", today: todayText)
            let timeZh = todaysTime(event["predateC"]?.first ?? "", today: todayText)
            let item = WhatsOnItem(
                id: "lcsd-\(id)",
                titleEn: titleEn,
                titleZh: titleZh,
                categoryEn: category.en,
                categoryZh: category.zh,
                symbol: category.symbol,
                venueEn: venue.en,
                venueZh: venue.zh,
                whenEn: timeEn.map { "Today \($0)" } ?? firstLine(event["predateE"]?.first ?? ""),
                whenZh: timeZh.map { zh("今日 \($0)") } ?? firstLine(event["predateC"]?.first ?? ""),
                latitude: venue.lat,
                longitude: venue.lon,
                photoName: venueBaseName(venue.en)
            )
            if let timeEn { timed.append((timeEn, item)) } else { allDay.append(item) }
        }
        let ordered = timed.sorted { $0.0 < $1.0 }.map(\.1) + allDay
        return Array(ordered.prefix(limit))
    }

    private static func fetch(_ file: String) async -> Data? {
        guard let url = URL(string: base + file),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    private static func clean(_ title: String) -> String {
        title.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'‘’「」《》 \n\t"))
    }

    /// The show times on today's line, e.g. "15:00, 19:30" from "08/11/2026 (Sun) 15:00, 19:30".
    private static func todaysTime(_ dates: String, today: String) -> String? {
        guard let line = dates.split(separator: "\n").first(where: { $0.contains(today) }),
              let close = line.firstIndex(of: ")") else { return nil }
        let time = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
        return time.isEmpty ? nil : time
    }

    private static func firstLine(_ text: String) -> String {
        text.split(separator: "\n").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
    }

    /// "East Kowloon Cultural Centre (The Hall)" becomes "East Kowloon Cultural Centre".
    private static func venueBaseName(_ venue: String) -> String {
        venue.replacingOccurrences(of: #"\s*\(.*\)\s*$"#, with: "", options: .regularExpression)
    }
}

/// Flattens simple LCSD records into `[child tag: [text]]`, with the record's `id` attribute under "id".
private final class RecordParser: NSObject, XMLParserDelegate {
    private let tag: String
    private var records: [[String: [String]]] = []
    private var current: [String: [String]]?
    private var element: String?
    private var text = ""

    private init(tag: String) {
        self.tag = tag
    }

    static func records(_ data: Data, tag: String) -> [[String: [String]]] {
        let delegate = RecordParser(tag: tag)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.records
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        if elementName == tag {
            current = ["id": [attributes["id"] ?? ""]]
        } else if current != nil {
            element = elementName
            text = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if element != nil { text += string }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if element != nil, let string = String(data: CDATABlock, encoding: .utf8) { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        if elementName == tag, let record = current {
            records.append(record)
            current = nil
        } else if elementName == element {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { current?[elementName, default: []].append(value) }
            element = nil
        }
    }
}
