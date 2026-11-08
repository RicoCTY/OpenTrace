import MapKit
import SwiftUI
import UIKit
import WTDesignSystem

/// A picture of a place: Apple's Look Around street view when there is coverage, otherwise a satellite view.
/// Shows a soft placeholder with the category icon while loading or offline.
public struct PlacePhoto: View {
    let id: String
    let latitude: Double
    let longitude: Double
    let symbol: String

    @State private var image: UIImage?

    public init(id: String, latitude: Double, longitude: Double, symbol: String) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.symbol = symbol
        _image = State(initialValue: PlacePhotoStore.shared.cached(id))
    }

    public var body: some View {
        LinearGradient(
            colors: [Theme.brandSubtle, Theme.fill],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.brand.opacity(0.35))
        }
        .overlay {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .task(id: id) {
            guard image == nil else { return }
            let loaded = await PlacePhotoStore.shared.image(
                id: id,
                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            )
            withAnimation(.easeOut(duration: 0.25)) { image = loaded }
        }
    }
}

@MainActor
final class PlacePhotoStore {
    static let shared = PlacePhotoStore()

    private var images: [String: UIImage] = [:]
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let size = CGSize(width: 600, height: 400)

    func cached(_ id: String) -> UIImage? { images[id] }

    func image(id: String, coordinate: CLLocationCoordinate2D) async -> UIImage? {
        if let image = images[id] { return image }
        if let task = inFlight[id] { return await task.value }
        let task = Task { [size] () -> UIImage? in
            if let street = await Self.lookAround(coordinate, size: size) { return street }
            return await Self.satellite(coordinate, size: size)
        }
        inFlight[id] = task
        let image = await task.value
        inFlight[id] = nil
        if let image { images[id] = image }
        return image
    }

    private static func lookAround(_ coordinate: CLLocationCoordinate2D, size: CGSize) async -> UIImage? {
        guard let scene = try? await MKLookAroundSceneRequest(coordinate: coordinate).scene else { return nil }
        let options = MKLookAroundSnapshotter.Options()
        options.size = size
        return try? await MKLookAroundSnapshotter(scene: scene, options: options).snapshot.image
    }

    private static func satellite(_ coordinate: CLLocationCoordinate2D, size: CGSize) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: coordinate, latitudinalMeters: 450, longitudinalMeters: 450)
        options.size = size
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        return try? await MKMapSnapshotter(options: options).start().image
    }
}
