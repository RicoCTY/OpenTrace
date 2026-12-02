import MapKit
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// A photo shown in the app together with the place it belongs to, for the credits page.
public struct PhotoCredit: Codable, Sendable, Hashable, Identifiable {
    public var place: String
    public var photo: PhotoRef
    public var id: String { photo.small.absoluteString }

    public init(place: String, photo: PhotoRef) {
        self.place = place
        self.photo = photo
    }
}

/// A real photo of a place. Uses the known photo when given, otherwise the place's Wikidata main image,
/// then Apple's Look Around street view, then a freely licensed Commons photo taken nearby.
/// Shows a skeleton while loading.
/// `exact` shows only the known photo. A post cover from the server uses this so a failed download
/// is not replaced with a different picture.
public struct PlacePhoto: View {
    let key: String
    let name: String
    let latitude: Double
    let longitude: Double
    var known: PhotoRef?
    var large: Bool
    var exact: Bool

    @State private var photo: PlacePhotoStore.Photo?
    @State private var finished = false

    private var sourceID: String {
        "\(key)|\(large)|\(exact)|\(known?.small.absoluteString ?? "")"
    }

    public init(key: String, name: String, latitude: Double, longitude: Double, known: PhotoRef? = nil, large: Bool = false, exact: Bool = false) {
        self.key = key
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.known = known
        self.large = large
        self.exact = exact
        let cached = PlacePhotoStore.shared.cached(key, large: large, known: exact ? known : nil)
        _photo = State(initialValue: cached)
        _finished = State(initialValue: cached != nil)
    }

    /// Credits for every photo this device has shown for places that are not in the catalog (event venues).
    @MainActor
    public static func venueCredits() -> [PhotoCredit] {
        PlacePhotoStore.shared.credits()
    }

    /// Starts loading photos before their views appear, so scrolling shows them straight away.
    @MainActor
    public static func prefetch(_ places: [(key: String, name: String, latitude: Double, longitude: Double, known: PhotoRef?)]) {
        for place in places {
            Task {
                _ = await PlacePhotoStore.shared.photo(
                    key: place.key,
                    name: place.name,
                    coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                    known: place.known,
                    large: false
                )
            }
        }
    }

    public var body: some View {
        ZStack {
            if let image = photo?.image {
                Color.clear
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .allowsHitTesting(false)
                    }
                    .transition(.opacity)
            } else if finished {
                Theme.fill.overlay {
                    Image(systemName: "photo")
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.textSecondary.opacity(0.5))
                }
            } else {
                Skeleton(cornerRadius: 0)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .accessibilityHidden(true)
        .task(id: sourceID) {
            let loaded = await PlacePhotoStore.shared.photo(
                key: key,
                name: name,
                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                known: known,
                large: large,
                exact: exact
            )
            guard !Task.isCancelled else { return }
            if loaded == nil, photo == nil {
                finished = true
                return
            }
            if let loaded, photo?.image === loaded.image || (loaded.ref != nil && photo?.ref == loaded.ref) {
                finished = true
                return
            }
            withAnimation(.easeOut(duration: 0.2)) {
                photo = loaded
                finished = true
            }
        }
    }
}

private struct CommonsResult: Decodable {
    struct Query: Decodable { var pages: [Page]? }
    struct Page: Decodable {
        struct Info: Decodable {
            struct Field: Decodable { var value: String }
            var thumburl: String?
            var url: String?
            var descriptionurl: String?
            var mime: String?
            var extmetadata: [String: Field]?
        }
        struct Point: Decodable { var dist: Double? }
        var title: String
        var imageinfo: [Info]?
        var coordinates: [Point]?
    }
    var query: Query?
}

private struct WikidataSearch: Decodable {
    struct Hit: Decodable { var id: String }
    var search: [Hit]
}

private struct WikidataEntities: Decodable {
    struct Entity: Decodable {
        struct Label: Decodable { var value: String }
        struct Claim: Decodable {
            struct Snak: Decodable {
                struct DataValue: Decodable {
                    struct Point: Decodable { var latitude: Double; var longitude: Double }
                    enum Value: Decodable {
                        case text(String), point(Point), other
                        init(from decoder: Decoder) throws {
                            let container = try decoder.singleValueContainer()
                            if let text = try? container.decode(String.self) { self = .text(text) }
                            else if let point = try? container.decode(Point.self) { self = .point(point) }
                            else { self = .other }
                        }
                        var text: String? { if case .text(let value) = self { value } else { nil } }
                        var point: Point? { if case .point(let value) = self { value } else { nil } }
                    }
                    var value: Value
                }
                var datavalue: DataValue?
            }
            var mainsnak: Snak
        }
        var labels: [String: Label]?
        var claims: [String: [Claim]]?
    }
    var entities: [String: Entity]
}

/// Limits how many Wikimedia API lookups run at once; image downloads themselves are not limited.
/// Also pauses lookups briefly after a transport failure so unreachable networks do not spam sockets.
private actor LookupGate {
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var blockedUntil: Date?
    private let limit: Int

    init(limit: Int) { self.limit = limit }

    func isBlocked() -> Bool {
        guard let blockedUntil else { return false }
        if Date() < blockedUntil { return true }
        self.blockedUntil = nil
        return false
    }

    func noteTransportFailure() {
        blockedUntil = Date().addingTimeInterval(60)
    }

    func enter() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func leave() {
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }
}

private enum LookupOutcome<T: Sendable>: Sendable {
    case value(T)
    case empty
    case unreachable
}

@MainActor
final class PlacePhotoStore {
    struct Photo {
        var image: UIImage
        var ref: PhotoRef?
    }

    static let shared = PlacePhotoStore()

    nonisolated private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 150 << 20)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.httpMaximumConnectionsPerHost = 6
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 15
        configuration.httpAdditionalHeaders = ["User-Agent": "OpenTrace/1.0 (iOS; Hong Kong walking routes)"]
        return URLSession(configuration: configuration)
    }()
    nonisolated private static let gate = LookupGate(limit: 2)
    private static let refsKey = "opentrace.photoRefs.v3"
    private static let missesKey = "opentrace.photoMisses.v2"

    private var photos: [String: Photo] = [:]
    private var inFlight: [String: Task<Photo?, Never>] = [:]
    private var refs: [String: PhotoCredit]
    /// Venues with no matching Wikidata photo, so the lookup isn't repeated every launch.
    private var misses: [String: Date]

    private init() {
        let data = UserDefaults.standard.data(forKey: Self.refsKey)
        refs = data.flatMap { try? JSONDecoder().decode([String: PhotoCredit].self, from: $0) } ?? [:]
        misses = (UserDefaults.standard.dictionary(forKey: Self.missesKey) as? [String: Date] ?? [:])
            .filter { $0.value.timeIntervalSinceNow > -7 * 86_400 }
    }

    func cached(_ key: String, large: Bool, known: PhotoRef? = nil) -> Photo? {
        photos[cacheKey(key, large, known)]
    }

    private func cacheKey(_ key: String, _ large: Bool, _ known: PhotoRef? = nil) -> String {
        var slot = large ? key + "#large" : key
        if let known { slot += "\n" + known.small.absoluteString }
        return slot
    }

    func photo(key: String, name: String, coordinate: CLLocationCoordinate2D, known: PhotoRef?, large: Bool, exact: Bool = false) async -> Photo? {
        let slot = cacheKey(key, large, exact ? known : nil)
        if let photo = photos[slot] { return photo }
        if let task = inFlight[slot] { return await task.value }
        let task = Task { () -> Photo? in
            if exact {
                guard let known, let image = await Self.image(known, large: large) else { return nil }
                return Photo(image: image, ref: known)
            }
            var ref = known ?? self.refs[key]?.photo
            let missed = self.misses[key] != nil
            if ref == nil, !missed {
                switch await Self.wikidata(name: name, latitude: coordinate.latitude, longitude: coordinate.longitude) {
                case .value(let found):
                    ref = found
                    self.remember(found, for: key, place: name)
                case .empty:
                    self.rememberMiss(key)
                case .unreachable:
                    break
                }
            }
            if let ref, let image = await Self.image(ref, large: large) {
                return Photo(image: image, ref: ref)
            }
            if let street = await Self.lookAround(coordinate) {
                return Photo(image: street, ref: nil)
            }
            let nearby = await Self.commonsNearby(name: name, latitude: coordinate.latitude, longitude: coordinate.longitude)
            if let fallback = nearby.match ?? nearby.nearest, let image = await Self.image(fallback, large: large) {
                self.remember(fallback, for: key, place: name)
                return Photo(image: image, ref: fallback)
            }
            return nil
        }
        inFlight[slot] = task
        let photo = await task.value
        inFlight[slot] = nil
        if let photo { photos[slot] = photo }
        return photo
    }

    private func rememberMiss(_ key: String) {
        misses[key] = Date()
        UserDefaults.standard.set(misses, forKey: Self.missesKey)
    }

    func credits() -> [PhotoCredit] {
        Array(Set(refs.values)).sorted { $0.place < $1.place }
    }

    private func remember(_ ref: PhotoRef, for key: String, place: String) {
        refs[key] = PhotoCredit(place: place, photo: ref)
        if let data = try? JSONEncoder().encode(refs) {
            UserDefaults.standard.set(data, forKey: Self.refsKey)
        }
    }

    nonisolated private static func image(_ ref: PhotoRef, large: Bool) async -> UIImage? {
        if large, let image = await download(ref.large) { return image }
        return await download(ref.small)
    }

    nonisolated private static func download(_ url: URL) async -> UIImage? {
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = UIImage(data: data) else { return nil }
        return await image.byPreparingForDisplay() ?? image
    }

    // MARK: Wikimedia Commons

    nonisolated private static func request<T: Decodable & Sendable>(_ host: String, _ items: [String: String], as type: T.Type) async -> LookupOutcome<T> {
        guard !Task.isCancelled else { return .unreachable }
        if await gate.isBlocked() { return .unreachable }
        var components = URLComponents(string: "https://\(host)/w/api.php")!
        components.queryItems = (items.merging(["format": "json", "formatversion": "2"]) { a, _ in a })
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { return .empty }
        await gate.enter()
        var outcome: LookupOutcome<T> = .empty
        let blocked = await gate.isBlocked()
        if Task.isCancelled || blocked {
            outcome = .unreachable
        } else {
            for attempt in 0..<3 {
                do {
                    let (body, response) = try await session.data(from: url)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if status == 200 {
                        if let decoded = try? JSONDecoder().decode(T.self, from: body) {
                            outcome = .value(decoded)
                        } else {
                            outcome = .empty
                        }
                        break
                    }
                    if status == 429, attempt < 2 {
                        try? await Task.sleep(for: .seconds(Double(attempt + 1)))
                        continue
                    }
                    outcome = .empty
                    break
                } catch is CancellationError {
                    outcome = .unreachable
                    break
                } catch let error as URLError where error.code == .cancelled {
                    outcome = .unreachable
                    break
                } catch {
                    await gate.noteTransportFailure()
                    outcome = .unreachable
                    break
                }
            }
        }
        await gate.leave()
        return outcome
    }

    nonisolated private static func wikidata(name: String, latitude: Double, longitude: Double) async -> LookupOutcome<PhotoRef> {
        let searchOutcome = await request("www.wikidata.org", [
            "action": "wbsearchentities", "search": name, "language": "en", "type": "item", "limit": "7",
        ], as: WikidataSearch.self)
        let search: WikidataSearch
        switch searchOutcome {
        case .value(let value): search = value
        case .empty: return .empty
        case .unreachable: return .unreachable
        }
        guard !search.search.isEmpty else { return .empty }
        let ids = search.search.map(\.id)
        let entitiesOutcome = await request("www.wikidata.org", [
            "action": "wbgetentities", "ids": ids.joined(separator: "|"), "props": "claims|labels", "languages": "en",
        ], as: WikidataEntities.self)
        let entities: WikidataEntities
        switch entitiesOutcome {
        case .value(let value): entities = value
        case .empty: return .empty
        case .unreachable: return .unreachable
        }
        let wanted = keywords(name)
        for id in ids {
            guard let entity = entities.entities[id],
                  let file = entity.claims?["P18"]?.first?.mainsnak.datavalue?.value.text,
                  let point = entity.claims?["P625"]?.first?.mainsnak.datavalue?.value.point,
                  GeoMath.distanceMeters(fromLat: latitude, fromLon: longitude, toLat: point.latitude, toLon: point.longitude) < 3_000 else { continue }
            let label = entity.labels?["en"]?.value ?? ""
            if !wanted.isEmpty, Double(wanted.intersection(keywords(label)).count) / Double(wanted.count) < 0.75 { continue }
            switch await request("commons.wikimedia.org", [
                "action": "query", "titles": "File:\(file)", "prop": "imageinfo", "iiprop": "url|mime|extmetadata",
                "iiurlwidth": "500", "iiextmetadatafilter": "Artist|LicenseShortName|NonFree",
            ], as: CommonsResult.self) {
            case .value(let result):
                if let found = result.query?.pages?.compactMap({ ref(from: $0.imageinfo?.first) }).first {
                    return .value(found)
                }
                return .empty
            case .empty:
                return .empty
            case .unreachable:
                return .unreachable
            }
        }
        return .empty
    }

    nonisolated private static func commonsNearby(name: String, latitude: Double, longitude: Double) async -> (match: PhotoRef?, nearest: PhotoRef?) {
        guard case .value(let result) = await request("commons.wikimedia.org", [
            "action": "query", "generator": "geosearch", "ggscoord": "\(latitude)|\(longitude)", "ggsradius": "500",
            "ggslimit": "20", "ggsnamespace": "6", "prop": "imageinfo|coordinates",
            "codistancefrompoint": "\(latitude)|\(longitude)", "iiprop": "url|mime|extmetadata", "iiurlwidth": "500",
            "iiextmetadatafilter": "Artist|LicenseShortName|NonFree",
        ], as: CommonsResult.self), let pages = result.query?.pages else { return (nil, nil) }
        let wanted = keywords(name)
        let candidates = pages.compactMap { page -> (PhotoRef, Int, Double)? in
            guard let ref = ref(from: page.imageinfo?.first) else { return nil }
            return (ref, wanted.intersection(keywords(page.title)).count, page.coordinates?.first?.dist ?? 9_999)
        }
        let named = candidates.filter { $0.1 > 0 }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }.first?.0
        let nearest = candidates.min { $0.2 < $1.2 }?.0
        return (named, named == nil ? nearest : nil)
    }

    /// Keeps only freely licensed JPEG photos.
    nonisolated private static func ref(from info: CommonsResult.Page.Info?) -> PhotoRef? {
        guard let info, info.mime == "image/jpeg", let meta = info.extmetadata, meta["NonFree"] == nil,
              let thumb = info.thumburl.flatMap(URL.init(string:)) else { return nil }
        let license = plain(meta["LicenseShortName"]?.value ?? "")
        guard isFree(license) else { return nil }
        let author = plain(meta["Artist"]?.value ?? "")
        let large = URL(string: thumb.absoluteString.replacingOccurrences(of: "/500px-", with: "/960px-")) ?? thumb
        return PhotoRef(small: thumb, large: large, author: author.isEmpty ? "Wikimedia Commons" : author, license: license,
                        page: info.descriptionurl.flatMap(URL.init(string:)))
    }

    nonisolated private static func isFree(_ license: String) -> Bool {
        let lower = license.lowercased()
        return lower.hasPrefix("cc by") || lower.hasPrefix("cc-by") || lower.hasPrefix("cc0") || lower.hasPrefix("public domain")
    }

    nonisolated private static func keywords(_ text: String) -> Set<String> {
        let ignored: Set<String> = ["hong", "kong", "the", "of", "and", "a", "an", "in", "at", "file", "jpg", "jpeg"]
        let words = text.lowercased().components(separatedBy: CharacterSet.letters.inverted)
        return Set(words.filter { $0.count > 1 && !ignored.contains($0) }.map { $0.count > 3 && $0.hasSuffix("s") ? String($0.dropLast()) : $0 })
    }

    nonisolated private static func plain(_ html: String) -> String {
        let stripped = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.count > 40 ? String(stripped.prefix(40)) + "…" : stripped
    }

    // MARK: Look Around

    private static func lookAround(_ coordinate: CLLocationCoordinate2D) async -> UIImage? {
        guard let scene = try? await MKLookAroundSceneRequest(coordinate: coordinate).scene else { return nil }
        let options = MKLookAroundSnapshotter.Options()
        options.size = CGSize(width: 600, height: 400)
        return try? await MKLookAroundSnapshotter(scene: scene, options: options).snapshot.image
    }
}
