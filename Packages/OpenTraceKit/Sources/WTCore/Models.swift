import Foundation

public struct Profile: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var handle: String
    public var displayName: String
    public var avatarPreset: String
    public var bio: String
    public var language: String
    public var showExplorationStats: Bool
    public var shareProgressByDefault: Bool

    public init(id: UUID, handle: String, displayName: String, avatarPreset: String = "monogram", bio: String = "", language: String = "en", showExplorationStats: Bool = true, shareProgressByDefault: Bool = true) {
        self.id = id
        self.handle = handle
        self.displayName = displayName
        self.avatarPreset = avatarPreset
        self.bio = bio
        self.language = language
        self.showExplorationStats = showExplorationStats
        self.shareProgressByDefault = shareProgressByDefault
    }

    public static let guest = Profile(id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, handle: "guest", displayName: "Guest")
}

public struct AreaRecord: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var kind: String
    public var parentID: String?
    public var code: String
    public var nameEn: String
    public var nameZh: String
    public var geomJSON: String
    public var cellCount: Int
    public var exploredCells: Int

    public init(id: String, kind: String, parentID: String?, code: String, nameEn: String, nameZh: String, geomJSON: String, cellCount: Int, exploredCells: Int = 0) {
        self.id = id
        self.kind = kind
        self.parentID = parentID
        self.code = code
        self.nameEn = nameEn
        self.nameZh = nameZh
        self.geomJSON = geomJSON
        self.cellCount = cellCount
        self.exploredCells = exploredCells
    }

    public var exploredFraction: Double {
        guard cellCount > 0 else { return 0 }
        return min(1, Double(exploredCells) / Double(cellCount))
    }

    public var bilingualName: String { "\(nameEn) \(nameZh)" }
}

public enum AmenityKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case toilet
    case seating
    case airConditioned
    case shelter

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .toilet: "Toilet"
        case .seating: "Seating"
        case .airConditioned: "Cool down"
        case .shelter: "Heat shelter"
        }
    }

    public var symbol: String {
        switch self {
        case .toilet: "toilet"
        case .seating: "chair.lounge"
        case .airConditioned: "snowflake"
        case .shelter: "sun.max"
        }
    }
}

public struct Amenity: Codable, Sendable, Identifiable, Equatable {
    public var id: Int64
    public var externalID: String
    public var kind: AmenityKind
    public var subkind: String?
    public var nameEn: String
    public var nameZh: String
    public var addressEn: String
    public var addressZh: String
    public var latitude: Double
    public var longitude: Double
    public var districtCode: String
    public var openingHours: String?
    public var accessible: Bool?
    public var babyChanging: Bool?
    public var sourceName: String
    public var sourceUpdatedAt: String?
    public var walkingMinutes: Int?

    public init(id: Int64, externalID: String, kind: AmenityKind, subkind: String? = nil, nameEn: String, nameZh: String, addressEn: String = "", addressZh: String = "", latitude: Double, longitude: Double, districtCode: String = "", openingHours: String? = nil, accessible: Bool? = nil, babyChanging: Bool? = nil, sourceName: String, sourceUpdatedAt: String? = nil, walkingMinutes: Int? = nil) {
        self.id = id
        self.externalID = externalID
        self.kind = kind
        self.subkind = subkind
        self.nameEn = nameEn
        self.nameZh = nameZh
        self.addressEn = addressEn
        self.addressZh = addressZh
        self.latitude = latitude
        self.longitude = longitude
        self.districtCode = districtCode
        self.openingHours = openingHours
        self.accessible = accessible
        self.babyChanging = babyChanging
        self.sourceName = sourceName
        self.sourceUpdatedAt = sourceUpdatedAt
        self.walkingMinutes = walkingMinutes
    }

    public var bilingualName: String { nameZh.isEmpty ? nameEn : "\(nameEn) \(nameZh)" }
}

public struct WeatherWarning: Codable, Sendable, Equatable, Identifiable {
    public var code: String
    public var name: String
    public var summary: String
    public var blocksOutdoor: Bool
    public var prefersIndoor: Bool

    public var id: String { code }

    public init(code: String, name: String, summary: String, blocksOutdoor: Bool, prefersIndoor: Bool) {
        self.code = code
        self.name = name
        self.summary = summary
        self.blocksOutdoor = blocksOutdoor
        self.prefersIndoor = prefersIndoor
    }
}

public struct WeatherSnapshot: Codable, Sendable, Equatable {
    public var temperatureC: Double?
    public var uvIndex: Double?
    public var warnings: [WeatherWarning]
    public var fetchedAt: Date

    public init(temperatureC: Double?, uvIndex: Double?, warnings: [WeatherWarning], fetchedAt: Date) {
        self.temperatureC = temperatureC
        self.uvIndex = uvIndex
        self.warnings = warnings
        self.fetchedAt = fetchedAt
    }

    public var blocksOutdoor: Bool { warnings.contains { $0.blocksOutdoor } }
    public var prefersIndoor: Bool { warnings.contains { $0.prefersIndoor } }
}

public struct AppRemoteConfig: Codable, Sendable, Equatable {
    public var minSupportedVersion: String
    public var forceUpdate: Bool
    public var freeMonthlyAIPlans: Int
    public var routesEnabled: Bool
    public var togetherEnabled: Bool
    public var aiEnabled: Bool
    public var aiApplePOICandidates: Bool
    public var tierExplorer: Double
    public var tierLocal: Double
    public var tierLegend: Double
    public var aiDailyBudgetUSD: Double

    public init(minSupportedVersion: String = "1.0.0", forceUpdate: Bool = false, freeMonthlyAIPlans: Int = 10, routesEnabled: Bool = true, togetherEnabled: Bool = true, aiEnabled: Bool = true, aiApplePOICandidates: Bool = false, tierExplorer: Double = 0.1, tierLocal: Double = 0.3, tierLegend: Double = 0.6, aiDailyBudgetUSD: Double = 25) {
        self.minSupportedVersion = minSupportedVersion
        self.forceUpdate = forceUpdate
        self.freeMonthlyAIPlans = freeMonthlyAIPlans
        self.routesEnabled = routesEnabled
        self.togetherEnabled = togetherEnabled
        self.aiEnabled = aiEnabled
        self.aiApplePOICandidates = aiApplePOICandidates
        self.tierExplorer = tierExplorer
        self.tierLocal = tierLocal
        self.tierLegend = tierLegend
        self.aiDailyBudgetUSD = aiDailyBudgetUSD
    }

    public static let bundled = AppRemoteConfig()

    public func tierName(for fraction: Double) -> String {
        if fraction >= tierLegend { return "Legend" }
        if fraction >= tierLocal { return "Local" }
        if fraction >= tierExplorer { return "Explorer" }
        if fraction > 0 { return "Visited" }
        return "New"
    }
}

public struct Coordinate: Codable, Sendable, Equatable, Hashable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct ItineraryStop: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var nameEn: String
    public var nameZh: String
    public var latitude: Double
    public var longitude: Double
    public var dwellMin: Int
    public var why: String
    public var whyZh: String?
    public var tip: String
    public var tipZh: String?
    public var amenityIDs: [String]

    public init(id: String, nameEn: String, nameZh: String, latitude: Double, longitude: Double, dwellMin: Int, why: String, whyZh: String? = nil, tip: String, tipZh: String? = nil, amenityIDs: [String] = []) {
        self.id = id
        self.nameEn = nameEn
        self.nameZh = nameZh
        self.latitude = latitude
        self.longitude = longitude
        self.dwellMin = dwellMin
        self.why = why
        self.whyZh = whyZh
        self.tip = tip
        self.tipZh = tipZh
        self.amenityIDs = amenityIDs
    }

    public func localizedWhy(chinese: Bool) -> String {
        if chinese, let whyZh, !whyZh.isEmpty { return zh(whyZh) }
        if !why.isEmpty { return chinese ? zh(why) : why }
        return whyZh.map { chinese ? zh($0) : $0 } ?? ""
    }

    public func localizedTip(chinese: Bool) -> String {
        if chinese, let tipZh, !tipZh.isEmpty { return zh(tipZh) }
        if !tip.isEmpty { return chinese ? zh(tip) : tip }
        return tipZh.map { chinese ? zh($0) : $0 } ?? ""
    }
}

public struct ItineraryLeg: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var mode: String
    public var instruction: String
    public var instructionZh: String?
    public var minutes: Int
    public var distanceMeters: Int
    public var lineCode: String?
    public var lineColorHex: String?
    public var fromName: String
    public var toName: String
    /// Ways to make a hop too long to walk, fastest first. The leg itself follows the first one.
    public var options: [TransitOption]?

    public init(id: String, mode: String, instruction: String, instructionZh: String? = nil, minutes: Int, distanceMeters: Int, lineCode: String? = nil, lineColorHex: String? = nil, fromName: String = "", toName: String = "", options: [TransitOption]? = nil) {
        self.id = id
        self.mode = mode
        self.instruction = instruction
        self.instructionZh = instructionZh
        self.minutes = minutes
        self.distanceMeters = distanceMeters
        self.lineCode = lineCode
        self.lineColorHex = lineColorHex
        self.fromName = fromName
        self.toName = toName
        self.options = options
    }

    public func localizedInstruction(chinese: Bool) -> String {
        if chinese, let instructionZh, !instructionZh.isEmpty { return zh(instructionZh) }
        if !instruction.isEmpty { return chinese ? zh(instruction) : instruction }
        return instructionZh.map { chinese ? zh($0) : $0 } ?? ""
    }
}

/// One MTR or bus suggestion for a long hop, e.g. "Tsuen Wan line" · "Central → Mong Kok · 4 stops".
public struct TransitOption: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var mode: String
    public var title: String
    public var titleZh: String?
    public var detail: String
    public var detailZh: String?
    /// The whole option as a sentence for the chat reply, e.g. "the Tsuen Wan line from Central to Mong Kok".
    public var sentence: String
    public var sentenceZh: String?
    public var minutes: Int
    public var lineCode: String?
    public var lineColorHex: String?

    public init(id: String, mode: String, title: String, titleZh: String? = nil, detail: String, detailZh: String? = nil, sentence: String, sentenceZh: String? = nil, minutes: Int, lineCode: String? = nil, lineColorHex: String? = nil) {
        self.id = id
        self.mode = mode
        self.title = title
        self.titleZh = titleZh
        self.detail = detail
        self.detailZh = detailZh
        self.sentence = sentence
        self.sentenceZh = sentenceZh
        self.minutes = minutes
        self.lineCode = lineCode
        self.lineColorHex = lineColorHex
    }

    public func localizedTitle(chinese: Bool) -> String {
        if chinese, let titleZh, !titleZh.isEmpty { return zh(titleZh) }
        return chinese ? zh(title) : title
    }

    public func localizedDetail(chinese: Bool) -> String {
        if chinese, let detailZh, !detailZh.isEmpty { return zh(detailZh) }
        return chinese ? zh(detail) : detail
    }

    public func localizedSentence(chinese: Bool) -> String {
        if chinese, let sentenceZh, !sentenceZh.isEmpty { return zh(sentenceZh) }
        return chinese ? zh(sentence) : sentence
    }
}

public struct Itinerary: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var title: String
    public var titleZh: String?
    public var summary: String
    public var summaryZh: String?
    public var stops: [ItineraryStop]
    public var legs: [ItineraryLeg]
    public var safetyNotes: [String]
    public var safetyNotesZh: [String]?
    public var usedFallback: Bool
    public var createdAt: Date

    public init(id: UUID = UUID(), title: String, titleZh: String? = nil, summary: String, summaryZh: String? = nil, stops: [ItineraryStop], legs: [ItineraryLeg], safetyNotes: [String] = [], safetyNotesZh: [String]? = nil, usedFallback: Bool = false, createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.titleZh = titleZh
        self.summary = summary
        self.summaryZh = summaryZh
        self.stops = stops
        self.legs = legs
        self.safetyNotes = safetyNotes
        self.safetyNotesZh = safetyNotesZh
        self.usedFallback = usedFallback
        self.createdAt = createdAt
    }

    public var durationMin: Int { stops.reduce(0) { $0 + $1.dwellMin } + legs.reduce(0) { $0 + $1.minutes } }

    public var isBilingual: Bool {
        !(titleZh ?? "").isEmpty || !(summaryZh ?? "").isEmpty
    }

    public func localizedTitle(chinese: Bool) -> String {
        if chinese, let titleZh, !titleZh.isEmpty { return zh(titleZh) }
        if !title.isEmpty { return chinese ? zh(title) : title }
        return titleZh.map { chinese ? zh($0) : $0 } ?? ""
    }

    public func localizedSummary(chinese: Bool) -> String {
        if chinese, let summaryZh, !summaryZh.isEmpty { return zh(summaryZh) }
        if !summary.isEmpty { return chinese ? zh(summary) : summary }
        return summaryZh.map { chinese ? zh($0) : $0 } ?? ""
    }

    public func localizedSafetyNotes(chinese: Bool) -> [String] {
        if chinese, let safetyNotesZh {
            let clean = safetyNotesZh.filter { !$0.isEmpty }.map { zh($0) }
            if !clean.isEmpty { return clean }
        }
        return safetyNotes.filter { !$0.isEmpty }.map { chinese ? zh($0) : $0 }
    }
}

public struct PlanRequest: Codable, Sendable, Equatable {
    public var latitude: Double
    public var longitude: Double
    public var startTime: Date
    public var durationHours: Int
    public var interests: [String]
    public var groupType: String
    public var modes: [String]
    public var pace: String
    public var stepFree: Bool
    public var language: String
    public var note: String
    public var classicOnly: Bool

    public init(latitude: Double, longitude: Double, startTime: Date = Date(), durationHours: Int = 2, interests: [String] = ["views"], groupType: String = "couple", modes: [String] = ["walk", "mtr"], pace: String = "easy", stepFree: Bool = false, language: String = "en", note: String = "", classicOnly: Bool = false) {
        let rounded = HongKong.rounded(latitude: latitude, longitude: longitude)
        self.latitude = rounded.latitude
        self.longitude = rounded.longitude
        self.startTime = startTime
        self.durationHours = durationHours
        self.interests = interests
        self.groupType = groupType
        self.modes = modes
        self.pace = pace
        self.stepFree = stepFree
        self.language = language
        self.note = String(note.prefix(140))
        self.classicOnly = classicOnly
    }
}

public struct RouteSummary: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var title: String
    public var summary: String
    public var authorHandle: String
    public var authorID: UUID
    public var durationMin: Int
    public var distanceMeters: Int
    public var districts: [String]
    public var likeCount: Int
    public var saveCount: Int
    public var remixCount: Int
    public var liked: Bool
    public var saved: Bool
    public var coverPath: String?
    public var remixedFrom: String?
    public var status: String
    public var stops: [ItineraryStop]
    public var legs: [ItineraryLeg]

    public init(id: UUID, title: String, summary: String, authorHandle: String, authorID: UUID, durationMin: Int, distanceMeters: Int, districts: [String], likeCount: Int = 0, saveCount: Int = 0, remixCount: Int = 0, liked: Bool = false, saved: Bool = false, coverPath: String? = nil, remixedFrom: String? = nil, status: String = "published", stops: [ItineraryStop] = [], legs: [ItineraryLeg] = []) {
        self.id = id
        self.title = title
        self.summary = summary
        self.authorHandle = authorHandle
        self.authorID = authorID
        self.durationMin = durationMin
        self.distanceMeters = distanceMeters
        self.districts = districts
        self.likeCount = likeCount
        self.saveCount = saveCount
        self.remixCount = remixCount
        self.liked = liked
        self.saved = saved
        self.coverPath = coverPath
        self.remixedFrom = remixedFrom
        self.status = status
        self.stops = stops
        self.legs = legs
    }
}

public struct GroupMember: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var displayName: String
    public var handle: String
    public var exploredCells: Int
    public var colorHex: String

    public init(id: UUID, displayName: String, handle: String, exploredCells: Int, colorHex: String = "1A5CFF") {
        self.id = id
        self.displayName = displayName
        self.handle = handle
        self.exploredCells = exploredCells
        self.colorHex = colorHex
    }
}

public struct GroupSummary: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var kind: String
    public var exploredFraction: Double
    public var shareProgress: Bool
    public var inviteCode: String?
    public var members: [GroupMember]

    public init(id: UUID, name: String, kind: String, exploredFraction: Double, shareProgress: Bool, inviteCode: String? = nil, members: [GroupMember]) {
        self.id = id
        self.name = name
        self.kind = kind
        self.exploredFraction = exploredFraction
        self.shareProgress = shareProgress
        self.inviteCode = inviteCode
        self.members = members
    }
}

public struct InboxItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var category: String
    public var title: String
    public var subtitle: String
    public var unread: Bool
    public var createdAt: Date

    public init(id: UUID = UUID(), category: String, title: String, subtitle: String, unread: Bool, createdAt: Date = Date()) {
        self.id = id
        self.category = category
        self.title = title
        self.subtitle = subtitle
        self.unread = unread
        self.createdAt = createdAt
    }
}

public struct OpenRiceLink: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var url: String
    public var restaurantID: String?
    public var name: String
    public var latitude: Double?
    public var longitude: Double?
    public var isShortLink: Bool

    public init(id: String = UUID().uuidString, url: String, restaurantID: String?, name: String, latitude: Double? = nil, longitude: Double? = nil, isShortLink: Bool) {
        self.id = id
        self.url = url
        self.restaurantID = restaurantID
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.isShortLink = isShortLink
    }
}

public struct WantToGoItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var listID: UUID
    public var title: String
    public var subtitle: String
    public var latitude: Double?
    public var longitude: Double?
    public var openRiceURL: String?
    public var deleted: Bool

    public init(id: UUID = UUID(), listID: UUID, title: String, subtitle: String = "", latitude: Double? = nil, longitude: Double? = nil, openRiceURL: String? = nil, deleted: Bool = false) {
        self.id = id
        self.listID = listID
        self.title = title
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
        self.openRiceURL = openRiceURL
        self.deleted = deleted
    }
}

public enum OpenRiceParser {
    /// Parses a full OpenRice link. Short links (`s.openrice.com`) have no id and are never fetched.
    public static func parse(_ raw: String) -> OpenRiceLink? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else { return nil }
        if host == "s.openrice.com" || host.hasSuffix(".s.openrice.com") {
            return OpenRiceLink(url: trimmed, restaurantID: nil, name: "", isShortLink: true)
        }
        guard host.hasSuffix("openrice.com") else { return nil }
        if let range = trimmed.range(of: #"-r(\d+)\b"#, options: .regularExpression) {
            let digits = trimmed[range].dropFirst(2).filter(\.isNumber)
            return OpenRiceLink(url: trimmed, restaurantID: String(digits), name: "", isShortLink: false)
        }
        if let items = URLComponents(string: trimmed)?.queryItems,
           let shop = items.first(where: { $0.name.lowercased() == "shopid" })?.value,
           !shop.isEmpty {
            return OpenRiceLink(url: trimmed, restaurantID: shop, name: "", isShortLink: false)
        }
        return nil
    }
}

public struct ModerationItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var kind: String
    public var title: String
    public var body: String
    public var status: String
    public var reportCount: Int

    public init(id: UUID, kind: String, title: String, body: String, status: String, reportCount: Int) {
        self.id = id
        self.kind = kind
        self.title = title
        self.body = body
        self.status = status
        self.reportCount = reportCount
    }
}

public struct CreditBalance: Codable, Sendable, Equatable {
    public var freeRemaining: Int
    public var purchased: Int
    public init(freeRemaining: Int, purchased: Int) {
        self.freeRemaining = freeRemaining
        self.purchased = purchased
    }
    public var total: Int { freeRemaining + purchased }
}
