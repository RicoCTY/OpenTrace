import Foundation
import WTCore

/// The trip choices picked on the AI tab, sent with the next message as a short brief.
struct PlanBrief: Equatable {
    struct Option: Identifiable, Equatable {
        var id: String
        var en: String
        var zhText: String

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

        var options: [Option] {
            switch self {
            case .area: [
                Option(id: "near", en: "Near me", zhText: "我附近"),
                Option(id: "central", en: "Central / Sheung Wan", zhText: "中環／上環"),
                Option(id: "wanchai", en: "Wan Chai / Causeway Bay", zhText: "灣仔／銅鑼灣"),
                Option(id: "tst", en: "Tsim Sha Tsui / West Kowloon", zhText: "尖沙咀／西九龍"),
                Option(id: "mongkok", en: "Mong Kok", zhText: "旺角"),
                Option(id: "ssp", en: "Sham Shui Po", zhText: "深水埗"),
                Option(id: "kowlooncity", en: "Kowloon City", zhText: "九龍城"),
                Option(id: "shatin", en: "Sha Tin", zhText: "沙田"),
                Option(id: "south", en: "Stanley / Repulse Bay", zhText: "赤柱／淺水灣"),
                Option(id: "saikung", en: "Sai Kung", zhText: "西貢"),
                Option(id: "islands", en: "Lantau / islands", zhText: "大嶼山／離島"),
                Option(id: "anywhere", en: "Anywhere in Hong Kong", zhText: "香港任何地方"),
            ]
            case .length: [
                Option(id: "1h", en: "1 hour", zhText: "1 小時"),
                Option(id: "2h", en: "2 hours", zhText: "2 小時"),
                Option(id: "half", en: "Half day", zhText: "半天"),
                Option(id: "full", en: "Full day", zhText: "一整天"),
                Option(id: "evening", en: "Evening only", zhText: "只在晚上"),
            ]
            case .time: [
                Option(id: "morning", en: "Morning", zhText: "早上"),
                Option(id: "afternoon", en: "Afternoon", zhText: "下午"),
                Option(id: "evening", en: "Evening", zhText: "傍晚"),
                Option(id: "night", en: "Night", zhText: "夜晚"),
            ]
            case .people: [
                Option(id: "1", en: "1 person", zhText: "1 人"),
                Option(id: "2", en: "2 people", zhText: "2 人"),
                Option(id: "3-4", en: "3–4 people", zhText: "3–4 人"),
                Option(id: "5-8", en: "5–8 people", zhText: "5–8 人"),
                Option(id: "9+", en: "9 or more", zhText: "9 人或以上"),
            ]
            case .company: [
                Option(id: "solo", en: "Solo", zhText: "獨自"),
                Option(id: "partner", en: "Partner", zhText: "伴侶"),
                Option(id: "friends", en: "Friends", zhText: "朋友"),
                Option(id: "kids", en: "Family with kids", zhText: "帶小朋友"),
                Option(id: "seniors", en: "Parents or seniors", zhText: "父母或長者"),
                Option(id: "colleagues", en: "Colleagues", zhText: "同事"),
            ]
            case .purpose: [
                Option(id: "date", en: "Date", zhText: "約會"),
                Option(id: "hangout", en: "Hang out", zhText: "閒逛聚會"),
                Option(id: "family", en: "Family day", zhText: "家庭日"),
                Option(id: "sightseeing", en: "Sightseeing", zhText: "觀光"),
                Option(id: "photos", en: "Photos", zhText: "拍照"),
                Option(id: "food", en: "Food crawl", zhText: "搵食"),
                Option(id: "shopping", en: "Shopping", zhText: "購物"),
                Option(id: "firsttime", en: "First time in Hong Kong", zhText: "第一次來香港"),
                Option(id: "rainy", en: "Rainy day", zhText: "雨天"),
                Option(id: "nightout", en: "Night out", zhText: "夜遊"),
            ]
            case .activities: [
                Option(id: "views", en: "Views", zhText: "景觀"),
                Option(id: "history", en: "History", zhText: "歷史"),
                Option(id: "hidden_gems", en: "Hidden gems", zhText: "秘境"),
                Option(id: "photo_spots", en: "Photo spots", zhText: "打卡"),
                Option(id: "food_markets", en: "Markets", zhText: "美食市集"),
                Option(id: "nature", en: "Nature", zhText: "大自然"),
                Option(id: "family", en: "Family", zhText: "親子"),
                Option(id: "shopping", en: "Shopping", zhText: "購物"),
                Option(id: "restaurant", en: "A sit-down meal", zhText: "坐下吃一餐"),
            ]
            case .setting: [
                Option(id: "outside", en: "Mostly outside", zhText: "以戶外為主"),
                Option(id: "inside", en: "Mostly inside or covered", zhText: "以室內或有蓋為主"),
                Option(id: "mix", en: "A mix", zhText: "室內戶外都可以"),
            ]
            case .budget: [
                Option(id: "free", en: "Free", zhText: "免費"),
                Option(id: "low", en: "Under HK$100", zhText: "HK$100 以下"),
                Option(id: "mid", en: "HK$100–300", zhText: "HK$100–300"),
                Option(id: "high", en: "HK$300 or more", zhText: "HK$300 以上"),
                Option(id: "any", en: "No limit", zhText: "不限"),
            ]
            case .transport: [
                Option(id: "walk", en: "Walk only", zhText: "只步行"),
                Option(id: "mtr", en: "MTR is fine", zhText: "可以搭港鐵"),
                Option(id: "bus", en: "Bus is fine", zhText: "可以搭巴士"),
            ]
            case .pace: [
                Option(id: "slow", en: "Slow, with seats", zhText: "慢慢走，有座位"),
                Option(id: "normal", en: "Normal", zhText: "正常"),
                Option(id: "brisk", en: "Keep moving", zhText: "節奏緊湊"),
            ]
            case .comfort: [
                Option(id: "stairs", en: "Few stairs", zhText: "少樓梯"),
                Option(id: "seats", en: "Somewhere to sit", zhText: "有座位"),
                Option(id: "toilets", en: "Toilets", zhText: "有廁所"),
                Option(id: "aircon", en: "Air-con", zhText: "有冷氣"),
                Option(id: "quiet", en: "Quieter streets", zhText: "較清靜"),
            ]
            case .eat: [
                Option(id: "dimsum", en: "Dim sum", zhText: "點心"),
                Option(id: "noodles", en: "Noodles", zhText: "麵食"),
                Option(id: "chachaanteng", en: "Cha chaan teng", zhText: "茶餐廳"),
                Option(id: "seafood", en: "Seafood", zhText: "海鮮"),
                Option(id: "dessert", en: "Dessert", zhText: "甜品"),
                Option(id: "snacks", en: "Street snacks", zhText: "街頭小食"),
                Option(id: "coffee", en: "Coffee", zhText: "咖啡"),
                Option(id: "hotpot", en: "Hotpot", zhText: "火鍋"),
                Option(id: "vegetarian", en: "Vegetarian", zhText: "素食"),
            ]
            case .avoid: [
                Option(id: "beef", en: "No beef", zhText: "不吃牛肉"),
                Option(id: "pork", en: "No pork", zhText: "不吃豬肉"),
                Option(id: "seafood", en: "No seafood", zhText: "不吃海鮮"),
                Option(id: "vegetarian", en: "Vegetarian", zhText: "素食者"),
                Option(id: "vegan", en: "Vegan", zhText: "純素"),
                Option(id: "halal", en: "Halal", zhText: "清真"),
                Option(id: "spicy", en: "No spicy", zhText: "不吃辣"),
                Option(id: "alcohol", en: "No alcohol", zhText: "不喝酒"),
                Option(id: "nuts", en: "Nut allergy", zhText: "果仁過敏"),
            ]
            case .mbti:
                ["INTJ", "INTP", "ENTJ", "ENTP", "INFJ", "INFP", "ENFJ", "ENFP",
                 "ISTJ", "ISFJ", "ESTJ", "ESFJ", "ISTP", "ISFP", "ESTP", "ESFP"]
                    .map { Option(id: $0, en: $0, zhText: $0) }
            }
        }
    }

    /// One screen of Plan mode. The last step has no groups and asks for anything else.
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
        Step(id: 0, titleEn: "Where do you want to go?", titleZh: "想去哪一區？",
             subtitleEn: "Pick an area, or let the AI choose.", subtitleZh: "選一個地區，或交給 AI 決定。",
             groups: [.area]),
        Step(id: 1, titleEn: "When, and for how long?", titleZh: "甚麼時候去？去多久？",
             subtitleEn: "The AI fits the stops to your time.", subtitleZh: "AI 會按時間安排站點。",
             groups: [.time, .length]),
        Step(id: 2, titleEn: "Who's coming?", titleZh: "和誰一起去？",
             subtitleEn: "So the route suits everyone.", subtitleZh: "讓路線適合每一位同行者。",
             groups: [.company, .people]),
        Step(id: 3, titleEn: "What's the trip for?", titleZh: "這次出行的目的是？",
             subtitleEn: "Pick the one that fits best.", subtitleZh: "選最貼近的一項。",
             groups: [.purpose]),
        Step(id: 4, titleEn: "What do you want to do?", titleZh: "想做些甚麼？",
             subtitleEn: "Pick as many as you like.", subtitleZh: "可以選多項。",
             groups: [.activities, .setting]),
        Step(id: 5, titleEn: "What's the budget?", titleZh: "每人預算多少？",
             subtitleEn: "Per person. The AI uses it as a rough guide.", subtitleZh: "以每人計算，AI 會作大概參考。",
             groups: [.budget]),
        Step(id: 6, titleEn: "What do you want to eat?", titleZh: "想吃甚麼？",
             subtitleEn: "Food you don't eat is always kept off the route.", subtitleZh: "你不吃的食物一定不會安排。",
             groups: [.eat, .avoid]),
        Step(id: 7, titleEn: "How do you like to get around?", titleZh: "想怎樣走？",
             subtitleEn: "Transport, pace and comfort on the way.", subtitleZh: "交通、節奏及沿途舒適度。",
             groups: [.transport, .pace, .comfort]),
        Step(id: 8, titleEn: "What's your MBTI?", titleZh: "你的 MBTI 是？",
             subtitleEn: "Optional. Only a style hint, it never changes your other choices.", subtitleZh: "可略過。只作風格參考，不會改變其他設定。",
             groups: [.mbti]),
        Step(id: 9, titleEn: "Anything else?", titleZh: "還有其他要求嗎？",
             subtitleEn: "Add a place or a wish, then plan the route.", subtitleZh: "可加入想去的地方或要求，然後規劃路線。",
             groups: []),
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
