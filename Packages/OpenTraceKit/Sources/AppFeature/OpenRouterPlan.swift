import Foundation
import Synchronization
import WTCore

/// The place catalog from the database. `ContentStore` fills it from the local cache at launch
/// and refreshes it from Supabase; any thread may read it.
enum PlaceCatalog {
    private static let storage = Mutex<[CatalogPlace]>([])

    static var shared: [CatalogPlace] { storage.withLock { $0 } }

    static func load() -> [CatalogPlace] { shared }

    static func replace(_ places: [CatalogPlace]) {
        storage.withLock { $0 = places }
    }
}

struct PlannerReply: Sendable {
    var text: String
    var plan: Itinerary?
}

struct DeepSeekPlanner: Sendable {
    var apiKey: String
    var model: String

    func reply(history: [(role: String, text: String)], catalog: [CatalogPlace], chinese: Bool) async -> PlannerReply {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.hasPrefix("$(") else {
            return PlannerReply(text: Self.missingKey(chinese), plan: nil)
        }
        guard !catalog.isEmpty else {
            return PlannerReply(text: Self.missingCatalog(chinese), plan: nil)
        }
        let chosenModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "deepseek-flash" : model
        do {
            let content = try await complete(
                apiKey: key,
                model: chosenModel,
                system: Self.systemPrompt(catalog: catalog, chinese: chinese),
                history: history
            )
            switch ItineraryParser.parse(content, catalog: catalog) {
            case .plan(let plan):
                let summary = plan.summary.isEmpty ? Self.madePlan(chinese) : plan.summary
                return PlannerReply(text: summary, plan: plan)
            case .noMatch:
                return PlannerReply(text: Self.noMatch(chinese), plan: nil)
            case .unreadable:
                return PlannerReply(text: Self.failed(chinese), plan: nil)
            }
        } catch PlannerError.rejectedKey {
            return PlannerReply(text: Self.rejectedKey(chinese), plan: nil)
        } catch {
            return PlannerReply(text: Self.failed(chinese), plan: nil)
        }
    }

    private func complete(apiKey: String, model: String, system: String, history: [(role: String, text: String)]) async throws -> String {
        for _ in 0..<2 {
            do {
                return try await send(apiKey: apiKey, model: model, system: system, history: history, jsonMode: true)
            } catch PlannerError.formatRejected {
                continue
            }
        }
        return try await send(apiKey: apiKey, model: model, system: system, history: history, jsonMode: false)
    }

    func send(apiKey: String, model: String, system: String, history: [(role: String, text: String)], jsonMode: Bool) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.deepseek.com/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        var messages = [APIMessage(role: "system", content: system)]
        messages.append(contentsOf: history.map { APIMessage(role: $0.role, content: $0.text) })
        let body = APIRequest(model: model, messages: messages, temperature: 0.4, maxTokens: 4096, jsonMode: jsonMode)
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw PlannerError.rejectedKey }
        if status == 400, jsonMode { throw PlannerError.formatRejected }
        guard (200...299).contains(status) else { throw PlannerError.failed }
        let decoded = try JSONDecoder().decode(APIResponse.self, from: data)
        let content = decoded.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // JSON mode can replace a bad reply with spaces and still finish with stop.
        if content.isEmpty { throw PlannerError.formatRejected }
        return content
    }

    private static func systemPrompt(catalog: [CatalogPlace], chinese: Bool) -> String {
        let lines = catalog.map { "\($0.id) | \($0.nameEn) | \($0.nameZh) | \($0.category)" }.joined(separator: "\n")
        let language = chinese
            ? "Write title, summary, why, tip, instruction, and safety_notes in \(ChineseScript.aiLanguage)."
            : "Write title, summary, why, tip, instruction, and safety_notes in English."
        return """
        You are OpenTrace's Hong Kong itinerary planner.
        Reply with one json object and no markdown.
        Choose 3 to 6 stops. Use only catalog ids. Never invent an id.
        Order stops so the geography is sensible.
        Keep each hop between consecutive stops within 5 km so it can be walked, and set mode to walk.
        If the user asks for places farther apart, still order them sensibly; the app adds MTR and bus directions for hops over 5 km.
        legs[i] is the hop from stops[i] to stops[i+1], so legs has one fewer item than stops.
        Respect the time, group, interests, and weather the user mentions.
        A message may carry a trip brief headed "Trip brief" or "行程設定". Its lines are the user's own choices: keep stops in the chosen area, fit the number of stops and dwell_min to the chosen length and time of day, and follow the group, purpose, pace, comfort, indoor or outdoor, and transport choices.
        "Don't eat" is mandatory: never pick a food stop known for food the user avoids, and add a tip at any food stop saying what to skip or ask for.
        Budget is per person. The catalog has no prices, so treat budget as a bias: Free favours views, parks, temples, promenades and free museums; under HK$100 favours markets and street food and skips paid attractions such as Ocean Park, Disneyland and Ngong Ping 360. When a budget is set, say in the summary that costs are a rough guess.
        MBTI is only a style hint (E busier, I quieter, N hidden gems, S well-known sights, J tighter schedule, P looser). It never overrides any other choice.
        \(language)
        EXAMPLE JSON OUTPUT:
        {"title":"Central views","summary":"A short walk.","stops":[{"poi_id":"poi-art-museum","dwell_min":45,"why":"Harbour views.","tip":"Go before sunset."}],"legs":[],"safety_notes":["Stay on the pavement."]}
        mode is walk, mtr, or bus.
        Catalog:
        \(lines)
        """
    }

    private static func missingKey(_ chinese: Bool) -> String {
        chinese
            ? zh("請先在 Config/Secrets.xcconfig 填入 DeepSeek 金鑰，然後再傳送一次。")
            : "Add your DeepSeek key to Config/Secrets.xcconfig, then send that again."
    }

    private static func rejectedKey(_ chinese: Bool) -> String {
        chinese ? zh("DeepSeek 未接受此金鑰。") : "DeepSeek didn't accept that key."
    }

    private static func missingCatalog(_ chinese: Bool) -> String {
        chinese ? zh("地點清單未能載入，暫時無法規劃路線。") : "The place list didn't load, so I can't plan a route yet."
    }

    private static func noMatch(_ chinese: Bool) -> String {
        chinese
            ? zh("我找不到相符的地點。請試試中環、旺角、赤柱或西貢。")
            : "I couldn't match that to places I know. Try Central, Mong Kok, Stanley, or Sai Kung."
    }

    private static func failed(_ chinese: Bool) -> String {
        chinese ? zh("暫時無法規劃行程，請稍後再試。") : "I couldn't make a plan just now. Try again in a moment."
    }

    private static func madePlan(_ chinese: Bool) -> String {
        chinese ? zh("我為你規劃了這條路線。") : "Here's a route."
    }
}

private enum PlannerError: Error {
    case rejectedKey
    case formatRejected
    case failed
}

private struct APIRequest: Encodable {
    var model: String
    var messages: [APIMessage]
    var temperature: Double
    var maxTokens: Int
    var jsonMode: Bool

    enum CodingKeys: String, CodingKey {
        case model, messages, temperature
        case maxTokens = "max_tokens"
        case responseFormat = "response_format"
        case thinking
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(model, forKey: .model)
        try container.encode(messages, forKey: .messages)
        try container.encode(temperature, forKey: .temperature)
        try container.encode(maxTokens, forKey: .maxTokens)
        // Thinking mode ignores temperature. Keep Flash on a direct JSON answer.
        try container.encode(ThinkingOff(), forKey: .thinking)
        if jsonMode {
            try container.encode(JSONMode(), forKey: .responseFormat)
        }
    }
}

private struct ThinkingOff: Encodable {
    var type = "disabled"
}

private struct JSONMode: Encodable {
    var type = "json_object"
}

private struct APIMessage: Codable {
    var role: String
    var content: String
}

private struct APIResponse: Decodable {
    struct Choice: Decodable {
        var message: APIMessage
    }
    var choices: [Choice]
}
