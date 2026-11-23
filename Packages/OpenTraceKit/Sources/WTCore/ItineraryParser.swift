import Foundation

/// A freely licensed Wikimedia Commons photo and who to credit for it.
public struct PhotoRef: Codable, Sendable, Hashable {
    public var small: URL
    public var large: URL
    public var author: String
    public var license: String
    public var page: URL?

    public init(small: URL, large: URL, author: String, license: String, page: URL? = nil) {
        self.small = small
        self.large = large
        self.author = author
        self.license = license
        self.page = page
    }
}

public struct CatalogPlace: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var nameEn: String
    public var nameZh: String
    public var category: String
    public var latitude: Double
    public var longitude: Double
    public var photo: PhotoRef?
    public var blurbEn: String
    public var blurbZh: String

    public init(id: String, nameEn: String, nameZh: String, category: String, latitude: Double, longitude: Double, photo: PhotoRef? = nil, blurbEn: String = "", blurbZh: String = "") {
        self.id = id
        self.nameEn = nameEn
        self.nameZh = nameZh
        self.category = category
        self.latitude = latitude
        self.longitude = longitude
        self.photo = photo
        self.blurbEn = blurbEn
        self.blurbZh = blurbZh
    }

    private enum CodingKeys: String, CodingKey {
        case id, nameEn, nameZh, category, latitude, longitude, photo, blurbEn, blurbZh
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        nameEn = try container.decode(String.self, forKey: .nameEn)
        nameZh = try container.decodeIfPresent(String.self, forKey: .nameZh) ?? ""
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? ""
        latitude = try container.decode(Double.self, forKey: .latitude)
        longitude = try container.decode(Double.self, forKey: .longitude)
        photo = try container.decodeIfPresent(PhotoRef.self, forKey: .photo)
        blurbEn = try container.decodeIfPresent(String.self, forKey: .blurbEn) ?? ""
        blurbZh = try container.decodeIfPresent(String.self, forKey: .blurbZh) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(nameEn, forKey: .nameEn)
        try container.encode(nameZh, forKey: .nameZh)
        try container.encode(category, forKey: .category)
        try container.encode(latitude, forKey: .latitude)
        try container.encode(longitude, forKey: .longitude)
        try container.encodeIfPresent(photo, forKey: .photo)
        try container.encode(blurbEn, forKey: .blurbEn)
        try container.encode(blurbZh, forKey: .blurbZh)
    }
}

public enum ItineraryParseResult: Sendable, Equatable {
    case plan(Itinerary)
    case noMatch
    case unreadable
}

public enum ItineraryParser {
    /// Turns a model reply into an itinerary. Coordinates always come from `catalog`. Unknown place ids are dropped.
    public static func parse(_ raw: String, catalog: [CatalogPlace]) -> ItineraryParseResult {
        let json = strippedJSON(raw)
        guard let data = json.data(using: .utf8),
              let draft = try? JSONDecoder().decode(Draft.self, from: data) else {
            return .unreadable
        }
        guard let plan = materialize(draft, catalog: catalog) else { return .noMatch }
        return .plan(plan)
    }

    /// Reads `{"plans":[...]}` or, failing that, one itinerary object.
    public static func parseMany(_ raw: String, catalog: [CatalogPlace]) -> [Itinerary] {
        let json = strippedJSON(raw)
        if let data = json.data(using: .utf8),
           let wrapper = try? JSONDecoder().decode(PlanList.self, from: data) {
            let plans = wrapper.plans.compactMap(\.value).compactMap { materialize($0, catalog: catalog) }
            if !plans.isEmpty { return plans }
        }
        if case .plan(let plan) = parse(raw, catalog: catalog) { return [plan] }
        return []
    }

    private static func materialize(_ draft: Draft, catalog: [CatalogPlace]) -> Itinerary? {
        let places = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var stops: [ItineraryStop] = []
        var seen: Set<String> = []
        for item in draft.stops {
            guard let place = places[item.poiID], seen.insert(place.id).inserted else { continue }
            stops.append(ItineraryStop(
                id: place.id,
                nameEn: place.nameEn,
                nameZh: place.nameZh,
                latitude: place.latitude,
                longitude: place.longitude,
                dwellMin: min(360, max(10, item.dwellMin)),
                why: clip(item.why, 160),
                tip: clip(item.tip, 160)
            ))
            if stops.count == 8 { break }
        }
        let title = clip(draft.title, 80)
        guard !stops.isEmpty, !title.isEmpty else { return nil }
        return Itinerary(
            title: title,
            summary: clip(draft.summary, 360),
            stops: stops,
            legs: makeLegs(draft.legs, stops: stops),
            safetyNotes: draft.safetyNotes.prefix(3).map { clip($0, 160) }.filter { !$0.isEmpty }
        )
    }

    /// The outermost `{...}` in a model reply, without a markdown fence around it.
    public static func strippedJSON(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let newline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: newline)...])
            }
            if let fence = text.range(of: "```", options: .backwards) {
                text = String(text[..<fence.lowerBound])
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start <= end else {
            return text
        }
        return String(text[start...end])
    }

    private static func makeLegs(_ drafts: [LegDraft], stops: [ItineraryStop]) -> [ItineraryLeg] {
        guard stops.count >= 2 else { return [] }
        return (0..<(stops.count - 1)).map { index in
            let from = stops[index]
            let to = stops[index + 1]
            let draft = index < drafts.count ? drafts[index] : nil
            let mode = normalizedMode(draft?.mode)
            let minutes: Int
            if let given = draft?.minutes, given > 0 {
                minutes = min(180, given)
            } else {
                minutes = estimatedMinutes(from: from, to: to, mode: mode)
            }
            return ItineraryLeg(
                id: "\(from.id)-\(to.id)",
                mode: mode,
                instruction: clip(draft?.instruction ?? "", 180),
                minutes: minutes,
                distanceMeters: Int(GeoMath.distanceMeters(
                    fromLat: from.latitude,
                    fromLon: from.longitude,
                    toLat: to.latitude,
                    toLon: to.longitude
                ).rounded()),
                fromName: from.nameEn,
                toName: to.nameEn
            )
        }
    }

    private static func normalizedMode(_ raw: String?) -> String {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "mtr": "mtr"
        case "bus": "bus"
        default: "walk"
        }
    }

    private static func estimatedMinutes(from: ItineraryStop, to: ItineraryStop, mode: String) -> Int {
        let meters = GeoMath.distanceMeters(fromLat: from.latitude, fromLon: from.longitude, toLat: to.latitude, toLon: to.longitude)
        let pace: Double
        switch mode {
        case "mtr": pace = 500
        case "bus": pace = 250
        default: pace = 70
        }
        return min(120, max(5, Int((meters / pace).rounded())))
    }

    private static func clip(_ text: String, _ limit: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        return String(trimmed.prefix(limit))
    }
}

private struct PlanList: Decodable {
    var plans: [Lossy<Draft>]

    enum CodingKeys: String, CodingKey { case plans }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        plans = try container.decodeIfPresent([Lossy<Draft>].self, forKey: .plans) ?? []
    }
}

private struct Draft: Decodable {
    var title: String
    var summary: String
    var stops: [StopDraft]
    var legs: [LegDraft]
    var safetyNotes: [String]

    enum CodingKeys: String, CodingKey {
        case title, summary, stops, legs
        case safetyNotes = "safety_notes"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
        stops = try container.decodeIfPresent([Lossy<StopDraft>].self, forKey: .stops)?.compactMap(\.value) ?? []
        legs = try container.decodeIfPresent([Lossy<LegDraft>].self, forKey: .legs)?.compactMap(\.value) ?? []
        safetyNotes = try container.decodeIfPresent([String].self, forKey: .safetyNotes) ?? []
    }
}

private struct StopDraft: Decodable {
    var poiID: String
    var dwellMin: Int
    var why: String
    var tip: String

    enum CodingKeys: String, CodingKey {
        case poiID = "poi_id"
        case dwellMin = "dwell_min"
        case why, tip
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let poiID = try container.decode(String.self, forKey: .poiID).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !poiID.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .poiID, in: container, debugDescription: "empty poi_id")
        }
        self.poiID = poiID
        if let minutes = try? container.decode(Int.self, forKey: .dwellMin) {
            dwellMin = minutes
        } else if let minutes = try? container.decode(Double.self, forKey: .dwellMin) {
            dwellMin = Int(minutes.rounded())
        } else {
            dwellMin = 30
        }
        why = try container.decodeIfPresent(String.self, forKey: .why) ?? ""
        tip = try container.decodeIfPresent(String.self, forKey: .tip) ?? ""
    }
}

private struct LegDraft: Decodable {
    var mode: String
    var minutes: Int
    var instruction: String

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mode = try container.decodeIfPresent(String.self, forKey: .mode) ?? "walk"
        if let value = try? container.decode(Int.self, forKey: .minutes) {
            minutes = value
        } else if let value = try? container.decode(Double.self, forKey: .minutes) {
            minutes = Int(value.rounded())
        } else {
            minutes = 0
        }
        instruction = try container.decodeIfPresent(String.self, forKey: .instruction) ?? ""
    }

    enum CodingKeys: String, CodingKey {
        case mode, minutes, instruction
    }
}

private struct Lossy<Value: Decodable>: Decodable {
    var value: Value?

    init(from decoder: Decoder) throws {
        do {
            value = try Value(from: decoder)
        } catch {
            value = nil
        }
    }
}
