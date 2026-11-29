import Foundation
import MapKit
import WTCore

/// One thing to do, from Hong Kong government open data.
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
    /// English venue name, used to find a photo of the venue.
    var photoName: String
    /// Events at the same venue share one photo.
    var photoKey: String
    var link: URL?
    var sourceEn: String
    var sourceZh: String

    func title(chinese: Bool) -> String { chinese && !titleZh.isEmpty ? titleZh : titleEn }
    func category(chinese: Bool) -> String { chinese ? categoryZh : categoryEn }
    func venue(chinese: Bool) -> String { chinese && !venueZh.isEmpty ? venueZh : venueEn }
    func when(chinese: Bool) -> String { chinese && !whenZh.isEmpty ? whenZh : whenEn }
    func source(chinese: Bool) -> String { chinese ? sourceZh : sourceEn }
}

/// Today's events merged from four open data feeds:
/// LCSD Cultural Programmes, URBTIX performances, LCSD Museums exhibitions, and "M" Mark / Mega ACE major events.
enum CityEvents {
    static let sources: [(en: String, zh: String, url: String)] = [
        ("LCSD Cultural Programmes", zh("康文署文化節目"), "https://data.gov.hk/en-data/dataset/hk-lcsd-event-event-cultural"),
        ("Events on sale through URBTIX", zh("城市售票網節目"), "https://data.gov.hk/en-data/dataset/hk-lcsd-event-urbtix-event"),
        ("LCSD Museums exhibitions", zh("康文署博物館展覽"), "https://www.museums.gov.hk/en/web/portal/what-s-on.html"),
        ("\"M\" Mark and Mega ACE events", zh("「M」品牌及大型藝術文化活動"), "https://data.gov.hk/en-data/dataset/hk-cstb-cstbdiv011-result-of-m-mark-events"),
    ]

    fileprivate static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 4 << 20, diskCapacity: 60 << 20)
        configuration.timeoutIntervalForRequest = 25
        return URLSession(configuration: configuration)
    }()

    /// A raw event before its venue has a location.
    fileprivate struct Draft: Sendable {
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
        var link: URL?
        var coordinate: (Double, Double)?
        var rank: Int
        var sortKey: String
        var sourceIndex: Int
    }

    fileprivate struct Day: Sendable {
        var key: String
        var slash: String
        var dash: String
        var date: Date
        var calendar: Calendar
    }

    @MainActor
    static func load() async -> [WhatsOnItem] {
        let day = today()
        async let cultural = Task.detached { await LCSDCultural.drafts(day) }.value
        async let urbtix = Task.detached { await URBTIX.drafts(day) }.value
        async let museums = Task.detached { await Museums.drafts(day) }.value
        async let major = Task.detached { await MajorEvents.drafts(day) }.value
        let (lcsd, venues) = await cultural
        var drafts = lcsd + (await urbtix) + (await museums) + (await major)

        var seen = Set<String>()
        drafts = drafts.filter { seen.insert(dedupeKey($0.titleEn)).inserted }
        drafts.sort { ($0.rank, $0.sortKey) < ($1.rank, $1.sortKey) }

        var items: [WhatsOnItem] = []
        for draft in drafts.prefix(60) {
            let base = venueBaseName(draft.venueEn)
            var coordinate = draft.coordinate
            if coordinate == nil { coordinate = venues[base.lowercased()] }
            if coordinate == nil { coordinate = await VenueLocator.shared.locate(base) }
            guard let (latitude, longitude) = coordinate else { continue }
            let source = sources[draft.sourceIndex]
            items.append(WhatsOnItem(
                id: draft.id,
                titleEn: draft.titleEn,
                titleZh: draft.titleZh,
                categoryEn: draft.categoryEn,
                categoryZh: draft.categoryZh,
                symbol: draft.symbol,
                venueEn: draft.venueEn,
                venueZh: draft.venueZh,
                whenEn: draft.whenEn,
                whenZh: draft.whenZh,
                latitude: latitude,
                longitude: longitude,
                photoName: base,
                photoKey: "venue-" + dedupeKey(base),
                link: draft.link,
                sourceEn: source.en,
                sourceZh: source.zh
            ))
        }
        return items
    }

    private static func today() -> Day {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong") ?? .current
        let now = Date()
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        let (y, m, d) = (parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)
        return Day(
            key: String(format: "%04d%02d%02d", y, m, d),
            slash: String(format: "%02d/%02d/%04d", d, m, y),
            dash: String(format: "%04d-%02d-%02d", y, m, d),
            date: calendar.startOfDay(for: now),
            calendar: calendar
        )
    }

    fileprivate static func fetch(_ url: String) async -> Data? {
        guard let url = URL(string: url),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    fileprivate static func clean(_ title: String) -> String {
        title.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'‘’「」《》 \n\t\r"))
    }

    fileprivate static func dedupeKey(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.prefix(40).map(Character.init))
    }

    /// "East Kowloon Cultural Centre (The Hall)" becomes "East Kowloon Cultural Centre".
    fileprivate static func venueBaseName(_ venue: String) -> String {
        venue.replacingOccurrences(of: #"\s*\(.*\)\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    fileprivate static func url(_ text: String?) -> URL? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), text.hasPrefix("http") else { return nil }
        return URL(string: text)
    }

    fileprivate static func untilText(_ date: Date, calendar: Calendar) -> (String, String) {
        let parts = calendar.dateComponents([.month, .day], from: date)
        let english = DateFormatter()
        english.locale = Locale(identifier: "en_GB")
        english.timeZone = calendar.timeZone
        english.dateFormat = "d MMM"
        return ("Until \(english.string(from: date))", zh("展至\(parts.month ?? 1)月\(parts.day ?? 1)日"))
    }
}

// MARK: LCSD Cultural Programmes

private enum LCSDCultural {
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

    /// Today's programmes, plus every venue location keyed by lower-cased base name for the other feeds.
    static func drafts(_ day: CityEvents.Day) async -> ([CityEvents.Draft], [String: (Double, Double)]) {
        let base = "https://www.lcsd.gov.hk/datagovhk/event/"
        async let eventsData = CityEvents.fetch(base + "events.xml")
        async let datesData = CityEvents.fetch(base + "eventDates.xml")
        async let venuesData = CityEvents.fetch(base + "venues.xml")
        guard let venuesXML = await venuesData else { return ([], [:]) }

        var places: [String: (en: String, zh: String, lat: Double, lon: Double)] = [:]
        var byName: [String: (Double, Double)] = [:]
        for venue in RecordParser.records(venuesXML, tag: "venue") {
            guard let id = venue["id"]?.first,
                  let lat = Double(venue["latitude"]?.first ?? ""),
                  let lon = Double(venue["longitude"]?.first ?? "") else { continue }
            let en = venue["venuee"]?.first ?? ""
            places[id] = (en, venue["venuec"]?.first ?? "", lat, lon)
            byName[CityEvents.venueBaseName(en).lowercased()] = (lat, lon)
        }
        guard let events = await eventsData, let dates = await datesData else { return ([], byName) }

        let todayIDs = Set(RecordParser.records(dates, tag: "event")
            .filter { $0["indate"]?.contains(day.key) == true }
            .compactMap { $0["id"]?.first })

        var drafts: [CityEvents.Draft] = []
        for event in RecordParser.records(events, tag: "event") {
            guard let id = event["id"]?.first, todayIDs.contains(id),
                  let category = categories[event["cat2"]?.first ?? ""],
                  let venue = places[event["venueid"]?.first ?? ""] else { continue }
            let titleEn = CityEvents.clean(event["titlee"]?.first ?? "")
            guard !titleEn.isEmpty, !titleEn.hasPrefix("(") else { continue }
            let timeEn = todaysTime(event["predateE"]?.first ?? "", today: day.slash)
            let timeZh = todaysTime(event["predateC"]?.first ?? "", today: day.slash)
            drafts.append(CityEvents.Draft(
                id: "lcsd-\(id)",
                titleEn: titleEn,
                titleZh: CityEvents.clean(event["titlec"]?.first ?? ""),
                categoryEn: category.en,
                categoryZh: category.zh,
                symbol: category.symbol,
                venueEn: venue.en,
                venueZh: venue.zh,
                whenEn: timeEn.map { "Today \($0)" } ?? firstLine(event["predateE"]?.first ?? ""),
                whenZh: timeZh.map { zh("今日 \($0)") } ?? firstLine(event["predateC"]?.first ?? ""),
                link: CityEvents.url(event["urle"]?.first),
                coordinate: (venue.lat, venue.lon),
                rank: timeEn == nil ? 1 : 0,
                sortKey: timeEn ?? "",
                sourceIndex: 0
            ))
        }
        return (drafts, byName)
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
}

// MARK: URBTIX

private enum URBTIX {
    static func drafts(_ day: CityEvents.Day) async -> [CityEvents.Draft] {
        let base = "https://fs-open-1304240968.cos.ap-hongkong.myqcloud.com/prod/gprd/URBTIX_eventBatch_"
        var data = await CityEvents.fetch(base + day.key + ".xml")
        if data == nil, let yesterday = day.calendar.date(byAdding: .day, value: -1, to: day.date) {
            let parts = day.calendar.dateComponents([.year, .month, .day], from: yesterday)
            data = await CityEvents.fetch(base + String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0) + ".xml")
        }
        guard let data else { return [] }
        return URBTIXParser.events(data).compactMap { event in
            let times = event.performances.filter { $0.hasPrefix(day.dash) }.map { String($0.dropFirst(11).prefix(5)) }
            guard !times.isEmpty, event.venueEn != "-", !event.venueEn.isEmpty else { return nil }
            let joined = Array(Set(times)).sorted().joined(separator: ", ")
            let venueEn = event.venueEn.capitalized
            return CityEvents.Draft(
                id: "urbtix-\(event.code)",
                titleEn: CityEvents.clean(event.titleEn),
                titleZh: CityEvents.clean(event.titleZh),
                categoryEn: event.categoryEn.isEmpty ? "Performance" : event.categoryEn,
                categoryZh: event.categoryZh.isEmpty ? zh("表演") : event.categoryZh,
                symbol: "ticket",
                venueEn: venueEn,
                venueZh: event.venueZh,
                whenEn: "Today \(joined)",
                whenZh: zh("今日 \(joined)"),
                link: CityEvents.url(event.link),
                coordinate: nil,
                rank: 0,
                sortKey: joined,
                sourceIndex: 1
            )
        }
    }
}

private final class URBTIXParser: NSObject, XMLParserDelegate {
    struct Event {
        var code = ""
        var titleEn = ""
        var titleZh = ""
        var categoryEn = ""
        var categoryZh = ""
        var venueEn = ""
        var venueZh = ""
        var link = ""
        var performances: [String] = []
    }

    private var events: [Event] = []
    private var current: Event?
    private var path: [String] = []
    private var text = ""

    static func events(_ data: Data) -> [Event] {
        let delegate = URBTIXParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.events
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        path.append(elementName)
        text = ""
        if elementName == "EVENT" { current = Event() }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = path.dropLast().last ?? ""
        let grand = path.dropLast(2).last ?? ""
        switch (grand, parent, elementName) {
        case (_, "EVENT", "EVENT_CODE"): current?.code = value
        case (_, "EVENT", "EVENT_EG"): current?.titleEn = value
        case (_, "EVENT", "EVENT_TC"): current?.titleZh = value
        case (_, "EVENT", "REFERENCE_LINK"): current?.link = value
        case ("CATEGORY", "MAIN_CAT", "EG"): current?.categoryEn = value
        case ("CATEGORY", "MAIN_CAT", "TC"): current?.categoryZh = value
        case (_, "LOCATION", "VENUE_EG"): current?.venueEn = value
        case (_, "LOCATION", "VENUE_TC"): current?.venueZh = value
        case (_, "PERFORMANCE", "PERFORMANCE_DATETIME"): current?.performances.append(value)
        case (_, _, "EVENT"):
            if let current { events.append(current) }
            current = nil
        default: break
        }
        path.removeLast()
        text = ""
    }
}

// MARK: LCSD Museums

private enum Museums {
    static func drafts(_ day: CityEvents.Day) async -> [CityEvents.Draft] {
        guard let data = await CityEvents.fetch("https://www.museums.gov.hk/calendar_data/exhibitions_data.txt"),
              let text = String(data: data, encoding: .utf8) else { return [] }
        let formatter = DateFormatter()
        formatter.calendar = day.calendar
        formatter.timeZone = day.calendar.timeZone
        formatter.dateFormat = "yyyy/MM/dd"
        let rows = text.components(separatedBy: "\n").dropFirst(3).map { $0.components(separatedBy: "\t") }
        return rows.compactMap { row in
            guard row.count > 17,
                  let start = formatter.date(from: row[2].trimmingCharacters(in: .whitespaces)),
                  let end = formatter.date(from: row[3].trimmingCharacters(in: .whitespaces)),
                  start <= day.date, day.date <= end else { return nil }
            let title = CityEvents.clean(row[8])
            let location = row[10].trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty, !location.isEmpty else { return nil }
            let museum = location.components(separatedBy: ",").last?
                .trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: #"^[Tt]he "#, with: "", options: .regularExpression) ?? location
            let museumZh = row[15].split(whereSeparator: { $0 == " " || $0 == "\u{3000}" }).first.map(String.init) ?? ""
            let until = CityEvents.untilText(end, calendar: day.calendar)
            return CityEvents.Draft(
                id: "museum-\(CityEvents.dedupeKey(title))",
                titleEn: title,
                titleZh: CityEvents.clean(row[13]),
                categoryEn: "Exhibition",
                categoryZh: zh("展覽"),
                symbol: "building.columns",
                venueEn: museum,
                venueZh: museumZh,
                whenEn: until.0,
                whenZh: until.1,
                link: CityEvents.url(row[12]),
                coordinate: nil,
                rank: 2,
                sortKey: row[3],
                sourceIndex: 2
            )
        }
    }
}

// MARK: "M" Mark and Mega ACE

private enum MajorEvents {
    private static let lookAhead = 30

    static func drafts(_ day: CityEvents.Day) async -> [CityEvents.Draft] {
        async let mMark = CityEvents.fetch("https://www.cstb.gov.hk/datagovhk/cstbdiv011/resource.csv")
        async let megaACE = CityEvents.fetch("https://www.cstb.gov.hk/datagovhk/cstbdiv013/resource.csv")
        var rows: [[String: String]] = []
        if let data = await mMark { rows += CSV.rows(data) }
        if let data = await megaACE { rows += CSV.rows(data) }
        let horizon = day.calendar.date(byAdding: .day, value: lookAhead, to: day.date) ?? day.date
        return rows.compactMap { row in
            let dateEn = row["date_en"] ?? ""
            guard let range = DateRange.parse(dateEn, calendar: day.calendar),
                  range.end >= day.date, range.start <= horizon else { return nil }
            let title = CityEvents.clean(row["event_name_en"] ?? "")
            let venue = (row["venue_en"] ?? "").trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty, !venue.isEmpty, !venue.lowercased().hasPrefix("covering") else { return nil }
            let onNow = range.start <= day.date
            return CityEvents.Draft(
                id: "major-\(CityEvents.dedupeKey(title))",
                titleEn: title,
                titleZh: CityEvents.clean(row["event_name_tc"] ?? ""),
                categoryEn: onNow ? "Major event" : "Coming up",
                categoryZh: onNow ? zh("大型活動") : zh("即將舉行"),
                symbol: "star.circle",
                venueEn: venue,
                venueZh: row["venue_tc"] ?? "",
                whenEn: dateEn.replacingOccurrences(of: "From ", with: ""),
                whenZh: row["date_tc"] ?? "",
                link: CityEvents.url(row["website"]),
                coordinate: nil,
                rank: onNow ? 2 : 3,
                sortKey: String(Int(range.start.timeIntervalSince1970)),
                sourceIndex: 3
            )
        }
    }
}

private enum DateRange {
    /// Reads "27-28/6/2026", "24/9-6/10/2026", "1/8/2026", "From 4 to 6 December 2026"
    /// and "From 29 July 2023 to 14 April 2024".
    static func parse(_ text: String, calendar: Calendar) -> (start: Date, end: Date)? {
        let value = text.trimmingCharacters(in: .whitespaces)
        if value.contains("/") { return numeric(value, calendar: calendar) }
        return written(value, calendar: calendar)
    }

    private static func numeric(_ value: String, calendar: Calendar) -> (Date, Date)? {
        let halves = value.components(separatedBy: CharacterSet(charactersIn: "-–")).map { $0.trimmingCharacters(in: .whitespaces) }
        let endParts = halves.last?.split(separator: "/").compactMap { Int($0) } ?? []
        guard endParts.count == 3 else { return nil }
        let startParts = halves.first?.split(separator: "/").compactMap { Int($0) } ?? []
        let startDay = startParts.first ?? endParts[0]
        let startMonth = startParts.count > 1 ? startParts[1] : endParts[1]
        let startYear = startParts.count > 2 ? startParts[2] : endParts[2]
        guard let start = calendar.date(from: DateComponents(year: startYear, month: startMonth, day: startDay)),
              let end = calendar.date(from: DateComponents(year: endParts[2], month: endParts[1], day: endParts[0])) else { return nil }
        return (start, end)
    }

    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]

    private static func written(_ value: String, calendar: Calendar) -> (Date, Date)? {
        let words = value.lowercased().replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
        var days: [Int] = []
        var monthList: [Int] = []
        var years: [Int] = []
        for word in words {
            if let number = Int(word) {
                if number > 1900 { years.append(number) } else { days.append(number) }
            } else if let index = months.firstIndex(of: word) {
                monthList.append(index + 1)
            }
        }
        guard let endYear = years.last, let endMonth = monthList.last, let endDay = days.last else { return nil }
        let startDay = days.first ?? endDay
        let startMonth = monthList.first ?? endMonth
        let startYear = years.first ?? endYear
        guard let start = calendar.date(from: DateComponents(year: startYear, month: startMonth, day: startDay)),
              let end = calendar.date(from: DateComponents(year: endYear, month: endMonth, day: endDay)) else { return nil }
        return (start, end)
    }
}

private enum CSV {
    /// Header-keyed rows; handles quoted fields with commas and line breaks.
    static func rows(_ data: Data) -> [[String: String]] {
        guard var text = String(data: data, encoding: .utf8) else { return [] }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        var records: [[String]] = []
        var field = ""
        var record: [String] = []
        var quoted = false
        var iterator = text.makeIterator()
        while let char = iterator.next() {
            if quoted {
                if char == "\"" {
                    quoted = false
                } else {
                    field.append(char)
                }
            } else if char == "\"" {
                quoted = true
            } else if char == "," {
                record.append(field)
                field = ""
            } else if char == "\n" || char == "\r\n" {
                record.append(field)
                records.append(record)
                record = []
                field = ""
            } else if char != "\r" {
                field.append(char)
            }
        }
        if !field.isEmpty || !record.isEmpty {
            record.append(field)
            records.append(record)
        }
        guard let header = records.first else { return [] }
        return records.dropFirst().map { values in
            Dictionary(uniqueKeysWithValues: header.enumerated().map { ($0.element, $0.offset < values.count ? values[$0.offset] : "") })
        }
    }
}

// MARK: Venue locations

/// Finds venues with Apple Maps search and remembers them, so each venue is looked up once.
@MainActor
final class VenueLocator {
    static let shared = VenueLocator()
    private static let key = "opentrace.venueLocations"
    private var known: [String: [Double]]

    private init() {
        known = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: [Double]] ?? [:]
    }

    func locate(_ name: String) async -> (Double, Double)? {
        let cacheKey = name.lowercased()
        if let saved = known[cacheKey], saved.count == 2 {
            return saved[0].isNaN ? nil : (saved[0], saved[1])
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = "\(name), Hong Kong"
        request.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 22.35, longitude: 114.15),
            span: MKCoordinateSpan(latitudeDelta: 0.6, longitudeDelta: 0.6)
        )
        request.resultTypes = [.pointOfInterest, .address]
        guard let response = try? await MKLocalSearch(request: request).start(),
              let item = response.mapItems.first else { return nil }
        let point = item.placemark.coordinate
        guard HongKong.contains(latitude: point.latitude, longitude: point.longitude) else {
            remember(cacheKey, [Double.nan, Double.nan])
            return nil
        }
        remember(cacheKey, [point.latitude, point.longitude])
        return (point.latitude, point.longitude)
    }

    private func remember(_ key: String, _ value: [Double]) {
        known[key] = value
        UserDefaults.standard.set(known, forKey: Self.key)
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
