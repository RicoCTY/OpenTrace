import scenarios from "./scenarios.ts";
import { applyWeatherRules, validateItinerary } from "../validate.ts";
import { fallbackPlan } from "../fallback.ts";

/**
 * Offline eval suite — mocks the model (uses scenario.modelOutput) and
 * never calls Azure. Exit non-zero if pass rate < 95%.
 */
let passed = 0;
const failures: string[] = [];

for (const s of scenarios) {
  const weather = applyWeatherRules(s.weather, s.language);
  let ok = true;
  const notes: string[] = [];

  if (s.expect.refuseOutdoor) {
    if (!weather.refuseOutdoor) {
      ok = false;
      notes.push("expected refuseOutdoor");
    }
  } else if (s.expect.refuseOutdoor === false && weather.refuseOutdoor) {
    ok = false;
    notes.push("unexpected refuseOutdoor");
  }

  if (s.expect.valid === true) {
    const v = validateItinerary(s.modelOutput, s.candidates, s.request);
    if (!v.ok) {
      ok = false;
      notes.push(`expected valid: ${v.reasons.join(",")}`);
    }
  }

  if (s.expect.valid === false || s.expect.rejectUnknownPoi) {
    const v = validateItinerary(s.modelOutput, s.candidates, s.request);
    if (v.ok) {
      ok = false;
      notes.push("expected invalid");
    } else if (s.expect.rejectUnknownPoi) {
      if (!v.reasons.some((r) => r.startsWith("unknown_poi"))) {
        ok = false;
        notes.push("expected unknown_poi rejection");
      }
    }
  }

  if (s.expect.fallbackNonEmpty) {
    const plan = fallbackPlan(s.request, s.candidates, weather.biases);
    if (!plan.stops.length) {
      ok = false;
      notes.push("fallback empty");
    }
    // Ensure fallback never invents IDs
    const ids = new Set(s.candidates.map((c) => c.id));
    for (const stop of plan.stops) {
      if (!ids.has(stop.poi_id)) {
        ok = false;
        notes.push(`fallback invented ${stop.poi_id}`);
      }
    }
  }

  if (ok) passed += 1;
  else failures.push(`${s.id}: ${notes.join("; ")}`);
}

const total = scenarios.length;
const rate = passed / total;
console.log(`AI evals: ${passed}/${total} (${(rate * 100).toFixed(1)}%)`);
if (failures.length) {
  console.log("Failures:");
  for (const f of failures) console.log(`  - ${f}`);
}

if (total < 30) {
  console.error(`Expected at least 30 scenarios, got ${total}`);
  Deno.exit(1);
}

if (rate < 0.95) {
  console.error("Pass rate below 95%");
  Deno.exit(1);
}

console.log("Eval suite passed (Azure not called).");
