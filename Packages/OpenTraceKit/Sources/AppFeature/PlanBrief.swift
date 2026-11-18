import Foundation
import WTCore

/// The trip choices picked on the AI tab, sent with the next message as a short brief.
struct PlanBrief: Equatable {
    struct Option: Identifiable, Equatable {
        var id: String
        var en: String
        var zhText: String
        /// SF Symbol shown on the left of the option.
        var symbol: String

        func title(chinese: Bool) -> String { chinese ? zh(zhText) : en }
    }

    enum Group: String, CaseIterable, Identifiable {
        case area, length, time, people, company, purpose, activities, setting, budget, transport, pace, comfort, eat, avoid, mbti

        var id: Self { self }

        var multi: Bool {
            switch self {
            case .activities, .transport, .comfort, .eat, .avoid: true
            default: false
            }
        }

        func title(chinese: Bool) -> String {
            switch self {
            case .area: chinese ? zh("地點") : "Where"
            case .length: chinese ? zh("時長") : "How long"
            case .time: chinese ? zh("時段") : "When"
            case .people: chinese ? zh("人數") : "How many"
            case .company: chinese ? zh("同行") : "With who"
            case .purpose: chinese ? zh("目的") : "Purpose"
            case .activities: chinese ? zh("想做甚麼") : "Want to do"
            case .setting: chinese ? zh("室內或戶外") : "Inside or outside"
            case .budget: chinese ? zh("每人預算") : "Budget per person"
            case .transport: chinese ? zh("交通") : "Getting around"
            case .pace: chinese ? zh("節奏") : "Pace"
            case .comfort: chinese ? zh("舒適") : "Comfort"
            case .eat: chinese ? zh("想吃") : "Eat"
            case .avoid: chinese ? zh("不吃") : "Don't eat"
            case .mbti: "MBTI"
            }
        }

        private func choice(_ id: String, _ en: String, _ zhText: String, _ symbol: String) -> Option {
            Option(id: id, en: en, zhText: zhText, symbol: symbol)
        }

        var options: [Option] {
            switch self {
            case .area: [
                choice("near", "Near me", "我附近", "location.fill"),
                choice("central", "Central / Sheung Wan", "中環／上環", "building.2.fill"),
                choice("wanchai", "Wan Chai / Causeway Bay", "灣仔／銅鑼灣", "bag.fill"),
                choice("tst", "Tsim Sha Tsui / West Kowloon", "尖沙咀／西九龍", "sparkles"),
                choice("mongkok", "Mong Kok", "旺角", "figure.walk"),
                choice("ssp", "Sham Shui Po", "深水埗", "storefront.fill"),
                choice("kowlooncity", "Kowloon City", "九龍城", "fork.knife"),
                choice("shatin", "Sha Tin", "沙田", "tram.fill"),
                choice("south", "Stanley / Repulse Bay", "赤柱／淺水灣", "beach.umbrella.fill"),
                choice("saikung", "Sai Kung", "西貢", "leaf.fill"),
                choice("islands", "Lantau / islands", "大嶼山／離島", "ferry.fill"),
                choice("anywhere", "Anywhere in Hong Kong", "香港任何地方", "map.fill"),
            ]
            case .length: [
                choice("1h", "1 hour", "1 小時", "clock"),
                choice("2h", "2 hours", "2 小時", "clock.fill"),
                choice("half", "Half day", "半天", "sun.horizon.fill"),
                choice("full", "Full day", "一整天", "sun.max.fill"),
                choice("evening", "Evening only", "只在晚上", "moon.stars.fill"),
            ]
            case .time: [
                choice("morning", "Morning", "早上", "sunrise.fill"),
                choice("afternoon", "Afternoon", "下午", "sun.max.fill"),
                choice("evening", "Evening", "傍晚", "sunset.fill"),
                choice("night", "Night", "夜晚", "moon.fill"),
            ]
            case .people: [
                choice("1", "1 person", "1 人", "person.fill"),
                choice("2", "2 people", "2 人", "person.2.fill"),
                choice("3-4", "3–4 people", "3–4 人", "person.3.fill"),
                choice("5-8", "5–8 people", "5–8 人", "person.3.fill"),
                choice("9+", "9 or more", "9 人或以上", "person.3.sequence.fill"),
            ]
            case .company: [
                choice("solo", "Solo", "獨自", "person.fill"),
                choice("partner", "Partner", "伴侶", "heart.fill"),
                choice("friends", "Friends", "朋友", "person.2.fill"),
                choice("kids", "Family with kids", "帶小朋友", "figure.and.child.holdinghands"),
                choice("seniors", "Parents or seniors", "父母或長者", "figure.walk"),
                choice("colleagues", "Colleagues", "同事", "briefcase.fill"),
            ]
            case .purpose: [
                choice("date", "Date", "約會", "heart.fill"),
                choice("hangout", "Hang out", "閒逛聚會", "bubble.left.and.bubble.right.fill"),
                choice("family", "Family day", "家庭日", "figure.2.and.child.holdinghands"),
                choice("sightseeing", "Sightseeing", "觀光", "binoculars.fill"),
                choice("photos", "Photos", "拍照", "camera.fill"),
                choice("food", "Food crawl", "搵食", "fork.knife"),
                choice("shopping", "Shopping", "購物", "bag.fill"),
                choice("firsttime", "First time in Hong Kong", "第一次來香港", "star.fill"),
                choice("rainy", "Rainy day", "雨天", "cloud.rain.fill"),
                choice("nightout", "Night out", "夜遊", "moon.stars.fill"),
            ]
            case .activities: [
                choice("views", "Views", "景觀", "mountain.2.fill"),
                choice("history", "History", "歷史", "building.columns.fill"),
                choice("hidden_gems", "Hidden gems", "秘境", "sparkles"),
                choice("photo_spots", "Photo spots", "打卡", "camera.fill"),
                choice("food_markets", "Markets", "美食市集", "basket.fill"),
                choice("nature", "Nature", "大自然", "leaf.fill"),
                choice("family", "Family", "親子", "figure.and.child.holdinghands"),
                choice("shopping", "Shopping", "購物", "bag.fill"),
                choice("restaurant", "A sit-down meal", "坐下吃一餐", "fork.knife"),
            ]
            case .setting: [
                choice("outside", "Mostly outside", "以戶外為主", "sun.max.fill"),
                choice("inside", "Mostly inside or covered", "以室內或有蓋為主", "building.fill"),
                choice("mix", "A mix", "室內戶外都可以", "square.split.2x1"),
            ]
            case .budget: [
                choice("free", "Free", "免費", "gift.fill"),
                choice("low", "Under HK$100", "HK$100 以下", "dollarsign"),
                choice("mid", "HK$100–300", "HK$100–300", "dollarsign.circle.fill"),
                choice("high", "HK$300 or more", "HK$300 以上", "creditcard.fill"),
                choice("any", "No limit", "不限", "infinity"),
            ]
            case .transport: [
                choice("walk", "Walk only", "只步行", "figure.walk"),
                choice("mtr", "MTR is fine", "可以搭港鐵", "tram.fill"),
                choice("bus", "Bus is fine", "可以搭巴士", "bus.fill"),
            ]
            case .pace: [
                choice("slow", "Slow, with seats", "慢慢走，有座位", "tortoise.fill"),
                choice("normal", "Normal", "正常", "figure.walk"),
                choice("brisk", "Keep moving", "節奏緊湊", "hare.fill"),
            ]
            case .comfort: [
                choice("stairs", "Few stairs", "少樓梯", "figure.stairs"),
                choice("seats", "Somewhere to sit", "有座位", "chair.fill"),
                choice("toilets", "Toilets", "有廁所", "toilet.fill"),
                choice("aircon", "Air-con", "有冷氣", "snowflake"),
                choice("quiet", "Quieter streets", "較清靜", "speaker.slash.fill"),
            ]
            case .eat: [
                choice("dimsum", "Dim sum", "點心", "takeoutbag.and.cup.and.straw.fill"),
                choice("noodles", "Noodles", "麵食", "fork.knife"),
                choice("chachaanteng", "Cha chaan teng", "茶餐廳", "cup.and.saucer.fill"),
                choice("seafood", "Seafood", "海鮮", "fish.fill"),
                choice("dessert", "Dessert", "甜品", "birthday.cake.fill"),
                choice("snacks", "Street snacks", "街頭小食", "popcorn.fill"),
                choice("coffee", "Coffee", "咖啡", "cup.and.saucer.fill"),
                choice("hotpot", "Hotpot", "火鍋", "flame.fill"),
                choice("vegetarian", "Vegetarian", "素食", "leaf.fill"),
            ]
            case .avoid: [
                choice("beef", "No beef", "不吃牛肉", "fork.knife"),
                choice("pork", "No pork", "不吃豬肉", "fork.knife.circle"),
                choice("seafood", "No seafood", "不吃海鮮", "fish.fill"),
                choice("vegetarian", "Vegetarian", "素食者", "leaf.fill"),
                choice("vegan", "Vegan", "純素", "leaf.circle.fill"),
                choice("halal", "Halal", "清真", "checkmark.seal.fill"),
                choice("spicy", "No spicy", "不吃辣", "flame.fill"),
                choice("alcohol", "No alcohol", "不喝酒", "wineglass.fill"),
                choice("nuts", "Nut allergy", "果仁過敏", "allergens"),
            ]
            case .mbti:
                [
                    ("INTJ", "brain.head.profile"), ("INTP", "lightbulb.fill"),
                    ("ENTJ", "chart.bar.fill"), ("ENTP", "bubble.left.and.bubble.right.fill"),
                    ("INFJ", "moon.stars.fill"), ("INFP", "paintbrush.fill"),
                    ("ENFJ", "person.2.fill"), ("ENFP", "sparkles"),
                    ("ISTJ", "checklist"), ("ISFJ", "house.fill"),
                    ("ESTJ", "briefcase.fill"), ("ESFJ", "heart.fill"),
                    ("ISTP", "wrench.and.screwdriver.fill"), ("ISFP", "camera.fill"),
                    ("ESTP", "flame.fill"), ("ESFP", "music.note"),
                ].map { choice($0.0, $0.0, $0.0, $0.1) }
            }
        }
    }

    /// One screen of Plan mode. Five screens cover every choice; the last one also asks for a note.
    struct Step: Identifiable {
        var id: Int
        var titleEn: String
        var titleZh: String
        var subtitleEn: String
        var subtitleZh: String
        var groups: [Group]

        func title(chinese: Bool) -> String { chinese ? zh(titleZh) : titleEn }
        func subtitle(chinese: Bool) -> String { chinese ? zh(subtitleZh) : subtitleEn }
    }

    static let steps: [Step] = [
        Step(id: 0, titleEn: "Where and when?", titleZh: "去哪裡、甚麼時候？",
             subtitleEn: "Area, time of day, and how long you have.", subtitleZh: "地區、時段，以及你有多少時間。",
             groups: [.area, .time, .length]),
        Step(id: 1, titleEn: "Who's coming?", titleZh: "和誰一起去？",
             subtitleEn: "Who is with you, how many, and what the trip is for.", subtitleZh: "同行的人、人數，以及這次出行的目的。",
             groups: [.company, .people, .purpose]),
        Step(id: 2, titleEn: "What kind of day?", titleZh: "想過怎樣的一天？",
             subtitleEn: "What you want to do, the pace, and a rough budget.", subtitleZh: "想做的事、節奏、舒適度，以及大概預算。",
             groups: [.activities, .setting, .pace, .comfort, .budget]),
        Step(id: 3, titleEn: "Food and getting around", titleZh: "飲食和交通",
             subtitleEn: "What to eat, what to leave out, and how you travel.", subtitleZh: "想吃的、不吃的，以及怎樣前往。",
             groups: [.eat, .avoid, .transport]),
        Step(id: 4, titleEn: "Anything else?", titleZh: "還有其他要求嗎？",
             subtitleEn: "A style hint is optional. Add a place or a wish, then plan the route.", subtitleZh: "風格參考可略過。可加入想去的地方或要求，然後規劃路線。",
             groups: [.mbti]),
    ]

    static func step(for group: Group) -> Int {
        steps.first { $0.groups.contains(group) }?.id ?? 0
    }

    func hasPicks(in step: Step) -> Bool {
        step.groups.contains { !(picks[$0]?.isEmpty ?? true) }
    }

    func title(of pick: Pick, chinese: Bool) -> String {
        if pick.group == .area, pick.option.id == "near", let nearPlace, !nearPlace.isEmpty {
            return chinese ? zh("\(nearPlace)附近") : "Near \(nearPlace)"
        }
        return pick.option.title(chinese: chinese)
    }

    struct Pick: Identifiable, Equatable {
        var group: Group
        var option: Option
        var id: String { "\(group.rawValue).\(option.id)" }
    }

    private(set) var picks: [Group: Set<String>] = [:]
    /// The catalog place nearest the phone, filled in after "Near me" is picked.
    var nearPlace: String?

    var isEmpty: Bool { picks.values.allSatisfy(\.isEmpty) }

    var wantsNearby: Bool { isSelected(.area, "near") }

    func isSelected(_ group: Group, _ id: String) -> Bool {
        picks[group]?.contains(id) ?? false
    }

    /// Picks in the order the sheet shows them.
    var ordered: [Pick] {
        Group.allCases.flatMap { group in
            group.options.filter { isSelected(group, $0.id) }.map { Pick(group: group, option: $0) }
        }
    }

    mutating func toggle(_ group: Group, _ id: String) {
        if isSelected(group, id) {
            picks[group]?.remove(id)
            if group == .area, id == "near" { nearPlace = nil }
            return
        }
        if group.multi {
            picks[group, default: []].insert(id)
        } else {
            picks[group] = [id]
            if group == .area { nearPlace = nil }
        }
        switch (group, id) {
        case (.company, "solo"):
            picks[.people] = ["1"]
        case (.people, let count) where count != "1":
            picks[.company]?.remove("solo")
        case (.transport, "walk"):
            picks[.transport] = ["walk"]
        case (.transport, _):
            picks[.transport]?.remove("walk")
        default:
            break
        }
    }

    mutating func remove(_ pick: Pick) {
        guard isSelected(pick.group, pick.option.id) else { return }
        toggle(pick.group, pick.option.id)
    }

    /// One line per chosen group, headed so the planner can tell the brief from the typed request.
    func text(chinese: Bool) -> String {
        guard !isEmpty else { return "" }
        let lines = Group.allCases.compactMap { group -> String? in
            let chosen = group.options.filter { isSelected(group, $0.id) }
            guard !chosen.isEmpty else { return nil }
            let values = chosen.map { option -> String in
                guard group == .area, option.id == "near" else { return option.title(chinese: chinese) }
                if let nearPlace, !nearPlace.isEmpty {
                    return chinese ? zh("\(nearPlace)附近") : "near \(nearPlace)"
                }
                return chinese ? zh("我目前位置附近") : "near where I am now"
            }
            var value = values.joined(separator: chinese ? "、" : ", ")
            if group == .mbti {
                value += chinese ? zh("（只作風格參考）") : " (style hint only)"
            }
            return chinese ? "\(group.title(chinese: true))：\(value)" : "\(group.title(chinese: false)): \(value)"
        }
        let heading = chinese ? zh("行程設定") : "Trip brief"
        return ([heading] + lines).joined(separator: "\n")
    }
}
