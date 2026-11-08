import Foundation
import WTCore

struct ChatMessage: Codable, Equatable, Identifiable, Sendable {
    enum Role: String, Codable, Sendable {
        case user
        case assistant
    }

    var id: UUID
    var role: Role
    var text: String
    var plan: Itinerary?
}

struct ChatRecord: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var title: String
    var messages: [ChatMessage]
    var pinned: Bool
    var updatedAt: Date
    var createdAt: Date

    static func title(from messages: [ChatMessage]) -> String? {
        guard let raw = messages.first(where: { $0.role == .user })?.text else { return nil }
        let collapsed = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        let limit = 42
        guard collapsed.count > limit else { return collapsed }
        let end = collapsed.index(collapsed.startIndex, offsetBy: limit)
        return collapsed[..<end].trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}

struct ChatSeed: Equatable {
    var id: UUID
    var messages: [ChatMessage]
}

enum ChatLibrary {
    private static let storageKey = "opentrace.chat.records.v1"

    static func load() -> [ChatRecord] {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let records = try? decoder.decode([ChatRecord].self, from: data) else { return [] }
        return trimmed(records)
    }

    static func save(_ records: [ChatRecord]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(trimmed(records)) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    static func order(_ lhs: ChatRecord, _ rhs: ChatRecord) -> Bool {
        if lhs.pinned != rhs.pinned { return lhs.pinned && !rhs.pinned }
        return lhs.updatedAt > rhs.updatedAt
    }

    /// Keeps every pinned chat, then the newest conversations.
    static func trimmed(_ records: [ChatRecord]) -> [ChatRecord] {
        var pinned: [ChatRecord] = []
        var recent: [ChatRecord] = []
        for record in records.sorted(by: order) {
            if record.pinned {
                pinned.append(record)
            } else if recent.count < 40 {
                recent.append(record)
            }
        }
        return pinned + recent
    }
}

struct SavedRoute: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var plan: Itinerary
    var savedAt: Date
    var sharedAt: Date?
}

enum SavedRouteLibrary {
    private static let storageKey = "opentrace.saved.routes.v1"
    private static let removedKey = "opentrace.saved.routes.removed.v1"
    private static let limit = 40

    static func forget(_ ids: [UUID]) {
        var removed = removedIDs()
        removed.formUnion(ids.map(\.uuidString))
        UserDefaults.standard.set(Array(removed), forKey: removedKey)
    }

    private static func removedIDs() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: removedKey) ?? [])
    }

    static func load() -> [SavedRoute] {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var routes = try? decoder.decode([SavedRoute].self, from: data) else { return [] }
        routes.sort { $0.savedAt > $1.savedAt }
        return Array(routes.prefix(limit))
    }

    static func save(_ routes: [SavedRoute]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let trimmed = Array(routes.sorted { $0.savedAt > $1.savedAt }.prefix(limit))
        guard let data = try? encoder.encode(trimmed) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    /// Keeps routes already saved, then adds plans that only exist inside chats.
    static func loadMerged(with conversations: [ChatRecord]) -> [SavedRoute] {
        var routes = load()
        var changed = false
        let removed = removedIDs()
        for conversation in conversations {
            for message in conversation.messages {
                guard let plan = message.plan, !removed.contains(plan.id.uuidString) else { continue }
                guard !routes.contains(where: { $0.id == plan.id }) else { continue }
                routes.append(SavedRoute(id: plan.id, plan: plan, savedAt: plan.createdAt))
                changed = true
            }
        }
        routes.sort { $0.savedAt > $1.savedAt }
        if routes.count > limit { routes = Array(routes.prefix(limit)) }
        if changed { save(routes) }
        return routes
    }

    /// Chat updates call this for every plan in the chat; `explicitly` is for a user tapping Save,
    /// which is the only thing allowed to bring back a route they removed.
    static func remember(_ plan: Itinerary, in routes: inout [SavedRoute], explicitly: Bool = false) {
        var removed = removedIDs()
        if removed.contains(plan.id.uuidString) {
            guard explicitly else { return }
            removed.remove(plan.id.uuidString)
            UserDefaults.standard.set(Array(removed), forKey: removedKey)
        }
        if let index = routes.firstIndex(where: { $0.id == plan.id }) {
            routes[index].plan = plan
            routes[index].savedAt = Date()
        } else {
            routes.insert(SavedRoute(id: plan.id, plan: plan, savedAt: Date()), at: 0)
        }
        routes.sort { $0.savedAt > $1.savedAt }
        if routes.count > limit { routes = Array(routes.prefix(limit)) }
    }
}
