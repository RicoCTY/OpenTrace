import Foundation
import OSLog

public struct AppConfiguration: Sendable, Equatable {
    public var supabaseURL: URL
    public var supabasePublishableKey: String
    public var sentryDSN: String
    public var telemetryDeckAppID: String
    public var linkDomain: String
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
        sentryDSN: String,
        telemetryDeckAppID: String,
        linkDomain: String,
        environment: String,
        appVersion: String,
        buildNumber: String,
        deepSeekAPIKey: String = "",
        deepSeekModel: String = "deepseek-flash"
    ) {
        self.supabaseURL = supabaseURL
        self.supabasePublishableKey = supabasePublishableKey
        self.sentryDSN = sentryDSN
        self.telemetryDeckAppID = telemetryDeckAppID
        self.linkDomain = linkDomain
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
            sentryDSN: string("SENTRY_DSN", ""),
            telemetryDeckAppID: string("TELEMETRYDECK_APP_ID", ""),
            linkDomain: string("LINK_DOMAIN", "opentrace.example"),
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
        print("OpenTrace [\(level)] \(message)")
        if level == "ERROR" {
            logger.error("\(message, privacy: .public)")
        } else {
            logger.info("\(message, privacy: .public)")
        }
        #endif
    }
}

public protocol Analytics: Sendable {
    func track(_ event: AnalyticsEvent)
}

public struct NoopAnalytics: Analytics {
    public init() {}
    public func track(_ event: AnalyticsEvent) {}
}

public enum AnalyticsEvent: Sendable, Equatable {
    case appLaunched
    case signInStarted(method: String)
    case signInCompleted(method: String)
    case walkStarted
    case walkEnded(minutes: Int, newCells: Int)
    case itineraryRequested(durationHours: Int, mode: String)
    case itineraryCompleted(usedFallback: Bool)
    case itineraryFailed
    case routePublished
    case routeLiked
    case groupCreated(kind: String)
    case amenityOpened(kind: String)
    case aiConsentChanged(granted: Bool)
    case screenViewed(name: String)

    public var name: String {
        switch self {
        case .appLaunched: "app_launched"
        case .signInStarted: "sign_in_started"
        case .signInCompleted: "sign_in_completed"
        case .walkStarted: "walk_started"
        case .walkEnded: "walk_ended"
        case .itineraryRequested: "itinerary_requested"
        case .itineraryCompleted: "itinerary_completed"
        case .itineraryFailed: "itinerary_failed"
        case .routePublished: "route_published"
        case .routeLiked: "route_liked"
        case .groupCreated: "group_created"
        case .amenityOpened: "amenity_opened"
        case .aiConsentChanged: "ai_consent_changed"
        case .screenViewed: "screen_viewed"
        }
    }

    public var parameters: [String: String] {
        switch self {
        case .signInStarted(let method), .signInCompleted(let method):
            ["method": method]
        case .walkEnded(let minutes, let newCells):
            ["minutes": String(minutes), "new_cells": String(newCells)]
        case .itineraryRequested(let hours, let mode):
            ["duration_hours": String(hours), "mode": mode]
        case .itineraryCompleted(let usedFallback):
            ["fallback": usedFallback ? "1" : "0"]
        case .groupCreated(let kind), .amenityOpened(let kind):
            ["kind": kind]
        case .aiConsentChanged(let granted):
            ["granted": granted ? "1" : "0"]
        case .screenViewed(let name):
            ["screen": name]
        default:
            [:]
        }
    }
}

public protocol CrashReporter: Sendable {
    func start(configuration: AppConfiguration)
    func record(_ error: Error)
    func record(message: String)
}

public struct NoopCrashReporter: CrashReporter {
    public init() {}
    public func start(configuration: AppConfiguration) {}
    public func record(_ error: Error) {}
    public func record(message: String) {}
}

public enum AppLink: Sendable, Equatable {
    case invite(code: String)
    case route(id: String)
    case unknown
}

public enum DeepLinkParser {
    public static func parse(_ url: URL) -> AppLink {
        let parts = url.path.split(separator: "/").map(String.init)
        if url.scheme == "opentrace" {
            if url.host == "invite", let code = parts.first ?? url.path.replacingOccurrences(of: "/", with: "").nilIfEmpty {
                return .invite(code: code)
            }
            if url.host == "r", let id = parts.first { return .route(id: id) }
        }
        if parts.count >= 2, parts[0] == "invite" { return .invite(code: parts[1]) }
        if parts.count >= 2, parts[0] == "r" { return .route(id: parts[1]) }
        return .unknown
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
