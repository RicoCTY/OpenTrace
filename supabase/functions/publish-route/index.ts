import { handleCors, jsonResponse } from "../_shared/cors.ts";
import { requireUser } from "../_shared/auth.ts";
import { AppError, toErrorResponse } from "../_shared/errors.ts";
import { analyzeText } from "../_shared/contentSafety.ts";

function stripLinksAndPhones(text: string): string {
  return text
    .replace(/https?:\/\/\S+/gi, "")
    .replace(/\b\d{8}\b/g, "")
    .replace(/\+\d[\d\s-]{7,}\d/g, "")
    .trim();
}

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;

  try {
    if (req.method !== "POST") throw new AppError("method_not_allowed", "POST only", 405);
    const ctx = await requireUser(req);

    const body = await req.json() as {
      route_id?: string;
      title: string;
      description?: string;
      stops: unknown[];
      legs?: unknown[];
      tags?: string[];
      districts?: string[];
      visibility?: "public" | "unlisted" | "group" | "private";
      group_id?: string;
      cover_path?: string;
      distance_m?: number;
      duration_min?: number;
      guidelines_accepted?: boolean;
    };

    if (!body.guidelines_accepted) {
      throw new AppError("guidelines_required", "Community guidelines must be accepted", 400);
    }
    if (!body.title?.trim() || !Array.isArray(body.stops)) {
      throw new AppError("invalid_request", "title and stops required");
    }

    const { data: allowed, error: rlErr } = await ctx.supabaseUser.rpc("check_publish_rate_limit");
    if (rlErr) throw new AppError("rate_limit_error", rlErr.message, 500);
    if (allowed !== true) {
      throw new AppError("rate_limited", "Publish rate limit exceeded (3/day new, 10/day otherwise)", 429);
    }

    const title = stripLinksAndPhones(body.title).slice(0, 120);
    const description = stripLinksAndPhones(body.description ?? "").slice(0, 2000);

    if (body.route_id) {
      const { data: owned } = await ctx.supabaseAdmin
        .from("routes")
        .select("id")
        .eq("id", body.route_id)
        .eq("owner_id", ctx.user.id)
        .maybeSingle();
      if (!owned) throw new AppError("not_your_route", "You can only upload your own routes", 403);
    }

    // Duplicate check on stop list for this owner. Uploading an already saved route is not a duplicate.
    const stopKey = JSON.stringify(body.stops);
    const { data: existing } = await ctx.supabaseUser
      .from("routes")
      .select("id, current_version_id, route_versions!inner(stops)")
      .eq("owner_id", ctx.user.id)
      .limit(20);

    for (const row of existing ?? []) {
      if ((row as { id: string }).id === body.route_id) continue;
      const versions = (row as { route_versions?: Array<{ stops: unknown }> }).route_versions;
      for (const v of versions ?? []) {
        if (JSON.stringify(v.stops) === stopKey) {
          throw new AppError("duplicate_route", "You already published a route with the same stops", 409);
        }
      }
    }

    const tips = (body.stops as Array<{ tip?: string }>)
      .map((s) => s.tip ?? "")
      .filter(Boolean)
      .join("\n");
    const safety = await analyzeText([title, description, tips].filter(Boolean).join("\n"));

    let moderationStatus: "approved" | "review" | "rejected" = "approved";
    let moderationReason: string | null = null;
    const routeStatus: "published" | "draft" = "published";

    if (safety.severity === "high") {
      throw new AppError("content_rejected", "Content rejected by Azure AI Content Safety", 400, safety);
    }
    if (safety.severity === "medium") {
      moderationStatus = "review";
      moderationReason = "Flagged for human review";
    }

    await ctx.supabaseUser
      .from("profiles")
      .update({ guidelines_accepted_at: new Date().toISOString() })
      .eq("id", ctx.user.id);

    let routeId = body.route_id;
    if (!routeId) {
      const { data: route, error } = await ctx.supabaseUser
        .from("routes")
        .insert({
          owner_id: ctx.user.id,
          visibility: body.visibility ?? "public",
          group_id: body.group_id ?? null,
          status: routeStatus,
          published_at: new Date().toISOString(),
        })
        .select("id")
        .single();
      if (error || !route) throw new AppError("create_failed", error?.message ?? "route create failed", 500);
      routeId = route.id;
    }

    const { data: lastVer } = await ctx.supabaseAdmin
      .from("route_versions")
      .select("version_no")
      .eq("route_id", routeId)
      .order("version_no", { ascending: false })
      .limit(1)
      .maybeSingle();

    const versionNo = (lastVer?.version_no ?? 0) + 1;
    const cleanedStops = (body.stops as Array<Record<string, unknown>>).map((s) => ({
      ...s,
      tip: s.tip ? stripLinksAndPhones(String(s.tip)).slice(0, 280) : "",
    }));

    // The cover is the first stop's catalog photo, saved on this version so the post keeps that picture.
    const firstStopID = typeof cleanedStops[0]?.id === "string" ? cleanedStops[0].id : null;
    let cover: unknown = null;
    if (firstStopID) {
      const { data: place } = await ctx.supabaseAdmin
        .from("pois")
        .select("photo")
        .eq("slug", firstStopID)
        .maybeSingle();
      cover = place?.photo ?? null;
    }

    // The service role records the safety result; client inserts are forced to pending.
    const { data: version, error: verErr } = await ctx.supabaseAdmin
      .from("route_versions")
      .insert({
        route_id: routeId,
        version_no: versionNo,
        title,
        description,
        stops: cleanedStops,
        legs: body.legs ?? [],
        districts: body.districts ?? [],
        tags: body.tags ?? [],
        cover,
        cover_path: body.cover_path ?? null,
        distance_m: body.distance_m ?? null,
        duration_min: body.duration_min ?? null,
        moderation_status: moderationStatus,
        moderation_reason: moderationReason,
        created_by: ctx.user.id,
      })
      .select("id")
      .single();

    if (verErr || !version) {
      throw new AppError("version_failed", verErr?.message ?? "version create failed", 500);
    }

    await ctx.supabaseAdmin
      .from("routes")
      .update({
        current_version_id: version.id,
        status: routeStatus,
        visibility: body.visibility ?? "public",
        published_at: new Date().toISOString(),
        updated_at: new Date().toISOString(),
      })
      .eq("id", routeId)
      .eq("owner_id", ctx.user.id);

    return jsonResponse({
      route_id: routeId,
      version_id: version.id,
      moderation_status: moderationStatus,
      moderation_reason: moderationReason,
    });
  } catch (err) {
    return toErrorResponse(err);
  }
});
