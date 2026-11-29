import { assertEquals, assertFalse, assert } from "@std/assert";
import { validateItinerary, applyWeatherRules } from "./validate.ts";
import { fallbackPlan } from "./fallback.ts";
import type { Candidate } from "./candidates.ts";
import type { PlanRequest } from "./prompt.ts";
import type { HkoWeather } from "../_shared/hko.ts";

const candidates: Candidate[] = [
  {
    id: "p1",
    kind: "poi",
    category: "heritage",
    name_en: "Tai Kwun",
    name_zh: "大館",
    tags: ["history"],
    lat: 22.28,
    lon: 114.15,
    indoor: true,
    kid_friendly: false,
    step_free: true,
    typical_dwell_min: 40,
    district_code: "CW",
    quality_score: 0.9,
  },
  {
    id: "a1",
    kind: "amenity",
    category: "toilet",
    name_en: "Toilet",
    name_zh: null,
    tags: ["toilet"],
    lat: 22.28,
    lon: 114.15,
    indoor: true,
    kid_friendly: false,
    step_free: true,
    typical_dwell_min: 5,
    district_code: "CW",
    quality_score: 0.2,
  },
];

const req: PlanRequest = {
  start: { lat: 22.28, lon: 114.15 },
  start_time: "2026-09-26T10:00:00+08:00",
  duration_hours: 2,
  interests: ["history"],
  group_type: "solo",
  modes: ["walk"],
  language: "en",
};

Deno.test("validate rejects unknown poi ids", () => {
  const result = validateItinerary({
    title: "x",
    summary: "y",
    stops: [{ poi_id: "nope", dwell_min: 30, why: "a", tip: "b", amenity_ids: [] }],
    hop_modes: [],
    safety_notes: [],
  }, candidates, req);
  assertFalse(result.ok);
  if (!result.ok) {
    assert(result.reasons.some((r) => r.startsWith("unknown_poi")));
  }
});

Deno.test("validate accepts known candidates", () => {
  const result = validateItinerary({
    title: "Walk",
    summary: "Nice",
    stops: [{ poi_id: "p1", dwell_min: 50, why: "a", tip: "b", amenity_ids: ["a1"] }],
    hop_modes: [],
    safety_notes: [],
  }, candidates, req);
  assert(result.ok);
});

Deno.test("fallback only uses candidate ids", () => {
  const plan = fallbackPlan(req, candidates, []);
  assert(plan.stops.length > 0);
  for (const s of plan.stops) {
    assertEquals(candidates.some((c) => c.id === s.poi_id), true);
  }
});

Deno.test("weather rules refuse typhoon 8+", () => {
  const weather: HkoWeather = {
    temperature_c: 26,
    humidity: 90,
    warnings: { WTCSGNL: { code: "TC8NE" } },
    fetched_at: new Date().toISOString(),
    raw: {},
  };
  const rules = applyWeatherRules(weather, "en");
  assert(rules.refuseOutdoor);
  assert(rules.notice);
});

Deno.test("weather rules refuse black rain", () => {
  const weather: HkoWeather = {
    temperature_c: 26,
    humidity: 95,
    warnings: { WRAIN: { code: "WRAINB" } },
    fetched_at: new Date().toISOString(),
    raw: {},
  };
  assert(applyWeatherRules(weather, "zh-HK").refuseOutdoor);
});

Deno.test("hot weather biases indoor", () => {
  const weather: HkoWeather = {
    temperature_c: 34,
    humidity: 70,
    warnings: { WHOT: { code: "WHOT" } },
    fetched_at: new Date().toISOString(),
    raw: {},
  };
  const rules = applyWeatherRules(weather, "en");
  assertFalse(rules.refuseOutdoor);
  assert(rules.biases.includes("prefer_ac"));
});
