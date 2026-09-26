import { handleCors, jsonResponse } from "../_shared/cors.ts";
import { requireUser } from "../_shared/auth.ts";
import { AppError, toErrorResponse } from "../_shared/errors.ts";
import { analyzeText } from "../_shared/contentSafety.ts";
import { enforceRateLimit } from "../_shared/rateLimit.ts";

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;

  try {
    if (req.method !== "POST") throw new AppError("method_not_allowed", "POST only", 405);

    const ctx = await requireUser(req);
    await enforceRateLimit(ctx.supabaseUser, "update_profile", ctx.user.id, 20, 3600);

    const body = await req.json() as {
      handle?: string;
      display_name?: string;
      bio?: string;
      avatar_preset?: string;
      locale?: string;
      show_exploration_stats?: boolean;
      default_share_progress?: boolean;
    };

    const textBits = [body.display_name, body.bio, body.handle].filter(Boolean).join("\n");
    if (textBits) {
      const safety = await analyzeText(textBits);
      if (safety.blocked) {
        throw new AppError("content_rejected", "Profile text rejected by Content Safety", 400, safety);
      }
    }

    if (body.handle) {
      const handle = body.handle.toLowerCase();
      if (!/^[a-z0-9_]{3,20}$/.test(handle)) {
        throw new AppError("invalid_handle", "Handle must be 3-20 chars [a-z0-9_]");
      }
      body.handle = handle;
    }

    const patch: Record<string, unknown> = { updated_at: new Date().toISOString() };
    for (const key of [
      "handle",
      "display_name",
      "bio",
      "avatar_preset",
      "locale",
      "show_exploration_stats",
      "default_share_progress",
    ] as const) {
      if (body[key] !== undefined) patch[key] = body[key];
    }

    const { data, error } = await ctx.supabaseUser
      .from("profiles")
      .update(patch)
      .eq("id", ctx.user.id)
      .select("*")
      .single();

    if (error) throw new AppError("update_failed", error.message, 400);
    return jsonResponse({ profile: data });
  } catch (err) {
    return toErrorResponse(err);
  }
});
