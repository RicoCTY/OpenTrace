#!/usr/bin/env python3
"""Build district and neighbourhood GeoJSON from HAD boundaries + picks.

Downloads the HAD 18-district boundary GeoJSON (cached under .cache/).
Neighbourhood polygons are Voronoi cells around curated pick points, clipped
to their parent district. Fails hard if the HAD download is unavailable.
"""

from __future__ import annotations

import argparse
import csv
import json
import sys
from pathlib import Path

import httpx
from pyproj import Transformer
from shapely.geometry import mapping, Point, shape
from shapely.ops import transform, unary_union, voronoi_diagram
from shapely.validation import make_valid

# Allow running as `uv run python areas/build_areas.py` from data-pipeline/
_ROOT = Path(__file__).resolve().parents[1]
if str(_ROOT) not in sys.path:
    sys.path.insert(0, str(_ROOT))

from areas.geohash import cells_inside_polygon  # noqa: E402
from areas.walkable import apply_mask, load_pedestrian_mask  # noqa: E402
from data_pipeline.paths import CACHE_DIR, DATA_DIR, ensure_cache  # noqa: E402

HAD_URL = (
    "https://www.had.gov.hk/psi/hong-kong-administrative-boundaries/"
    "hksar_18_district_boundary.json"
)
HAD_CACHE = "hksar_18_district_boundary.json"

# Map common English district names / codes from HAD to our short codes.
DISTRICT_CODE_BY_NAME = {
    "Central and Western": "CW",
    "Central & Western": "CW",
    "Wan Chai": "WC",
    "Eastern": "E",
    "Southern": "S",
    "Yau Tsim Mong": "YTM",
    "Sham Shui Po": "SSP",
    "Kowloon City": "KC",
    "Wong Tai Sin": "WTS",
    "Kwun Tong": "KT",
    "Kwai Tsing": "KW",
    "Tsuen Wan": "TW",
    "Tuen Mun": "TM",
    "Yuen Long": "YL",
    "North": "N",
    "Tai Po": "TP",
    "Sha Tin": "ST",
    "Sai Kung": "SK",
    "Islands": "IS",
}

# Approximate English -> Chinese for districts if HAD only has one language.
DISTRICT_ZH = {
    "CW": "中西區",
    "WC": "灣仔區",
    "E": "東區",
    "S": "南區",
    "YTM": "油尖旺區",
    "SSP": "深水埗區",
    "KC": "九龍城區",
    "WTS": "黃大仙區",
    "KT": "觀塘區",
    "KW": "葵青區",
    "TW": "荃灣區",
    "TM": "屯門區",
    "YL": "元朗區",
    "N": "北區",
    "TP": "大埔區",
    "ST": "沙田區",
    "SK": "西貢區",
    "IS": "離島區",
}

TO_HK1980 = Transformer.from_crs("EPSG:4326", "EPSG:2326", always_xy=True)
TO_WGS84 = Transformer.from_crs("EPSG:2326", "EPSG:4326", always_xy=True)


def _project_to_hk(geom):
    return transform(lambda x, y: TO_HK1980.transform(x, y), geom)


def _project_to_wgs(geom):
    return transform(lambda x, y: TO_WGS84.transform(x, y), geom)


def download_had(force: bool = False) -> Path:
    ensure_cache()
    dest = CACHE_DIR / HAD_CACHE
    if dest.exists() and not force:
        print(f"Using cached HAD boundaries: {dest}")
        return dest

    print(f"Downloading HAD district boundaries from {HAD_URL}")
    try:
        with httpx.Client(timeout=60.0, follow_redirects=True) as client:
            resp = client.get(HAD_URL)
            resp.raise_for_status()
            data = resp.json()
    except Exception as exc:
        raise SystemExit(
            f"ERROR: Failed to download HAD district boundaries from {HAD_URL}.\n"
            f"Cannot invent district borders. Details: {exc}"
        ) from exc

    if not isinstance(data, dict) or "features" not in data:
        raise SystemExit(
            "ERROR: HAD response is not a GeoJSON FeatureCollection. "
            "Refusing to invent district borders."
        )

    dest.write_text(json.dumps(data), encoding="utf-8")
    print(f"Cached HAD boundaries ({len(data['features'])} features) -> {dest}")
    return dest


def _props_name(props: dict) -> tuple[str, str]:
    """Extract English and Chinese district names from HAD properties."""
    # HAD field names vary; try common keys.
    en_keys = (
        "District",
        "DISTRICT",
        "District_E",
        "NAME_EN",
        "name_en",
        "English",
        "ENAME",
    )
    zh_keys = (
        "District_C",
        "DISTRICT_C",
        "NAME_TC",
        "name_zh",
        "Chinese",
        "CNAME",
        "區議會分區",
    )
    en = ""
    zh = ""
    for k in en_keys:
        if props.get(k):
            en = str(props[k]).strip()
            break
    for k in zh_keys:
        if props.get(k):
            zh = str(props[k]).strip()
            break
    if not en:
        # Fall back to any stringy property
        for k, v in props.items():
            if isinstance(v, str) and v and not v.isdigit():
                en = v.strip()
                break
    return en, zh


def _code_for(en: str, props: dict) -> str:
    if en in DISTRICT_CODE_BY_NAME:
        return DISTRICT_CODE_BY_NAME[en]
    # Partial match
    for name, code in DISTRICT_CODE_BY_NAME.items():
        if name.lower() in en.lower() or en.lower() in name.lower():
            return code
    # Some HAD files use codes already
    for key in ("CODE", "DISTRICT_CODE", "code"):
        if props.get(key) in DISTRICT_CODE_BY_NAME.values():
            return str(props[key])
    raise SystemExit(f"ERROR: Cannot map district name to code: {en!r} props={props}")


def load_districts(had_path: Path) -> list[dict]:
    data = json.loads(had_path.read_text(encoding="utf-8"))
    districts = []
    for feat in data["features"]:
        props = feat.get("properties") or {}
        en, zh = _props_name(props)
        code = _code_for(en, props)
        if not zh:
            zh = DISTRICT_ZH.get(code, en)
        # Normalise English display names
        en_norm = next(
            (k for k, v in DISTRICT_CODE_BY_NAME.items() if v == code and "&" not in k),
            en,
        )
        if code == "CW":
            en_norm = "Central and Western"
        geom = make_valid(shape(feat["geometry"]))
        districts.append(
            {
                "id": f"district-{code}",
                "kind": "district",
                "parent_id": None,
                "code": code,
                "name_en": en_norm,
                "name_zh": zh,
                "geometry": geom,
            }
        )
    if len(districts) < 18:
        raise SystemExit(
            f"ERROR: Expected 18 districts from HAD, got {len(districts)}"
        )
    return districts


def load_picks(path: Path) -> list[dict]:
    rows = []
    with path.open(encoding="utf-8") as f:
        reader = csv.DictReader(f)
        required = {"place_id", "name_en", "name_zh", "district_code", "lat", "lon"}
        if not required.issubset(set(reader.fieldnames or [])):
            raise SystemExit(f"ERROR: neighbourhood_picks.csv missing columns; need {required}")
        for row in reader:
            rows.append(
                {
                    "place_id": row["place_id"].strip(),
                    "name_en": row["name_en"].strip(),
                    "name_zh": row["name_zh"].strip(),
                    "district_code": row["district_code"].strip(),
                    "lat": float(row["lat"]),
                    "lon": float(row["lon"]),
                }
            )
    return rows


def build_neighbourhoods(districts: list[dict], picks: list[dict]) -> list[dict]:
    by_code = {d["code"]: d for d in districts}
    neighbourhoods: list[dict] = []

    # Group picks by district
    by_district: dict[str, list[dict]] = {}
    for p in picks:
        by_district.setdefault(p["district_code"], []).append(p)

    for code, group in by_district.items():
        if code not in by_code:
            raise SystemExit(f"ERROR: pick district_code {code} not in HAD districts")
        district = by_code[code]
        d_geom = district["geometry"]
        d_proj = _project_to_hk(d_geom)

        if len(group) == 1:
            # Whole district as one neighbourhood polygon
            poly = d_geom
            p = group[0]
            neighbourhoods.append(
                {
                    "id": f"nbhd-{p['place_id']}",
                    "kind": "neighbourhood",
                    "parent_id": district["id"],
                    "code": p["place_id"],
                    "name_en": p["name_en"],
                    "name_zh": p["name_zh"],
                    "district_code": code,
                    "geometry": poly,
                }
            )
            continue

        # Build multipoint in projected CRS, clipped envelope slightly expanded
        points_proj = []
        for p in group:
            pt = Point(p["lon"], p["lat"])
            if not d_geom.contains(pt) and not d_geom.buffer(0.01).contains(pt):
                # Snap to nearest point inside district
                pt = d_geom.representative_point()
            points_proj.append(_project_to_hk(pt))

        # Voronoi of the district envelope covering all seeds
        seeds = unary_union(points_proj)
        # Expand envelope so edge cells are large enough
        envelope = d_proj.envelope.buffer(2000)
        diagram = voronoi_diagram(seeds, envelope=envelope)

        # Match each voronoi cell to nearest seed
        used = set()
        for cell in diagram.geoms:
            cell_clip = cell.intersection(d_proj)
            if cell_clip.is_empty:
                continue
            # Find which seed is inside / nearest
            best_i = None
            best_d = float("inf")
            for i, sp in enumerate(points_proj):
                if i in used:
                    continue
                if cell_clip.contains(sp) or cell_clip.distance(sp) < 1.0:
                    best_i = i
                    break
                dist = cell_clip.centroid.distance(sp)
                if dist < best_d:
                    best_d = dist
                    best_i = i
            if best_i is None:
                continue
            used.add(best_i)
            p = group[best_i]
            poly = make_valid(_project_to_wgs(cell_clip))
            if poly.is_empty:
                continue
            neighbourhoods.append(
                {
                    "id": f"nbhd-{p['place_id']}",
                    "kind": "neighbourhood",
                    "parent_id": district["id"],
                    "code": p["place_id"],
                    "name_en": p["name_en"],
                    "name_zh": p["name_zh"],
                    "district_code": code,
                    "geometry": poly,
                }
            )

        # Any seed that didn't get a cell: assign leftover or a buffer
        for i, p in enumerate(group):
            if i in used:
                continue
            # Small buffer clipped to leftover district
            assigned = unary_union([n["geometry"] for n in neighbourhoods if n["district_code"] == code])
            leftover = d_geom.difference(assigned) if not assigned.is_empty else d_geom
            pt = Point(p["lon"], p["lat"])
            if leftover.is_empty:
                poly = pt.buffer(0.003).intersection(d_geom)
            else:
                # Take leftover piece containing or nearest the point
                if leftover.geom_type == "MultiPolygon":
                    parts = list(leftover.geoms)
                    parts.sort(key=lambda g: g.distance(pt))
                    poly = parts[0]
                else:
                    poly = leftover
            neighbourhoods.append(
                {
                    "id": f"nbhd-{p['place_id']}",
                    "kind": "neighbourhood",
                    "parent_id": district["id"],
                    "code": p["place_id"],
                    "name_en": p["name_en"],
                    "name_zh": p["name_zh"],
                    "district_code": code,
                    "geometry": make_valid(poly),
                }
            )

    return neighbourhoods


def validate(districts: list[dict], neighbourhoods: list[dict]) -> None:
    by_code = {d["code"]: d for d in districts}
    errors: list[str] = []

    if not (90 <= len(neighbourhoods) <= 120):
        # soft warning — still fail if wildly off
        if len(neighbourhoods) < 50:
            errors.append(f"too few neighbourhoods: {len(neighbourhoods)}")
        print(f"WARN: neighbourhood count={len(neighbourhoods)} (expected ~100)")

    for n in neighbourhoods:
        d = by_code[n["district_code"]]
        # Most of neighbourhood should be inside district
        inter = n["geometry"].intersection(d["geometry"])
        if n["geometry"].area > 0 and inter.area / n["geometry"].area < 0.85:
            errors.append(
                f"{n['name_en']}: less than 85% inside district {n['district_code']}"
            )

    # Pairwise overlap within district
    by_d: dict[str, list] = {}
    for n in neighbourhoods:
        by_d.setdefault(n["district_code"], []).append(n)
    for code, group in by_d.items():
        for i in range(len(group)):
            for j in range(i + 1, len(group)):
                a, b = group[i], group[j]
                ov = a["geometry"].intersection(b["geometry"])
                if ov.is_empty:
                    continue
                # Allow tiny sliver overlaps (~1e-8 deg^2 ~ few m^2)
                if ov.area > 1e-7:
                    errors.append(
                        f"overlap {a['name_en']} ∩ {b['name_en']} area={ov.area:.2e}"
                    )

    if errors:
        for e in errors[:30]:
            print(f"VALIDATION ERROR: {e}")
        if len(errors) > 30:
            print(f"... and {len(errors) - 30} more")
        raise SystemExit(f"ERROR: validation failed with {len(errors)} issue(s)")
    print(
        f"Validation OK: {len(districts)} districts, {len(neighbourhoods)} neighbourhoods"
    )


def write_geojson(path: Path, features: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fc = {
        "type": "FeatureCollection",
        "features": [
            {
                "type": "Feature",
                "id": f["id"],
                "properties": {
                    "id": f["id"],
                    "kind": f["kind"],
                    "parent_id": f.get("parent_id"),
                    "code": f["code"],
                    "name_en": f["name_en"],
                    "name_zh": f["name_zh"],
                    **(
                        {"district_code": f["district_code"]}
                        if "district_code" in f
                        else {}
                    ),
                },
                "geometry": mapping(f["geometry"]),
            }
            for f in features
        ],
    }
    path.write_text(json.dumps(fc, ensure_ascii=False), encoding="utf-8")
    print(f"Wrote {path} ({len(features)} features)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--force-download", action="store_true")
    parser.add_argument(
        "--pedestrian",
        type=Path,
        default=None,
        help="Optional LandsD 3D Pedestrian Network GeoJSON; buffered 25 m. "
        "Default walkable mask is the district land polygon.",
    )
    parser.add_argument(
        "--skip-cells-preview",
        action="store_true",
        help="Skip printing sample cell counts (cells are built in the bundle step).",
    )
    args = parser.parse_args()

    had = download_had(force=args.force_download)
    districts = load_districts(had)
    picks_path = DATA_DIR / "areas" / "neighbourhood_picks.csv"
    picks = load_picks(picks_path)
    print(f"Loaded {len(picks)} neighbourhood picks")

    neighbourhoods = build_neighbourhoods(districts, picks)
    validate(districts, neighbourhoods)

    mask = None
    if args.pedestrian:
        print(f"Loading pedestrian network from {args.pedestrian}")
        mask = load_pedestrian_mask(args.pedestrian, buffer_m=25.0)

    # Optionally apply mask (primarily for downstream cell building)
    if mask is not None:
        for d in districts:
            d["geometry"] = apply_mask(d["geometry"], mask)
        for n in neighbourhoods:
            n["geometry"] = apply_mask(n["geometry"], mask)

    write_geojson(DATA_DIR / "areas" / "districts.geojson", districts)
    write_geojson(DATA_DIR / "areas" / "neighbourhoods.geojson", neighbourhoods)

    if not args.skip_cells_preview:
        # Quick sanity: cells for Central district if present
        sample = next((d for d in districts if d["code"] == "CW"), districts[0])
        cells = cells_inside_polygon(sample["geometry"], precision=7)
        print(f"Sample geohash-7 cells for {sample['name_en']}: {len(cells)}")


if __name__ == "__main__":
    main()
