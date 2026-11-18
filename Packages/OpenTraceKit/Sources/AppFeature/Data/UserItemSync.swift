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

    private struct Row<Payload: Codable>: Codable {
        var user_id: UUID
        var collection: String
        var item_id: String
        var payload: Payload?
        var deleted: Bool
        var updated_at: Date
    }

    private struct Tombstone: Encodable {
        var user_id: UUID
        var collection: String
        var item_id: String
        var payload: [String: String]
        var deleted: Bool
        var updated_at: Date
    }

    /// Merges the server copy with this device's copy and uploads anything the server is missing.
    func merge<Item: Codable & Identifiable>(
        _ collection: Collection,
        local: [Item],
        updatedAt: (Item) -> Date
    ) async -> [Item]? where Item.ID == UUID {
        guard let client, let userID else { return nil }
        do {
            let response = try await client.from("user_items")
                .select()
                .eq("collection", value: collection.rawValue)
                .execute()
            let rows = try RemoteJSON.decoder.decode([Row<Item>].self, from: response.data)
            var merged: [UUID: Item] = [:]
            var stamps: [UUID: Date] = [:]
            var removed = Set<UUID>()
            for row in rows {
                guard let id = UUID(uuidString: row.item_id) else { continue }
                if row.deleted {
                    removed.insert(id)
                    stamps[id] = row.updated_at
                } else if let payload = row.payload {
                    merged[id] = payload
                    stamps[id] = row.updated_at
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
            for item in uploads { await push(collection, item, updatedAt: updatedAt(item)) }
            return merged.values.filter { !removed.contains($0.id) }
        } catch {
            Log.error("sync \(collection.rawValue) failed: \(error.localizedDescription)")
            return nil
        }
    }

    func push<Item: Codable & Identifiable>(_ collection: Collection, _ item: Item, updatedAt: Date) async where Item.ID == UUID {
        guard let client, let userID else { return }
        let row = Row(user_id: userID, collection: collection.rawValue, item_id: item.id.uuidString,
                      payload: item, deleted: false, updated_at: updatedAt)
        do {
            try await client.from("user_items").upsert(row, onConflict: "user_id,collection,item_id").execute()
        } catch {
            Log.error("push \(collection.rawValue) failed: \(error.localizedDescription)")
        }
    }

    func delete(_ collection: Collection, ids: [UUID]) async {
        guard let client, let userID, !ids.isEmpty else { return }
        let rows = ids.map {
            Tombstone(user_id: userID, collection: collection.rawValue, item_id: $0.uuidString,
                      payload: [:], deleted: true, updated_at: Date())
        }
        do {
            try await client.from("user_items").upsert(rows, onConflict: "user_id,collection,item_id").execute()
        } catch {
            Log.error("delete \(collection.rawValue) failed: \(error.localizedDescription)")
        }
    }
}
