import Foundation
import WTCore

/// Crash reporting and analytics wrappers. Sentry and TelemetryDeck are wired in a later step;
/// this build records nothing so the first screen can run without those downloads.
public struct SentryCrashReporter: CrashReporter {
    public init() {}
    public func start(configuration: AppConfiguration) {}
    public func record(_ error: Error) { Log.error(error.localizedDescription) }
    public func record(message: String) { Log.error(message) }
}

public struct TelemetryDeckAnalytics: Analytics {
    public init(appID: String) {}
    public func track(_ event: AnalyticsEvent) {}
}
