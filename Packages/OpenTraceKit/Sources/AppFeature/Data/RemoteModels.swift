import Foundation
import SwiftUI
import WTCore
import WTDesignSystem

/// Who posted a route.
struct RouteAuthor: Codable, Hashable, Sendable {
    var id: UUID
    var handle: String?
    var displayName: String
    var avatarTint: String?
    var avatarURL: String?

    var tint: Color? { avatarTint.flatMap(Color.init(hexString:)) }
    var photoURL: URL? { avatarURL.flatMap(URL.init(string:)) }
}

/// A route as the server returns it, with the caller's like and save state.
struct RemoteRoute: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var ownerID: UUID
    var visibility: String
    var status: String
    var publishedAt: Date?
    var updatedAt: Date?
    var likeCount: Int
    var saveCount: Int
    var title: String
    var titleZh: String
    var description: String
    var descriptionZh: String
    var tags: [String]
    /// Cover saved with the published route. The post shows this photo and no other.
    var cover: PhotoRef?
    var stops: [ItineraryStop]
    var legs: [ItineraryLeg]
    var distanceM: Int?
    var durationMin: Int?
    var liked: Bool
    var saved: Bool
    var author: RouteAuthor
    /// Only on `get_my_routes`: whether the caller owns it, and when it entered their list.
    var mine: Bool?
    var savedAt: Date?
    var moderationStatus: String?

    var topic: CommunityTopic { tags.compactMap(CommunityTopic.init(rawValue:)).first ?? .photo }
    var isShared: Bool { visibility == "public" && status == "published" }

    func title(chinese: Bool) -> String {
        if chinese, !titleZh.isEmpty { return zh(titleZh) }
        return chinese ? zh(title) : title
    }

    func text(chinese: Bool) -> String {
        if chinese, !descriptionZh.isEmpty { return zh(descriptionZh) }
        return chinese ? zh(description) : description
    }

    func plan(chinese: Bool) -> Itinerary {
        Itinerary(
            id: id,
            title: title.isEmpty ? titleZh : title,
            titleZh: titleZh.isEmpty ? nil : titleZh,
            summary: description.isEmpty ? descriptionZh : description,
            summaryZh: descriptionZh.isEmpty ? nil : descriptionZh,
            stops: stops,
            legs: legs,
            createdAt: publishedAt ?? updatedAt ?? Date()
        )
    }

    func saved(chinese: Bool) -> SavedRoute {
        SavedRoute(
            id: id,
            plan: plan(chinese: chinese),
            savedAt: savedAt ?? updatedAt ?? Date(),
            sharedAt: mine == true && isShared ? publishedAt : nil,
            mine: mine ?? false,
            moderation: moderationStatus
        )
    }
}

/// A guide shown on Home, with the caller's follow state.
struct GuideProfile: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var handle: String?
    var displayName: String
    var bio: String
    var bioZh: String
    var avatarTint: String?
    var following: Bool
    var followerCount: Int
    var routeCount: Int
    var likeCount: Int
    var saveCount: Int

    var tint: Color? { avatarTint.flatMap(Color.init(hexString:)) }
    func bio(chinese: Bool) -> String { chinese && !bioZh.isEmpty ? bioZh : bio }
}

/// The signed-in user's own profile row.
struct UserProfile: Codable, Hashable, Sendable {
    var id: UUID
    var handle: String?
    var displayName: String?
    var bio: String?
    var bioZh: String?
    var avatarTint: String?
    var avatarURL: String?
    var createdAt: Date?

    var tint: Color? { avatarTint.flatMap(Color.init(hexString:)) }
    var photoURL: URL? { avatarURL.flatMap(URL.init(string:)) }
    func bio(chinese: Bool) -> String { chinese && !(bioZh ?? "").isEmpty ? (bioZh ?? "") : (bio ?? "") }

    enum CodingKeys: String, CodingKey {
        case id, handle, bio
        case displayName = "display_name"
        case bioZh = "bio_zh"
        case avatarTint = "avatar_tint"
        case avatarURL = "avatar_url"
        case createdAt = "created_at"
    }
}

/// A licensed restaurant or other amenity near a point.
struct NearbyAmenity: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var kind: String
    var nameEn: String
    var nameZh: String
    var addressEn: String
    var addressZh: String
    var latitude: Double
    var longitude: Double
    var distanceM: Int

    enum CodingKeys: String, CodingKey {
        case id, kind, nameEn, nameZh, addressEn, addressZh, latitude, longitude
        case distanceM = "distance_m"
    }

    func name(chinese: Bool) -> String { chinese && !nameZh.isEmpty ? nameZh : nameEn }
    func address(chinese: Bool) -> String { chinese && !addressZh.isEmpty ? addressZh : addressEn }
}

extension Color {
    /// "#1D9BF0" or "1D9BF0".
    init?(hexString: String) {
        let digits = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(hex: value)
    }
}
