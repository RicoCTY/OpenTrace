import Foundation
import Supabase
import WTCore

/// Keeps per-user documents (AI chats, saved links) in `public.user_items`.
/// The newest copy of each item wins; deletions are kept as tombstones so they reach other devices.
@MainActor
struct UserItemSync {
    enum Collection: String { case chats, savedLinks = "saved_links" }

    let client: SupabaseClient?
    let userID: UUID?

    private struct OutgoingRow<Payload: Encodable>: Encodable {
        var user_id: UUID
        var collection: String
        var item_id: String
        var payload: Payload
        var deleted: Bool
        var updated_at: Date
    }

    private struct IncomingRow<Payload: Decodable>: Decodable {
        var item_id: String
        var payload: Payload?
        var deleted: Bool
        var updated_at: Date

        private enum CodingKeys: String, CodingKey {
            case item_id, payload, deleted, updated_at
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            item_id = try container.decode(String.self, forKey: .item_id)
            deleted = try container.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
            updated_at = try container.decode(Date.self, forKey: .updated_at)
            // Tombstones store `{}` as `payload` because the column is NOT NULL, so skip decoding when deleted.
            if deleted {
                payload = nil
            } else {
                payload = try container.decodeIfPresent(Payload.self, forKey: .payload)
            }
        }
    }

    /// Decodes each row independently so one malformed legacy row never blocks syncing the rest.
    private struct LossyRow<Payload: Decodable>: Decodable {
        var value: IncomingRow<Payload>?

        init(from decoder: Decoder) {
            do {
                value = try IncomingRow<Payload>(from: decoder)
            } catch {
                Log.error("skipping unreadable user_items row: \(error)")
                value = nil
            }
        }
    }

    private struct Tombstone: Encodable {
        var user_id: UUID
        var collection: String
        var item_id: String
        var payload: [String: String]
        var deleted: Bool
        var updated_at: Date
    }

    /// Accepts ISO-8601 strings (with/without fractional seconds or timezone suffix) as well as numeric timestamps.
    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) {
                if let date = RemoteJSON.parse(text) { return date }
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unreadable date \(text)"))
            }
            if let seconds = try? container.decode(Double.self) {
                return Date(timeIntervalSinceReferenceDate: seconds)
            }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Expected date string or number"))
        }
        return decoder
    }()

    /// Merges the server copy with this device's copy and uploads anything the server is missing.
    func merge<Item: Codable & Identifiable>(
        _ collection: Collection,
        local: [Item],
        updatedAt: (Item) -> Date
    ) async -> [Item]? where Item.ID == UUID {
        guard let client, let userID else { return nil }
        do {
            let response = try await client.from("user_items")
                .select("item_id,payload,deleted,updated_at")
                .eq("user_id", value: userID.uuidString)
                .eq("collection", value: collection.rawValue)
                .execute()
            let decoded = try Self.decoder.decode([LossyRow<Item>].self, from: response.data)
            let rows = decoded.compactMap(\.value)
            Log.info("sync \(collection.rawValue): fetched \(decoded.count) rows (\(rows.count) decoded) for \(userID.uuidString)")

            var merged: [UUID: Item] = [:]
            var stamps: [UUID: Date] = [:]
            var removed = Set<UUID>()
            for row in rows {
                guard let id = UUID(uuidString: row.item_id) else { continue }
                if let existing = stamps[id], existing > row.updated_at { continue }
                stamps[id] = row.updated_at
                if row.deleted {
                    removed.insert(id)
                    merged.removeValue(forKey: id)
                } else if let payload = row.payload {
                    removed.remove(id)
                    merged[id] = payload
                }
            }

            var uploads: [Item] = []
            for item in local {
                let stamp = updatedAt(item)
                if let remote = stamps[item.id], remote >= stamp { continue }
                merged[item.id] = item
                removed.remove(item.id)
                uploads.append(item)
            }

            for item in uploads {
                await push(collection, item, updatedAt: updatedAt(item))
            }
            return merged.values.filter { !removed.contains($0.id) }
        } catch {
            Log.error("sync \(collection.rawValue) failed: \(error)")
            return nil
        }
    }

    func push<Item: Codable & Identifiable>(_ collection: Collection, _ item: Item, updatedAt: Date) async where Item.ID == UUID {
        guard let client, let userID else { return }
        let row = OutgoingRow(
            user_id: userID,
            collection: collection.rawValue,
            item_id: item.id.uuidString,
            payload: item,
            deleted: false,
            updated_at: updatedAt
        )
        do {
            try await client.from("user_items")
                .upsert(row, onConflict: "user_id,collection,item_id")
                .execute()
            Log.info("push \(collection.rawValue) ok: \(item.id.uuidString)")
        } catch {
            Log.error("push \(collection.rawValue) failed: \(error)")
        }
    }

    func delete(_ collection: Collection, ids: [UUID]) async {
        guard let client, let userID, !ids.isEmpty else { return }
        let now = Date()
        let rows = ids.map {
            Tombstone(
                user_id: userID,
                collection: collection.rawValue,
                item_id: $0.uuidString,
                payload: [:],
                deleted: true,
                updated_at: now
            )
        }
        do {
            try await client.from("user_items")
                .upsert(rows, onConflict: "user_id,collection,item_id")
                .execute()
        } catch {
            Log.error("delete \(collection.rawValue) failed: \(error.localizedDescription)")
        }
    }
}
