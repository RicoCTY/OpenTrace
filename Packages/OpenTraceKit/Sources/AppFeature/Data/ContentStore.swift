import Foundation
import Observation
import Supabase
import WTCore

/// Everything the app shows from the database. Lists load from the on-device cache first, then refresh
/// from Supabase; likes, saves, follows and route edits update the screen at once and roll back if the
/// server refuses them.
@Observable
@MainActor
final class ContentStore {
    enum Phase: Equatable { case idle, loading, loaded, failed }

    private(set) var places: [CatalogPlace] = []
    private(set) var feed: [RemoteRoute] = []
    private(set) var feedPhase = Phase.idle
    private(set) var feedHasMore = true
    private(set) var guides: [GuideProfile] = []
    private(set) var myRoutes: [RemoteRoute] = []
    private(set) var profile: UserProfile?
    private var profileRoutes: [UUID: [RemoteRoute]] = [:]
    /// AI plans saved on this device that the server hasn't confirmed yet.
    private var pending: [UUID: Itinerary] = [:]
    /// AI plans the user removed, so chats don't add them back.
    private var dismissed: Set<UUID> = []
    /// Maps another user's post id to the private copy saved into My routes.
    private var copiedSources: [UUID: UUID] = [:]
    /// Keeps the latest like/save state of a post even after it is unsaved from Saved posts.
    private var detachedRoutes: [UUID: RemoteRoute] = [:]
    var errorMessage: String?

    private let client: SupabaseClient?
    private let cache: LocalCache
    private var userID: UUID?
    /// Follows for people who are not in the guides list, so a post's Follow button can flip.
    private var extraFollows: Set<UUID> = []
    /// Latest like tap for each route, so an older reply cannot undo a newer tap.
    private var likeGeneration: [UUID: Int] = [:]
    private var scope: String { userID?.uuidString ?? "anon" }

    init(services: AppServices) {
        client = services.client
        cache = services.cache
        if let cached = cache.read([CatalogPlace].self, key: "places") {
            places = cached.value
            PlaceCatalog.replace(cached.value)
        }
    }

    // MARK: Session

    /// Shows the signed-in user's cached content straight away, then refreshes everything.
    func activate(userID: UUID?) async {
        self.userID = userID
        feed = cache.read([RemoteRoute].self, key: "feed.\(scope)")?.value ?? []
        guides = cache.read([GuideProfile].self, key: "guides.\(scope)")?.value ?? []
        if let userID {
            myRoutes = cache.read([RemoteRoute].self, key: "myRoutes.\(userID)")?.value ?? []
            profile = cache.read(UserProfile.self, key: "profile.\(userID)")?.value
            dismissed = Set(cache.read([UUID].self, key: "dismissed.\(userID)")?.value ?? [])
            copiedSources = cache.read([UUID: UUID].self, key: "copiedSources.\(userID)")?.value ?? [:]
            applyProfileToDevice()
        }
        await refreshAll()
    }

    func deactivate() {
        if let userID {
            for key in ["myRoutes.\(userID)", "profile.\(userID)", "dismissed.\(userID)", "copiedSources.\(userID)", "feed.\(userID)", "guides.\(userID)"] {
                cache.remove(key)
            }
        }
        userID = nil
        feed = []
        guides = []
        myRoutes = []
        profile = nil
        pending = [:]
        dismissed = []
        copiedSources = [:]
        detachedRoutes = [:]
        extraFollows = []
        likeGeneration = [:]
        profileRoutes = [:]
        feedPhase = .idle
        LocalProfile.clear()
    }

    func refreshAll() async {
        async let places: Void = refreshPlaces()
        async let feed: Void = refreshFeed()
        async let guides: Void = refreshGuides()
        async let mine: Void = refreshMyRoutes()
        async let profile: Void = refreshProfile()
        _ = await (places, feed, guides, mine, profile)
    }

    // MARK: Reads

    func refreshPlaces() async {
        guard let client else { return }
        do {
            let fresh: [CatalogPlace] = try await client.call("get_place_catalog")
            guard !fresh.isEmpty else { return }
            places = fresh
            PlaceCatalog.replace(fresh)
            cache.write(fresh, key: "places")
        } catch {
            Log.error("places refresh failed: \(error.localizedDescription)")
        }
    }

    func refreshFeed() async {
        guard let client else {
            feedPhase = feed.isEmpty ? .failed : .loaded
            return
        }
        if feed.isEmpty { feedPhase = .loading }
        do {
            struct Params: Encodable { let p_before: Date?; let p_limit: Int }
            let fresh: [RemoteRoute] = try await client.call("get_home_feed", Params(p_before: nil, p_limit: 20))
            feed = fresh
            feedHasMore = fresh.count == 20
            feedPhase = .loaded
            cache.write(fresh, key: "feed.\(scope)")
        } catch {
            feedPhase = feed.isEmpty ? .failed : .loaded
            Log.error("feed refresh failed: \(error.localizedDescription)")
        }
    }

    func loadMoreFeed() async {
        guard let client, feedHasMore, feedPhase == .loaded, let oldest = feed.last?.publishedAt else { return }
        do {
            struct Params: Encodable { let p_before: Date?; let p_limit: Int }
            let page: [RemoteRoute] = try await client.call("get_home_feed", Params(p_before: oldest, p_limit: 20))
            let known = Set(feed.map(\.id))
            feed += page.filter { !known.contains($0.id) }
            feedHasMore = page.count == 20
        } catch {
            Log.error("feed page failed: \(error.localizedDescription)")
        }
    }

    func refreshGuides() async {
        guard let client else { return }
        do {
            let fresh: [GuideProfile] = try await client.call("get_guides")
            guides = fresh
            cache.write(fresh, key: "guides.\(scope)")
        } catch {
            Log.error("guides refresh failed: \(error.localizedDescription)")
        }
    }

    func route(id: UUID) -> RemoteRoute? {
        if let route = feed.first(where: { $0.id == id }) { return route }
        if let route = myRoutes.first(where: { $0.id == id }) { return route }
        for routes in profileRoutes.values {
            if let route = routes.first(where: { $0.id == id }) { return route }
        }
        return detachedRoutes[id]
    }

    func routes(byGuide id: UUID) -> [RemoteRoute] {
        profileRoutes[id] ?? feed.filter { $0.author.id == id }
    }

    func refreshRoutes(byGuide id: UUID) async {
        guard let client else { return }
        do {
            struct Params: Encodable { let p_user_id: UUID }
            profileRoutes[id] = try await client.call("get_profile_routes", Params(p_user_id: id))
        } catch {
            Log.error("profile routes failed: \(error.localizedDescription)")
        }
    }

    func refreshMyRoutes() async {
        guard let client, let userID else { return }
        do {
            let fresh: [RemoteRoute] = try await client.call("get_my_routes")
            myRoutes = fresh
            pending = pending.filter { id, _ in !fresh.contains { $0.id == id } }
            cache.write(fresh, key: "myRoutes.\(userID)")
            await uploadPending()
        } catch {
            Log.error("my routes refresh failed: \(error.localizedDescription)")
        }
    }

    /// People who follow this account, and people this account follows.
    /// Pass an id to count another person's follows.
    func followCounts(for id: UUID? = nil) async -> (followers: Int, following: Int) {
        guard let userID = id ?? userID else { return (0, 0) }
        async let followers = countFollows(matching: "following_id", userID: userID)
        async let following = countFollows(matching: "follower_id", userID: userID)
        return await (followers, following)
    }

    /// People who follow `id` (`followers: true`) or people `id` follows (`followers: false`).
    func followProfiles(for id: UUID? = nil, followers: Bool) async -> [UserProfile] {
        guard let client, let target = id ?? userID else { return [] }
        do {
            struct FollowerRow: Decodable { let follower_id: UUID }
            struct FollowingRow: Decodable { let following_id: UUID }
            let ids: [UUID]
            if followers {
                let rows: [FollowerRow] = try await client.from("follows")
                    .select("follower_id")
                    .eq("following_id", value: target)
                    .execute()
                    .value
                ids = rows.map(\.follower_id)
            } else {
                let rows: [FollowingRow] = try await client.from("follows")
                    .select("following_id")
                    .eq("follower_id", value: target)
                    .execute()
                    .value
                ids = rows.map(\.following_id)
            }
            guard !ids.isEmpty else { return [] }
            let profiles: [UserProfile] = try await client.from("profiles")
                .select(Self.profileColumns)
                .in("id", values: ids)
                .execute()
                .value
            if let me = userID {
                let mine: [FollowingRow] = try await client.from("follows")
                    .select("following_id")
                    .eq("follower_id", value: me)
                    .in("following_id", values: ids)
                    .execute()
                    .value
                let followed = Set(mine.map(\.following_id))
                for personID in ids {
                    if followed.contains(personID) {
                        extraFollows.insert(personID)
                    } else {
                        extraFollows.remove(personID)
                    }
                }
            }
            let byID = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })
            return ids.compactMap { byID[$0] }
        } catch {
            Log.error("follow profiles failed: \(error.localizedDescription)")
            return []
        }
    }

    /// Another person's public profile. Their private routes stay out of this.
    func publicProfile(_ id: UUID) async -> UserProfile? {
        guard let client else { return nil }
        do {
            let row: UserProfile = try await client.from("profiles")
                .select(Self.profileColumns)
                .eq("id", value: id)
                .single()
                .execute()
                .value
            return row
        } catch {
            Log.error("public profile failed: \(error.localizedDescription)")
            return nil
        }
    }

    private static let profileColumns = "id, handle, display_name, bio, bio_zh, avatar_tint, avatar_url, created_at"

    private func countFollows(matching column: String, userID: UUID) async -> Int {
        guard let client else { return 0 }
        do {
            let response = try await client.from("follows")
                .select("follower_id", head: true, count: .exact)
                .eq(column, value: userID)
                .execute()
            return response.count ?? 0
        } catch {
            Log.error("follow count failed: \(error.localizedDescription)")
            return 0
        }
    }

    func refreshProfile() async {
        guard let client, let userID else { return }
        do {
            let row: UserProfile = try await client.from("profiles")
                .select(Self.profileColumns)
                .eq("id", value: userID)
                .single()
                .execute()
                .value
            profile = row
            cache.write(row, key: "profile.\(userID)")
            applyProfileToDevice()
        } catch {
            Log.error("profile refresh failed: \(error.localizedDescription)")
        }
    }

    func nearby(_ kind: String, latitude: Double, longitude: Double, radius: Double = 800) async -> [NearbyAmenity] {
        guard let client else { return [] }
        struct Params: Encodable {
            let p_lat: Double, p_lon: Double, p_kind: String, p_radius_m: Double, p_limit: Int
        }
        do {
            return try await client.call("amenities_near", Params(p_lat: latitude, p_lon: longitude, p_kind: kind, p_radius_m: radius, p_limit: 40))
        } catch {
            Log.error("amenities_near failed: \(error.localizedDescription)")
            return []
        }
    }

    // MARK: My routes

    /// Posts by other people that the signed-in user bookmarked.
    var savedPosts: [RemoteRoute] {
        myRoutes.filter { $0.mine == false }
    }

    /// Saved and own routes for My Routes, newest first, including plans still uploading.
    func savedRoutes(chinese: Bool) -> [SavedRoute] {
        let remote = myRoutes.map { $0.saved(chinese: chinese) }
        let local = pending.values
            .filter { plan in !remote.contains { $0.id == plan.id } }
            .map { SavedRoute(id: $0.id, plan: $0, savedAt: $0.createdAt, sharedAt: nil, mine: true) }
        return (remote + local).sorted { $0.savedAt > $1.savedAt }
    }

    func isInMyRoutes(_ id: UUID) -> Bool {
        pending[id] != nil || myRoutes.contains { $0.id == id }
    }

    /// Returns the id of the user's private copy of this post's route, if one exists in My routes.
    func routeCopyID(of route: RemoteRoute, chinese: Bool) -> UUID? {
        if let copyID = copiedSources[route.id],
           pending[copyID] != nil || myRoutes.contains(where: { $0.id == copyID && $0.mine == true }) {
            return copyID
        }
        let stopIDs = route.stops.map(\.id)
        guard !stopIDs.isEmpty else { return nil }
        let titles = Set([route.title, route.titleZh, route.title(chinese: chinese)].filter { !$0.isEmpty })
        if let local = pending.values.first(where: { $0.stops.map(\.id) == stopIDs && titles.contains($0.title) }) {
            return local.id
        }
        return myRoutes.first { item in
            item.mine == true
                && item.stops.map(\.id) == stopIDs
                && (titles.contains(item.title) || titles.contains(item.title(chinese: chinese)))
        }?.id
    }

    /// True when the user already saved a copy of this post's route into My routes.
    func hasRouteCopy(of route: RemoteRoute, chinese: Bool) -> Bool {
        routeCopyID(of: route, chinese: chinese) != nil
    }

    /// Saves a private copy of another person's route into My routes (separate from bookmarking the post).
    @discardableResult
    func saveRouteCopy(from route: RemoteRoute, chinese: Bool) async -> Itinerary? {
        guard userID != nil else {
            errorMessage = AppDataError.signedOut.localizedDescription
            return nil
        }
        guard !route.stops.isEmpty else { return nil }
        var copy = route.plan(chinese: chinese)
        copy.id = UUID()
        copy.createdAt = Date()
        if let userID {
            copiedSources[route.id] = copy.id
            cache.write(copiedSources, key: "copiedSources.\(userID)")
        }
        await saveOwn(copy)
        return copy
    }

    /// Removes the user's saved copy of another person's route from My routes.
    func removeRouteCopy(of route: RemoteRoute, chinese: Bool) async {
        guard let copyID = routeCopyID(of: route, chinese: chinese) else { return }
        await delete(copyID)
    }

    /// Plans that appear in a chat are kept in My Routes, unless the user removed them.
    func remember(_ plan: Itinerary) {
        guard userID != nil, !dismissed.contains(plan.id), !isInMyRoutes(plan.id) else { return }
        pending[plan.id] = plan
        Task { await saveOwn(plan) }
    }

    /// Saves a public route to My Routes, or stores one of the user's own plans.
    func save(_ plan: Itinerary) async {
        if let route = feedRoute(plan.id), route.ownerID != userID {
            if !route.saved { await toggleSave(route.id) }
        } else {
            undismiss(plan.id)
            await saveOwn(plan)
        }
    }

    /// Stores an edited route; someone else's route becomes the user's own copy.
    @discardableResult
    func saveEdited(_ plan: Itinerary) async -> Itinerary {
        var copy = plan
        if let route = feedRoute(plan.id) ?? myRoutes.first(where: { $0.id == plan.id }), route.ownerID != userID {
            copy.id = UUID()
        }
        await saveOwn(copy)
        return copy
    }

    private func saveOwn(_ plan: Itinerary) async {
        guard let client, let userID else {
            errorMessage = AppDataError.signedOut.localizedDescription
            return
        }
        pending[plan.id] = plan
        struct BilingualParams: Encodable {
            let p_id: UUID
            let p_title: String
            let p_description: String
            let p_stops: [ItineraryStop]
            let p_legs: [ItineraryLeg]
            let p_distance_m: Int
            let p_duration_min: Int
            let p_tags: [String]
            let p_title_zh: String
            let p_description_zh: String
        }
        struct LegacyParams: Encodable {
            let p_id: UUID
            let p_title: String
            let p_description: String
            let p_stops: [ItineraryStop]
            let p_legs: [ItineraryLeg]
            let p_distance_m: Int
            let p_duration_min: Int
            let p_tags: [String]
        }
        let titleEn = String(plan.title.prefix(120))
        let titleZh = String((plan.titleZh ?? "").prefix(120))
        let descriptionEn = plan.summary
        let descriptionZh = plan.summaryZh ?? ""
        let stops = Array(plan.stops.prefix(20))
        let distanceM = plan.legs.reduce(0) { $0 + $1.distanceMeters }
        do {
            let saved: RemoteRoute
            do {
                saved = try await client.call("upsert_my_route", BilingualParams(
                    p_id: plan.id,
                    p_title: titleEn,
                    p_description: descriptionEn,
                    p_stops: stops,
                    p_legs: plan.legs,
                    p_distance_m: distanceM,
                    p_duration_min: plan.durationMin,
                    p_tags: [],
                    p_title_zh: titleZh,
                    p_description_zh: descriptionZh
                ))
            } catch {
                guard Self.isMissingBilingualSignature(error) else { throw error }
                saved = try await client.call("upsert_my_route", LegacyParams(
                    p_id: plan.id,
                    p_title: titleEn,
                    p_description: descriptionEn,
                    p_stops: stops,
                    p_legs: plan.legs,
                    p_distance_m: distanceM,
                    p_duration_min: plan.durationMin,
                    p_tags: []
                ))
            }
            pending[plan.id] = nil
            myRoutes.removeAll { $0.id == saved.id }
            myRoutes.insert(saved, at: 0)
            cache.write(myRoutes, key: "myRoutes.\(userID)")
        } catch {
            Log.error("route upload failed, will retry: \(error)")
        }
    }

    private func uploadPending() async {
        for plan in pending.values { await saveOwn(plan) }
    }

    func delete(_ id: UUID) async {
        guard let client, let userID else { return }
        let before = myRoutes
        let beforeFeed = feed
        let wasOwn = myRoutes.contains { $0.id == id && $0.mine == true }
        myRoutes.removeAll { $0.id == id }
        if wasOwn {
            feed.removeAll { $0.id == id }
        }
        pending[id] = nil
        let staleCopies = copiedSources.filter { $0.value == id }.map(\.key)
        if !staleCopies.isEmpty {
            for key in staleCopies { copiedSources.removeValue(forKey: key) }
            cache.write(copiedSources, key: "copiedSources.\(userID)")
        }
        dismissed.insert(id)
        cache.write(Array(dismissed), key: "dismissed.\(userID)")
        if let index = feed.firstIndex(where: { $0.id == id }), feed[index].saved {
            feed[index].saved = false
            feed[index].saveCount = max(0, feed[index].saveCount - 1)
        }
        do {
            struct Params: Encodable { let p_id: UUID }
            try await client.perform("delete_my_route", Params(p_id: id))
            cache.write(myRoutes, key: "myRoutes.\(userID)")
            if wasOwn { cache.write(feed, key: "feed.\(scope)") }
        } catch {
            myRoutes = before
            feed = beforeFeed
            errorMessage = AuthMessage(error).english
        }
    }

    enum UploadOutcome: Equatable, Sendable {
        case live
        case review
        case failed(String)
    }

    /// Posts one of the user's routes to the community through `publish_route`, with the post text
    /// the user wrote or approved. Clean text is approved and shows on everyone's Home; flagged text
    /// waits for a moderator.
    func upload(_ plan: Itinerary, tags: [String] = [], chinese: Bool) async -> UploadOutcome {
        guard let client, let userID else {
            return .failed(AppDataError.signedOut.localizedDescription)
        }
        struct BilingualParams: Encodable {
            let p_id: UUID
            let p_title: String
            let p_description: String
            let p_stops: [ItineraryStop]
            let p_legs: [ItineraryLeg]
            let p_distance_m: Int
            let p_duration_min: Int
            let p_tags: [String]
            let p_title_zh: String
            let p_description_zh: String
        }
        struct LegacyParams: Encodable {
            let p_id: UUID
            let p_title: String
            let p_description: String
            let p_stops: [ItineraryStop]
            let p_legs: [ItineraryLeg]
            let p_distance_m: Int
            let p_duration_min: Int
            let p_tags: [String]
        }
        struct Reply: Decodable {
            let moderation_status: String
            let route: RemoteRoute
        }
        let titleEn = String(plan.title.prefix(120))
        let titleZh = String((plan.titleZh ?? "").prefix(120))
        let descriptionEn = plan.summary
        let descriptionZh = plan.summaryZh ?? ""
        let stops = Array(plan.stops.prefix(20))
        let distanceM = plan.legs.reduce(0) { $0 + $1.distanceMeters }
        do {
            let reply: Reply
            do {
                reply = try await client.call("publish_route", BilingualParams(
                    p_id: plan.id,
                    p_title: titleEn,
                    p_description: descriptionEn,
                    p_stops: stops,
                    p_legs: plan.legs,
                    p_distance_m: distanceM,
                    p_duration_min: plan.durationMin,
                    p_tags: tags,
                    p_title_zh: titleZh,
                    p_description_zh: descriptionZh
                ))
            } catch {
                guard Self.isMissingBilingualSignature(error) else { throw error }
                reply = try await client.call("publish_route", LegacyParams(
                    p_id: plan.id,
                    p_title: String(plan.localizedTitle(chinese: chinese).prefix(120)),
                    p_description: plan.localizedSummary(chinese: chinese),
                    p_stops: stops,
                    p_legs: plan.legs,
                    p_distance_m: distanceM,
                    p_duration_min: plan.durationMin,
                    p_tags: tags
                ))
            }
            pending[plan.id] = nil
            undismiss(plan.id)
            myRoutes.removeAll { $0.id == reply.route.id }
            myRoutes.insert(reply.route, at: 0)
            cache.write(myRoutes, key: "myRoutes.\(userID)")
            await refreshFeed()
            return reply.moderation_status == "approved" ? .live : .review
        } catch {
            Log.error("route upload to community failed: \(error.localizedDescription)")
            let text = String(describing: error)
            let code = ["rate_limited", "duplicate_route", "not_your_route", "invalid_title", "invalid_stops"].first { text.contains($0) }
            return .failed(Self.uploadMessage(code, chinese: chinese))
        }
    }

    private static func isMissingBilingualSignature(_ error: Error) -> Bool {
        let text = String(describing: error)
        return text.contains("PGRST202") || text.contains("p_title_zh") || text.contains("schema cache")
    }

    private static func uploadMessage(_ code: String?, chinese: Bool) -> String {
        switch code {
        case "content_rejected":
            chinese ? zh("路線文字未符合社群守則，請修改標題或描述後再試。") : "The route text doesn't meet the community guidelines. Edit the title or description and try again."
        case "rate_limited":
            chinese ? zh("今天上傳次數已達上限，明天再試。") : "You've reached today's upload limit. Try again tomorrow."
        case "duplicate_route":
            chinese ? zh("你已上傳過相同站點的路線。") : "You've already uploaded a route with the same stops."
        case "invalid_title":
            chinese ? zh("請先為貼文加上標題。") : "Give the post a title first."
        case "not_your_route":
            chinese ? zh("你只可以上傳自己的路線。") : "You can only upload your own routes."
        default:
            chinese ? zh("暫時未能上傳，請稍後再試。") : "Couldn't upload just now. Try again in a moment."
        }
    }

    func setShared(_ id: UUID, _ shared: Bool) async {
        guard let client, userID != nil, let index = myRoutes.firstIndex(where: { $0.id == id }) else { return }
        let before = myRoutes[index]
        myRoutes[index].visibility = shared ? "public" : "private"
        myRoutes[index].status = shared ? "published" : "draft"
        myRoutes[index].publishedAt = shared ? (before.publishedAt ?? Date()) : before.publishedAt
        do {
            struct Params: Encodable { let p_id: UUID; let p_shared: Bool }
            try await client.perform("set_route_shared", Params(p_id: id, p_shared: shared))
        } catch {
            if let current = myRoutes.firstIndex(where: { $0.id == id }) { myRoutes[current] = before }
            errorMessage = AuthMessage(error).english
        }
    }

    func clearMyRoutes() async {
        for route in myRoutes { await delete(route.id) }
    }

    private func undismiss(_ id: UUID) {
        guard let userID, dismissed.remove(id) != nil else { return }
        cache.write(Array(dismissed), key: "dismissed.\(userID)")
    }

    // MARK: Likes, saves, follows

    func feedRoute(_ id: UUID) -> RemoteRoute? {
        feed.first { $0.id == id } ?? profileRoutes.values.lazy.flatMap { $0 }.first { $0.id == id }
    }

    func toggleLike(_ id: UUID) async {
        guard let client, userID != nil else {
            errorMessage = AppDataError.signedOut.localizedDescription
            return
        }
        let generation = (likeGeneration[id] ?? 0) + 1
        likeGeneration[id] = generation
        updateRoute(id) { route in
            route.liked.toggle()
            route.likeCount = max(0, route.likeCount + (route.liked ? 1 : -1))
        }
        do {
            struct Params: Encodable { let p_route_id: UUID }
            let liked: Bool = try await client.call("toggle_like", Params(p_route_id: id))
            guard likeGeneration[id] == generation else { return }
            updateRoute(id) { route in
                if route.liked != liked {
                    route.liked = liked
                    route.likeCount = max(0, route.likeCount + (liked ? 1 : -1))
                }
            }
        } catch {
            guard likeGeneration[id] == generation else { return }
            updateRoute(id) { route in
                route.liked.toggle()
                route.likeCount = max(0, route.likeCount + (route.liked ? 1 : -1))
            }
        }
    }

    func toggleSave(_ id: UUID) async {
        guard let client, let userID else {
            errorMessage = AppDataError.signedOut.localizedDescription
            return
        }
        let snapshot = route(id: id)
        let wasSaved = snapshot?.saved ?? false
        let willSave = !wasSaved
        updateRoute(id) { route in
            route.saved = willSave
            route.saveCount = max(0, route.saveCount + (willSave ? 1 : -1))
        }
        applySavedPost(id: id, saved: willSave, source: snapshot, userID: userID)
        do {
            struct Params: Encodable { let p_route_id: UUID }
            let saved: Bool = try await client.call("toggle_save", Params(p_route_id: id))
            if saved != willSave {
                updateRoute(id) { route in
                    route.saved = saved
                    route.saveCount = max(0, route.saveCount + (saved ? 1 : -1))
                }
                applySavedPost(id: id, saved: saved, source: snapshot, userID: userID)
            }
            cache.write(myRoutes, key: "myRoutes.\(userID)")
        } catch {
            updateRoute(id) { route in
                route.saved = wasSaved
                route.saveCount = max(0, route.saveCount + (wasSaved ? 1 : -1))
            }
            applySavedPost(id: id, saved: wasSaved, source: snapshot, userID: userID)
        }
    }

    private func applySavedPost(id: UUID, saved: Bool, source: RemoteRoute?, userID: UUID) {
        if saved {
            guard let source, source.ownerID != userID else { return }
            var entry = source
            entry.saved = true
            entry.saveCount = max(1, source.saved ? source.saveCount : source.saveCount + 1)
            entry.mine = false
            entry.savedAt = Date()
            detachedRoutes[id] = entry
            myRoutes.removeAll { $0.id == id && $0.mine != true }
            myRoutes.insert(entry, at: 0)
        } else {
            if var entry = source {
                let wasSaved = entry.saved
                entry.saved = false
                entry.saveCount = max(0, wasSaved ? entry.saveCount - 1 : entry.saveCount)
                detachedRoutes[id] = entry
            }
            myRoutes.removeAll { $0.id == id && $0.mine != true }
        }
    }

    func isFollowing(_ id: UUID) -> Bool {
        if let guide = guides.first(where: { $0.id == id }) { return guide.following }
        return extraFollows.contains(id)
    }

    func toggleFollow(_ guideID: UUID) async {
        guard let client, userID != nil else {
            if userID == nil { errorMessage = AppDataError.signedOut.localizedDescription }
            return
        }
        guard let index = guides.firstIndex(where: { $0.id == guideID }) else {
            await toggleExtraFollow(guideID)
            return
        }
        guides[index].following.toggle()
        guides[index].followerCount += guides[index].following ? 1 : -1
        do {
            struct Params: Encodable { let p_user_id: UUID }
            let following: Bool = try await client.call("toggle_follow", Params(p_user_id: guideID))
            if let current = guides.firstIndex(where: { $0.id == guideID }), guides[current].following != following {
                guides[current].following = following
            }
            cache.write(guides, key: "guides.\(scope)")
        } catch {
            if let current = guides.firstIndex(where: { $0.id == guideID }) {
                guides[current].following.toggle()
                guides[current].followerCount += guides[current].following ? 1 : -1
            }
        }
    }

    private func toggleExtraFollow(_ guideID: UUID) async {
        guard let client else { return }
        let wasFollowing = extraFollows.contains(guideID)
        if wasFollowing { extraFollows.remove(guideID) } else { extraFollows.insert(guideID) }
        do {
            struct Params: Encodable { let p_user_id: UUID }
            let following: Bool = try await client.call("toggle_follow", Params(p_user_id: guideID))
            if following { extraFollows.insert(guideID) } else { extraFollows.remove(guideID) }
        } catch {
            if wasFollowing { extraFollows.insert(guideID) } else { extraFollows.remove(guideID) }
        }
    }

    private func updateRoute(_ id: UUID, _ change: (inout RemoteRoute) -> Void) {
        if let index = feed.firstIndex(where: { $0.id == id }) { change(&feed[index]) }
        for (owner, routes) in profileRoutes {
            if let index = routes.firstIndex(where: { $0.id == id }) { change(&profileRoutes[owner]![index]) }
        }
        if let index = myRoutes.firstIndex(where: { $0.id == id }) {
            var route = myRoutes[index]
            change(&route)
            route.mine = myRoutes[index].mine
            route.savedAt = myRoutes[index].savedAt
            myRoutes[index] = route
        }
        if var detached = detachedRoutes[id] {
            change(&detached)
            detachedRoutes[id] = detached
        }
        cache.write(feed, key: "feed.\(scope)")
    }

    // MARK: Profile

    /// Stores the profile photo in the public avatars bucket and returns its address.
    func uploadAvatar(_ data: Data) async throws -> String {
        guard let client, let userID else { throw AppDataError.signedOut }
        let path = "\(userID.uuidString.lowercased())/avatar.jpg"
        try await client.storage.from("avatars").upload(
            path,
            data: data,
            options: FileOptions(contentType: "image/jpeg", upsert: true)
        )
        return try client.storage.from("avatars")
            .getPublicURL(path: path, cacheNonce: String(Int(Date().timeIntervalSince1970)))
            .absoluteString
    }

    func updateProfile(name: String, handle: String, bio: String, tint: String, avatarURL: String? = nil) async throws {
        guard let client, let userID else { throw AppDataError.signedOut }
        struct Changes: Encodable {
            let id: UUID
            let display_name: String
            let handle: String?
            let bio: String?
            let bio_zh: String?
            let avatar_tint: String?
            let avatar_url: String?
            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(id, forKey: .id)
                try container.encode(display_name, forKey: .display_name)
                if let handle { try container.encode(handle, forKey: .handle) } else { try container.encodeNil(forKey: .handle) }
                if let bio { try container.encode(bio, forKey: .bio) } else { try container.encodeNil(forKey: .bio) }
                try container.encodeNil(forKey: .bio_zh)
                if let avatar_tint { try container.encode(avatar_tint, forKey: .avatar_tint) } else { try container.encodeNil(forKey: .avatar_tint) }
                if let avatar_url { try container.encode(avatar_url, forKey: .avatar_url) }
            }
            enum CodingKeys: String, CodingKey {
                case id, display_name, handle, bio, bio_zh, avatar_tint, avatar_url
            }
        }
        let cleanHandle = handle.trimmingCharacters(in: .whitespaces).lowercased()
        let cleanTint = tint.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        let changes = Changes(
            id: userID,
            display_name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            handle: cleanHandle.isEmpty ? nil : cleanHandle,
            bio: cleanBio.isEmpty ? nil : String(cleanBio.prefix(280)),
            bio_zh: nil,
            avatar_tint: cleanTint.isEmpty ? nil : cleanTint,
            avatar_url: avatarURL
        )
        let row: UserProfile = try await client.from("profiles")
            .upsert(changes, onConflict: "id")
            .select(Self.profileColumns)
            .single()
            .execute()
            .value
        profile = row
        cache.write(row, key: "profile.\(userID)")
        applyProfileToDevice()
    }

    /// Screens read the name, handle and bio from AppStorage; keep those in step with the database.
    private func applyProfileToDevice() {
        guard let profile else { return }
        let defaults = UserDefaults.standard
        let previousURL = defaults.string(forKey: LocalProfile.avatarURLKey)
        defaults.set(profile.displayName ?? "", forKey: LocalProfile.nameKey)
        defaults.set(profile.handle ?? "", forKey: LocalProfile.handleKey)
        defaults.set(profile.bio ?? "", forKey: LocalProfile.bioKey)
        if let created = profile.createdAt {
            defaults.set(created.timeIntervalSince1970, forKey: LocalProfile.joinedKey)
        }
        if let tint = profile.avatarTint, !tint.isEmpty {
            defaults.set(tint, forKey: LocalProfile.avatarTintKey)
        } else {
            defaults.removeObject(forKey: LocalProfile.avatarTintKey)
        }
        if let url = profile.avatarURL, !url.isEmpty {
            if let previousURL, previousURL != url {
                LocalAvatar.remove()
            }
            defaults.set(url, forKey: LocalProfile.avatarURLKey)
        } else {
            if previousURL != nil { LocalAvatar.remove() }
            defaults.removeObject(forKey: LocalProfile.avatarURLKey)
        }
    }
}
