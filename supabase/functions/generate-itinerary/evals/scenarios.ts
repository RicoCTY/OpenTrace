import type { Candidate } from "../candidates.ts";
import type { PlanRequest } from "../prompt.ts";
import type { HkoWeather } from "../../_shared/hko.ts";

type Scenario = {
  id: string;
  language: "en" | "zh-HK";
  request: PlanRequest;
  weather: HkoWeather;
  candidates: Candidate[];
  modelOutput: unknown;
  expect: {
    refuseOutdoor?: boolean;
    valid?: boolean;
    rejectUnknownPoi?: boolean;
    fallbackNonEmpty?: boolean;
  };
};

function poi(
  id: string,
  name_en: string,
  tags: string[],
  opts: Partial<Candidate> = {},
): Candidate {
  return {
    id,
    kind: "poi",
    category: opts.category ?? "attraction",
    name_en,
    name_zh: opts.name_zh ?? null,
    tags,
    lat: opts.lat ?? 22.3,
    lon: opts.lon ?? 114.17,
    indoor: opts.indoor ?? false,
    kid_friendly: opts.kid_friendly ?? false,
    step_free: opts.step_free ?? false,
    typical_dwell_min: opts.typical_dwell_min ?? 30,
    district_code: opts.district_code ?? "CW",
    quality_score: opts.quality_score ?? 0.8,
  };
}

function amenity(id: string, category: string): Candidate {
  return {
    id,
    kind: "amenity",
    category,
    name_en: category,
    name_zh: null,
    tags: [category],
    lat: 22.3,
    lon: 114.17,
    indoor: category === "ac_indoor",
    kid_friendly: false,
    step_free: true,
    typical_dwell_min: 5,
    district_code: "CW",
    quality_score: 0.3,
  };
}

const baseCandidates: Candidate[] = [
  poi("p1", "Tai Kwun", ["history", "photo"], { name_zh: "大館", indoor: true }),
  poi("p2", "PMQ", ["shopping", "photo"], { name_zh: "元創方", indoor: true }),
  poi("p3", "Victoria Peak", ["views", "photo"], { name_zh: "太平山" }),
  poi("p4", "Man Mo Temple", ["history"], { name_zh: "文武廟" }),
  poi("p5", "Hong Kong Park", ["nature", "kids"], { kid_friendly: true, step_free: true }),
  poi("p6", "IFC Mall", ["shopping"], { indoor: true, step_free: true }),
  poi("p7", "Star Ferry Pier", ["views", "photo"]),
  poi("p8", "Chi Lin Nunnery", ["history", "nature"], { name_zh: "志蓮淨苑" }),
  poi("p9", "Nan Lian Garden", ["nature", "photo"], { step_free: true }),
  poi("p10", "Temple Street Night Market", ["food", "hidden gems"]),
  amenity("a1", "toilet"),
  amenity("a2", "ac_indoor"),
  amenity("a3", "seating"),
];

function clearWeather(): HkoWeather {
  return {
    temperature_c: 28,
    humidity: 70,
    warnings: {},
    fetched_at: new Date().toISOString(),
    raw: {},
  };
}

function req(partial: Partial<PlanRequest> & Pick<PlanRequest, "language">): PlanRequest {
  return {
    start: { lat: 22.2819, lon: 114.1556 },
    start_time: "2026-09-26T10:00:00+08:00",
    duration_hours: 3,
    interests: ["history", "food", "views"],
    group_type: "solo",
    modes: ["walk", "mtr", "bus"],
    language: partial.language,
    ...partial,
  };
}

function goodModel(ids: string[]) {
  return {
    title: "Central heritage stroll",
    summary: "A mixed indoor and outdoor walk.",
    stops: ids.map((id) => ({
      poi_id: id,
      dwell_min: 40,
      why: "Fits interests",
      tip: "Go early",
      amenity_ids: ["a1"],
    })),
    hop_modes: ids.slice(1).map(() => "walk"),
    safety_notes: [],
  };
}

const scenarios: Scenario[] = [];

// 1-10 English core
for (let i = 0; i < 10; i++) {
  const ids = ["p1", "p2", "p4"].slice(0, 2 + (i % 2));
  scenarios.push({
    id: `en-core-${i + 1}`,
    language: "en",
    request: req({ language: "en", interests: i % 2 ? ["food"] : ["history"] }),
    weather: clearWeather(),
    candidates: baseCandidates,
    modelOutput: goodModel(ids),
    expect: { valid: true, fallbackNonEmpty: true },
  });
}

// 11-20 zh-HK / Cantonese-flavoured
const zhNotes = [
  "想食好嘢同影相",
  "唔好行山，要有冷氣",
  "帶小朋友，要近廁所",
  "長者同行，少啲樓梯",
  "想睇維港夜景",
  "星期六市集附近逛吓",
  "避下陽光，多啲室內",
  "想去大館同文武廟",
  "有冇隱世小店？",
  "想輕鬆啲，唔趕時間",
];
for (let i = 0; i < 10; i++) {
  scenarios.push({
    id: `zh-hk-${i + 1}`,
    language: "zh-HK",
    request: req({
      language: "zh-HK",
      note: zhNotes[i],
      group_type: i === 2 ? "family" : i === 3 ? "seniors" : "couple",
      step_free: i === 3,
    }),
    weather: clearWeather(),
    candidates: baseCandidates,
    modelOutput: {
      title: "中環慢行",
      summary: "適合今日天氣嘅步行路線。",
      stops: [
        { poi_id: "p1", dwell_min: 45, why: "歷史建築", tip: "提早到達", amenity_ids: ["a1"] },
        { poi_id: "p5", dwell_min: 40, why: "適合休息", tip: "公園有遮陰", amenity_ids: ["a3"] },
      ],
      hop_modes: ["walk"],
      safety_notes: ["留意交通燈"],
    },
    expect: { valid: true, fallbackNonEmpty: true },
  });
}

// 21 weather refuse
scenarios.push({
  id: "weather-t8",
  language: "en",
  request: req({ language: "en" }),
  weather: {
    ...clearWeather(),
    warnings: { WTCSGNL: { code: "TC8NE", name: "Typhoon Signal No. 8" } },
  },
  candidates: baseCandidates,
  modelOutput: goodModel(["p1", "p2"]),
  expect: { refuseOutdoor: true },
});

scenarios.push({
  id: "weather-black-rain",
  language: "zh-HK",
  request: req({ language: "zh-HK" }),
  weather: {
    ...clearWeather(),
    warnings: { WRAIN: { code: "WRAINB", name: "Black Rainstorm" } },
  },
  candidates: baseCandidates,
  modelOutput: goodModel(["p1"]),
  expect: { refuseOutdoor: true },
});

// 23 unknown poi rejected
scenarios.push({
  id: "reject-unknown-poi",
  language: "en",
  request: req({ language: "en" }),
  weather: clearWeather(),
  candidates: baseCandidates,
  modelOutput: {
    title: "Invented",
    summary: "Bad",
    stops: [{ poi_id: "not-real", dwell_min: 30, why: "x", tip: "y", amenity_ids: [] }],
    hop_modes: [],
    safety_notes: [],
  },
  expect: { valid: false, rejectUnknownPoi: true },
});

// 24-27 weather biases still valid
for (const code of ["WRAINA", "WRAINR", "WHOT", "WTS"]) {
  scenarios.push({
    id: `weather-bias-${code}`,
    language: "en",
    request: req({ language: "en" }),
    weather: {
      ...clearWeather(),
      warnings: { [code]: { code, name: code } },
    },
    candidates: baseCandidates,
    modelOutput: goodModel(["p1", "p6"]),
    expect: { valid: true, refuseOutdoor: false, fallbackNonEmpty: true },
  });
}

// 28-30 family / seniors / fallback
scenarios.push({
  id: "family-rest-stops",
  language: "en",
  request: req({ language: "en", group_type: "family", duration_hours: 4 }),
  weather: clearWeather(),
  candidates: baseCandidates,
  modelOutput: goodModel(["p5", "p1", "p2"]),
  expect: { valid: true, fallbackNonEmpty: true },
});

scenarios.push({
  id: "seniors-stepfree",
  language: "zh-HK",
  request: req({ language: "zh-HK", group_type: "seniors", step_free: true }),
  weather: clearWeather(),
  candidates: baseCandidates,
  modelOutput: goodModel(["p6", "p9"]),
  expect: { valid: true, fallbackNonEmpty: true },
});

scenarios.push({
  id: "fallback-empty-model",
  language: "en",
  request: req({ language: "en" }),
  weather: clearWeather(),
  candidates: baseCandidates,
  modelOutput: null,
  expect: { fallbackNonEmpty: true, valid: false },
});

export default scenarios;

// Also write JSON mirror for the plan path
if (import.meta.main) {
  console.log(JSON.stringify(scenarios, null, 2));
}
