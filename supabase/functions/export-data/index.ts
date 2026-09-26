import { handleCors, jsonResponse } from "../_shared/cors.ts";
import { requireUser } from "../_shared/auth.ts";
import { AppError, toErrorResponse } from "../_shared/errors.ts";

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;

  try {
    if (req.method !== "POST" && req.method !== "GET") {
      throw new AppError("method_not_allowed", "GET or POST", 405);
    }

    const ctx = await requireUser(req);
    const uid = ctx.user.id;
    const admin = ctx.supabaseAdmin;

    const [
      profile,
      cells,
      stats,
      itineraries,
      routes,
      likes,
      saves,
      follows,
      blocks,
      groups,
      ledger,
      consents,
      lists,
      openrice,
    ] = await Promise.all([
      admin.from("profiles").select("*").eq("id", uid).maybeSingle(),
      admin.from("user_cells").select("cell, first_visited_on").eq("user_id", uid),
      admin.from("user_area_stats").select("*").eq("user_id", uid),
      admin.from("itineraries").select("id, title, summary, language, source, created_at").eq("user_id", uid),
      admin.from("routes").select("id, visibility, status, published_at, created_at").eq("owner_id", uid),
      admin.from("route_likes").select("route_id, created_at").eq("user_id", uid),
      admin.from("route_saves").select("route_id, created_at").eq("user_id", uid),
      admin.from("follows").select("*").or(`follower_id.eq.${uid},following_id.eq.${uid}`),
      admin.from("blocks").select("*").eq("blocker_id", uid),
      admin.from("group_members").select("group_id, role, share_progress, joined_at").eq("user_id", uid),
      admin.from("ai_credit_ledger").select("kind, amount, balance_bucket, created_at, idempotency_key").eq("user_id", uid),
      admin.from("ai_consents").select("*").eq("user_id", uid).maybeSingle(),
      admin.from("lists").select("*").eq("owner_id", uid),
      admin.from("openrice_links").select("*").eq("user_id", uid),
    ]);

    return jsonResponse({
      exported_at: new Date().toISOString(),
      user: {
        id: uid,
        email: ctx.user.email,
        created_at: ctx.user.created_at,
      },
      profile: profile.data,
      user_cells: cells.data ?? [],
      user_area_stats: stats.data ?? [],
      itineraries: itineraries.data ?? [],
      routes: routes.data ?? [],
      route_likes: likes.data ?? [],
      route_saves: saves.data ?? [],
      follows: follows.data ?? [],
      blocks: blocks.data ?? [],
      group_memberships: groups.data ?? [],
      ai_credit_ledger: ledger.data ?? [],
      ai_consent: consents.data,
      lists: lists.data ?? [],
      openrice_links: openrice.data ?? [],
      note:
        "Location history is stored only as geohash-7 cells and the day visited — never as GPS traces.",
    });
  } catch (err) {
    return toErrorResponse(err);
  }
});
