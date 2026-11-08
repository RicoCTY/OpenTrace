import MapKit
import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// A real photo of a place: its Wikimedia Commons picture (credited to the author and licence),
/// otherwise Apple's Look Around street view. Never an aerial or satellite view.
public struct PlacePhoto: View {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
    let symbol: String
    var showsCredit: Bool

    @Environment(\.locale) private var locale
    @State private var photo: PlacePhotoStore.Photo?

    public init(id: String, name: String, latitude: Double, longitude: Double, symbol: String, showsCredit: Bool = true) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.symbol = symbol
        self.showsCredit = showsCredit
        _photo = State(initialValue: PlacePhotoStore.shared.cached(id))
    }

    public var body: some View {
        Theme.fill
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(Theme.textSecondary.opacity(0.4))
            }
            .overlay {
                if let image = photo?.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if showsCredit, let credit = photo?.credit {
                    Text(credit.line(chinese: locale.language.languageCode == .chinese))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .padding(5)
                }
            }
            .accessibilityHidden(true)
            .task(id: id) {
                guard photo == nil else { return }
                let loaded = await PlacePhotoStore.shared.photo(
                    id: id,
                    name: name,
                    coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                )
                withAnimation(.easeOut(duration: 0.25)) { photo = loaded }
            }
    }
}

struct PhotoCredit: Sendable, Equatable {
    var author: String
    var license: String

    func line(chinese: Bool) -> String {
        let label = chinese ? zh("相片") : "Photo"
        return license.isEmpty ? "\(label) \(author)" : "\(label) \(author), \(license)"
    }
}

private struct WikiSearch: Decodable {
    struct Query: Decodable { var pages: [Page]? }
    struct Page: Decodable {
        struct Thumbnail: Decodable { var source: String }
        struct Point: Decodable { var lat: Double; var lon: Double }
        var title: String
        var index: Int?
        var pageimage: String?
        var thumbnail: Thumbnail?
        var coordinates: [Point]?
    }
    var query: Query?
}

private struct WikiFile: Decodable {
    struct Query: Decodable { var pages: [Page]? }
    struct Page: Decodable {
        struct Info: Decodable {
            struct Field: Decodable { var value: String }
            var extmetadata: [String: Field]?
        }
        var imageinfo: [Info]?
    }
    var query: Query?
}

@MainActor
final class PlacePhotoStore {
    struct Photo { var image: UIImage; var credit: PhotoCredit? }

    static let shared = PlacePhotoStore()

    nonisolated private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 100 << 20)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.httpAdditionalHeaders = ["User-Agent": "OpenTrace/1.0 (iOS; Hong Kong walking routes)"]
        return URLSession(configuration: configuration)
    }()

    private var photos: [String: Photo] = [:]
    private var misses: Set<String> = []
    private var inFlight: [String: Task<Photo?, Never>] = [:]
    /// Wikipedia rate-limits bursts, so lookups run one at a time with a short gap.
    private var wikiTail: Task<Void, Never>?
    private let lookAroundSize = CGSize(width: 600, height: 400)

    func cached(_ id: String) -> Photo? { photos[id] }

    func photo(id: String, name: String, coordinate: CLLocationCoordinate2D) async -> Photo? {
        if let photo = photos[id] { return photo }
        if misses.contains(id) { return nil }
        if let task = inFlight[id] { return await task.value }
        let size = lookAroundSize
        let task = Task { () -> Photo? in
            if let (data, credit) = await self.queuedWikimedia(name: name, coordinate: coordinate),
               let image = UIImage(data: data) {
                return Photo(image: image, credit: credit)
            }
            if let street = await Self.lookAround(coordinate, size: size) {
                return Photo(image: street, credit: nil)
            }
            return nil
        }
        inFlight[id] = task
        let photo = await task.value
        inFlight[id] = nil
        if let photo { photos[id] = photo } else { misses.insert(id) }
        return photo
    }

    // MARK: Wikimedia Commons

    private func queuedWikimedia(name: String, coordinate: CLLocationCoordinate2D) async -> (Data, PhotoCredit?)? {
        let previous = wikiTail
        let latitude = coordinate.latitude
        let longitude = coordinate.longitude
        let work = Task { () -> (Data, PhotoCredit?)? in
            await previous?.value
            let result = await Self.wikimedia(name: name, latitude: latitude, longitude: longitude)
            try? await Task.sleep(for: .milliseconds(250))
            return result
        }
        wikiTail = Task { _ = await work.value }
        return await work.value
    }

    /// Searches English Wikipedia for the place and takes the article's free-licence lead photo,
    /// accepting the article only when it sits within 3 km and its title shares most of the place's name.
    nonisolated private static func wikimedia(name: String, latitude: Double, longitude: Double) async -> (Data, PhotoCredit?)? {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        var components = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        components.queryItems = [
            .init(name: "action", value: "query"),
            .init(name: "format", value: "json"),
            .init(name: "formatversion", value: "2"),
            .init(name: "generator", value: "search"),
            .init(name: "gsrsearch", value: "\(cleaned) Hong Kong"),
            .init(name: "gsrlimit", value: "4"),
            .init(name: "prop", value: "pageimages|coordinates"),
            .init(name: "piprop", value: "thumbnail|name"),
            .init(name: "pithumbsize", value: "800"),
            .init(name: "pilicense", value: "free"),
        ]
        guard let url = components.url,
              let (data, _) = try? await session.data(from: url),
              let result = try? JSONDecoder().decode(WikiSearch.self, from: data),
              let pages = result.query?.pages else { return nil }
        let wanted = keywords(cleaned)
        let match = pages
            .sorted { ($0.index ?? 0) < ($1.index ?? 0) }
            .first { page in
                guard page.thumbnail != nil, isPhoto(page.pageimage), let point = page.coordinates?.first,
                      GeoMath.distanceMeters(fromLat: latitude, fromLon: longitude, toLat: point.lat, toLon: point.lon) < 3_000 else { return false }
                guard !wanted.isEmpty else { return true }
                let found = keywords(page.title)
                return Double(wanted.intersection(found).count) / Double(wanted.count) >= 0.75
            }
        guard let match, let source = match.thumbnail?.source, let imageURL = URL(string: source),
              let (imageData, response) = try? await session.data(from: imageURL),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let credit = await fileCredit(match.pageimage)
        return (imageData, credit)
    }

    /// Flags, logos and maps are usually SVG or PNG; real photos are JPEG.
    nonisolated private static func isPhoto(_ file: String?) -> Bool {
        guard let ext = file?.split(separator: ".").last?.lowercased() else { return false }
        return ["jpg", "jpeg", "webp"].contains(ext)
    }

    nonisolated private static func keywords(_ text: String) -> Set<String> {
        let ignored: Set<String> = ["hong", "kong", "the", "of", "and", "a", "an", "in", "at"]
        let words = text.lowercased().components(separatedBy: CharacterSet.letters.inverted)
        return Set(words.filter { $0.count > 1 && !ignored.contains($0) }.map { $0.count > 3 && $0.hasSuffix("s") ? String($0.dropLast()) : $0 })
    }

    nonisolated private static func fileCredit(_ file: String?) async -> PhotoCredit? {
        guard let file else { return nil }
        var components = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        components.queryItems = [
            .init(name: "action", value: "query"),
            .init(name: "format", value: "json"),
            .init(name: "formatversion", value: "2"),
            .init(name: "titles", value: "File:\(file)"),
            .init(name: "prop", value: "imageinfo"),
            .init(name: "iiprop", value: "extmetadata"),
            .init(name: "iiextmetadatafilter", value: "Artist|LicenseShortName"),
        ]
        guard let url = components.url,
              let (data, _) = try? await session.data(from: url),
              let result = try? JSONDecoder().decode(WikiFile.self, from: data),
              let metadata = result.query?.pages?.first?.imageinfo?.first?.extmetadata else { return nil }
        let author = plain(metadata["Artist"]?.value ?? "")
        let license = plain(metadata["LicenseShortName"]?.value ?? "")
        return PhotoCredit(author: author.isEmpty ? "Wikimedia Commons" : author, license: license)
    }

    nonisolated private static func plain(_ html: String) -> String {
        let stripped = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.count > 40 ? String(stripped.prefix(40)) + "…" : stripped
    }

    // MARK: Look Around

    private static func lookAround(_ coordinate: CLLocationCoordinate2D, size: CGSize) async -> UIImage? {
        guard let scene = try? await MKLookAroundSceneRequest(coordinate: coordinate).scene else { return nil }
        let options = MKLookAroundSnapshotter.Options()
        options.size = size
        return try? await MKLookAroundSnapshotter(scene: scene, options: options).snapshot.image
    }
}
