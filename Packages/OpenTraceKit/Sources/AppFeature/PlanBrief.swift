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
        case company, people, purpose, personality, pace, activities
        case time, length, area, setting, budget
        case avoid, motion, eat, comfort, transport

        var id: Self { self }

        var multi: Bool {
            switch self {
            case .activities, .transport, .comfort, .eat, .avoid, .motion: true
            default: false
            }
        }

        /// Preferences the route can do without. Who, why, when, how long and where cannot be skipped.
        var optional: Bool {
            switch self {
            case .company, .people, .purpose, .time, .length, .area: false
            default: true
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
            case .personality: chinese ? zh("性格") : "Personality"
            case .activities: chinese ? zh("喜歡做的事") : "What you enjoy"
            case .setting: chinese ? zh("室內或戶外") : "Inside or outside"
            case .budget: chinese ? zh("每人預算") : "Budget per person"
            case .transport: chinese ? zh("交通") : "Getting around"
            case .pace: chinese ? zh("節奏") : "Pace"
            case .comfort: chinese ? zh("舒適") : "Comfort"
            case .eat: chinese ? zh("想吃") : "Want to eat"
            case .avoid: chinese ? zh("不吃") : "Don't eat"
            case .motion: chinese ? zh("會不會暈") : "Motion sickness"
            }
        }

        /// The question asked for this group in the guide card.
        func question(chinese: Bool) -> String {
            switch self {
            case .company: chinese ? zh("告訴我同行的人是誰，我就能更準確地為你推薦路線！") : "Who's coming with you? I'll match the route to them."
            case .people: chinese ? zh("一共有多少人？") : "How many of you are going?"
            case .purpose: chinese ? zh("這次出行是為了甚麼？") : "What's this trip for?"
            case .personality: chinese ? zh("你們是怎樣的人？") : "What are you like?"
            case .pace: chinese ? zh("想用怎樣的節奏走？") : "What pace suits you?"
            case .activities: chinese ? zh("你們喜歡做甚麼？") : "What do you enjoy?"
            case .time: chinese ? zh("打算甚麼時段出發？") : "When do you want to go?"
            case .length: chinese ? zh("打算玩多久？") : "How long do you have?"
            case .area: chinese ? zh("想去哪一區？") : "Which area?"
            case .setting: chinese ? zh("想在室內還是戶外？") : "Inside or outside?"
            case .budget: chinese ? zh("每人預算大約多少？") : "Roughly what can each person spend?"
            case .avoid: chinese ? zh("有甚麼不吃？") : "Anything you don't eat?"
            case .motion: chinese ? zh("會不會暈車或暈船？") : "Do you get carsick or seasick?"
            case .eat: chinese ? zh("想吃甚麼？") : "What do you want to eat?"
            case .comfort: chinese ? zh("沿途需要甚麼？") : "What do you need on the way?"
            case .transport: chinese ? zh("想怎樣前往？") : "How do you want to get around?"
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
                choice("partner", "Couple", "情侶", "heart.fill"),
                choice("friends", "Friends", "朋友", "person.2.fill"),
                choice("kids", "Family with kids", "帶小朋友", "figure.and.child.holdinghands"),
                choice("seniors", "Parents or seniors", "父母或長者", "figure.walk"),
                choice("colleagues", "Colleagues", "同事", "briefcase.fill"),
            ]
            case .purpose: [
                choice("sightseeing", "Sightseeing", "觀光", "binoculars.fill"),
                choice("photos", "Photos", "拍照", "camera.fill"),
                choice("food", "Food crawl", "搵食", "fork.knife"),
                choice("shopping", "Shopping", "購物", "bag.fill"),
                choice("hangout", "Hang out", "閒逛聚會", "bubble.left.and.bubble.right.fill"),
                choice("nightout", "Night out", "夜遊", "moon.stars.fill"),
                choice("rainy", "Rainy day", "雨天", "cloud.rain.fill"),
                choice("firsttime", "First time in Hong Kong", "第一次來香港", "star.fill"),
                choice("date", "Date", "約會", "heart.fill"),
                choice("family", "Family day", "家庭日", "figure.2.and.child.holdinghands"),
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
                choice("under200", "Under HK$200", "HK$200 以下", "dollarsign"),
                choice("200-500", "HK$200–500", "HK$200–500", "dollarsign.circle"),
                choice("500-1000", "HK$500–1,000", "HK$500–1,000", "dollarsign.circle.fill"),
                choice("1000+", "HK$1,000 or more", "HK$1,000 或以上", "creditcard.fill"),
            ]
            case .transport: [
                choice("walk", "Walk only", "只步行", "figure.walk"),
                choice("mtr", "MTR is fine", "可以搭港鐵", "tram.fill"),
                choice("bus", "Bus is fine", "可以搭巴士", "bus.fill"),
            ]
            case .personality: [
                choice("quiet", "Quiet, we take it slow", "喜歡安靜，想慢慢走", "speaker.slash.fill"),
                choice("curious", "Curious, we like to explore", "好奇，喜歡探索", "binoculars.fill"),
                choice("foodie", "Food comes first", "以吃為先", "fork.knife"),
                choice("photos", "We're here for photos", "為了拍照", "camera.fill"),
                choice("active", "We like to keep moving", "喜歡一直走", "figure.walk"),
                choice("comfort", "Comfort comes first", "以舒適為先", "chair.fill"),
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
            case .motion: [
                choice("fine", "No problem", "不會暈", "checkmark.circle.fill"),
                choice("car", "Gets carsick, avoid buses", "容易暈車，避開巴士", "car.fill"),
                choice("sea", "Gets seasick, avoid ferries", "容易暈船，避開渡輪", "ferry.fill"),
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
            }
        }
    }

    /// One screen of Plan mode. The questions follow how a route is thought through.
    /// The last screen is the choice table, then a free note.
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
        Step(id: 0, titleEn: "Who's coming, and what for?", titleZh: "和誰一起，為了甚麼？",
             subtitleEn: "Start with the people. The headcount only shows numbers that fit them.", subtitleZh: "先想同行的人。人數只會顯示適合他們的選擇。",
             groups: [.company, .people, .purpose]),
        Step(id: 1, titleEn: "What are you like?", titleZh: "你們是怎樣的人？",
             subtitleEn: "How you and they like to spend a day.", subtitleZh: "你和同行者喜歡怎樣過一天。",
             groups: [.personality, .pace, .activities]),
        Step(id: 2, titleEn: "When do you have time?", titleZh: "你有甚麼時間？",
             subtitleEn: "The route is built around when you start and how long you can stay.", subtitleZh: "路線會按開始的時段和可停留的時間來排。",
             groups: [.time, .length]),
        Step(id: 3, titleEn: "Where, and what's the budget?", titleZh: "去哪裡，預算多少？",
             subtitleEn: "Pick an area, indoors or outdoors, and what each person can spend.", subtitleZh: "選一個地區、室內或戶外，以及每人大約可花多少。",
             groups: [.area, .setting, .budget]),
        Step(id: 4, titleEn: "What should the route avoid?", titleZh: "有甚麼要避開？",
             subtitleEn: "Food you don't eat, motion sickness, and how you like to travel.", subtitleZh: "不吃的食物、會不會暈車，以及沿途想怎樣走。",
             groups: [.avoid, .motion, .eat, .comfort, .transport]),
        Step(id: 5, titleEn: "Here's your trip", titleZh: "這是你的行程",
             subtitleEn: "Check the choices, then add anything the questions missed.", subtitleZh: "核對下面的選擇，再補上問題沒有問到的要求。",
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

    /// Choices that still make sense with what has already been picked.
    func options(for group: Group) -> [Option] {
        group.options.filter { canChoose(group, $0.id) }
    }

    /// A question stays on screen. Solo already means one person, so headcount is not asked.
    func shows(_ group: Group) -> Bool {
        if group == .people, isSelected(.company, "solo") { return false }
        return !options(for: group).isEmpty
    }

    /// Picks in the order the questions ask them.
    var ordered: [Pick] {
        Group.allCases.flatMap { group in
            group.options.filter { isSelected(group, $0.id) }.map { Pick(group: group, option: $0) }
        }
    }

    struct ReviewRow: Identifiable, Equatable {
        var group: Group
        var title: String
        var value: String
        var id: Group { group }
    }

    /// One table row per chosen group, in question order.
    func reviewRows(chinese: Bool) -> [ReviewRow] {
        Group.allCases.compactMap { group in
            let chosen = group.options.filter { isSelected(group, $0.id) }
            guard !chosen.isEmpty else { return nil }
            let value = chosen
                .map { title(of: Pick(group: group, option: $0), chinese: chinese) }
                .joined(separator: chinese ? "、" : ", ")
            return ReviewRow(group: group, title: group.title(chinese: chinese), value: value)
        }
    }

    func hasPick(in group: Group) -> Bool {
        !(picks[group]?.isEmpty ?? true)
    }

    /// Drops every pick in one group, for skipping a question.
    mutating func clear(_ group: Group) {
        picks[group] = []
        if group == .area { nearPlace = nil }
        reconcile(keeping: group)
    }

    mutating func toggle(_ group: Group, _ id: String) {
        if isSelected(group, id) {
            picks[group]?.remove(id)
            if group == .area, id == "near" { nearPlace = nil }
            reconcile(keeping: group)
            return
        }
        if group.multi {
            picks[group, default: []].insert(id)
        } else {
            picks[group] = [id]
            if group == .area { nearPlace = nil }
        }
        switch (group, id) {
        case (.people, let count) where count != "1":
            picks[.company]?.remove("solo")
        case (.transport, "walk"):
            picks[.transport] = ["walk"]
        case (.transport, _):
            picks[.transport]?.remove("walk")
        case (.motion, "fine"):
            picks[.motion] = ["fine"]
        case (.motion, _):
            picks[.motion]?.remove("fine")
        default:
            break
        }
        reconcile(keeping: group)
    }

    /// The latest choice stays. Anything it rules out is dropped, including a headcount that no longer fits.
    private mutating func reconcile(keeping locked: Group) {
        for _ in 0..<4 {
            let before = picks
            enforceHeadcount()
            for group in Group.allCases where group != locked {
                guard let chosen = picks[group], !chosen.isEmpty else { continue }
                let allowed = Set(options(for: group).map(\.id))
                let next = chosen.intersection(allowed)
                if next != chosen { picks[group] = next }
            }
            if picks == before { return }
        }
    }

    private mutating func enforceHeadcount() {
        if isSelected(.company, "solo") {
            picks[.people] = ["1"]
            return
        }
        if isSelected(.company, "partner") {
            let kept = picks[.people, default: []].intersection(["2", "3-4"])
            picks[.people] = kept.isEmpty ? ["2"] : kept
            return
        }
        if picks[.company]?.isEmpty == false {
            picks[.people]?.remove("1")
        }
    }

    func canChoose(_ group: Group, _ id: String) -> Bool {
        switch group {
        case .people:
            return allowedPeople.contains(id)
        case .company:
            if isSelected(.purpose, "date") { return id == "partner" }
            if isSelected(.purpose, "family") { return id != "solo" && id != "colleagues" }
            if isSelected(.purpose, "nightout") { return id != "kids" && id != "seniors" }
            return true
        case .purpose:
            if isSelected(.company, "solo"), id == "date" || id == "family" { return false }
            if isSelected(.company, "partner"), id == "family" { return false }
            if isSelected(.company, "friends"), id == "date" || id == "family" { return false }
            if isSelected(.company, "kids"), id == "date" || id == "nightout" { return false }
            if isSelected(.company, "seniors"), id == "date" || id == "nightout" { return false }
            if isSelected(.company, "colleagues"), id == "date" || id == "family" { return false }
            return true
        case .pace:
            let gentle = isSelected(.company, "kids") || isSelected(.company, "seniors")
                || isSelected(.personality, "quiet") || isSelected(.personality, "comfort")
            if id == "brisk", gentle { return false }
            if id == "slow", isSelected(.personality, "active") { return false }
            return true
        case .time:
            let startsLate = isSelected(.purpose, "nightout") || isSelected(.length, "evening")
            if startsLate, id == "morning" || id == "afternoon" { return false }
            return true
        case .length:
            if id == "evening", isSelected(.time, "morning") || isSelected(.time, "afternoon") { return false }
            return true
        case .setting:
            if id == "outside", isSelected(.purpose, "rainy") { return false }
            return true
        case .transport:
            if id == "bus", isSelected(.motion, "car") { return false }
            return true
        case .area:
            if id == "islands", isSelected(.motion, "sea") { return false }
            return true
        case .eat:
            let skipsSeafood = isSelected(.avoid, "seafood") || isSelected(.avoid, "vegetarian") || isSelected(.avoid, "vegan")
            if id == "seafood", skipsSeafood { return false }
            return true
        default:
            return true
        }
    }

    /// Headcount that still fits the company, and a date.
    private var allowedPeople: Set<String> {
        if isSelected(.company, "solo") { return ["1"] }
        if isSelected(.company, "partner") { return ["2", "3-4"] }
        var allowed: Set<String> = ["1", "2", "3-4", "5-8", "9+"]
        if picks[.company]?.isEmpty == false {
            allowed.remove("1")
        }
        if isSelected(.purpose, "date") {
            allowed.formIntersection(["2", "3-4"])
        }
        return allowed.isEmpty ? ["2"] : allowed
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
            let value = values.joined(separator: chinese ? "、" : ", ")
            return chinese ? "\(group.title(chinese: true))：\(value)" : "\(group.title(chinese: false)): \(value)"
        }
        let heading = chinese ? zh("行程設定") : "Trip brief"
        return ([heading] + lines).joined(separator: "\n")
    }
}
