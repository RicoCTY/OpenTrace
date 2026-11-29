import type { Candidate } from "./candidates.ts";
import type { PlanRequest } from "./prompt.ts";
import type { ModelItinerary } from "./validate.ts";

function scoreCandidate(c: Candidate, req: PlanRequest, biases: string[]): number {
  let score = c.quality_score * 10;
  for (const interest of req.interests) {
    if (c.tags.map((t) => t.toLowerCase()).includes(interest.toLowerCase())) score += 3;
    if (c.category.toLowerCase().includes(interest.toLowerCase())) score += 2;
  }
  if (req.group_type === "family" && c.kid_friendly) score += 4;
  if ((req.group_type === "seniors" || req.step_free || req.stroller) && c.step_free) score += 4;
  if (req.group_type === "couple" && (c.tags.includes("views") || c.tags.includes("photo"))) {
    score += 3;
  }
  if (biases.includes("prefer_indoor") && c.indoor) score += 5;
  if (biases.includes("prefer_ac") && c.indoor) score += 5;
  if (biases.includes("avoid_hikes") && c.tags.includes("hike")) score -= 10;
  if (biases.includes("avoid_trails") && c.tags.includes("trail")) score -= 10;
  if (biases.includes("avoid_exposed_views") && c.tags.includes("viewpoint")) score -= 5;
  if (c.kind === "amenity") score -= 2;
  return score;
}

/** Deterministic greedy planner — used on timeout, content filter, or budget cut-off. */
export function fallbackPlan(
  req: PlanRequest,
  candidates: Candidate[],
  biases: string[] = [],
): ModelItinerary {
  const poiOnly = candidates.filter((c) => c.kind === "poi");
  const amenities = candidates.filter((c) => c.kind === "amenity");
  const ranked = [...poiOnly].sort(
    (a, b) => scoreCandidate(b, req, biases) - scoreCandidate(a, req, biases),
  );

  const targetMin = Math.round(req.duration_hours * 60);
  const stops: ModelItinerary["stops"] = [];
  let used = 0;
  let lastRest = 0;

  for (const c of ranked) {
    if (used >= targetMin * 0.9) break;
    if (stops.some((s) => s.poi_id === c.id)) continue;

    const dwell = Math.min(c.typical_dwell_min, Math.max(15, targetMin - used));
    const amenity_ids: string[] = [];

    if (
      (req.group_type === "family" || biases.includes("rest_stops")) &&
      used - lastRest >= 45
    ) {
      const rest = amenities.find((a) =>
        a.category === "toilet" || a.category === "seating" || a.category === "ac_indoor"
      );
      if (rest) {
        amenity_ids.push(rest.id);
        lastRest = used;
      }
    }

    stops.push({
      poi_id: c.id,
      dwell_min: dwell,
      why: req.language === "zh-HK" ? "根據興趣與天氣選出的推薦地點" : "Picked for your interests and conditions",
      tip: req.language === "zh-HK" ? "請留意開放時間與人流。" : "Check opening hours and crowds.",
      amenity_ids,
    });
    used += dwell;
    if (stops.length >= 8) break;
  }

  const hop_modes = stops.slice(1).map(() => "any" as const);

  return {
    title: req.language === "zh-HK" ? "經典步行計劃" : "Classic walking plan",
    summary: req.language === "zh-HK"
      ? "系統備用規劃（未使用 AI 額度）。"
      : "Fallback plan generated without using an AI credit.",
    stops,
    hop_modes,
    safety_notes: biases.includes("prefer_indoor")
      ? [req.language === "zh-HK" ? "天氣欠佳，已偏向室內地點。" : "Weather bias: prefer indoor stops."]
      : [],
  };
}
