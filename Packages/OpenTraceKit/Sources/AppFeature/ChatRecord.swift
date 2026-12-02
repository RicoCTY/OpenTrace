import Foundation
import WTCore

/// One clarifying question the AI asks in Chat mode so the user can pick options before getting a route.
struct ChatQuestion: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var prompt: String
    var options: [String]
    var multiSelect: Bool = false
}

struct ChatMessage: Codable, Equatable, Identifiable, Sendable {
    enum Role: String, Codable, Sendable {
        case user
        case assistant
    }

    var id: UUID
    var role: Role
    var text: String
    var plan: Itinerary?
    /// Structured questions with selectable choices. Only the latest assistant message shows them.
    var questions: [ChatQuestion]? = nil
    /// Short replies the user can tap to send next. Only the latest assistant message shows them.
    var suggestions: [String]?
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
    private static let ownerKey = "opentrace.chat.owner.v1"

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

    static func load() -> [ChatRecord] {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let records = try? decoder.decode([ChatRecord].self, from: data) else { return [] }
        return trimmed(records)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        UserDefaults.standard.removeObject(forKey: ownerKey)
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

/// A route in My Routes: one of the user's own (`mine`) or someone else's they saved.
struct SavedRoute: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var plan: Itinerary
    var savedAt: Date
    var sharedAt: Date?
    var mine = true
    /// The current version's moderation result: approved, pending, review or rejected.
    var moderation: String?

    enum Upload: Equatable, Sendable { case none, review, live }

    /// Other people see an uploaded route on Home only once its version is approved.
    var upload: Upload {
        guard sharedAt != nil else { return .none }
        return moderation == "approved" ? .live : .review
    }
}
