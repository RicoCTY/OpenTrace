import type { SupabaseClient } from "@supabase/supabase-js";
import { AppError } from "./errors.ts";

export async function enforceRateLimit(
  supabase: SupabaseClient,
  bucket: string,
  subject: string,
  maxCount: number,
  windowSeconds: number,
): Promise<void> {
  const { data, error } = await supabase.rpc("check_rate_limit", {
    bucket,
    subject,
    max_count: maxCount,
    window_seconds: windowSeconds,
  });

  if (error) {
    throw new AppError("rate_limit_error", error.message, 500);
  }
  if (data !== true) {
    throw new AppError("rate_limited", "Too many requests", 429);
  }
}
