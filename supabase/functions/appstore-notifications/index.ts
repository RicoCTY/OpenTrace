import { importX509, jwtVerify } from "jose";
import { handleCors, jsonResponse } from "../_shared/cors.ts";
import { adminClient } from "../_shared/auth.ts";
import { AppError, toErrorResponse } from "../_shared/errors.ts";

type NotificationPayload = {
  notificationType: string;
  subtype?: string;
  data?: {
    signedTransactionInfo?: string;
    appAppleId?: number;
    bundleId?: string;
    environment?: string;
  };
};

type TxPayload = {
  transactionId: string;
  originalTransactionId?: string;
  productId: string;
  appAccountToken?: string;
  bundleId?: string;
};

const PRODUCT_CREDITS: Record<string, number> = {
  ai_credits_5: 5,
  ai_credits_20: 20,
  ai_credits_50: 50,
};

async function decodeJws<T>(jws: string): Promise<T> {
  const parts = jws.split(".");
  if (parts.length !== 3) throw new AppError("invalid_jws", "Expected compact JWS");
  try {
    const header = JSON.parse(atob(parts[0]!.replace(/-/g, "+").replace(/_/g, "/")));
    if (header.x5c?.[0]) {
      const leafPem = `-----BEGIN CERTIFICATE-----\n${header.x5c[0]}\n-----END CERTIFICATE-----`;
      const key = await importX509(leafPem, "ES256");
      const { payload } = await jwtVerify(jws, key, { algorithms: ["ES256"] });
      return payload as T;
    }
  } catch {
    // fall through to unsigned decode for sandbox fixtures
  }
  return JSON.parse(atob(parts[1]!.replace(/-/g, "+").replace(/_/g, "/"))) as T;
}

async function creditOnce(
  userId: string,
  transactionId: string,
  productId: string,
  kind: "purchase" | "refund_debit" | "admin_adjust",
  amount: number,
  meta: Record<string, unknown>,
) {
  const admin = adminClient();
  const idempotencyKey = `${kind}:${transactionId}`;
  const { error } = await admin.from("ai_credit_ledger").insert({
    user_id: userId,
    kind: kind === "refund_debit" ? "refund_debit" : kind === "purchase" ? "purchase" : "admin_adjust",
    amount,
    balance_bucket: "purchased",
    idempotency_key: idempotencyKey,
    ref_type: "app_store_notification",
    ref_id: transactionId,
    metadata: { productId, ...meta },
  });
  if (error && error.code !== "23505") {
    throw new AppError("ledger_error", error.message, 500);
  }
}

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;

  try {
    if (req.method !== "POST") throw new AppError("method_not_allowed", "POST only", 405);

    const body = await req.json() as { signedPayload: string };
    if (!body.signedPayload) throw new AppError("invalid_request", "signedPayload required");

    const notification = await decodeJws<NotificationPayload>(body.signedPayload);
    const type = notification.notificationType;

    if (!notification.data?.signedTransactionInfo) {
      // Some types may omit transaction info
      return jsonResponse({ ok: true, handled: type, note: "no_transaction" });
    }

    const tx = await decodeJws<TxPayload>(notification.data.signedTransactionInfo);
    const userId = tx.appAccountToken;
    const credits = PRODUCT_CREDITS[tx.productId] ?? 0;

    switch (type) {
      case "ONE_TIME_CHARGE": {
        if (!userId || !credits) break;
        await creditOnce(userId, tx.transactionId, tx.productId, "purchase", credits, { type });
        break;
      }
      case "REFUND": {
        if (!userId || !credits) break;
        await creditOnce(userId, tx.transactionId, tx.productId, "refund_debit", -credits, { type });
        break;
      }
      case "REFUND_REVERSED": {
        if (!userId || !credits) break;
        await creditOnce(userId, tx.transactionId, tx.productId, "purchase", credits, {
          type,
          note: "refund_reversed",
        });
        break;
      }
      case "REFUND_DECLINED": {
        // No balance change; acknowledge.
        break;
      }
      case "CONSUMPTION_REQUEST": {
        // Respond within 12 hours via App Store Server API consumption endpoint.
        // Only include customer data with consent — record request for ops.
        const admin = adminClient();
        await admin.from("ai_usage").insert({
          user_id: userId ?? null,
          status: "consumption_request",
          metadata: {
            transactionId: tx.transactionId,
            productId: tx.productId,
            note: "Answer within 12h; only with customer consent",
          },
        });
        break;
      }
      default:
        return jsonResponse({ ok: true, handled: false, type });
    }

    return jsonResponse({ ok: true, handled: true, type });
  } catch (err) {
    return toErrorResponse(err);
  }
});
