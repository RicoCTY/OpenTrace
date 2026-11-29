import CoreLocation
import Foundation
import Synchronization
import WTCore
import WTTransit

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
    var questions: [ChatQuestion] = []
    var suggestions: [String] = []
}

/// The words of a community post in both English and Traditional Chinese.
/// The AI drafts both languages from a route; the user edits their current language before posting.
struct PostDraft: Sendable, Equatable {
    var title: String
    var titleZh: String
    var caption: String
    var captionZh: String
    var tags: [String]
    /// One tip per stop, keyed by stop id.
    var tips: [String: String]
    var tipsZh: [String: String]
}

struct DeepSeekPlanner: Sendable {
    var apiKey: String
    var model: String

    private static let traditionalChineseRule =
        "Traditional Chinese as written in Hong Kong, using standard written Chinese (not Cantonese colloquial wording such as 嘅, 咗, 喺, 唔)"

    /// Drafts a bilingual post (English + Traditional Chinese) for the community feed from a route.
    /// Returns nil when the AI can't be reached.
    func writePost(for plan: Itinerary, chinese: Bool) async -> PostDraft? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.hasPrefix("$(") else { return nil }
        let chosenModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "deepseek-flash" : model
        let stops = plan.stops.enumerated().map { index, stop in
            "\(index + 1). id=\(stop.id) | \(stop.nameEn) | \(stop.nameZh) | \(stop.dwellMin) min | why: \(stop.localizedWhy(chinese: false)) / \(stop.localizedWhy(chinese: true)) | tip: \(stop.localizedTip(chinese: false)) / \(stop.localizedTip(chinese: true))"
        }.joined(separator: "\n")
        let legs = plan.legs.map { "\($0.fromName) to \($0.toName): \($0.mode), \($0.minutes) min" }.joined(separator: "\n")
        let system = """
        You write bilingual posts for OpenTrace's community feed, where people in Hong Kong share walking routes, like a short Instagram or RedNote post.
        Write EVERY text field in BOTH natural English AND \(Self.traditionalChineseRule). Sound like a friendly local who walked it, not an advert.
        Reply with one json object and no markdown:
        {"title": "...", "title_zh": "...", "caption": "...", "caption_zh": "...", "tags": ["..."], "tips": {"<stop id>": "..."}, "tips_zh": {"<stop id>": "..."}}
        - title / title_zh: catchy and specific, under 40 English characters / under 20 Chinese characters. No emoji, no hashtags.
        - caption / caption_zh: two to four short sentences: who it suits, the feel of the walk, and one highlight. Under 280 characters each.
        - tags: three to five single lowercase English words without #, such as food, harbour, heritage, rainyday.
        - tips / tips_zh: one practical tip for every stop id given, under 100 characters each: best time, what to order, which exit, what to bring.
        - Never include links, phone numbers, emails, prices you aren't sure of, or anyone's personal details.
        """
        let user = """
        Route title (EN): \(plan.localizedTitle(chinese: false))
        Route title (ZH): \(plan.localizedTitle(chinese: true))
        Summary (EN): \(plan.localizedSummary(chinese: false))
        Summary (ZH): \(plan.localizedSummary(chinese: true))
        Length: \(plan.durationMin) min
        Stops:
        \(stops)
        Getting around:
        \(legs)
        """
        guard let content = try? await complete(
            apiKey: key,
            model: chosenModel,
            system: system,
            history: [("user", user)],
            temperature: 0.8,
            maxTokens: 2000
        ) else { return nil }
        let json = ItineraryParser.strippedJSON(content)
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let titleEn = (object["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let titleZh = (object["title_zh"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let captionEn = (object["caption"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let captionZh = (object["caption_zh"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tags = ((object["tags"] as? [Any]) ?? [])
            .compactMap { ($0 as? String)?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased() }
            .filter { !$0.isEmpty }
        let known = Set(plan.stops.map(\.id))
        var tipsEn: [String: String] = [:]
        for (id, value) in (object["tips"] as? [String: Any]) ?? [:] where known.contains(id) {
            if let tip = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !tip.isEmpty {
                tipsEn[id] = String(tip.prefix(280))
            }
        }
        var tipsZh: [String: String] = [:]
        for (id, value) in (object["tips_zh"] as? [String: Any]) ?? [:] where known.contains(id) {
            if let tip = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !tip.isEmpty {
                tipsZh[id] = String(tip.prefix(280))
            }
        }
        guard !titleEn.isEmpty || !titleZh.isEmpty || !captionEn.isEmpty || !captionZh.isEmpty else { return nil }
        let resolvedTitleEn = titleEn.isEmpty ? (titleZh.isEmpty ? plan.localizedTitle(chinese: false) : titleZh) : titleEn
        let resolvedTitleZh = titleZh.isEmpty ? plan.localizedTitle(chinese: true) : titleZh
        let resolvedCaptionEn = captionEn.isEmpty ? captionZh : captionEn
        let resolvedCaptionZh = captionZh.isEmpty ? captionEn : captionZh
        return PostDraft(
            title: String(resolvedTitleEn.prefix(120)),
            titleZh: String(resolvedTitleZh.prefix(120)),
            caption: String(resolvedCaptionEn.prefix(2000)),
            captionZh: String(resolvedCaptionZh.prefix(2000)),
            tags: Array(tags.prefix(5)),
            tips: tipsEn,
            tipsZh: tipsZh
        )
    }

    /// Translates user-edited post fields into the paired language so both English and Chinese readers see matching text.
    func translatePost(
        title: String,
        caption: String,
        tips: [String: String],
        toChinese: Bool
    ) async -> (title: String, caption: String, tips: [String: String])? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.hasPrefix("$(") else { return nil }
        let chosenModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "deepseek-flash" : model
        let target = toChinese ? Self.traditionalChineseRule : "natural English"
        let payload: [String: Any] = ["title": title, "caption": caption, "tips": tips]
        guard let encoded = try? JSONSerialization.data(withJSONObject: payload),
              let input = String(data: encoded, encoding: .utf8) else { return nil }
        let system = """
        Translate the given Hong Kong walking route post JSON into \(target).
        Keep the tone friendly and natural like a local friend. Preserve all keys in "tips" unchanged.
        Reply with one json object and no markdown:
        {"title": "...", "caption": "...", "tips": {"<stop id>": "..."}}
        """
        guard let content = try? await complete(
            apiKey: key,
            model: chosenModel,
            system: system,
            history: [("user", input)],
            temperature: 0.3,
            maxTokens: 1400
        ) else { return nil }
        let json = ItineraryParser.strippedJSON(content)
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let outTitle = (object["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let outCaption = (object["caption"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var outTips: [String: String] = [:]
        for (id, value) in (object["tips"] as? [String: Any]) ?? [:] where tips[id] != nil {
            if let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                outTips[id] = String(text.prefix(280))
            }
        }
        guard !outTitle.isEmpty || !outCaption.isEmpty else { return nil }
        return (
            title: String((outTitle.isEmpty ? title : outTitle).prefix(120)),
            caption: String((outCaption.isEmpty ? caption : outCaption).prefix(2000)),
            tips: outTips
        )
    }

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
                system: Self.chatPrompt(catalog: catalog, chinese: chinese),
                history: history,
                temperature: 0.7
            )
            try Task.checkCancellation()
            return Self.chatReply(content, catalog: catalog, chinese: chinese)
        } catch _ where Task.isCancelled {
            return PlannerReply(text: "", plan: nil)
        } catch PlannerError.rejectedKey {
            return PlannerReply(text: Self.rejectedKey(chinese), plan: nil)
        } catch {
            return PlannerReply(text: Self.failed(chinese), plan: nil)
        }
    }

    /// Chats with the user about an existing route and returns an updated bilingual route when they ask to change it.
    func editRoute(
        current: Itinerary,
        history: [(role: String, text: String)],
        catalog: [CatalogPlace],
        chinese: Bool
    ) async -> PlannerReply {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.hasPrefix("$(") else {
            return PlannerReply(text: Self.missingKey(chinese), plan: nil)
        }
        guard !catalog.isEmpty else {
            return PlannerReply(text: Self.missingCatalog(chinese), plan: nil)
        }
        // Keep every existing stop parseable even if it came from outside the current place catalog.
        let knownIDs = Set(catalog.map(\.id))
        let extra = current.stops.filter { !knownIDs.contains($0.id) }.map { stop in
            CatalogPlace(
                id: stop.id,
                nameEn: stop.nameEn,
                nameZh: stop.nameZh,
                category: "place",
                latitude: stop.latitude,
                longitude: stop.longitude
            )
        }
        let mergedCatalog = catalog + extra
        let chosenModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "deepseek-flash" : model
        do {
            let content = try await complete(
                apiKey: key,
                model: chosenModel,
                system: Self.editPrompt(current: current, catalog: mergedCatalog, chinese: chinese),
                history: history,
                temperature: 0.5
            )
            try Task.checkCancellation()
            return Self.chatReply(content, catalog: mergedCatalog, chinese: chinese)
        } catch _ where Task.isCancelled {
            return PlannerReply(text: "", plan: nil)
        } catch PlannerError.rejectedKey {
            return PlannerReply(text: Self.rejectedKey(chinese), plan: nil)
        } catch {
            return PlannerReply(text: Self.failed(chinese), plan: nil)
        }
    }

    /// Reads `{"reply": ..., "plan": ...}`. A route the catalog can't place is dropped and the words are kept.
    private static func chatReply(_ content: String, catalog: [CatalogPlace], chinese: Bool) -> PlannerReply {
        let json = ItineraryParser.strippedJSON(content)
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            let plain = content.trimmingCharacters(in: .whitespacesAndNewlines)
            return PlannerReply(text: plain.isEmpty || plain.hasPrefix("{") ? failed(chinese) : plain, plan: nil)
        }
        let words = (object["reply"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var plan: Itinerary?
        if let draft = object["plan"] as? [String: Any],
           let planData = try? JSONSerialization.data(withJSONObject: draft),
           let planJSON = String(data: planData, encoding: .utf8),
           case .plan(let parsed) = ItineraryParser.parse(planJSON, catalog: catalog) {
            plan = parsed
        } else if object["reply"] == nil, case .plan(let parsed) = ItineraryParser.parse(json, catalog: catalog) {
            plan = parsed
        }
        let suggestions = ((object["suggestions"] as? [Any]) ?? [])
            .compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 60 }
            .reduce(into: [String]()) { kept, item in if !kept.contains(item) { kept.append(item) } }
            .prefix(3)
        let questions = parseQuestions(object["questions"])
        if !words.isEmpty {
            return PlannerReply(text: words, plan: plan, questions: plan == nil ? questions : [], suggestions: Array(suggestions))
        }
        if let plan {
            let summary = plan.localizedSummary(chinese: chinese)
            return PlannerReply(text: summary.isEmpty ? madePlan(chinese) : summary, plan: plan, suggestions: Array(suggestions))
        }
        if !questions.isEmpty {
            let lead = chinese ? zh("先了解幾個細節，幫你規劃更合適的路線：") : "Tell me a bit more so I can tailor the best route:"
            return PlannerReply(text: lead, plan: nil, questions: questions, suggestions: Array(suggestions))
        }
        return PlannerReply(text: object["plan"] is [String: Any] ? noMatch(chinese) : failed(chinese), plan: nil)
    }

    private static func parseQuestions(_ raw: Any?) -> [ChatQuestion] {
        guard let list = raw as? [[String: Any]] else { return [] }
        var result: [ChatQuestion] = []
        for (index, item) in list.prefix(4).enumerated() {
            let prompt = (item["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let options = ((item["options"] as? [Any]) ?? [])
                .compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0.count <= 40 }
                .reduce(into: [String]()) { kept, value in if !kept.contains(value) { kept.append(value) } }
                .prefix(6)
            guard !prompt.isEmpty, options.count >= 2 else { continue }
            let id = (item["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let multi = (item["multi_select"] as? Bool) ?? (item["multiSelect"] as? Bool) ?? false
            result.append(ChatQuestion(
                id: (id?.isEmpty == false ? id! : "q-\(index)"),
                prompt: String(prompt.prefix(120)),
                options: Array(options),
                multiSelect: multi
            ))
        }
        return result
    }

    /// Three different routes from one trip brief. Fewer than three can come back if some cannot be read.
    func plans(brief: String, catalog: [CatalogPlace], chinese: Bool) async -> [Itinerary] {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.hasPrefix("$("), !catalog.isEmpty else { return [] }
        let chosenModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "deepseek-flash" : model
        let ask = brief.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = ask.isEmpty
            ? (chinese ? zh("請給我一條香港路線。") : "Give me a Hong Kong route.")
            : ask
        let system = Self.systemPrompt(catalog: catalog, chinese: chinese)
        // One request per angle, in parallel, so a single bad reply still leaves the others.
        let drafted = await withTaskGroup(of: (Int, Itinerary?).self) { group in
            for (index, angle) in Self.angles.enumerated() {
                group.addTask {
                    let content = try? await complete(
                        apiKey: key,
                        model: chosenModel,
                        system: system,
                        history: [("user", user + "\n\n" + angle)],
                        temperature: 0.8
                    )
                    guard let content, case .plan(let plan) = ItineraryParser.parse(content, catalog: catalog) else {
                        return (index, nil)
                    }
                    return (index, plan)
                }
            }
            var found: [(Int, Itinerary)] = []
            for await (index, plan) in group {
                if let plan { found.append((index, plan)) }
            }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
        var kept: [Itinerary] = []
        for plan in drafted {
            let stops = Set(plan.stops.map(\.id))
            let repeats = kept.contains { Set($0.stops.map(\.id)) == stops || $0.title == plan.title }
            if !repeats { kept.append(plan) }
        }
        return kept
    }

    /// Each of the three routes leans a different way while still following the brief.
    private static let angles = [
        "Version 1 of 3: the classic route that fits the trip brief best.",
        "Version 2 of 3: lean on local food, with good places to eat or snack between the sights. Use different stops from the obvious classic route.",
        "Version 3 of 3: a calmer route with hidden gems and fewer crowds. Use different stops from the obvious classic route.",
    ]

    private func complete(
        apiKey: String,
        model: String,
        system: String,
        history: [(role: String, text: String)],
        temperature: Double = 0.4,
        maxTokens: Int = 4096
    ) async throws -> String {
        for _ in 0..<2 {
            do {
                return try await send(
                    apiKey: apiKey,
                    model: model,
                    system: system,
                    history: history,
                    jsonMode: true,
                    temperature: temperature,
                    maxTokens: maxTokens
                )
            } catch PlannerError.formatRejected {
                continue
            }
        }
        return try await send(
            apiKey: apiKey,
            model: model,
            system: system,
            history: history,
            jsonMode: false,
            temperature: temperature,
            maxTokens: maxTokens
        )
    }

    func send(
        apiKey: String,
        model: String,
        system: String,
        history: [(role: String, text: String)],
        jsonMode: Bool,
        temperature: Double = 0.4,
        maxTokens: Int = 4096
    ) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.deepseek.com/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        var messages = [APIMessage(role: "system", content: system)]
        messages.append(contentsOf: history.map { APIMessage(role: $0.role, content: $0.text) })
        let body = APIRequest(model: model, messages: messages, temperature: temperature, maxTokens: maxTokens, jsonMode: jsonMode)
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

    /// One line per place. The nearest station and the coordinates let the model keep a route in one area.
    private static func catalogLines(_ catalog: [CatalogPlace]) -> String {
        catalog.map { place in
            let near = MTRRouter.nearestStation(to: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude))
            let station = near.walkMinutes <= 25 ? "\(near.station.nameEn) MTR \(near.walkMinutes) min" : "no MTR nearby"
            let position = String(format: "%.3f,%.3f", place.latitude, place.longitude)
            return "\(place.id) | \(place.nameEn) | \(place.nameZh) | \(place.category) | \(station) | \(position)"
        }
        .joined(separator: "\n")
    }

    private static func systemPrompt(catalog: [CatalogPlace], chinese: Bool) -> String {
        """
        You are OpenTrace's Hong Kong itinerary planner. Plan a day a local friend would actually recommend.
        Reply with one json object and no markdown.
        \(routeRules)
        Bilingual route output (required):
        - Write title, summary, why, tip, instruction, and safety_notes in natural English.
        - ALSO write title_zh, summary_zh, why_zh, tip_zh, instruction_zh, and safety_notes_zh in \(Self.traditionalChineseRule).
        EXAMPLE JSON OUTPUT:
        {"title":"Central views","title_zh":"中環海濱漫步","summary":"A short walk along the harbour.","summary_zh":"沿著海濱輕鬆散步，欣賞維港景色。","stops":[{"poi_id":"poi-art-museum","dwell_min":45,"why":"Harbour views.","why_zh":"欣賞維港景色。","tip":"Go before sunset.","tip_zh":"日落前到達光線最好。"}],"legs":[{"mode":"walk","minutes":8,"instruction":"Walk along the promenade.","instruction_zh":"沿著海濱長廊步行。"}],"safety_notes":["Stay on the pavement."],"safety_notes_zh":["請沿行人路前行。"]}
        mode is walk, mtr, or bus.
        Catalog:
        \(catalogLines(catalog))
        """
    }

    /// Chat mode: a conversation that helps the user decide. Asks structured questions when helpful so the final route fits well.
    private static func chatPrompt(catalog: [CatalogPlace], chinese: Bool) -> String {
        let replyLanguage = chinese
            ? "Write reply, questions, and suggestions in \(ChineseScript.aiLanguage)."
            : "Write reply, questions, and suggestions in English."
        return """
        You are OpenTrace's Hong Kong trip companion, chatting with the user like a local friend who knows the city well.
        Help them work out what to do: ask smart clarifying questions with selectable options first when needed, then build a tailored route.

        How to talk:
        - Keep replies short and easy to read on a phone: one to two short sentences.
        - You may use **bold** and "- " bullet lists in reply. No headings, tables or links.
        - When you name a specific place, use one from the catalog and call it by its catalog name.
        - Remember what they said earlier in the chat and build on it. When they change their mind, follow the change.
        - Stay on Hong Kong trips, food, places and getting around. Politely steer anything else back.

        Clarifying questions ("questions") — USE THESE TO GIVE MUCH BETTER RESULTS:
        - Whenever the user wants ideas or a trip plan and hasn't specified key preferences yet (such as area, duration/time of day, who they're going with, vibe/interests, food/budget, or indoor vs outdoor), ask 2 to 3 focused clarifying questions in "questions" and set "plan": null.
        - Each question has: {"id": "short_key", "prompt": "Short friendly question", "options": ["Option 1", "Option 2", "Option 3", "Option 4"], "multi_select": false or true}.
        - Give 3 to 5 concise, distinct options per question (each under 20 English characters / under 10 Chinese characters) so the user can tap them quickly.
        - Set "multi_select": true for interests, food, or vibes where picking several makes sense; false for area, length, or group size.
        - Never repeat a question the user already answered earlier in the chat.
        - Do not ask more than 2 rounds of questions. Once the user answers your questions (or says "surprise me" / "just make a route", or already gave specific area + duration + vibe), return the tailored route in "plan" and set "questions": [].

        When to attach a route:
        - Attach "plan" once you know enough to craft a genuinely personalised route (typically after 1 round of questions, or immediately if the user already gave clear preferences or asked to tweak an existing route).
        - When they ask to change a route from earlier in the chat, attach the whole updated route and set "questions": [].
        - When you attach a route, reply in one or two sentences about why it suits them; the route card shows the stops.

        Suggested replies:
        - Add "suggestions": 1 to 3 short messages the user might tap next (under 24 characters / under 12 Chinese characters).
        - When "questions" is non-empty, keep "suggestions" to 1 shortcut like "Surprise me" / "直接幫我規劃" (or []).
        - When "plan" is returned, offer 2 to 3 useful tweaks like "Add a dinner stop", "Make it shorter", "More indoor stops".

        Reply with one json object and no markdown around it:
        {"reply": "...", "plan": null or a route object, "questions": [...], "suggestions": ["...", "..."]}.

        Route object rules:
        \(routeRules)
        \(replyLanguage)
        When "plan" is not null, ALWAYS provide BOTH languages inside "plan":
        - title, summary, why, tip, instruction, safety_notes in natural English.
        - title_zh, summary_zh, why_zh, tip_zh, instruction_zh, safety_notes_zh in \(Self.traditionalChineseRule).
        EXAMPLE JSON OUTPUT ASKING QUESTIONS:
        {"reply":"Happy to plan that for you! Pick a few preferences so I can tailor the best route.","plan":null,"questions":[{"id":"area","prompt":"Which area sounds best?","options":["Central & Sheung Wan","Tsim Sha Tsui","Sai Kung","Surprise me"],"multi_select":false},{"id":"duration","prompt":"How long do you have?","options":["2 hours","Half day","Full day"],"multi_select":false},{"id":"vibe","prompt":"What do you enjoy most?","options":["Local food","Views & photos","History","Hidden gems","Indoor / AC"],"multi_select":true}],"suggestions":["Surprise me"]}
        EXAMPLE JSON OUTPUT WITH A ROUTE:
        {"reply":"Here's an easy evening in Central with harbour views.","plan":{"title":"Central views","title_zh":"中環海濱漫步","summary":"A short walk along the harbour.","summary_zh":"沿著海濱輕鬆散步。","stops":[{"poi_id":"poi-art-museum","dwell_min":45,"why":"Harbour views.","why_zh":"欣賞維港景色。","tip":"Go before sunset.","tip_zh":"日落前到達光線最好。"}],"legs":[],"safety_notes":["Stay on the pavement."],"safety_notes_zh":["請沿行人路前行。"]},"questions":[],"suggestions":["Add a dinner stop","Fewer stairs please","Start later"]}
        mode is walk, mtr, or bus.
        Catalog:
        \(catalogLines(catalog))
        """
    }

    /// Route-editing sheet prompt: knows the exact current route and modifies it on request.
    private static func editPrompt(current: Itinerary, catalog: [CatalogPlace], chinese: Bool) -> String {
        let replyLanguage = chinese
            ? "Write reply and suggestions in \(ChineseScript.aiLanguage)."
            : "Write reply and suggestions in English."
        let stops = current.stops.enumerated().map { index, stop in
            "\(index + 1). poi_id=\(stop.id) | \(stop.nameEn) | \(stop.nameZh) | \(stop.dwellMin) min | why: \(stop.localizedWhy(chinese: false)) | tip: \(stop.localizedTip(chinese: false))"
        }.joined(separator: "\n")
        let legs = current.legs.map { "\($0.fromName) -> \($0.toName): \($0.mode), \($0.minutes) min" }.joined(separator: "\n")
        return """
        You are OpenTrace's Hong Kong route editor. The user is viewing their route and chatting with you to edit or ask about it.

        CURRENT ROUTE (\(current.stops.count) stops):
        Title (EN): \(current.localizedTitle(chinese: false))
        Title (ZH): \(current.localizedTitle(chinese: true))
        Summary (EN): \(current.localizedSummary(chinese: false))
        Summary (ZH): \(current.localizedSummary(chinese: true))
        Total length: \(current.durationMin) min
        Stops:
        \(stops)
        Legs:
        \(legs.isEmpty ? "none" : legs)

        EDITING RULES (strict):
        - Whenever the user asks to add, remove, swap, reorder, shorten, lengthen, make indoor, or change the route in ANY way, you MUST return the complete updated route inside "plan" (never set "plan" to null for an edit request).
        - When asked to ADD N places (for example "add two more places"), KEEP ALL \(current.stops.count) existing stops using their exact poi_id AND add N NEW distinct catalog poi_id places near the route, ordered smoothly so there is no backtracking. The updated route can have up to 12 stops (do NOT drop existing stops to stay under 6).
        - When asked to REMOVE or SWAP a stop, only change what the user asked for and keep the remaining existing stops.
        - Every stop in "plan.stops" MUST use an exact "poi_id" from CURRENT ROUTE or CATALOG below. Never invent a poi_id.
        - Only set "plan" to null when the user is purely asking a question without asking for any route change.
        - Keep "reply" concise (1 to 3 short sentences) naming the specific changes made.
        - Add 2 or 3 short follow-up "suggestions" (under 24 characters / 12 Chinese characters).
        - \(replyLanguage)

        BILINGUAL ROUTE OUTPUT (required whenever "plan" is not null):
        - Write title, summary, why, tip, instruction, safety_notes in natural English.
        - ALSO write title_zh, summary_zh, why_zh, tip_zh, instruction_zh, safety_notes_zh in \(Self.traditionalChineseRule).
        - mode is "walk", "mtr", or "bus". legs has one fewer item than stops.

        Reply with ONE json object and no markdown around it.
        EXAMPLE JSON OUTPUT WHEN EDITING:
        {"reply":"Added Man Mo Temple and PMQ along Hollywood Road.","plan":{"title":"Central & Sheung Wan Walk","title_zh":"中上環漫步","summary":"A harbour and heritage walk with two extra stops.","summary_zh":"結合維港與歷史建築的漫步路線，新增兩個站點。","stops":[{"poi_id":"poi-art-museum","dwell_min":45,"why":"Harbour views.","why_zh":"欣賞維港景色。","tip":"Go before sunset.","tip_zh":"日落前到達光線最好。"}],"legs":[],"safety_notes":["Wear comfortable shoes."],"safety_notes_zh":["建議穿著舒適步鞋。"]},"suggestions":["Swap a stop for food","Make it shorter","Add an indoor stop"]}

        CATALOG (id | English name | Chinese name | category | nearest MTR | lat,lon):
        \(catalogLines(catalog))
        """
    }

    private static let routeRules = """
        Choose 3 to 6 stops. Use only catalog ids. Never invent an id.
        Each catalog line is: id | English name | Chinese name | category | nearest MTR station and walk time | latitude,longitude.

        Geography:
        - Keep the route compact. Put every stop in one neighbourhood, or in two neighbourhoods joined by one MTR or bus ride. Never zig-zag across Hong Kong.
        - Order stops so the route moves in one direction and never doubles back.
        - Start and end near an MTR station, so the trip is easy to reach and easy to leave.
        - A hop under about 1.2 km (15 minutes) is a walk. A longer hop is mtr when both stops have a station nearby, otherwise bus.
        - For an mtr leg, name the line and the stations in instruction, e.g. "Tsuen Wan line from Central to Mong Kok". For a bus leg, say where to board and alight.
        - Follow the transport choice. "Walk only" means every hop is a short walk in one neighbourhood. If they get carsick, never use bus. If only MTR is chosen, use mtr for long hops.
        - legs[i] is the hop from stops[i] to stops[i+1], so legs has one fewer item than stops.

        Making sense:
        - Fit the time of day. Markets, temples and parks suit mornings; museums and malls close around 6 to 8 pm; viewpoints suit sunset; night markets, harbour lights and bars suit evenings. Never put a hike or a beach at night.
        - Fit the length. Count dwell_min plus leg minutes: 1 hour is 2 to 3 stops, 2 hours is 3 to 4, half a day is 4 to 5, a full day is 5 to 6 with a proper meal.
        - If the trip covers lunch or dinner time, include a food stop at that time.
        - Fit the people. Kids want hands-on places and short walks; parents and seniors want flat paths, seats and toilets; couples want views and a nice meal; friends want food and lively streets; colleagues want an easy walk and a meal together.
        - Mix the kinds of stop. Don't put two of the same category back to back unless the purpose asks for it, like a food crawl.
        - In each why, say what to do there in one plain sentence. In each tip, give one practical detail such as the best time, what to order, or which exit to take.
        - Respect the time, group, interests, and weather the user mentions.

        A message may carry a trip brief headed "Trip brief" or "行程設定". Its lines are the user's own choices and they all apply: area, length, time, group, purpose, personality, pace, what they enjoy, indoor or outdoor, budget, food, comfort and transport.
        "Don't eat" is mandatory: never pick a food stop known for food the user avoids, and add a tip at any food stop saying what to skip or ask for.
        Budget is per person, in Hong Kong dollars. The catalog has no prices, so treat it as a bias. Free favours views, parks, temples, promenades and free museums. Under HK$200 favours markets, street food and cheap snacks, and skips paid attractions such as Ocean Park, Disneyland and Ngong Ping 360. HK$200–500 can include a casual meal and small paid stops. HK$500–1,000 can include a sit-down meal or one paid attraction. HK$1,000 or more can include the pricier attractions. When a budget is set, say in the summary that costs are a rough guess.
        In the summary, say in one or two sentences why this route suits them and how they get around, e.g. walk then one MTR ride.
        """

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
