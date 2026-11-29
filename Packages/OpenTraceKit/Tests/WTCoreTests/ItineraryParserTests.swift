import XCTest
@testable import WTCore

final class ItineraryParserTests: XCTestCase {
    private let taiKwun = CatalogPlace(
        id: "poi-tai-kwun",
        nameEn: "Tai Kwun",
        nameZh: "大館",
        category: "history",
        latitude: 22.2815,
        longitude: 114.154
    )
    private let pmq = CatalogPlace(
        id: "poi-pmq",
        nameEn: "PMQ",
        nameZh: "元創方",
        category: "hidden_gems",
        latitude: 22.2835,
        longitude: 114.1515
    )

    func testDropsUnknownIDsAndKeepsCatalogCoordinates() {
        let raw = """
        ```json
        {
          "title": "Central courtyards",
          "summary": "Two compounds and a courtyard.",
          "stops": [
            {"poi_id": "poi-tai-kwun", "dwell_min": 40, "why": "Courtyards", "tip": "Go early", "latitude": 1, "longitude": 2},
            {"poi_id": "poi-pmq", "dwell_min": 30.4, "why": "Shops", "tip": "Stairs"},
            {"poi_id": "poi-tai-kwun", "dwell_min": 15, "why": "Again", "tip": "Skip"},
            {"poi_id": "not-a-place", "dwell_min": 15, "why": "Nope", "tip": "Nope"}
          ],
          "legs": [
            {"mode": "walk", "minutes": 12, "instruction": "Walk up Hollywood Road"},
            {"mode": "bus", "minutes": 5, "instruction": "This extra hop is dropped"}
          ],
          "safety_notes": ["Bring water"]
        }
        ```
        """

        guard case .plan(let plan) = ItineraryParser.parse(raw, catalog: [taiKwun, pmq]) else {
            return XCTFail("Expected a plan")
        }

        XCTAssertEqual(plan.title, "Central courtyards")
        XCTAssertEqual(plan.stops.map(\.id), ["poi-tai-kwun", "poi-pmq"])
        XCTAssertEqual(plan.stops[0].latitude, 22.2815)
        XCTAssertEqual(plan.stops[0].longitude, 114.154)
        XCTAssertEqual(plan.stops[0].dwellMin, 40)
        XCTAssertEqual(plan.stops[1].dwellMin, 30)
        XCTAssertEqual(plan.legs.count, 1)
        XCTAssertEqual(plan.legs[0].mode, "walk")
        XCTAssertEqual(plan.legs[0].minutes, 12)
        XCTAssertEqual(plan.legs[0].instruction, "Walk up Hollywood Road")
        XCTAssertEqual(plan.safetyNotes, ["Bring water"])
    }

    func testMissingLegsStillConnectKeptStops() {
        let raw = """
        {"title":"A short walk","summary":"","stops":[{"poi_id":"poi-tai-kwun"},{"poi_id":"poi-pmq"}],"legs":[]}
        """
        guard case .plan(let plan) = ItineraryParser.parse(raw, catalog: [taiKwun, pmq]) else {
            return XCTFail("Expected a plan")
        }
        XCTAssertEqual(plan.stops.map(\.id), ["poi-tai-kwun", "poi-pmq"])
        XCTAssertEqual(plan.legs.count, 1)
        XCTAssertEqual(plan.legs[0].mode, "walk")
        XCTAssertGreaterThan(plan.legs[0].minutes, 0)
        XCTAssertEqual(plan.legs[0].instruction, "")
    }

    func testParsesSeveralPlans() {
        let raw = """
        {"plans":[
          {"title":"One","summary":"A","stops":[{"poi_id":"poi-tai-kwun"}],"legs":[]},
          {"title":"Two","summary":"B","stops":[{"poi_id":"poi-pmq"}],"legs":[]},
          {"title":"","summary":"Dropped","stops":[{"poi_id":"poi-tai-kwun"}],"legs":[]}
        ]}
        """
        let plans = ItineraryParser.parseMany(raw, catalog: [taiKwun, pmq])
        XCTAssertEqual(plans.map(\.title), ["One", "Two"])
        XCTAssertEqual(plans[0].stops.map(\.id), ["poi-tai-kwun"])
        XCTAssertEqual(plans[1].stops.map(\.id), ["poi-pmq"])
    }

    func testUnknownPlacesDoNotInventARoute() {
        let raw = """
        {"title":"Nowhere","summary":"Nothing matched","stops":[{"poi_id":"made-up","dwell_min":20,"why":"","tip":""}],"legs":[]}
        """
        XCTAssertEqual(ItineraryParser.parse(raw, catalog: [taiKwun]), .noMatch)
    }

    func testPlainTextIsUnreadable() {
        XCTAssertEqual(ItineraryParser.parse("I would start at the harbour.", catalog: [taiKwun]), .unreadable)
    }

    func testParsesBilingualFieldsAndLocalizes() {
        let raw = """
        {
          "title": "Central Heritage Walk",
          "title_zh": "中環歷史散步",
          "summary": "Explore two restored landmarks.",
          "summary_zh": "漫步兩個活化歷史地標。",
          "stops": [
            {
              "poi_id": "poi-tai-kwun",
              "dwell_min": 45,
              "why": "Historic courtyards",
              "why_zh": "歷史庭院與展覽",
              "tip": "Go in the morning",
              "tip_zh": "早上人流較少"
            },
            {
              "poi_id": "poi-pmq",
              "dwell_min": 30,
              "why": "Local design shops",
              "why_zh": "本地設計小店",
              "tip": "Check the courtyard market",
              "tip_zh": "留意中庭市集"
            }
          ],
          "legs": [
            {
              "mode": "walk",
              "minutes": 8,
              "instruction": "Walk up Hollywood Road",
              "instruction_zh": "沿荷李活道步行前往"
            }
          ],
          "safety_notes": ["Wear comfortable shoes"],
          "safety_notes_zh": ["建議穿著舒適步鞋"]
        }
        """

        guard case .plan(let plan) = ItineraryParser.parse(raw, catalog: [taiKwun, pmq]) else {
            return XCTFail("Expected a bilingual plan")
        }

        XCTAssertTrue(plan.isBilingual)
        XCTAssertEqual(plan.localizedTitle(chinese: false), "Central Heritage Walk")
        XCTAssertEqual(plan.localizedTitle(chinese: true), zh("中環歷史散步"))
        XCTAssertEqual(plan.localizedSummary(chinese: false), "Explore two restored landmarks.")
        XCTAssertEqual(plan.localizedSummary(chinese: true), zh("漫步兩個活化歷史地標。"))
        XCTAssertEqual(plan.stops[0].localizedWhy(chinese: false), "Historic courtyards")
        XCTAssertEqual(plan.stops[0].localizedWhy(chinese: true), zh("歷史庭院與展覽"))
        XCTAssertEqual(plan.stops[0].localizedTip(chinese: false), "Go in the morning")
        XCTAssertEqual(plan.stops[0].localizedTip(chinese: true), zh("早上人流較少"))
        XCTAssertEqual(plan.legs[0].localizedInstruction(chinese: false), "Walk up Hollywood Road")
        XCTAssertEqual(plan.legs[0].localizedInstruction(chinese: true), zh("沿荷李活道步行前往"))
        XCTAssertEqual(plan.localizedSafetyNotes(chinese: false), ["Wear comfortable shoes"])
        XCTAssertEqual(plan.localizedSafetyNotes(chinese: true), [zh("建議穿著舒適步鞋")])
    }

    func testAcceptsIDFallbackAndMoreThanEightStops() {
        let places = (1...10).map { index in
            CatalogPlace(
                id: "poi-\(index)",
                nameEn: "Spot \(index)",
                nameZh: "地點\(index)",
                category: "views",
                latitude: 22.28 + Double(index) * 0.001,
                longitude: 114.15 + Double(index) * 0.001
            )
        }
        let stopsJSON = places.map { #"{"id":"\#($0.id)","dwell_min":20,"why":"Nice","tip":"Go"}"# }.joined(separator: ",")
        let raw = #"{"title":"Long Walk","summary":"Ten stops","stops":[\#(stopsJSON)],"legs":[]}"#
        guard case .plan(let plan) = ItineraryParser.parse(raw, catalog: places) else {
            return XCTFail("Expected a 10-stop plan")
        }
        XCTAssertEqual(plan.stops.count, 10)
        XCTAssertEqual(plan.legs.count, 9)
    }
}
