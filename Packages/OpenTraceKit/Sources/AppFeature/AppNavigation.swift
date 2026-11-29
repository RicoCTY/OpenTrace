import Foundation
import SwiftUI
import WTCore

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case home, map, ask, routes, you

    var id: String { rawValue }

    func title(chinese: Bool) -> String {
        switch self {
        case .home: chinese ? zh("主頁") : "Home"
        case .map: chinese ? zh("地圖") : "Map"
        case .ask: "AI"
        case .routes: chinese ? zh("收藏地點") : "Saved places"
        case .you: chinese ? zh("我的") : "You"
        }
    }
}

enum AppRoute: Hashable {
    case saves
    case settings
    case appearance
    case account
    case privacy
    case storage
    case about
    case profile
    case chatHistory
    case guide(UUID)
    case note(UUID)
    case photoCredits
}

/// Text handed to the AI tab from elsewhere (an event, a nearby place, a saved post).
struct PromptSeed: Equatable {
    var id = UUID()
    var text: String
}

enum LocalProfile {
    static let nameKey = "opentrace.profile.name"
    static let handleKey = "opentrace.profile.handle"
    static let bioKey = "opentrace.profile.bio"
    static let joinedKey = "opentrace.profile.joined"
    static let showFootprintKey = "opentrace.profile.showFootprint"
    static let avatarTintKey = "opentrace.profile.avatarTint"

    static func shownName(_ stored: String, chinese: Bool) -> String {
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return chinese ? zh("訪客") : "Guest"
    }

    static func shownHandle(_ stored: String) -> String {
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "@", with: "")
        return "@" + (trimmed.isEmpty ? "guest" : trimmed)
    }

    /// Forgets the signed-out account's details on this device.
    static func clear() {
        let defaults = UserDefaults.standard
        for key in [nameKey, handleKey, bioKey, joinedKey, avatarTintKey] { defaults.removeObject(forKey: key) }
    }

    static func markJoinedIfNeeded() {
        let defaults = UserDefaults.standard
        if defaults.double(forKey: joinedKey) == 0 {
            defaults.set(Date().timeIntervalSince1970, forKey: joinedKey)
        }
    }

    static func joinedLine(_ stamp: Double, chinese: Bool) -> String {
        let date = stamp > 0 ? Date(timeIntervalSince1970: stamp) : Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: chinese ? ChineseScript.dateLocaleIdentifier : "en_US_POSIX")
        formatter.dateFormat = chinese ? zh("yyyy年M月") : "MMMM yyyy"
        let text = formatter.string(from: date)
        return chinese ? zh("\(text)加入") : "Joined \(text)"
    }
}

extension Locale {
    var prefersChinese: Bool { language.languageCode == .chinese }
}

enum RelativeTime {
    static func short(_ date: Date, chinese: Bool) -> String {
        let seconds = max(0, Date().timeIntervalSince(date))
        if seconds < 60 { return chinese ? zh("剛剛") : "now" }
        if seconds < 3_600 { return chinese ? zh("\(Int(seconds / 60))分鐘") : "\(Int(seconds / 60))m" }
        if seconds < 86_400 { return chinese ? zh("\(Int(seconds / 3_600))小時") : "\(Int(seconds / 3_600))h" }
        let calendar = Calendar.current
        if calendar.isDateInYesterday(date) { return chinese ? zh("昨天") : "Yesterday" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: chinese ? ChineseScript.dateLocaleIdentifier : "en_US_POSIX")
        formatter.dateFormat = seconds < 6 * 86_400 ? "EEEE" : "d/M/yyyy"
        return formatter.string(from: date)
    }
}
