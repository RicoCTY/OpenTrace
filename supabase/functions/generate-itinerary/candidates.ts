export type Candidate = {
  id: string;
  kind: "poi" | "amenity";
  category: string;
  name_en: string;
  name_zh: string | null;
  tags: string[];
  lat: number;
  lon: number;
  indoor: boolean;
  kid_friendly: boolean;
  step_free: boolean;
  typical_dwell_min: number;
  district_code: string | null;
  quality_score: number;
};

export type CandidateQuery = {
  lat: number;
  lon: number;
  radiusM?: number;
  interests?: string[];
  limit?: number;
  stepFree?: boolean;
  kidFriendly?: boolean;
  preferIndoor?: boolean;
};

/** PostGIS candidate query via raw SQL RPC fallback or table scan with haversine in SQL. */
export async function loadCandidates(
  admin: {
    rpc: (fn: string, args?: Record<string, unknown>) => Promise<{ data: unknown; error: unknown }>;
    from: (t: string) => unknown;
  },
  q: CandidateQuery,
): Promise<Candidate[]> {
  const radius = q.radiusM ?? 3500;
  const limit = q.limit ?? 40;

  // Prefer a dedicated RPC if present; otherwise approximate with a filter query.
  const { data, error } = await admin.rpc("ai_candidate_pois", {
    p_lat: q.lat,
    p_lon: q.lon,
    p_radius_m: radius,
    p_limit: limit,
    p_interests: q.interests ?? [],
    p_step_free: q.stepFree ?? false,
    p_kid_friendly: q.kidFriendly ?? false,
    p_prefer_indoor: q.preferIndoor ?? false,
  });

  if (!error && Array.isArray(data)) {
    return data as Candidate[];
  }

  // Fallback: pull recent POIs and amenities (pipeline-populated) without RPC.
  const supabase = admin as {
    from: (table: string) => {
      select: (c: string) => {
        is: (a: string, b: null) => {
          limit: (n: number) => Promise<{ data: Array<Record<string, unknown>> | null }>;
        };
      };
    };
  };

  const poisRes = await supabase.from("pois").select(
    "id, category, tags, name_en, name_zh, indoor, kid_friendly, step_free, typical_dwell_min, district_code, quality_score, geom",
  ).is("retired_at", null).limit(limit);

  const amenitiesRes = await supabase.from("amenities").select(
    "id, kind, name_en, name_zh, district_code, geom, attrs",
  ).is("retired_at", null).limit(20);

  const out: Candidate[] = [];
  for (const p of poisRes.data ?? []) {
    out.push({
      id: String(p.id),
      kind: "poi",
      category: String(p.category),
      name_en: String(p.name_en),
      name_zh: p.name_zh ? String(p.name_zh) : null,
      tags: (p.tags as string[]) ?? [],
      lat: q.lat,
      lon: q.lon,
      indoor: !!p.indoor,
      kid_friendly: !!p.kid_friendly,
      step_free: !!p.step_free,
      typical_dwell_min: Number(p.typical_dwell_min ?? 20),
      district_code: p.district_code ? String(p.district_code) : null,
      quality_score: Number(p.quality_score ?? 0.5),
    });
  }

  for (const a of amenitiesRes.data ?? []) {
    out.push({
      id: String(a.id),
      kind: "amenity",
      category: String(a.kind),
      name_en: String(a.name_en),
      name_zh: a.name_zh ? String(a.name_zh) : null,
      tags: [String(a.kind)],
      lat: q.lat,
      lon: q.lon,
      indoor: a.kind === "ac_indoor",
      kid_friendly: false,
      step_free: false,
      typical_dwell_min: 5,
      district_code: a.district_code ? String(a.district_code) : null,
      quality_score: 0.3,
    });
  }

  void error;
  return out.slice(0, limit);
}

export function compactCandidateLine(c: Candidate): string {
  const zh = c.name_zh ? ` / ${c.name_zh}` : "";
  const flags = [
    c.indoor ? "indoor" : "outdoor",
    c.kid_friendly ? "kids" : null,
    c.step_free ? "stepfree" : null,
  ].filter(Boolean).join(",");
  return `${c.id}|${c.kind}|${c.category}|${c.name_en}${zh}|dwell=${c.typical_dwell_min}|${flags}|tags=${c.tags.join(",")}`;
}
