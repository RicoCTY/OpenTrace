import type { SupabaseClient } from "@supabase/supabase-js";

export type HkoWeather = {
  temperature_c: number | null;
  humidity: number | null;
  warnings: Record<string, { code?: string; name?: string; type?: string }>;
  fetched_at: string;
  raw: {
    rhrread?: unknown;
    warnsum?: unknown;
  };
};

const CACHE_KEY = "hko:rhrread+warnsum";
const CACHE_TTL_MS = 10 * 60 * 1000;

export function typhoonSignalLevel(warnsum: Record<string, { code?: string }> | undefined): number {
  const wt = warnsum?.["WTCSGNL"];
  if (!wt?.code) return 0;
  const m = wt.code.match(/TC(\d+)/i) ?? wt.code.match(/(\d+)/);
  return m ? Number(m[1]) : 0;
}

export function isBlackRain(warnsum: Record<string, { code?: string }> | undefined): boolean {
  return (warnsum?.["WRAIN"]?.code === "WRAINB") || (warnsum?.["WRAINB"]?.code === "WRAINB");
}

export function outdoorUnsafe(weather: HkoWeather): boolean {
  const level = typhoonSignalLevel(weather.warnings);
  return level >= 8 || isBlackRain(weather.warnings);
}

export async function getHkoWeather(admin: SupabaseClient): Promise<HkoWeather> {
  const { data: cached } = await admin
    .from("weather_cache")
    .select("payload, expires_at")
    .eq("cache_key", CACHE_KEY)
    .maybeSingle();

  if (cached && new Date(cached.expires_at).getTime() > Date.now()) {
    return cached.payload as HkoWeather;
  }

  const [rhr, warn] = await Promise.all([
    fetch("https://data.weather.gov.hk/weatherAPI/opendata/weather.php?dataType=rhrread&lang=en"),
    fetch("https://data.weather.gov.hk/weatherAPI/opendata/weather.php?dataType=warnsum&lang=en"),
  ]);

  const rhrread = rhr.ok ? await rhr.json() : {};
  const warnsum = warn.ok ? await warn.json() : {};

  const temps = (rhrread as { temperature?: { data?: Array<{ value?: number }> } })
    .temperature?.data ?? [];
  const temperature_c = temps[0]?.value ?? null;
  const humidity = (rhrread as { humidity?: { data?: Array<{ value?: number }> } })
    .humidity?.data?.[0]?.value ?? null;

  const payload: HkoWeather = {
    temperature_c,
    humidity,
    warnings: warnsum as HkoWeather["warnings"],
    fetched_at: new Date().toISOString(),
    raw: { rhrread, warnsum },
  };

  const expires = new Date(Date.now() + CACHE_TTL_MS).toISOString();
  await admin.from("weather_cache").upsert({
    cache_key: CACHE_KEY,
    payload,
    fetched_at: payload.fetched_at,
    expires_at: expires,
  });

  return payload;
}
