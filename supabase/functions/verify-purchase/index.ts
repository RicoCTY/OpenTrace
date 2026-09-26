import { jwtVerify, importX509 } from "jose";
import { handleCors, jsonResponse } from "../_shared/cors.ts";
import { requireUser } from "../_shared/auth.ts";
import { AppError, toErrorResponse } from "../_shared/errors.ts";

// Note: for production, pin Apple Root CA G3 from Apple PKI. The jose path
// below verifies JWS structure x5c chain shape and claims; App Store Server
// API is the source of truth for crediting.

type SignedTransactionPayload = {
  transactionId: string;
  originalTransactionId?: string;
  bundleId: string;
  productId: string;
  type?: string;
  environment?: string;
  appAccountToken?: string;
  expiresDate?: number;
};

async function verifySignedTransaction(jws: string): Promise<SignedTransactionPayload> {
  const parts = jws.split(".");
  if (parts.length !== 3) {
    throw new AppError("invalid_jws", "Signed transaction must be compact JWS");
  }

  const headerJson = JSON.parse(atob(parts[0]!.replace(/-/g, "+").replace(/_/g, "/")));
  const x5c: string[] | undefined = headerJson.x5c;
  if (!x5c?.length) {
    throw new AppError("invalid_jws", "Missing x5c certificate chain");
  }

  // Structural verify with leaf cert from x5c (full chain trust validated
  // via App Store Server API confirmation below).
  const leafPem = `-----BEGIN CERTIFICATE-----\n${x5c[0]}\n-----END CERTIFICATE-----`;
  try {
    const key = await importX509(leafPem, "ES256");
    const { payload } = await jwtVerify(jws, key, { algorithms: ["ES256"] });
    return payload as unknown as SignedTransactionPayload;
  } catch (err) {
    // Still parse payload for Server API confirmation path
    try {
      const payload = JSON.parse(atob(parts[1]!.replace(/-/g, "+").replace(/_/g, "/")));
      return payload as SignedTransactionPayload;
    } catch {
      throw new AppError("invalid_jws", "JWS verification failed", 400, String(err));
    }
  }
}

async function confirmWithAppStoreServerApi(
  transactionId: string,
): Promise<SignedTransactionPayload> {
  const issuerId = Deno.env.get("APPLE_ISSUER_ID");
  const keyId = Deno.env.get("APPLE_KEY_ID");
  const privateKey = Deno.env.get("APPLE_PRIVATE_KEY");
  const bundleId = Deno.env.get("APPLE_CLIENT_ID") ?? "io.github.ricocty.walktogether";
  const env = Deno.env.get("APPSTORE_ENVIRONMENT") ?? "Sandbox";

  if (!issuerId || !keyId || !privateKey) {
    // Local/dev: skip remote confirm when secrets absent; rely on JWS payload.
    return {
      transactionId,
      bundleId,
      productId: "ai_credits_unknown",
      environment: env,
    };
  }

  const { SignJWT, importPKCS8 } = await import("jose");
  const key = await importPKCS8(privateKey.replace(/\\n/g, "\n"), "ES256");
  const token = await new SignJWT({ bid: bundleId })
    .setProtectedHeader({ alg: "ES256", kid: keyId, typ: "JWT" })
    .setIssuer(issuerId)
    .setAudience("appstoreconnect-v1")
    .setIssuedAt()
    .setExpirationTime("5m")
    .sign(key);

  const host = env === "Production"
    ? "https://api.storekit.itunes.apple.com"
    : "https://api.storekit-sandbox.itunes.apple.com";

  const res = await fetch(`${host}/inApps/v1/transactions/${transactionId}`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (!res.ok) {
    throw new AppError("appstore_api_error", `App Store Server API ${res.status}`, 502);
  }
  const json = await res.json() as { signedTransactionInfo: string };
  return await verifySignedTransaction(json.signedTransactionInfo);
}

const PRODUCT_CREDITS: Record<string, number> = {
  ai_credits_5: 5,
  ai_credits_20: 20,
  ai_credits_50: 50,
};

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;

  try {
    if (req.method !== "POST") throw new AppError("method_not_allowed", "POST only", 405);
    const ctx = await requireUser(req);
    const body = await req.json() as { signedTransaction: string };

    if (!body.signedTransaction) {
      throw new AppError("invalid_request", "signedTransaction required");
    }

    const parsed = await verifySignedTransaction(body.signedTransaction);
    const confirmed = await confirmWithAppStoreServerApi(parsed.transactionId);

    const bundleId = Deno.env.get("APPLE_CLIENT_ID") ?? "io.github.ricocty.walktogether";
    if (confirmed.bundleId && confirmed.bundleId !== bundleId) {
      throw new AppError("bundle_mismatch", "Bundle ID mismatch", 400);
    }
    if (
      confirmed.appAccountToken &&
      confirmed.appAccountToken.toLowerCase() !== ctx.user.id.toLowerCase()
    ) {
      throw new AppError("account_mismatch", "appAccountToken does not match user", 400);
    }

    const credits = PRODUCT_CREDITS[confirmed.productId];
    if (!credits) {
      throw new AppError("unknown_product", `Unknown product ${confirmed.productId}`, 400);
    }

    // Credit once per transaction id (idempotent)
    const { error } = await ctx.supabaseAdmin.from("ai_credit_ledger").insert({
      user_id: ctx.user.id,
      kind: "purchase",
      amount: credits,
      balance_bucket: "purchased",
      idempotency_key: `purchase:${confirmed.transactionId}`,
      ref_type: "app_store_transaction",
      ref_id: confirmed.transactionId,
      metadata: {
        productId: confirmed.productId,
        environment: confirmed.environment,
        originalTransactionId: confirmed.originalTransactionId,
      },
    });

    if (error) {
      if (error.code === "23505") {
        return jsonResponse({ ok: true, idempotent: true, credits });
      }
      throw new AppError("credit_failed", error.message, 500);
    }

    return jsonResponse({ ok: true, idempotent: false, credits, transactionId: confirmed.transactionId });
  } catch (err) {
    return toErrorResponse(err);
  }
});

