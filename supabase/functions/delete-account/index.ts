import { importPKCS8, SignJWT } from "jose";
import { handleCors, jsonResponse } from "../_shared/cors.ts";
import { requireUser } from "../_shared/auth.ts";
import { AppError, toErrorResponse } from "../_shared/errors.ts";

async function appleClientSecret(): Promise<string> {
  const teamId = Deno.env.get("APPLE_TEAM_ID");
  const keyId = Deno.env.get("APPLE_KEY_ID");
  const clientId = Deno.env.get("APPLE_CLIENT_ID") ?? "io.github.ricocty.walktogether";
  const privateKeyPem = Deno.env.get("APPLE_PRIVATE_KEY");
  if (!teamId || !keyId || !privateKeyPem) {
    throw new AppError("misconfigured", "Apple Sign in secrets missing", 500);
  }

  const key = await importPKCS8(privateKeyPem.replace(/\\n/g, "\n"), "ES256");
  return await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: keyId })
    .setIssuer(teamId)
    .setAudience("https://appleid.apple.com")
    .setSubject(clientId)
    .setIssuedAt()
    .setExpirationTime("5m")
    .sign(key);
}

async function exchangeAndRevokeApple(authorizationCode: string): Promise<void> {
  const clientId = Deno.env.get("APPLE_CLIENT_ID") ?? "io.github.ricocty.walktogether";
  const clientSecret = await appleClientSecret();

  const tokenBody = new URLSearchParams({
    client_id: clientId,
    client_secret: clientSecret,
    code: authorizationCode,
    grant_type: "authorization_code",
  });

  const tokenRes = await fetch("https://appleid.apple.com/auth/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: tokenBody,
  });

  if (!tokenRes.ok) {
    const text = await tokenRes.text();
    throw new AppError("apple_token_exchange_failed", "Could not exchange Apple authorization code", 400, text);
  }

  const tokens = await tokenRes.json() as { access_token?: string; refresh_token?: string };
  // Do NOT store the Apple refresh token. Use access_token for revoke when present.
  const token = tokens.access_token ?? tokens.refresh_token;
  if (!token) {
    throw new AppError("apple_token_missing", "Apple token response missing tokens", 400);
  }

  const revokeBody = new URLSearchParams({
    client_id: clientId,
    client_secret: clientSecret,
    token,
    token_type_hint: tokens.access_token ? "access_token" : "refresh_token",
  });

  const revokeRes = await fetch("https://appleid.apple.com/auth/revoke", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: revokeBody,
  });

  if (!revokeRes.ok) {
    const text = await revokeRes.text();
    throw new AppError("apple_revoke_failed", "Apple token revoke failed", 400, text);
  }
}

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;

  try {
    if (req.method !== "POST") throw new AppError("method_not_allowed", "POST only", 405);
    const ctx = await requireUser(req);
    const body = await req.json() as { authorizationCode?: string };

    const identities = ctx.user.identities ?? [];
    const hasApple = identities.some((i) => i.provider === "apple");
    if (hasApple) {
      if (!body.authorizationCode) {
        throw new AppError(
          "authorization_code_required",
          "Fresh Apple authorizationCode required to revoke the token",
          400,
        );
      }
      await exchangeAndRevokeApple(body.authorizationCode);
    }

    // Delete storage objects under the user's folder in route-covers
    const { data: objects } = await ctx.supabaseAdmin.storage
      .from("route-covers")
      .list(ctx.user.id, { limit: 1000 });

    if (objects && objects.length > 0) {
      const paths = objects.map((o) => `${ctx.user.id}/${o.name}`);
      await ctx.supabaseAdmin.storage.from("route-covers").remove(paths);
    }

    const { error } = await ctx.supabaseAdmin.auth.admin.deleteUser(ctx.user.id);
    if (error) throw new AppError("delete_failed", error.message, 500);

    return jsonResponse({ ok: true });
  } catch (err) {
    return toErrorResponse(err);
  }
});
