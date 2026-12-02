import Foundation
import WTCore

struct HKOWeatherClient: Sendable {
    func current(language: String) async -> WeatherSnapshot {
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
