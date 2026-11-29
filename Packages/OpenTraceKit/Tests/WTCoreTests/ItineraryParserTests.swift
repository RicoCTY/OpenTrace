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
}
