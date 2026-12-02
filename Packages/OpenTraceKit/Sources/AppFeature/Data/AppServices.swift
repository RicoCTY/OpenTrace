import Foundation
import Supabase
import WTCore
import WTPersistence

/// Shared infrastructure: configuration, the on-device database and the Supabase client.
@MainActor
final class AppServices {
    static let shared = AppServices()

    let configuration: AppConfiguration
    let database: AppDatabase
    let client: SupabaseClient?
    let cache: LocalCache

    private init() {
        configuration = AppConfiguration.load()
        let database = (try? AppDatabase.live()) ?? (try? AppDatabase.memory())
        guard let database else { fatalError("OpenTrace could not open its local database") }
        self.database = database
        cache = LocalCache(database: database)
        if configuration.usesPlaceholderBackend {
            client = nil
        } else {
            client = SupabaseClient(
                supabaseURL: configuration.supabaseURL,
                supabaseKey: configuration.supabasePublishableKey,
                options: SupabaseClientOptions(
                    auth: .init(storage: KeychainLocalStorage(), emitLocalSessionAsInitialSession: true)
                )
            )
        }
    }
}

enum AppDataError: LocalizedError {
    case offline
    case signedOut

    var errorDescription: String? {
        switch self {
        case .offline: "OpenTrace can't reach its server. Check your connection."
        case .signedOut: "Sign in to do that."
        }
    }
}

/// JSON shapes from Postgres: timestamps come with up to six fractional digits and a UTC offset.
enum RemoteJSON {
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = parse(text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unreadable date \(text)"))
        }
        return decoder
    }()

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static func parse(_ text: String) -> Date? {
        var normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.contains(" ") {
            normalized = normalized.replacingOccurrences(of: " ", with: "T")
        }
        // Trim >3 fractional second digits for ISO8601DateFormatter compatibility.
        normalized = normalized.replacingOccurrences(of: #"(\.\d{3})\d+"#, with: "$1", options: .regularExpression)
        // supabase-swift's default encoder writes UTC dates without a trailing "Z" inside JSONB payloads.
        let hasZone = normalized.hasSuffix("Z") || normalized.hasSuffix("z")
            || normalized.range(of: #"[+-]\d{2}:?\d{2}$"#, options: .regularExpression) != nil
        if !hasZone {
            normalized += "Z"
        }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: normalized) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: normalized)
    }
}

extension SupabaseClient {
    /// Calls a Postgres function and decodes its JSON result.
    func call<T: Decodable>(_ function: String, _ params: some Encodable) async throws -> T {
        let response = try await rpc(function, params: params).execute()
        return try RemoteJSON.decoder.decode(T.self, from: response.data)
    }

    func call<T: Decodable>(_ function: String) async throws -> T {
        try await call(function, EmptyParams())
    }

    func perform(_ function: String, _ params: some Encodable) async throws {
        _ = try await rpc(function, params: params).execute()
    }
}

struct EmptyParams: Encodable {}

/// Last good copy of every remote list, stored in the on-device SQLite database,
/// so screens show content instantly and refresh in the background.
struct LocalCache: Sendable {
    let database: AppDatabase

    private struct Entry<T: Codable>: Codable {
        var savedAt: Date
        var value: T
    }

    func read<T: Codable>(_ type: T.Type, key: String) -> (value: T, savedAt: Date)? {
        guard let text = try? database.value(for: "cache." + key), !text.isEmpty,
              let entry = try? RemoteJSON.decoder.decode(Entry<T>.self, from: Data(text.utf8)) else { return nil }
        return (entry.value, entry.savedAt)
    }

    func write<T: Codable>(_ value: T, key: String) {
        guard let data = try? RemoteJSON.encoder.encode(Entry(savedAt: Date(), value: value)) else { return }
        try? database.setValue(String(decoding: data, as: UTF8.self), for: "cache." + key)
    }

    func remove(_ key: String) {
        try? database.setValue("", for: "cache." + key)
    }
}
