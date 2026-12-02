import Foundation
import MapKit
import SwiftUI
import WTCore
import WTDesignSystem

enum LinkPlatform: String, Codable, CaseIterable, Sendable {
    case instagram, rednote, youtube, tiktok, facebook, threads, x, openrice, googleMaps, web

    static func detect(_ url: URL) -> LinkPlatform {
        let host = (url.host ?? "").lowercased()
        if host.contains("instagram.com") || host == "instagr.am" { return .instagram }
        if host.contains("xiaohongshu.com") || host.contains("xhslink.com") { return .rednote }
        if host.contains("youtube.com") || host == "youtu.be" { return .youtube }
        if host.contains("tiktok.com") || host.contains("douyin.com") { return .tiktok }
        if host.contains("facebook.com") || host == "fb.watch" || host == "fb.me" { return .facebook }
        if host.contains("threads.net") || host.contains("threads.com") { return .threads }
        if host == "x.com" || host.hasSuffix(".x.com") || host.contains("twitter.com") { return .x }
        if host.contains("openrice.com") { return .openrice }
        if host == "maps.app.goo.gl" || (host.contains("google.") && url.path.contains("/maps")) { return .googleMaps }
        return .web
    }

    func name(chinese: Bool) -> String {
        switch self {
        case .instagram: "Instagram"
        case .rednote: chinese ? zh("小紅書") : "RedNote"
        case .youtube: "YouTube"
        case .tiktok: "TikTok"
        case .facebook: "Facebook"
        case .threads: "Threads"
        case .x: "X"
        case .openrice: "OpenRice"
        case .googleMaps: "Google Maps"
        case .web: chinese ? zh("網頁") : "Website"
        }
    }

    var symbol: String {
        switch self {
        case .instagram: "camera"
        case .rednote: "book.closed.fill"
        case .youtube: "play.fill"
        case .tiktok: "music.note"
        case .facebook: "person.2.fill"
        case .threads: "at"
        case .x: "text.bubble.fill"
        case .openrice: "fork.knife"
        case .googleMaps: "mappin"
        case .web: "globe"
        }
    }

    var tint: Color {
        switch self {
        case .instagram: Color(hex: 0xD62976)
        case .rednote: Color(hex: 0xFF2442)
        case .youtube: Color(hex: 0xFF0033)
        case .tiktok: Color(hex: 0x111111)
        case .facebook: Color(hex: 0x1877F2)
        case .threads: Color(hex: 0x101010)
        case .x: Color(hex: 0x0F1419)
        case .openrice: Color(hex: 0xF29100)
        case .googleMaps: Color(hex: 0x1E8E3E)
        case .web: Color(hex: 0x536471)
        }
    }
}

enum PlaceKind: String, Codable, CaseIterable, Sendable {
    case food, cafe, attraction, shopping, nature, other

    func title(chinese: Bool) -> String {
        switch self {
        case .food: chinese ? zh("美食") : "Food"
        case .cafe: chinese ? zh("咖啡店") : "Cafés"
        case .attraction: chinese ? zh("景點") : "Places"
        case .shopping: chinese ? zh("購物") : "Shopping"
        case .nature: chinese ? zh("大自然") : "Nature"
        case .other: chinese ? zh("其他") : "Other"
        }
    }

    var symbol: String {
        switch self {
        case .food: "fork.knife"
        case .cafe: "cup.and.saucer"
        case .attraction: "camera"
        case .shopping: "bag"
        case .nature: "leaf"
        case .other: "mappin"
        }
    }

    /// Category colour used on labels, matching the itinerary screens.
    var tint: Color {
        switch self {
        case .food: Color(hex: 0xE8830C)
        case .cafe: Color(hex: 0xB86B2B)
        case .attraction: Color(hex: 0x4CAF50)
        case .shopping: Color(hex: 0xC2185B)
        case .nature: Color(hex: 0x2E9D6A)
        case .other: Theme.textSecondary
        }
    }
}

struct SavedLink: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var url: String
    var platform: LinkPlatform
    var postTitle: String
    var placeName: String
    var area: String
    var kind: PlaceKind
    var summary: String
    var latitude: Double?
    var longitude: Double?
    var savedAt: Date

    var pinned: Bool { latitude != nil && longitude != nil }
}

/// A link that is still being read; shown as a placeholder row until it resolves.
struct PendingLink: Identifiable, Equatable {
    var id = UUID()
    var text: String
}

enum SavedLinkLibrary {
    private static let storageKey = "opentrace.saved.links.v1"
    private static let ownerKey = "opentrace.saved.links.owner.v1"
    private static let limit = 300

    static var ownerID: UUID? {
        UserDefaults.standard.string(forKey: ownerKey).flatMap(UUID.init(uuidString:))
    }

    static func setOwner(_ userID: UUID?) {
        if let userID {
            UserDefaults.standard.set(userID.uuidString, forKey: ownerKey)
        } else {
            UserDefaults.standard.removeObject(forKey: ownerKey)
        }
    }

    static func load() -> [SavedLink] {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let links = try? decoder.decode([SavedLink].self, from: data) else { return [] }
        return links.sorted { $0.savedAt > $1.savedAt }
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        UserDefaults.standard.removeObject(forKey: ownerKey)
    }

    static func save(_ links: [SavedLink]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let trimmed = Array(links.sorted { $0.savedAt > $1.savedAt }.prefix(limit))
        guard let data = try? encoder.encode(trimmed) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

struct LinkAnalyzer: Sendable {
    var apiKey: String
    var model: String

    struct Guess: Sendable {
        var name: String
        var area: String
        var kind: PlaceKind
        var summary: String
        var query: String
    }

    private struct Located: Sendable {
        var name: String
        var area: String
        var latitude: Double
        var longitude: Double
    }

    /// Returns nil only when the text holds no link at all.
    func analyze(_ raw: String, chinese: Bool) async -> SavedLink? {
        guard let (url, context) = Self.extract(raw) else { return nil }
        let platform = LinkPlatform.detect(url)
        let meta = await Self.metadata(for: url, platform: platform)
        let postText = [context, meta.title, meta.description]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let heuristic = Self.heuristic(postText, platform: platform, chinese: chinese)
        let reading = await aiGuess(text: postText, url: url, chinese: chinese)
        let guess: Guess
        let queries: [String]
        switch reading {
        case .place(let found):
            guess = found
            queries = [found.query, found.name]
        case .noPlace:
            // Geocoding a video or post title that names no venue pins a random shop.
            guess = Guess(name: heuristic.name, area: "", kind: .other, summary: "", query: "")
            queries = []
        case .unavailable:
            guess = heuristic
            queries = [heuristic.query]
        }
        var located: Located?
        for query in queries where !query.isEmpty {
            located = await Self.locate(query)
            if located != nil { break }
        }
        let title = meta.title.isEmpty ? (context.isEmpty ? url.absoluteString : context) : meta.title
        return SavedLink(
            id: UUID(),
            url: url.absoluteString,
            platform: platform,
            postTitle: String(title.prefix(160)),
            placeName: guess.name.isEmpty ? (located?.name ?? heuristic.name) : guess.name,
            area: guess.area.isEmpty ? (located?.area ?? "") : guess.area,
            kind: guess.kind,
            summary: guess.summary,
            latitude: located?.latitude,
            longitude: located?.longitude,
            savedAt: Date()
        )
    }

    static func extract(_ raw: String) -> (URL, String)? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = detector.firstMatch(in: text, options: [], range: range),
              let url = match.url,
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let matchRange = Range(match.range, in: text) else { return nil }
        var context = text
        context.removeSubrange(matchRange)
        let collapsed = context
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return (url, collapsed)
    }

    // MARK: - Reading the post

    private struct Metadata: Sendable {
        var title = ""
        var description = ""
    }

    private struct OEmbed: Decodable {
        var title: String?
        var author_name: String?
    }

    private static func metadata(for url: URL, platform: LinkPlatform) async -> Metadata {
        if platform == .youtube,
           let encoded = url.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let endpoint = URL(string: "https://www.youtube.com/oembed?format=json&url=\(encoded)") {
            var request = URLRequest(url: endpoint)
            request.timeoutInterval = 8
            if let (data, _) = try? await URLSession.shared.data(for: request),
               let embed = try? JSONDecoder().decode(OEmbed.self, from: data) {
                return Metadata(title: embed.title ?? "", description: embed.author_name ?? "")
            }
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return Metadata() }
        let html = String(decoding: data.prefix(600_000), as: UTF8.self)
        let title = meta("og:title", in: html) ?? tag("title", in: html) ?? ""
        let description = meta("og:description", in: html) ?? meta("description", in: html) ?? ""
        return Metadata(title: decodeEntities(title), description: decodeEntities(description))
    }

    private static func meta(_ key: String, in html: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: key)
        let patterns = [
            #"<meta[^>]+(?:property|name)\s*=\s*["']"# + escaped + #"["'][^>]*content\s*=\s*["']([^"']*)["']"#,
            #"<meta[^>]+content\s*=\s*["']([^"']*)["'][^>]*(?:property|name)\s*=\s*["']"# + escaped + #"["']"#,
        ]
        for pattern in patterns {
            if let value = firstCapture(pattern, in: html), !value.isEmpty { return value }
        }
        return nil
    }

    private static func tag(_ name: String, in html: String) -> String? {
        firstCapture("<\(name)[^>]*>([^<]*)</\(name)>", in: html)
    }

    private static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ text: String) -> String {
        var result = text
        let named = ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&#x27;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " "]
        for (entity, value) in named { result = result.replacingOccurrences(of: entity, with: value) }
        guard let regex = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") else { return result }
        let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result)).reversed()
        for match in matches {
            guard let whole = Range(match.range, in: result),
                  let hexFlag = Range(match.range(at: 1), in: result),
                  let digits = Range(match.range(at: 2), in: result),
                  let code = UInt32(result[digits], radix: result[hexFlag].isEmpty ? 10 : 16),
                  let scalar = Unicode.Scalar(code) else { continue }
            result.replaceSubrange(whole, with: String(Character(scalar)))
        }
        return result
    }

    // MARK: - Working out the place

    private struct AIPlace: Decodable {
        var place_name: String?
        var area: String?
        var kind: String?
        var summary: String?
        var search_query: String?
    }

    private enum Reading: Sendable {
        case place(Guess)
        case noPlace
        case unavailable
    }

    private func aiGuess(text: String, url: URL, chinese: Bool) async -> Reading {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.hasPrefix("$("), !text.isEmpty else { return .unavailable }
        let language = chinese ? ChineseScript.aiLanguage : "English"
        let system = """
        You read social media posts about Hong Kong and name the one place the post is about.
        Reply with one json object and no markdown:
        {"place_name":"","area":"","kind":"food|cafe|attraction|shopping|nature|other","summary":"","search_query":""}
        place_name: the venue's usual name. area: the Hong Kong district or neighbourhood.
        summary: one short sentence in \(language) on why people go.
        search_query: what to type into Apple Maps to find it, including the area.
        If the post names no specific place, leave place_name and search_query empty.
        """
        let user = "Link: \(url.absoluteString)\nPost:\n\(text.prefix(1_800))"
        let chosen = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "deepseek-flash" : model
        guard let content = try? await DeepSeekPlanner(apiKey: key, model: chosen)
            .send(apiKey: key, model: chosen, system: system, history: [("user", user)], jsonMode: true),
            let data = Self.jsonObject(in: content).data(using: .utf8),
            let place = try? JSONDecoder().decode(AIPlace.self, from: data) else { return .unavailable }
        let name = (place.place_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .noPlace }
        return .place(Guess(
            name: name,
            area: place.area ?? "",
            kind: PlaceKind(rawValue: (place.kind ?? "").lowercased()) ?? .other,
            summary: place.summary ?? "",
            query: place.search_query ?? name
        ))
    }

    private static func jsonObject(in text: String) -> String {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") else { return text }
        return String(text[start...end])
    }

    static func heuristic(_ text: String, platform: LinkPlatform, chinese: Bool) -> Guess {
        let noise = [
            " - YouTube", "| 小红书 - 你的生活指南", "- 小红书", "小红书", "on Instagram", "Instagram",
            "| TikTok", "TikTok", "| OpenRice Hong Kong", "OpenRice", "| Facebook",
        ]
        var line = text.components(separatedBy: .newlines).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        for word in noise { line = line.replacingOccurrences(of: word, with: "") }
        line = line.replacingOccurrences(of: #"[#@][^\s#@]+"#, with: "", options: .regularExpression)
        line = line.replacingOccurrences(of: #"[【】「」"“”:：|]"#, with: " ", options: .regularExpression)
        let name = line
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let clipped = String(name.prefix(48))
        return Guess(
            name: clipped.isEmpty ? platform.name(chinese: chinese) : clipped,
            area: "",
            kind: kind(for: text, platform: platform),
            summary: "",
            query: clipped
        )
    }

    private static func kind(for text: String, platform: LinkPlatform) -> PlaceKind {
        if platform == .openrice { return .food }
        let lower = ChineseScript.traditional(text).lowercased()
        let groups: [(PlaceKind, [String])] = [
            (.cafe, ["cafe", "café", "coffee", "咖啡", "latte", "brunch"]),
            (.food, ["restaurant", "food", "eat", "dim sum", "noodle", "餐", "食", "茶餐廳", "點心", "麵", "飯", "甜品", "bar"]),
            (.nature, ["hike", "trail", "beach", "行山", "郊野", "海灘", "山"]),
            (.shopping, ["mall", "shop", "market", "商場", "市集", "購物"]),
            (.attraction, ["museum", "view", "park", "打卡", "景點", "博物館", "公園", "夜景"]),
        ]
        for (kind, words) in groups where words.contains(where: { lower.contains($0) }) {
            return kind
        }
        return .other
    }

    @MainActor
    private static func locate(_ query: String) async -> Located? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        let request = MKLocalSearch.Request()
        let mentionsHongKong = trimmed.lowercased().contains("hong kong") || trimmed.contains("香港")
        request.naturalLanguageQuery = mentionsHongKong ? trimmed : "\(trimmed) Hong Kong"
        request.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 22.33, longitude: 114.16),
            span: MKCoordinateSpan(latitudeDelta: 0.45, longitudeDelta: 0.5)
        )
        request.resultTypes = [.pointOfInterest, .address]
        guard let response = try? await MKLocalSearch(request: request).start() else { return nil }
        for item in response.mapItems {
            let coordinate = item.placemark.coordinate
            guard HongKong.contains(latitude: coordinate.latitude, longitude: coordinate.longitude) else { continue }
            let area = [item.placemark.subLocality, item.placemark.locality]
                .compactMap { $0 }
                .first { !$0.localizedCaseInsensitiveContains("Hong Kong") && !$0.contains("香港") } ?? ""
            return Located(name: item.name ?? trimmed, area: area, latitude: coordinate.latitude, longitude: coordinate.longitude)
        }
        return nil
    }
}
