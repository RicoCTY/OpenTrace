import Foundation
import Supabase
import WTCore
import WTPersistence

public struct Backend: Sendable {
    public let configuration: AppConfiguration
    public let client: SupabaseClient?
    public let database: AppDatabase

    public init(configuration: AppConfiguration, database: AppDatabase) {
        self.configuration = configuration
        self.database = database
        if configuration.usesPlaceholderBackend {
            client = nil
        } else {
            client = SupabaseClient(supabaseURL: configuration.supabaseURL, supabaseKey: configuration.supabasePublishableKey)
        }
    }

    public func currentUserID() async -> UUID? {
        guard let client else { return nil }
        return client.auth.currentSession?.user.id
    }

    public func signInWithApple(idToken: String, rawNonce: String) async throws {
        guard let client else { throw BackendError.offline }
        try await client.auth.signInWithIdToken(credentials: .init(provider: .apple, idToken: idToken, nonce: rawNonce))
    }

    public func requestEmailCode(email: String) async throws {
        guard let client else { throw BackendError.offline }
        try await client.auth.signInWithOTP(email: email)
    }

    public func verifyEmailCode(email: String, token: String) async throws {
        guard let client else { throw BackendError.offline }
        try await client.auth.verifyOTP(email: email, token: token, type: .email)
    }

    public func updateProfileName(_ name: String) async {
        guard let client else { return }
        _ = try? await client.auth.update(user: UserAttributes(data: ["display_name": .string(name)]))
    }

    public func invoke<T: Decodable>(_ name: String, body: some Encodable) async throws -> T {
        guard let client else { throw BackendError.offline }
        return try await client.functions.invoke(name, options: FunctionInvokeOptions(body: body))
    }

    public func rpc(_ name: String, params: some Encodable) async throws {
        guard let client else { return }
        try await client.rpc(name, params: params).execute()
    }
}

public enum BackendError: Error, LocalizedError {
    case offline
    case message(String)
    public var errorDescription: String? {
        switch self {
        case .offline: "Sign in needs a network connection."
        case .message(let text): text
        }
    }
}

public struct ConfigService: Sendable {
    private let database: AppDatabase
    private let backend: Backend
    public init(database: AppDatabase, backend: Backend) {
        self.database = database
        self.backend = backend
    }

    public func load() -> AppRemoteConfig {
        if let cached = try? database.value(for: "remote_config"),
           let data = cached.data(using: .utf8),
           let config = try? JSONDecoder().decode(AppRemoteConfig.self, from: data) {
            return config
        }
        if let url = Bundle.module.url(forResource: "DefaultConfig", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let config = try? JSONDecoder().decode(AppRemoteConfig.self, from: data) {
            return config
        }
        return .bundled
    }

    public func refresh(appVersion: String) async -> AppRemoteConfig {
        let installID = (try? database.value(for: "install_id")) ?? UUID().uuidString
        if (try? database.value(for: "install_id")) == nil {
            try? database.setValue(installID, for: "install_id")
        }
        struct Params: Encodable { let app_version: String; let install_id: String }
        struct Payload: Decodable {
            var config: [String: JSONValue]
            var flags: [String: Bool]
        }
        guard backend.client != nil else { return load() }
        do {
            let payload: Payload = try await backend.client!.rpc("get_client_config", params: Params(app_version: appVersion, install_id: installID)).execute().value
            var config = AppRemoteConfig.bundled
            if case let .string(version) = payload.config["min_supported_version"] { config.minSupportedVersion = version }
            if case let .integer(plans) = payload.config["free_monthly_ai_plans"] { config.freeMonthlyAIPlans = plans }
            config.routesEnabled = payload.flags["routes_enabled"] ?? true
            config.togetherEnabled = payload.flags["together_enabled"] ?? true
            config.aiEnabled = payload.flags["ai_enabled"] ?? true
            config.aiApplePOICandidates = payload.flags["ai_apple_poi_candidates"] ?? false
            if let data = try? JSONEncoder().encode(config) {
                try? database.setValue(String(decoding: data, as: UTF8.self), for: "remote_config")
            }
            return config
        } catch {
            Log.error("config refresh failed: \(error.localizedDescription)")
            return load()
        }
    }
}

public struct HKOWeatherClient: Sendable {
    public init() {}
    public func current(language: String) async -> WeatherSnapshot {
        let lang = language == "zh-HK" ? "tc" : language == "zh-CN" ? "sc" : "en"
        async let report = fetch(dataType: "rhrread", lang: lang)
        async let warnings = fetch(dataType: "warnsum", lang: lang)
        let reportJSON = await report
        let warningJSON = await warnings
        let temperature = Self.observatoryTemperature(in: reportJSON)
        var uv: Double?
        if let data = (reportJSON?["uvindex"] as? [String: Any])?["data"] as? [[String: Any]] {
            uv = data.first?["value"] as? Double
        }
        let parsed = Self.warnings(from: warningJSON)
        return WeatherSnapshot(temperatureC: temperature, uvIndex: uv, warnings: parsed, fetchedAt: Date())
    }

    private func fetch(dataType: String, lang: String) async -> [String: Any]? {
        var components = URLComponents(string: "https://data.weather.gov.hk/weatherAPI/opendata/weather.php")!
        components.queryItems = [URLQueryItem(name: "dataType", value: dataType), URLQueryItem(name: "lang", value: lang)]
        guard let url = components.url, let data = try? await URLSession.shared.data(from: url).0 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// Headline temperature is the Hong Kong Observatory reading published on data.gov.hk, not the first station in the list.
    static func observatoryTemperature(in json: [String: Any]?) -> Double? {
        guard let data = (json?["temperature"] as? [String: Any])?["data"] as? [[String: Any]] else { return nil }
        let preferred = ["Hong Kong Observatory", "香港天文台"]
        let station = data.first { preferred.contains($0["place"] as? String ?? "") } ?? data.first
        return doubleValue(station?["value"])
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    static func warnings(from json: [String: Any]?) -> [WeatherWarning] {
        guard let json else { return [] }
        var results: [WeatherWarning] = []
        for (key, value) in json {
            guard let object = value as? [String: Any] else { continue }
            let code = (object["code"] as? String) ?? key
            let name = (object["name"] as? String) ?? key
            let upper = code.uppercased()
            let blocks = upper.hasPrefix("TC") && (Int(upper.dropFirst(2)) ?? 0) >= 8 || upper == "WRAINB" || upper.contains("BLACK")
            let indoor = ["WRAINA", "WRAINR", "WHOT"].contains(upper) || key == "WHOT" || key == "WRAIN"
            if key == "WRAIN" || key == "WTCSGNL" || key == "WHOT" || key == "WTS" || key == "WL" || blocks || indoor {
                results.append(WeatherWarning(code: code, name: name, summary: name, blocksOutdoor: blocks, prefersIndoor: indoor || blocks))
            }
        }
        return results
    }
}

public struct SyncEngine: Sendable {
    let backend: Backend
    let database: AppDatabase
    public init(backend: Backend, database: AppDatabase) {
        self.backend = backend
        self.database = database
    }
    public func pushCells() async {
        guard let hashes = try? database.unsyncedCells(), !hashes.isEmpty else { return }
        struct Params: Encodable { let p_cells: [String]; let p_day: String }
        let day = ISO8601DateFormatter().string(from: Date()).prefix(10)
        do {
            try await backend.rpc("record_cells", params: Params(p_cells: hashes, p_day: String(day)))
            try database.markSynced(hashes)
        } catch {
            Log.error("cell sync failed: \(error.localizedDescription)")
        }
    }
}

enum JSONValue: Decodable {
    case string(String)
    case integer(Int)
    case double(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Int.self) { self = .integer(value) }
        else if let value = try? container.decode(Double.self) { self = .double(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([String: JSONValue].self) { self = .object(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else { self = .null }
    }
}
