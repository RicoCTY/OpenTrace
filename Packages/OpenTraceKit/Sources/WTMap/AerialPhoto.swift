import SwiftUI
import UIKit
import WTCore
import WTDesignSystem

/// Lands Department aerial photography of a place, stitched from the open Imagery Map API.
/// The LandsD terms require their logo and copyright notice on the image itself.
public struct AerialPhoto: View {
    public enum Credit { case compact, full }

    let id: String
    let latitude: Double
    let longitude: Double
    var credit: Credit

    @Environment(\.locale) private var locale
    @State private var image: UIImage?

    public init(id: String, latitude: Double, longitude: Double, credit: Credit = .compact) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.credit = credit
        _image = State(initialValue: AerialPhotoStore.shared.cached(id))
    }

    public var body: some View {
        Theme.fill
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
        .overlay(alignment: .bottomLeading) { LandsDCredit(style: credit).padding(6) }
        .accessibilityHidden(true)
        .task(id: id) {
            guard image == nil else { return }
            let loaded = await AerialPhotoStore.shared.image(id: id, latitude: latitude, longitude: longitude)
            withAnimation(.easeOut(duration: 0.25)) { image = loaded }
        }
    }
}

/// The LandsD logo with the copyright notice, as their Map API terms ask for.
public struct LandsDCredit: View {
    var style: AerialPhoto.Credit
    var onImage: Bool
    @Environment(\.locale) private var locale

    public init(style: AerialPhoto.Credit = .full, onImage: Bool = true) {
        self.style = style
        self.onImage = onImage
    }

    private static let logo = UIImage(named: "landsd-logo.jpg", in: .module, with: nil) ?? UIImage()

    public static func notice(chinese: Bool) -> String {
        chinese ? zh("航空照片由地政總署提供") : "Aerial Photograph from Lands Department"
    }

    public var body: some View {
        let chinese = locale.language.languageCode == .chinese
        HStack(spacing: 4) {
            Image(uiImage: Self.logo)
                .resizable()
                .scaledToFit()
                .frame(width: style == .full ? 16 : 13, height: style == .full ? 16 : 13)
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            Text(style == .full ? Self.notice(chinese: chinese) : (chinese ? zh("地政總署") : "LandsD"))
                .font(.system(size: style == .full ? 10 : 9, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(onImage ? Color.white : Theme.textSecondary)
        .padding(.horizontal, onImage ? 5 : 0)
        .padding(.vertical, onImage ? 3 : 0)
        .background {
            if onImage { RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.black.opacity(0.45)) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.notice(chinese: chinese))
    }
}

@MainActor
final class AerialPhotoStore {
    static let shared = AerialPhotoStore()

    nonisolated private static let zoom = 18
    nonisolated private static let window = CGSize(width: 448, height: 336)
    nonisolated private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 80 << 20)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: configuration)
    }()

    private var images: [String: UIImage] = [:]
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    func cached(_ id: String) -> UIImage? { images[id] }

    func image(id: String, latitude: Double, longitude: Double) async -> UIImage? {
        if let image = images[id] { return image }
        if let task = inFlight[id] { return await task.value }
        let task = Task { await Self.stitch(latitude: latitude, longitude: longitude) }
        inFlight[id] = task
        let image = await task.value
        inFlight[id] = nil
        if let image { images[id] = image }
        return image
    }

    private struct Tile: Sendable { var x: Int; var y: Int; var data: Data }

    nonisolated private static func stitch(latitude: Double, longitude: Double) async -> UIImage? {
        let scale = pow(2, Double(zoom)) * 256
        let px = (longitude + 180) / 360 * scale
        let rad = latitude * .pi / 180
        let py = (1 - log(tan(rad) + 1 / cos(rad)) / .pi) / 2 * scale
        let left = (px - window.width / 2).rounded()
        let top = (py - window.height / 2).rounded()
        let xs = Int(floor(left / 256))...Int(floor((left + window.width - 1) / 256))
        let ys = Int(floor(top / 256))...Int(floor((top + window.height - 1) / 256))

        let tiles = await withTaskGroup(of: Tile?.self) { group in
            for x in xs {
                for y in ys {
                    group.addTask {
                        let url = URL(string: "https://mapapi.hkmapservice.gov.hk/gs/api/v1.0.0/xyz/imagery/WGS84/\(zoom)/\(x)/\(y).png")!
                        guard let (data, response) = try? await session.data(from: url),
                              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
                        return Tile(x: x, y: y, data: data)
                    }
                }
            }
            var result: [Tile] = []
            for await tile in group { if let tile { result.append(tile) } }
            return result
        }
        guard tiles.count == xs.count * ys.count else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: window, format: format).image { _ in
            for tile in tiles {
                guard let image = UIImage(data: tile.data) else { continue }
                image.draw(in: CGRect(x: Double(tile.x) * 256 - left, y: Double(tile.y) * 256 - top, width: 257, height: 257))
            }
        }
    }
}
