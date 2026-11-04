import Foundation
import WTCore

enum PlaceCatalog {
    static func load(bundle: Bundle = .module) -> [CatalogPlace] {
        guard let url = bundle.url(forResource: "places", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let places = try? JSONDecoder().decode([CatalogPlace].self, from: data) else {
            return []
        }
        return places
    }
}

struct PlannerReply: Sendable {
    var text: String
    var plan: Itinerary?
}

struct OpenRouterPlanner: Sendable {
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
        let chosenModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "openai/gpt-4o-mini" : model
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
        do {
            return try await send(apiKey: apiKey, model: model, system: system, history: history, jsonMode: true)
        } catch PlannerError.formatRejected {
            return try await send(apiKey: apiKey, model: model, system: system, history: history, jsonMode: false)
        }
    }

    private func send(apiKey: String, model: String, system: String, history: [(role: String, text: String)], jsonMode: Bool) async throws -> String {
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("OpenTrace", forHTTPHeaderField: "X-Title")
        var messages = [APIMessage(role: "system", content: system)]
        messages.append(contentsOf: history.map { APIMessage(role: $0.role, content: $0.text) })
        let body = APIRequest(model: model, messages: messages, temperature: 0.4, jsonMode: jsonMode)
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw PlannerError.rejectedKey }
        if status == 400, jsonMode { throw PlannerError.formatRejected }
        guard (200...299).contains(status) else { throw PlannerError.failed }
        let decoded = try JSONDecoder().decode(APIResponse.self, from: data)
        let content = decoded.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !content.isEmpty else { throw PlannerError.failed }
        return content
    }

    private static func systemPrompt(catalog: [CatalogPlace], chinese: Bool) -> String {
        let lines = catalog.map { "\($0.id) | \($0.nameEn) | \($0.nameZh) | \($0.category)" }.joined(separator: "\n")
        let language = chinese
            ? "Write title, summary, why, tip, instruction, and safety_notes in Traditional Chinese (Hong Kong)."
            : "Write title, summary, why, tip, instruction, and safety_notes in English."
        return """
        You are OpenTrace's Hong Kong itinerary planner.
        Reply with one JSON object and no markdown.
        Choose 3 to 6 stops. Use only catalog ids. Never invent an id.
        Order stops so the geography is sensible.
        Prefer walking. Use mtr or bus only when the user asks for transit or the stops are far apart.
        legs[i] is the hop from stops[i] to stops[i+1], so legs has one fewer item than stops.
        Respect the time, group, interests, and weather the user mentions.
        \(language)
        JSON fields:
        {"title":"","summary":"","stops":[{"poi_id":"","dwell_min":45,"why":"","tip":""}],"legs":[{"mode":"walk","minutes":12,"instruction":""}],"safety_notes":[]}
        mode is walk, mtr, or bus.
        Catalog:
        \(lines)
        """
    }

    private static func missingKey(_ chinese: Bool) -> String {
        chinese
            ? "請先在 Config/Secrets.xcconfig 填上 OpenRouter 金鑰，然後再送一次。"
            : "Add your OpenRouter key to Config/Secrets.xcconfig, then send that again."
    }

    private static func rejectedKey(_ chinese: Bool) -> String {
        chinese ? "OpenRouter 未接受呢條金鑰。" : "OpenRouter didn't accept that key."
    }

    private static func missingCatalog(_ chinese: Bool) -> String {
        chinese ? "地方名單未載入，暫時排唔到路線。" : "The place list didn't load, so I can't plan a route yet."
    }

    private static func noMatch(_ chinese: Bool) -> String {
        chinese
            ? "我對唔到熟悉的地方。試下中環、旺角、赤柱或者西貢。"
            : "I couldn't match that to places I know. Try Central, Mong Kok, Stanley, or Sai Kung."
    }

    private static func failed(_ chinese: Bool) -> String {
        chinese ? "暫時排唔到行程，等一陣再試。" : "I couldn't make a plan just now. Try again in a moment."
    }

    private static func madePlan(_ chinese: Bool) -> String {
        chinese ? "我排咗呢條路線。" : "Here's a route."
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
    var jsonMode: Bool

    enum CodingKeys: String, CodingKey {
        case model, messages, temperature
        case responseFormat = "response_format"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(model, forKey: .model)
        try container.encode(messages, forKey: .messages)
        try container.encode(temperature, forKey: .temperature)
        if jsonMode {
            try container.encode(JSONMode(), forKey: .responseFormat)
        }
    }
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
