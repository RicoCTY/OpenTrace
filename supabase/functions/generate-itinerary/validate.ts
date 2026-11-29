import type { Candidate } from "./candidates.ts";
import type { HkoWeather } from "../_shared/hko.ts";
import { isBlackRain, typhoonSignalLevel } from "../_shared/hko.ts";
import type { PlanRequest } from "./prompt.ts";

export type ModelItinerary = {
  title: string;
  summary: string;
  stops: Array<{
    poi_id: string;
    dwell_min: number;
    why: string;
    tip: string;
    amenity_ids: string[];
  }>;
  hop_modes: Array<"walk" | "mtr" | "bus" | "any">;
  safety_notes: string[];
};

export type ValidationResult =
  | { ok: true; itinerary: ModelItinerary }
  | { ok: false; reasons: string[] };

export function applyWeatherRules(
  weather: HkoWeather,
  language: "en" | "zh-HK",
): { refuseOutdoor: boolean; biases: string[]; notice?: string } {
  const warnings = weather.warnings;
  const level = typhoonSignalLevel(warnings);
  const black = isBlackRain(warnings);

  if (level >= 8 || black) {
    return {
      refuseOutdoor: true,
      biases: [],
      notice: language === "zh-HK"
        ? "目前有八號或以上熱帶氣旋警告信號／黑色暴雨警告，不宜戶外行程。請待天氣好轉後再計劃。"
        : "Typhoon signal 8+ or black rainstorm warning is in force. Outdoor plans are suspended.",
    };
  }

  const biases: string[] = [];
  const codes = Object.keys(warnings ?? {});
  if (codes.some((c) => c.startsWith("WRAIN") || warnings[c]?.code?.startsWith("WRAIN"))) {
    biases.push("prefer_indoor", "shorter_walks", "rest_stops");
  }
  if (warnings["WHOT"] || codes.includes("WHOT")) {
    biases.push("prefer_ac", "rest_stops", "shorter_walks");
  }
  if (warnings["WTS"] || codes.includes("WTS")) {
    biases.push("avoid_exposed_views", "avoid_hikes");
  }
  if (warnings["WL"] || codes.includes("WL")) {
    biases.push("avoid_trails");
  }

  return { refuseOutdoor: false, biases };
}

export function validateItinerary(
  raw: unknown,
  candidates: Candidate[],
  req: PlanRequest,
): ValidationResult {
  const reasons: string[] = [];
  if (!raw || typeof raw !== "object") {
    return { ok: false, reasons: ["not_an_object"] };
  }

  const itinerary = raw as ModelItinerary;
  const candidateIds = new Set(candidates.map((c) => c.id));
  const amenityIds = new Set(
    candidates.filter((c) => c.kind === "amenity").map((c) => c.id),
  );

  if (typeof itinerary.title !== "string" || !itinerary.title.trim()) {
    reasons.push("missing_title");
  }
  if (typeof itinerary.summary !== "string") reasons.push("missing_summary");
  if (!Array.isArray(itinerary.stops) || itinerary.stops.length === 0) {
    reasons.push("no_stops");
  }
  if (!Array.isArray(itinerary.hop_modes)) reasons.push("missing_hop_modes");
  if (!Array.isArray(itinerary.safety_notes)) reasons.push("missing_safety_notes");

  const seen = new Set<string>();
  let totalDwell = 0;
  for (const stop of itinerary.stops ?? []) {
    if (!candidateIds.has(stop.poi_id)) {
      reasons.push(`unknown_poi:${stop.poi_id}`);
    }
    if (seen.has(stop.poi_id)) reasons.push(`duplicate_poi:${stop.poi_id}`);
    seen.add(stop.poi_id);
    if (typeof stop.dwell_min !== "number" || stop.dwell_min <= 0) {
      reasons.push(`bad_dwell:${stop.poi_id}`);
    } else {
      totalDwell += stop.dwell_min;
    }
    for (const aid of stop.amenity_ids ?? []) {
      if (!amenityIds.has(aid) && !candidateIds.has(aid)) {
        reasons.push(`unknown_amenity:${aid}`);
      }
    }
  }

  const targetMin = req.duration_hours * 60;
  if (totalDwell > 0 && Math.abs(totalDwell - targetMin) / targetMin > 0.15) {
    // Allow hop/transit slack: only fail if dwell alone is wildly off by >50%
    if (Math.abs(totalDwell - targetMin) / targetMin > 0.5) {
      reasons.push("duration_out_of_range");
    }
  }

  if ((itinerary.hop_modes?.length ?? 0) !== Math.max(0, (itinerary.stops?.length ?? 0) - 1)) {
    // Soft: pad hop_modes rather than hard-fail
    if (Array.isArray(itinerary.stops) && itinerary.stops.length > 1) {
      const needed = itinerary.stops.length - 1;
      while (itinerary.hop_modes.length < needed) itinerary.hop_modes.push("any");
      itinerary.hop_modes = itinerary.hop_modes.slice(0, needed);
    }
  }

  const hard = reasons.filter((r) =>
    r.startsWith("unknown_poi") ||
    r === "no_stops" ||
    r === "not_an_object" ||
    r.startsWith("duplicate_poi")
  );
  if (hard.length) return { ok: false, reasons };

  return { ok: true, itinerary };
}
