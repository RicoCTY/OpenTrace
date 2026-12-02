import Foundation
import OSLog

public struct AppConfiguration: Sendable, Equatable {
    public var supabaseURL: URL
    public var supabasePublishableKey: String
    public var environment: String
    public var appVersion: String
    public var buildNumber: String
    public var deepSeekAPIKey: String
    public var deepSeekModel: String

    public var usesPlaceholderBackend: Bool {
        supabaseURL.host?.contains("placeholder") == true || supabasePublishableKey.contains("placeholder")
    }

    public init(
        supabaseURL: URL,
        supabasePublishableKey: String,
        environment: String,
        appVersion: String,
        buildNumber: String,
        deepSeekAPIKey: String = "",
        deepSeekModel: String = "deepseek-flash"
    ) {
        self.supabaseURL = supabaseURL
        self.supabasePublishableKey = supabasePublishableKey
        self.environment = environment
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.deepSeekAPIKey = deepSeekAPIKey
        self.deepSeekModel = deepSeekModel
    }

    public static func load(bundle: Bundle = .main) -> AppConfiguration {
        let info = bundle.infoDictionary ?? [:]
        func string(_ key: String, _ fallback: String) -> String {
            let value = info[key] as? String
            if let value, !value.isEmpty, !value.hasPrefix("$(") { return value }
            return fallback
        }
        let urlString = string("SUPABASE_URL", "https://placeholder.supabase.co")
        return AppConfiguration(
            supabaseURL: URL(string: urlString) ?? URL(string: "https://placeholder.supabase.co")!,
            supabasePublishableKey: string("SUPABASE_PUBLISHABLE_KEY", "sb_publishable_placeholder"),
            environment: string("APP_ENVIRONMENT", "debug"),
            appVersion: bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0",
            buildNumber: bundle.infoDictionary?["CFBundleVersion"] as? String ?? "1",
            deepSeekAPIKey: string("DEEPSEEK_API_KEY", ""),
            deepSeekModel: string("DEEPSEEK_MODEL", "deepseek-flash")
        )
    }
}

public enum Log: Sendable {
    private static let logger = Logger(subsystem: "io.github.ricocty.opentrace", category: "app")

    public static func info(_ message: String) { write("INFO", message) }
    public static func error(_ message: String) { write("ERROR", message) }

    private static func write(_ level: String, _ message: String) {
        #if DEBUG
        if level == "ERROR" {
            logger.error("\(message, privacy: .public)")
        } else {
            logger.info("\(message, privacy: .public)")
        }
        #endif
    }
}
