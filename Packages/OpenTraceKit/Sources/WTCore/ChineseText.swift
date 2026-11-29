import Foundation

/// Chinese copy is written once in standard written Traditional Chinese and converted to
/// Simplified on devices whose app language is Simplified Chinese.
public enum ChineseScript {
    /// iOS relaunches the app when its language changes, so this can be read once.
    public static let prefersSimplified: Bool = {
        let language = Locale.current.language
        guard language.languageCode == .chinese else { return false }
        return language.maximalIdentifier.contains("Hans")
    }()

    public static var dateLocaleIdentifier: String {
        prefersSimplified ? "zh_Hans_CN" : "zh_Hant_HK"
    }

    /// Hong Kong Observatory open data language code.
    public static var weatherLanguage: String {
        prefersSimplified ? "zh-CN" : "zh-HK"
    }

    /// How the AI should write when replying in Chinese.
    public static var aiLanguage: String {
        prefersSimplified
            ? "Simplified Chinese, using standard written Chinese (not Cantonese colloquial wording)"
            : "Traditional Chinese as written in Hong Kong, using standard written Chinese (not Cantonese colloquial wording such as 嘅, 咗, 喺, 唔)"
    }

    public static var speechLocales: [String] {
        prefersSimplified ? ["zh-CN", "zh-HK", "en-US"] : ["zh-HK", "zh-CN", "en-US"]
    }

    nonisolated(unsafe) private static let cache = NSCache<NSString, NSString>()

    static func simplified(_ text: String) -> String {
        let key = text as NSString
        if let hit = cache.object(forKey: key) { return hit as String }
        let converted = text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
        cache.setObject(converted as NSString, forKey: key)
        return converted
    }

    /// For matching user input or post text against Traditional keywords and place names.
    public static func traditional(_ text: String) -> String {
        text.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? text
    }
}

/// Wrap every user-facing Chinese string: returns it unchanged for Traditional, converted for Simplified.
public func zh(_ text: String) -> String {
    ChineseScript.prefersSimplified ? ChineseScript.simplified(text) : text
}
