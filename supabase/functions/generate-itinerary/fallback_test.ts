import { assertEquals } from "@std/assert";
import { fallbackPlan } from "./fallback.ts";
import type { Candidate } from "./candidates.ts";
import type { PlanRequest } from "./prompt.ts";

const candidates: Candidate[] = [
  {
    id: "p1",
    kind: "poi",
    category: "views",
    name_en: "Peak",
    name_zh: null,
    tags: ["views", "photo"],
    lat: 22.27,
    lon: 114.15,
    indoor: false,
    kid_friendly: false,
    step_free: false,
    typical_dwell_min: 45,
    district_code: "CW",
    quality_score: 0.9,
  },
  {
    id: "p2",
    kind: "poi",
    category: "shopping",
    name_en: "Mall",
    name_zh: null,
    tags: ["shopping"],
    lat: 22.28,
    lon: 114.16,
    indoor: true,
    kid_friendly: true,
    step_free: true,
    typical_dwell_min: 30,
    district_code: "CW",
    quality_score: 0.7,
  },
];

Deno.test("fallback prefers indoor under bias", () => {
  const req: PlanRequest = {
    start: { lat: 22.28, lon: 114.16 },
    start_time: "2026-09-26T11:00:00+08:00",
    duration_hours: 2,
    interests: ["shopping"],
    group_type: "solo",
    modes: ["walk"],
    language: "en",
  };
  const plan = fallbackPlan(req, candidates, ["prefer_indoor"]);
  assertEquals(plan.stops[0]?.poi_id, "p2");
});

Deno.test("fallback couples lean views", () => {
  const req: PlanRequest = {
    start: { lat: 22.28, lon: 114.16 },
    start_time: "2026-09-26T11:00:00+08:00",
    duration_hours: 2,
    interests: ["views"],
    group_type: "couple",
    modes: ["walk"],
    language: "en",
  };
  const plan = fallbackPlan(req, candidates, []);
  assertEquals(plan.stops.length > 0, true);
});
