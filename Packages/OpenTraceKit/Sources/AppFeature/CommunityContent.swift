import Foundation
import SwiftUI
import WTCore

/// Route topics; a route's first tag in the database is one of these raw values.
enum CommunityTopic: String, CaseIterable, Identifiable, Sendable {
    case hiking, food, photo, family, rainy, night, islands

    var id: String { rawValue }

    func title(chinese: Bool) -> String {
        switch self {
        case .hiking: chinese ? zh("遠足") : "Hiking"
        case .food: chinese ? zh("美食") : "Food"
        case .photo: chinese ? zh("攝影") : "Photography"
        case .family: chinese ? zh("親子") : "Family"
        case .rainy: chinese ? zh("雨天") : "Rainy day"
        case .night: chinese ? zh("夜景") : "Night views"
        case .islands: chinese ? zh("離島") : "Islands"
        }
    }

    var symbol: String {
        switch self {
        case .hiking: "figure.hiking"
        case .food: "fork.knife"
        case .photo: "camera"
        case .family: "figure.2.and.child.holdinghands"
        case .rainy: "cloud.rain"
        case .night: "moon.stars"
        case .islands: "ferry"
        }
    }
}

/// Route helpers shared by the feed and the route editor.
enum CommunityContent {
    /// Joins stops with walks; hops over the 5 km walking limit become MTR rides.
    static func legs(for stops: [ItineraryStop]) -> [ItineraryLeg] {
        zip(stops, stops.dropFirst()).map { from, to in
            let meters = GeoMath.distanceMeters(fromLat: from.latitude, fromLon: from.longitude, toLat: to.latitude, toLon: to.longitude)
            let transit = meters > TravelRule.walkLimitMeters
            return ItineraryLeg(
                id: "\(from.id)>\(to.id)",
                mode: transit ? "mtr" : "walk",
                instruction: "",
                minutes: transit ? Int(meters / 500) + 10 : max(3, Int((meters * 1.3 / 75).rounded())),
                distanceMeters: Int(meters * (transit ? 1 : 1.3)),
                fromName: from.nameEn,
                toName: to.nameEn
            )
        }
    }

    static func compact(_ count: Int) -> String {
        switch count {
        case 0..<1_000: return "\(count)"
        case 1_000..<10_000: return String(format: "%.1fK", Double(count) / 1_000).replacingOccurrences(of: ".0K", with: "K")
        default: return "\(count / 1_000)K"
        }
    }
}
