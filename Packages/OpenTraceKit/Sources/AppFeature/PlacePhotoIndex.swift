import Foundation
import WTMap

/// Freely licensed photo for each catalog place, resolved ahead of time by `scripts/build_place_photos.py`
/// so the app downloads one image per place without any lookups.
enum PlacePhotoIndex {
    static let shared: [String: PhotoRef] = {
        guard let url = Bundle.module.url(forResource: "place_photos", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: PhotoRef].self, from: data)) ?? [:]
    }()
}
