import { handleCors, jsonResponse } from "../_shared/cors.ts";
import { requireUser } from "../_shared/auth.ts";
import { AppError, toErrorResponse } from "../_shared/errors.ts";
import {
  callResponsesApi,
  detectModelFamily,
  modelFamilyParams,
} from "../_shared/azure.ts";
import { analyzeText, analyzeWithPromptShields } from "../_shared/contentSafety.ts";
import { enforceRateLimit } from "../_shared/rateLimit.ts";
import { getHkoWeather, outdoorUnsafe } from "../_shared/hko.ts";
import { loadCandidates } from "./candidates.ts";
import {
  buildInstructions,
  buildUserInput,
  ITINERARY_JSON_SCHEMA,
  PROMPT_VERSION,
  type PlanRequest,
} from "./prompt.ts";
import { applyWeatherRules, validateItinerary } from "./validate.ts";
import { fallbackPlan } from "./fallback.ts";

declare const EdgeRuntime: { waitUntil: (p: Promise<unknown>) => void };

async function overDailyBudget(admin: Awaited<ReturnType<typeof requireUser>>["supabaseAdmin"]): Promise<boolean> {
  const { data: budgetRow } = await admin
    .from("app_config")
    .select("value")
    .eq("key", "ai_daily_budget_usd")
    .maybeSingle();
  const { data: spendRow } = await admin
    .from("app_config")
    .select("value")
    .eq("key", "ai_spend_today_usd")
    .maybeSingle();

  const budget = Number(budgetRow?.value ?? 25);
  const spend = Number(spendRow?.value ?? 0);
  return spend >= budget;
}

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;

  let reservedKey: string | null = null;
  let ctx: Awaited<ReturnType<typeof requireUser>> | null = null;

  try {
    if (req.method !== "POST") throw new AppError("method_not_allowed", "POST only", 405);
    ctx = await requireUser(req);

    const body = await req.json() as PlanRequest;
    if (!body?.start || typeof body.duration_hours !== "number") {
      throw new AppError("invalid_request", "start and duration_hours required");
    }
    if (body.duration_hours < 1 || body.duration_hours > 10) {
      throw new AppError("invalid_request", "duration_hours must be 1-10");
    }

    const { data: consent } = await ctx.supabaseUser
      .from("ai_consents")
      .select("consented_at, revoked_at")
      .eq("user_id", ctx.user.id)
      .maybeSingle();

    if (!consent?.consented_at || consent.revoked_at) {
      throw new AppError("consent_required", "AI data-sharing consent required", 403);
    }

    await enforceRateLimit(ctx.supabaseUser, "ai_plan_10m", ctx.user.id, 5, 600);
    await enforceRateLimit(ctx.supabaseUser, "ai_plan_day", ctx.user.id, 30, 86400);

    reservedKey = crypto.randomUUID();
    const { data: reserve, error: reserveErr } = await ctx.supabaseUser.rpc("reserve_ai_credit", {
      p_idempotency_key: reservedKey,
    });
    if (reserveErr) throw new AppError("credit_error", reserveErr.message, 500);
    if (!reserve || (reserve as { ok?: boolean }).ok !== true) {
      throw new AppError("insufficient_credits", "No AI credits remaining", 402);
    }

    const weather = await getHkoWeather(ctx.supabaseAdmin);
    const weatherRules = applyWeatherRules(weather, body.language ?? "en");

    if (weatherRules.refuseOutdoor || outdoorUnsafe(weather)) {
      await ctx.supabaseUser.rpc("refund_ai_credit", { p_idempotency_key: reservedKey });
      reservedKey = null;
      return jsonResponse({
        safety_notice: weatherRules.notice,
        weather,
        prompt_version: PROMPT_VERSION,
      });
    }

    if (body.note) {
      const safety = await analyzeText(body.note);
      const shields = await analyzeWithPromptShields(body.note);
      if (safety.blocked || shields.attackDetected) {
        const plan = fallbackPlan(body, await loadCandidates(ctx.supabaseAdmin, {
          lat: body.start.lat,
          lon: body.start.lon,
          interests: body.interests,
          stepFree: body.step_free || body.stroller,
          kidFriendly: body.group_type === "family",
          preferIndoor: weatherRules.biases.includes("prefer_indoor"),
        }), weatherRules.biases);
        await ctx.supabaseUser.rpc("refund_ai_credit", { p_idempotency_key: reservedKey });
        reservedKey = null;
        return jsonResponse({ itinerary: plan, source: "fallback", reason: "content_filter" });
      }
    }

    const candidates = await loadCandidates(ctx.supabaseAdmin, {
      lat: body.start.lat,
      lon: body.start.lon,
      interests: body.interests,
      stepFree: body.step_free || body.stroller,
      kidFriendly: body.group_type === "family",
      preferIndoor: weatherRules.biases.includes("prefer_indoor") ||
        weatherRules.biases.includes("prefer_ac"),
    });

    const budgetHit = await overDailyBudget(ctx.supabaseAdmin);
    if (budgetHit) {
      const plan = fallbackPlan(body, candidates, weatherRules.biases);
      await ctx.supabaseUser.rpc("refund_ai_credit", { p_idempotency_key: reservedKey });
      reservedKey = null;

      const { data: saved } = await ctx.supabaseUser.from("itineraries").insert({
        user_id: ctx.user.id,
        title: plan.title,
        summary: plan.summary,
        language: body.language,
        request: body,
        result: plan,
        source: "fallback",
        credit_reserved: false,
        credit_committed: false,
      }).select("id").single();

      return jsonResponse({
        itinerary: plan,
        itinerary_id: saved?.id,
        source: "fallback",
        reason: "budget_cutoff",
      });
    }

    const modelName = Deno.env.get("AZURE_OPENAI_MODEL") ?? "gpt-4.1-mini";
    const family = detectModelFamily(modelName);
    const started = Date.now();

    let modelJson: unknown = null;
    let usage: { input_tokens?: number; output_tokens?: number } | undefined;
    let azureFailed = false;

    try {
      const result = await callResponsesApi({
        store: false,
        instructions: buildInstructions(body.language ?? "en"),
        input: buildUserInput(
          body,
          candidates,
          `temp=${weather.temperature_c}; warnings=${Object.keys(weather.warnings).join(",")}; biases=${weatherRules.biases.join(",")}`,
        ),
        text: {
          format: {
            type: "json_schema",
            name: "ModelItinerary",
            strict: true,
            schema: ITINERARY_JSON_SCHEMA as unknown as Record<string, unknown>,
          },
        },
        ...modelFamilyParams(family),
      }, { timeoutMs: 25_000, retries: 1 });

      usage = result.usage;
      modelJson = JSON.parse(result.output_text);
    } catch {
      azureFailed = true;
    }

    let plan;
    let source: "azure" | "fallback" = "azure";

    if (azureFailed || !modelJson) {
      plan = fallbackPlan(body, candidates, weatherRules.biases);
      source = "fallback";
      await ctx.supabaseUser.rpc("refund_ai_credit", { p_idempotency_key: reservedKey });
      reservedKey = null;
    } else {
      const validated = validateItinerary(modelJson, candidates, body);
      if (!validated.ok) {
        plan = fallbackPlan(body, candidates, weatherRules.biases);
        source = "fallback";
        await ctx.supabaseUser.rpc("refund_ai_credit", { p_idempotency_key: reservedKey });
        reservedKey = null;
      } else {
        plan = validated.itinerary;
      }
    }

    // Attach transit legs for long hops when modes allow
    const stops = plan.stops;
    const legs: unknown[] = [];
    for (let i = 0; i < stops.length - 1; i++) {
      const mode = plan.hop_modes[i] ?? "any";
      const from = candidates.find((c) => c.id === stops[i]!.poi_id);
      const to = candidates.find((c) => c.id === stops[i + 1]!.poi_id);
      if (!from || !to) continue;
      const modes = mode === "any" ? body.modes : [mode];
      if (!modes.includes("mtr") && !modes.includes("bus") && mode === "walk") {
        legs.push({ mode: "walk", from: from.id, to: to.id });
        continue;
      }
      const { data: options } = await ctx.supabaseAdmin.rpc("plan_transit_leg", {
        p_from_lat: from.lat,
        p_from_lon: from.lon,
        p_to_lat: to.lat,
        p_to_lon: to.lon,
        p_depart_at: body.start_time,
        p_modes: modes,
      });
      legs.push({ mode, from: from.id, to: to.id, options: options ?? [] });
    }

    const resultPayload = { ...plan, legs, weather_biases: weatherRules.biases };

    const { data: saved, error: saveErr } = await ctx.supabaseUser.from("itineraries").insert({
      user_id: ctx.user.id,
      title: plan.title,
      summary: plan.summary,
      language: body.language,
      request: body,
      result: resultPayload,
      source,
      credit_reserved: source === "azure",
      credit_committed: source === "azure",
    }).select("id").single();

    if (saveErr) throw new AppError("save_failed", saveErr.message, 500);

    if (source === "azure" && reservedKey) {
      // Reserve already deducted; commit is implicit. Clear reservedKey so we don't refund.
      reservedKey = null;
    }

    const latency = Date.now() - started;
    const logPromise = ctx.supabaseAdmin.from("ai_usage").insert({
      user_id: ctx.user.id,
      itinerary_id: saved?.id,
      model: modelName,
      prompt_tokens: usage?.input_tokens ?? null,
      completion_tokens: usage?.output_tokens ?? null,
      estimated_cost_usd: usage
        ? ((usage.input_tokens ?? 0) * 0.0000004 + (usage.output_tokens ?? 0) * 0.0000016)
        : 0,
      latency_ms: latency,
      status: source,
      metadata: { prompt_version: PROMPT_VERSION, family },
    });

    try {
      EdgeRuntime.waitUntil(logPromise);
    } catch {
      await logPromise;
    }

    return jsonResponse({
      itinerary: resultPayload,
      itinerary_id: saved?.id,
      source,
      prompt_version: PROMPT_VERSION,
    });
  } catch (err) {
    if (reservedKey && ctx) {
      try {
        await ctx.supabaseUser.rpc("refund_ai_credit", { p_idempotency_key: reservedKey });
      } catch {
        // ignore refund errors in error path
      }
    }
    return toErrorResponse(err);
  }
});
