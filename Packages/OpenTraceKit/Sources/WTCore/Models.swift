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

