import Foundation
import SwiftUI
import WTCore

/// Placeholder community content until route publishing is served by the backend.
/// Every stop id must exist in places.json so the route opens on the map.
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

struct Guide: Identifiable, Sendable {
    var id: String
    var name: String
    var handle: String
    var tint: UInt32
    var bioEn: String
    var bioZh: String

    func bio(chinese: Bool) -> String { chinese ? bioZh : bioEn }
}

struct CommunityGroup: Identifiable, Sendable {
    var id: String { topic.rawValue }
    var topic: CommunityTopic
    var nameEn: String
    var nameZh: String
    var members: Int
    var aboutEn: String
    var aboutZh: String

    func name(chinese: Bool) -> String { chinese ? nameZh : nameEn }
    func about(chinese: Bool) -> String { chinese ? aboutZh : aboutEn }
}

struct RoutePost: Identifiable, Sendable {
    var id: String
    var planID: UUID
    var guideID: String
    var hoursAgo: Int
    var topic: CommunityTopic
    var titleEn: String
    var titleZh: String
    var textEn: String
    var textZh: String
    var stopIDs: [String]
    var likes: Int
    var saves: Int
    var remixes: Int

    func title(chinese: Bool) -> String { chinese ? titleZh : titleEn }
    func text(chinese: Bool) -> String { chinese ? textZh : textEn }
}

struct WhatsOn: Identifiable, Sendable {
    var id: String
    var titleEn: String
    var titleZh: String
    var whenEn: String
    var whenZh: String
    var areaEn: String
    var areaZh: String
    var placeID: String
    var topic: CommunityTopic

    func title(chinese: Bool) -> String { chinese ? titleZh : titleEn }
    func when(chinese: Bool) -> String { chinese ? whenZh : whenEn }
    func area(chinese: Bool) -> String { chinese ? areaZh : areaEn }
}

enum CommunityContent {
    static let guides: [Guide] = [
        Guide(id: "mandy", name: "Mandy Walks", handle: "mandywalks", tint: 0x1D9BF0,
              bioEn: "Covered walkways, quiet cafés, rain-proof routes.", bioZh: zh("有蓋行人道、寧靜的咖啡店，雨天也能出行的路線。")),
        Guide(id: "kowloon", name: "Kowloon Eats", handle: "kowlooneats", tint: 0xE8830C,
              bioEn: "Street food loops across Sham Shui Po and Mong Kok.", bioZh: zh("深水埗和旺角的街頭小食路線。")),
        Guide(id: "harbour", name: "Harbour Hours", handle: "harbourhours", tint: 0x5B6CFF,
              bioEn: "Golden hour, ferries and the harbour at night.", bioZh: zh("黃金時段、天星小輪與維港夜色。")),
        Guide(id: "trail", name: "Trail Mix HK", handle: "trailmixhk", tint: 0x2E9D6A,
              bioEn: "Weekend hikes with a bus home and a beer at the end.", bioZh: zh("週末遠足，結束後乘巴士回家。")),
        Guide(id: "little", name: "Little Explorers", handle: "littleexplorershk", tint: 0xD62976,
              bioEn: "Air-conditioned, buggy-friendly days out with kids.", bioZh: zh("有空調、方便嬰兒車的親子行程。")),
        Guide(id: "island", name: "Island Days", handle: "islanddays", tint: 0x00A3A3,
              bioEn: "Ferries, fishing villages and slow island afternoons.", bioZh: zh("渡輪、漁村與悠閒的離島午後。")),
        Guide(id: "frame", name: "Frame by Frame", handle: "framebyframehk", tint: 0x7E57C2,
              bioEn: "Photo walks for blue hour and city lines.", bioZh: zh("藍調時刻與城市線條的攝影路線。")),
    ]

    static let groups: [CommunityGroup] = [
        CommunityGroup(topic: .hiking, nameEn: "Hiking HK", nameZh: zh("香港遠足"), members: 12_400,
                       aboutEn: "Trails, bus connections and where to eat after.", aboutZh: zh("山徑、交通接駁及完成後的用餐推薦。")),
        CommunityGroup(topic: .food, nameEn: "Eat Like a Local", nameZh: zh("跟著街坊吃"), members: 28_100,
                       aboutEn: "Markets, dai pai dong and snack crawls.", aboutZh: zh("街市、大排檔與小食路線。")),
        CommunityGroup(topic: .photo, nameEn: "Photo Walks", nameZh: zh("攝影散步"), members: 9_800,
                       aboutEn: "Spots, timing and angles that work.", aboutZh: zh("拍攝地點、時間與角度。")),
        CommunityGroup(topic: .family, nameEn: "Family Days Out", nameZh: zh("親子好去處"), members: 6_200,
                       aboutEn: "Toilets, lifts and shade worked out for you.", aboutZh: zh("廁所、電梯和遮蔭處都已為你安排好。")),
        CommunityGroup(topic: .rainy, nameEn: "Rainy Day Routes", nameZh: zh("雨天路線"), members: 3_400,
                       aboutEn: "Footbridges, malls and covered streets.", aboutZh: zh("天橋、商場與有蓋街道。")),
        CommunityGroup(topic: .night, nameEn: "Night Views", nameZh: zh("夜景研究所"), members: 5_100,
                       aboutEn: "Viewpoints and the last ferry home.", aboutZh: zh("觀景點與尾班船時間。")),
        CommunityGroup(topic: .islands, nameEn: "Island Hopping", nameZh: zh("跳島遊"), members: 4_700,
                       aboutEn: "Ferry times and island loops.", aboutZh: zh("船期與離島環迴路線。")),
    ]

    static let posts: [RoutePost] = [
        RoutePost(id: "rain-central", planID: uuid(1), guideID: "mandy", hoursAgo: 2, topic: .rainy,
                  titleEn: "Rain-proof Central", titleZh: zh("雨天也能走的中環"),
                  textEn: "Rainy Sunday? This one stays under cover almost the whole way. IFC footbridges to Central Market, then tea at Tai Kwun.",
                  textZh: zh("下雨的星期日？這條路線幾乎全程有蓋。由 IFC 經天橋步行至中環街市，再到大館喝杯茶。"),
                  stopIDs: ["poi-ifc-roof", "poi-central-market", "poi-tai-kwun", "poi-pacific-place"],
                  likes: 1_284, saves: 642, remixes: 87),
        RoutePost(id: "ssp-eats", planID: uuid(2), guideID: "kowloon", hoursAgo: 5, topic: .food,
                  titleEn: "Sham Shui Po in one loop", titleZh: zh("一圈走遍深水埗"),
                  textEn: "Fabric street, Apliu flea market, then Mei Ho House to rest your feet. Bring cash for the stalls.",
                  textZh: zh("布行街、鴨寮街，最後到美荷樓稍作休息。記得帶備現金。"),
                  stopIDs: ["poi-sham-shui-po-fabric", "poi-apliu-street", "poi-mei-ho-house"],
                  likes: 2_031, saves: 1_120, remixes: 143),
        RoutePost(id: "harbour-gold", planID: uuid(3), guideID: "harbour", hoursAgo: 9, topic: .night,
                  titleEn: "Golden hour to the light show", titleZh: zh("從黃金時段走到幻彩詠香江"),
                  textEn: "Star Ferry over at sunset, along the TST promenade, then the 8pm light show from the viewpoint.",
                  textZh: zh("日落時乘天星小輪過海，沿尖沙咀海濱漫步，八時欣賞幻彩詠香江。"),
                  stopIDs: ["poi-star-ferry-central", "poi-star-ferry", "poi-symphony", "poi-symphony-of-lights"],
                  likes: 3_412, saves: 1_876, remixes: 201),
        RoutePost(id: "dragon-stanley", planID: uuid(4), guideID: "trail", hoursAgo: 14, topic: .hiking,
                  titleEn: "Dragon's Back, then Stanley", titleZh: zh("走完龍脊再到赤柱"),
                  textEn: "Dragon's Back gets busy on weekends. Start before 9, then bus to Stanley for lunch by the water.",
                  textZh: zh("週末龍脊人多，建議九時前出發，完成後乘巴士到赤柱海邊午膳。"),
                  stopIDs: ["poi-dragon-back", "poi-stanley-promenade", "poi-stanley-market"],
                  likes: 958, saves: 704, remixes: 39),
        RoutePost(id: "tst-kids", planID: uuid(5), guideID: "little", hoursAgo: 20, topic: .family,
                  titleEn: "Cool museums for small legs", titleZh: zh("小朋友也能輕鬆遊覽的空調博物館"),
                  textEn: "All air-conditioned with lifts and toilets: Science Museum, History Museum, then the promenade once it cools down.",
                  textZh: zh("全程有空調、電梯和廁所：科學館、歷史博物館，天氣轉涼後再到海濱。"),
                  stopIDs: ["poi-science-museum", "poi-museum-of-history", "poi-symphony"],
                  likes: 612, saves: 455, remixes: 22),
        RoutePost(id: "lantau-day", planID: uuid(6), guideID: "island", hoursAgo: 26, topic: .islands,
                  titleEn: "Tai O to the Big Buddha", titleZh: zh("從大澳到大佛"),
                  textEn: "Tai O first thing, then Ngong Ping and the Big Buddha. Take the cable car down if the queue is short.",
                  textZh: zh("早上先到大澳，再上昂坪參觀大佛。如果排隊人不多，可乘纜車下山。"),
                  stopIDs: ["poi-tai-o", "poi-ngong-ping-360", "poi-big-buddha"],
                  likes: 1_507, saves: 990, remixes: 64),
        RoutePost(id: "wk-blue", planID: uuid(7), guideID: "frame", hoursAgo: 31, topic: .photo,
                  titleEn: "West Kowloon at blue hour", titleZh: zh("藍調時刻的西九"),
                  textEn: "M+ terrace, the Palace Museum facade, then the Art Park lawn as the skyline lights up.",
                  textZh: zh("M+ 平台、故宮外牆，再到藝術公園草地欣賞天際線亮燈。"),
                  stopIDs: ["poi-mplus", "poi-palace-museum", "poi-jordan-road-ferry"],
                  likes: 2_276, saves: 1_302, remixes: 118),
    ]

    static let whatsOn: [WhatsOn] = [
        WhatsOn(id: "symphony", titleEn: "A Symphony of Lights", titleZh: zh("幻彩詠香江"),
                whenEn: "Nightly 8:00 pm", whenZh: zh("每晚 8:00"),
                areaEn: "Tsim Sha Tsui", areaZh: zh("尖沙咀"),
                placeID: "poi-symphony-of-lights", topic: .night),
        WhatsOn(id: "temple", titleEn: "Temple Street Night Market", titleZh: zh("廟街夜市"),
                whenEn: "Evenings until late", whenZh: zh("每晚營業至深夜"),
                areaEn: "Jordan", areaZh: zh("佐敦"),
                placeID: "poi-temple-street", topic: .food),
        WhatsOn(id: "ladies", titleEn: "Ladies' Market stalls", titleZh: zh("女人街攤檔"),
                whenEn: "Daily from midday", whenZh: zh("每日中午起"),
                areaEn: "Mong Kok", areaZh: zh("旺角"),
                placeID: "poi-ladies-market", topic: .food),
        WhatsOn(id: "mplus", titleEn: "M+ galleries and harbour terrace", titleZh: zh("M+ 展覽與海港平台"),
                whenEn: "Closed Mondays", whenZh: zh("逢星期一休館"),
                areaEn: "West Kowloon", areaZh: zh("西九"),
                placeID: "poi-mplus", topic: .photo),
        WhatsOn(id: "stanley", titleEn: "Stanley Market by the sea", titleZh: zh("赤柱市集"),
                whenEn: "Daily", whenZh: zh("每日"),
                areaEn: "Stanley", areaZh: zh("赤柱"),
                placeID: "poi-stanley-market", topic: .food),
        WhatsOn(id: "taio", titleEn: "Tai O stilt houses", titleZh: zh("大澳棚屋"),
                whenEn: "Best before noon", whenZh: zh("最好在中午前前往"),
                areaEn: "Lantau", areaZh: zh("大嶼山"),
                placeID: "poi-tai-o", topic: .islands),
    ]

    static func guide(_ id: String) -> Guide {
        guides.first { $0.id == id } ?? guides[0]
    }

    static func group(_ topic: CommunityTopic) -> CommunityGroup {
        groups.first { $0.topic == topic } ?? groups[0]
    }

    /// Builds a walkable itinerary from catalog stops; long hops become MTR rides.
    static func itinerary(for post: RoutePost, catalog: [CatalogPlace]) -> Itinerary? {
        let stops = post.stopIDs.compactMap { id in catalog.first { $0.id == id } }
        guard stops.count == post.stopIDs.count, !stops.isEmpty else { return nil }
        let itineraryStops = stops.map { place in
            ItineraryStop(
                id: place.id,
                nameEn: place.nameEn,
                nameZh: place.nameZh,
                latitude: place.latitude,
                longitude: place.longitude,
                dwellMin: 40,
                why: "",
                tip: ""
            )
        }
        let legs = legs(for: itineraryStops)
        return Itinerary(
            id: post.planID,
            title: post.titleEn,
            summary: post.textEn,
            stops: itineraryStops,
            legs: legs,
            createdAt: Date().addingTimeInterval(-Double(post.hoursAgo) * 3_600)
        )
    }

    /// Joins stops with walks; hops over 3 km become MTR rides.
    static func legs(for stops: [ItineraryStop]) -> [ItineraryLeg] {
        zip(stops, stops.dropFirst()).map { from, to in
            let meters = GeoMath.distanceMeters(fromLat: from.latitude, fromLon: from.longitude, toLat: to.latitude, toLon: to.longitude)
            let transit = meters > 3_000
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

    /// The user's own editable copy of someone else's route.
    static func remix(_ plan: Itinerary) -> Itinerary {
        var copy = plan
        copy.id = UUID()
        copy.createdAt = Date()
        return copy
    }

    static func posts(by guideID: String) -> [RoutePost] {
        posts.filter { $0.guideID == guideID }
    }

    static func localized(_ plan: Itinerary, post: RoutePost, chinese: Bool) -> Itinerary {
        var copy = plan
        copy.title = post.title(chinese: chinese)
        copy.summary = post.text(chinese: chinese)
        return copy
    }

    private static func uuid(_ index: Int) -> UUID {
        UUID(uuidString: String(format: "0C0FFEE0-0000-4000-8000-%012d", index))!
    }

    static func compact(_ count: Int) -> String {
        switch count {
        case 0..<1_000: return "\(count)"
        case 1_000..<10_000: return String(format: "%.1fK", Double(count) / 1_000).replacingOccurrences(of: ".0K", with: "K")
        default: return "\(count / 1_000)K"
        }
    }
}

/// Guides the user follows, stored as a comma-separated list of guide ids.
enum FollowedGuides {
    static let key = "opentrace.guides.following"

    static func contains(_ raw: String, _ id: String) -> Bool {
        raw.split(separator: ",").contains { $0 == id }
    }

    static func toggled(_ raw: String, _ id: String) -> String {
        var ids = raw.split(separator: ",").map(String.init)
        if let index = ids.firstIndex(of: id) { ids.remove(at: index) } else { ids.append(id) }
        return ids.joined(separator: ",")
    }
}
