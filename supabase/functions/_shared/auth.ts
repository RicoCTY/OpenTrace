import { createClient, type SupabaseClient, type User } from "@supabase/supabase-js";
import { AppError } from "./errors.ts";

export type AuthedContext = {
  user: User;
  accessToken: string;
  supabaseUser: SupabaseClient;
  supabaseAdmin: SupabaseClient;
};

function requireEnv(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new AppError("misconfigured", `Missing ${name}`, 500);
  return value;
}

export function adminClient(): SupabaseClient {
  return createClient(
    requireEnv("SUPABASE_URL"),
    requireEnv("SUPABASE_SERVICE_ROLE_KEY"),
    { auth: { persistSession: false, autoRefreshToken: false } },
  );
}

export function userClient(accessToken: string): SupabaseClient {
  return createClient(
    requireEnv("SUPABASE_URL"),
    requireEnv("SUPABASE_ANON_KEY"),
    {
      global: { headers: { Authorization: `Bearer ${accessToken}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    },
  );
}

export async function requireUser(req: Request): Promise<AuthedContext> {
  const header = req.headers.get("Authorization") ?? "";
  const match = header.match(/^Bearer\s+(.+)$/i);
  if (!match) throw new AppError("unauthorized", "Missing bearer token", 401);

  const accessToken = match[1]!;
  const supabaseAdmin = adminClient();
  const { data, error } = await supabaseAdmin.auth.getUser(accessToken);
  if (error || !data.user) {
    throw new AppError("unauthorized", "Invalid session", 401);
  }

  return {
    user: data.user,
    accessToken,
    supabaseUser: userClient(accessToken),
    supabaseAdmin,
  };
}
