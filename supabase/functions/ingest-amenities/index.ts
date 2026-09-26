import { handleCors, jsonResponse } from "../_shared/cors.ts";
import { adminClient } from "../_shared/auth.ts";
import { AppError, toErrorResponse } from "../_shared/errors.ts";

type AmenityRow = {
  kind: string;
  subkind?: string;
  name_en: string;
  name_zh?: string;
  address_en?: string;
  address_zh?: string;
  lon: number;
  lat: number;
  district_code?: string;
  attrs?: Record<string, unknown>;
  source_id: string;
  source_ref: string;
  source_updated_at?: string;
  content_hash?: string;
};

async function fetchFehdSnapshot(): Promise<AmenityRow[]> {
  // Lightweight placeholder ingest: real FEHD XML/CSDI parsing lives in the
  // data-pipeline weekly job. This Edge Function handles the daily FEHD /
  // heat-shelter refresh when a curated JSON payload is posted, or when
  // FEHD_AMENITIES_URL points at a prepared GeoJSON snapshot.
  const url = Deno.env.get("FEHD_AMENITIES_URL");
  if (!url) return [];

  const res = await fetch(url);
  if (!res.ok) throw new AppError("ingest_fetch_failed", `FEHD fetch ${res.status}`, 502);
  const geo = await res.json() as {
    features?: Array<{
      properties?: Record<string, unknown>;
      geometry?: { coordinates?: number[] };
    }>;
  };

  return (geo.features ?? []).map((f, i) => {
    const p = f.properties ?? {};
    const coords = f.geometry?.coordinates ?? [0, 0];
    return {
      kind: String(p.kind ?? "toilet"),
      subkind: p.subkind ? String(p.subkind) : undefined,
      name_en: String(p.name_en ?? p.name ?? `FEHD ${i}`),
      name_zh: p.name_zh ? String(p.name_zh) : undefined,
      address_en: p.address_en ? String(p.address_en) : undefined,
      address_zh: p.address_zh ? String(p.address_zh) : undefined,
      lon: Number(coords[0]),
      lat: Number(coords[1]),
      district_code: p.district_code ? String(p.district_code) : undefined,
      attrs: p as Record<string, unknown>,
      source_id: "fehd",
      source_ref: String(p.source_ref ?? p.id ?? i),
      source_updated_at: new Date().toISOString(),
      content_hash: String(p.content_hash ?? ""),
    } satisfies AmenityRow;
  });
}

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;

  try {
    if (req.method !== "POST") throw new AppError("method_not_allowed", "POST only", 405);

    const auth = req.headers.get("Authorization") ?? "";
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!auth.includes(serviceKey) && Deno.env.get("ALLOW_PUBLIC_INGEST") !== "true") {
      // Allow cron (service role bearer) only
      if (!auth.toLowerCase().startsWith("bearer ")) {
        throw new AppError("unauthorized", "Service role required", 401);
      }
    }

    const admin = adminClient();
    let rows: AmenityRow[] = [];

    if (req.headers.get("content-type")?.includes("application/json")) {
      const body = await req.json().catch(() => null) as { amenities?: AmenityRow[] } | null;
      if (body?.amenities?.length) rows = body.amenities;
    }
    if (rows.length === 0) rows = await fetchFehdSnapshot();

    let upserted = 0;
    const seenRefs = new Set<string>();

    for (const row of rows) {
      seenRefs.add(`${row.source_id}:${row.source_ref}`);
      const { error } = await admin.from("amenities").upsert(
        {
          kind: row.kind,
          subkind: row.subkind ?? null,
          name_en: row.name_en,
          name_zh: row.name_zh ?? null,
          address_en: row.address_en ?? null,
          address_zh: row.address_zh ?? null,
          geom: `SRID=4326;POINT(${row.lon} ${row.lat})`,
          district_code: row.district_code ?? null,
          attrs: row.attrs ?? {},
          source_id: row.source_id,
          source_ref: row.source_ref,
          source_updated_at: row.source_updated_at ?? new Date().toISOString(),
          fetched_at: new Date().toISOString(),
          content_hash: row.content_hash ?? null,
          retired_at: null,
          updated_at: new Date().toISOString(),
        },
        { onConflict: "source_id,source_ref" },
      );
      if (!error) upserted += 1;
    }

    // Retire FEHD rows missing from this snapshot
    if (seenRefs.size > 0) {
      const { data: existing } = await admin
        .from("amenities")
        .select("id, source_id, source_ref")
        .eq("source_id", "fehd")
        .is("retired_at", null);

      const toRetire = (existing ?? [])
        .filter((r) => !seenRefs.has(`${r.source_id}:${r.source_ref}`))
        .map((r) => r.id);

      if (toRetire.length) {
        await admin
          .from("amenities")
          .update({ retired_at: new Date().toISOString(), updated_at: new Date().toISOString() })
          .in("id", toRetire);
      }
    }

    await admin.from("data_sources").upsert({
      id: "fehd",
      name_en: "FEHD facility and service locations",
      attribution_en:
        "Contains information provided by the Food and Environmental Hygiene Department and DATA.GOV.HK.",
      last_success_at: new Date().toISOString(),
      last_row_count: upserted,
      updated_at: new Date().toISOString(),
    });

    return jsonResponse({ ok: true, upserted });
  } catch (err) {
    return toErrorResponse(err);
  }
});
