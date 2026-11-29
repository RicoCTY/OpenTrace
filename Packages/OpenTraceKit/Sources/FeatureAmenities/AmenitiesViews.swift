import SwiftUI
import WTCore
import WTDesignSystem

public struct AmenityList: View {
    let amenities: [Amenity]
    var onSelect: (Amenity) -> Void
    public init(amenities: [Amenity], onSelect: @escaping (Amenity) -> Void = { _ in }) {
        self.amenities = amenities
        self.onSelect = onSelect
    }
    public var body: some View {
        VStack(spacing: 12) {
            ForEach(amenities) { amenity in
                Button { onSelect(amenity) } label: { AmenityCard(amenity) }
                    .buttonStyle(.plain)
            }
        }
    }
}
