#!/usr/bin/env python3
"""Build Packages/.../Resources/offline.sqlite from pipeline outputs."""

from __future__ import annotations

import csv
import json
import sqlite3
import sys
from datetime import datetime, timezone
from pathlib import Path

from shapely.geometry import shape
from shapely.validation import make_valid

_ROOT = Path(__file__).resolve().parents[1]
if str(_ROOT) not in sys.path:
    sys.path.insert(0, str(_ROOT))

from areas.geohash import cells_inside_polygon, subsample_cells  # noqa: E402
from data_pipeline.paths import DATA_DIR, OFFLINE_SQLITE  # noqa: E402

AREA_CELL_SOFT_CAP = 8000
TOTAL_CELL_PREF = 80_000
BUNDLE_VERSION = "2"


SCHEMA = """
CREATE TABLE bundle_meta(
  key TEXT PRIMARY KEY,
  value TEXT
);
CREATE TABLE areas(
  id TEXT PRIMARY KEY,
  kind TEXT,
  parent_id TEXT,
  code TEXT,
  name_en TEXT,
  name_zh TEXT,
  geom_json TEXT,
  cell_count INT,
  version INT
);
CREATE TABLE area_photos(
  area_id TEXT PRIMARY KEY,
  small_url TEXT NOT NULL,
  large_url TEXT NOT NULL,
  author TEXT,
  license TEXT,
  page_url TEXT
);
CREATE TABLE area_cells(
  area_id TEXT,
  cell TEXT,
  PRIMARY KEY(area_id, cell)
);
CREATE TABLE amenities(
  id INTEGER PRIMARY KEY,
  external_id TEXT UNIQUE,
  kind TEXT,
  subkind TEXT,
  name_en TEXT,
  name_zh TEXT,
  address_en TEXT,
  address_zh TEXT,
  lat REAL,
  lon REAL,
  district_code TEXT,
  attrs_json TEXT,
  source_name TEXT,
  source_updated_at TEXT
);
CREATE VIRTUAL TABLE amenities_idx USING rtree(
  id, minLat, maxLat, minLon, maxLon
);
CREATE TABLE mtr_stations(
  code TEXT PRIMARY KEY,
  name_en TEXT,
  name_zh TEXT,
  line_code TEXT,
  lat REAL,
  lon REAL,
  color_hex TEXT
);
CREATE TABLE mtr_exits(
  id TEXT PRIMARY KEY,
  station_code TEXT,
  name TEXT,
  lat REAL,
  lon REAL
);
CREATE TABLE pois(
  id TEXT PRIMARY KEY,
  category TEXT,
  name_en TEXT,
  name_zh TEXT,
  blurb_en TEXT,
  blurb_zh TEXT,
  lat REAL,
  lon REAL,
  district_code TEXT,
  tags TEXT,
  indoor INT,
  kid_friendly INT,
  step_free INT,
  typical_dwell_min INT,
  opening_hours TEXT
);
"""


def _load_fc(path: Path) -> list[dict]:
    data = json.loads(path.read_text(encoding="utf-8"))
    return list(data.get("features") or [])


def _simplify_geom(geom, tol: float = 0.00015) -> dict:
    g = make_valid(geom)
    if g.is_empty:
        return json.loads(json.dumps({"type": "GeometryCollection", "geometries": []}))
    try:
        simplified = g.simplify(tol, preserve_topology=True)
        if simplified.is_empty:
            simplified = g
    except Exception:
        simplified = g
    return json.loads(json.dumps(simplified.__geo_interface__))


def build_areas(conn: sqlite3.Connection) -> tuple[int, bool]:
    districts = _load_fc(DATA_DIR / "areas" / "districts.geojson")
    neighbourhoods = _load_fc(DATA_DIR / "areas" / "neighbourhoods.geojson")
    features = districts + neighbourhoods

    # First pass: true cell counts + stored cells
    area_rows = []
    cell_rows: list[tuple[str, str]] = []
    sampled = False
    total_stored = 0

    for feat in features:
        props = feat["properties"]
        geom = make_valid(shape(feat["geometry"]))
        area_id = props["id"]
        print(f"  cells for {area_id} ({props.get('name_en')})...")
        true_cells = cells_inside_polygon(geom, precision=7)
        true_count = len(true_cells)
        store = true_cells
        if true_count > AREA_CELL_SOFT_CAP:
            store = subsample_cells(true_cells, AREA_CELL_SOFT_CAP)
            sampled = True
            print(f"    subsampled {true_count} -> {len(store)}")
        total_stored += len(store)
        area_rows.append(
            (
                area_id,
                props.get("kind"),
                props.get("parent_id"),
                props.get("code"),
                props.get("name_en"),
                props.get("name_zh"),
                json.dumps(_simplify_geom(geom), ensure_ascii=False),
                true_count,
                1,
            )
        )
        for c in store:
            cell_rows.append((area_id, c))

    # If still over preferred total, further subsample proportionally
    if total_stored > TOTAL_CELL_PREF:
        sampled = True
        scale = TOTAL_CELL_PREF / total_stored
        print(f"  total stored cells {total_stored} > {TOTAL_CELL_PREF}; scaling by {scale:.3f}")
        by_area: dict[str, list[str]] = {}
        for aid, cell in cell_rows:
            by_area.setdefault(aid, []).append(cell)
        cell_rows = []
        for aid, cells in by_area.items():
            lim = max(50, int(len(cells) * scale))
            for c in subsample_cells(cells, lim):
                cell_rows.append((aid, c))

    conn.executemany(
        "INSERT INTO areas(id, kind, parent_id, code, name_en, name_zh, geom_json, cell_count, version) "
        "VALUES (?,?,?,?,?,?,?,?,?)",
        area_rows,
    )
    conn.executemany("INSERT INTO area_cells(area_id, cell) VALUES (?,?)", cell_rows)
    print(f"Areas: {len(area_rows)}; stored cells: {len(cell_rows)}; sampled={sampled}")
    return len(cell_rows), sampled


def build_area_photos(conn: sqlite3.Connection) -> int:
    """One fixed photo per district from data/areas/district_photos.json (hand-edited; Wikimedia Commons, free licences)."""
    path = DATA_DIR / "areas" / "district_photos.json"
    if not path.exists():
        print("WARN: district_photos.json missing; area_photos table empty")
        return 0
    photos = json.loads(path.read_text(encoding="utf-8"))
    conn.executemany(
        "INSERT OR REPLACE INTO area_photos(area_id, small_url, large_url, author, license, page_url) VALUES (?,?,?,?,?,?)",
        [
            (area_id, p["small"], p["large"], p.get("author", ""), p.get("license", ""), p.get("page", ""))
            for area_id, p in sorted(photos.items())
        ],
    )
    print(f"Area photos: {len(photos)}")
    return len(photos)


def build_amenities(conn: sqlite3.Connection) -> int:
    path = DATA_DIR / "amenities" / "fehd.geojson"
    if not path.exists():
        print("WARN: fehd.geojson missing; amenities table empty")
        return 0
    features = _load_fc(path)
    n = 0
    for i, feat in enumerate(features, start=1):
        p = feat["properties"]
        coords = feat["geometry"]["coordinates"]
        lon, lat = float(coords[0]), float(coords[1])
        attrs = p.get("attrs") or {}
        conn.execute(
            "INSERT INTO amenities(id, external_id, kind, subkind, name_en, name_zh, "
            "address_en, address_zh, lat, lon, district_code, attrs_json, source_name, source_updated_at) "
            "VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
            (
                i,
                p.get("external_id") or f"amenity-{i}",
                p.get("kind"),
                p.get("subkind"),
                p.get("name_en"),
                p.get("name_zh"),
                p.get("address_en") or "",
                p.get("address_zh") or "",
                lat,
                lon,
                p.get("district_code") or "",
                json.dumps(attrs, ensure_ascii=False),
                p.get("source_name") or "",
                p.get("source_updated_at") or "",
            ),
        )
        # R*Tree: point as zero-area box
        conn.execute(
            "INSERT INTO amenities_idx(id, minLat, maxLat, minLon, maxLon) VALUES (?,?,?,?,?)",
            (i, lat, lat, lon, lon),
        )
        n += 1
    print(f"Amenities: {n}")
    return n


def build_mtr(conn: sqlite3.Connection) -> None:
    stations = DATA_DIR / "transit" / "mtr_stations.csv"
    with stations.open(encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    conn.executemany(
        "INSERT INTO mtr_stations(code, name_en, name_zh, line_code, lat, lon, color_hex) "
        "VALUES (?,?,?,?,?,?,?)",
        [
            (
                r["code"],
                r["name_en"],
                r["name_zh"],
                r["line_code"],
                float(r["lat"]),
                float(r["lon"]),
                r.get("color_hex") or "",
            )
            for r in rows
        ],
    )
    exits = DATA_DIR / "transit" / "mtr_exits.csv"
    with exits.open(encoding="utf-8") as f:
        erows = list(csv.DictReader(f))
    conn.executemany(
        "INSERT INTO mtr_exits(id, station_code, name, lat, lon) VALUES (?,?,?,?,?)",
        [
            (
                r["id"],
                r["station_code"],
                r["name"],
                float(r["lat"]),
                float(r["lon"]),
            )
            for r in erows
        ],
    )
    print(f"MTR stations: {len(rows)}; exits: {len(erows)}")


def build_pois(conn: sqlite3.Connection) -> int:
    path = DATA_DIR / "pois" / "pois.geojson"
    features = _load_fc(path)
    rows = []
    for feat in features:
        p = feat["properties"]
        lon, lat = feat["geometry"]["coordinates"]
        tags = p.get("tags") or []
        if isinstance(tags, list):
            tags_s = ",".join(tags)
        else:
            tags_s = str(tags)
        rows.append(
            (
                p["id"],
                p.get("category"),
                p.get("name_en"),
                p.get("name_zh"),
                p.get("blurb_en"),
                p.get("blurb_zh"),
                float(lat),
                float(lon),
                p.get("district_code"),
                tags_s,
                1 if p.get("indoor") else 0,
                1 if p.get("kid_friendly") else 0,
                1 if p.get("step_free") else 0,
                int(p.get("typical_dwell_min") or 30),
                p.get("opening_hours"),
            )
        )
    conn.executemany(
        "INSERT INTO pois(id, category, name_en, name_zh, blurb_en, blurb_zh, lat, lon, "
        "district_code, tags, indoor, kid_friendly, step_free, typical_dwell_min, opening_hours) "
        "VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
        rows,
    )
    print(f"POIs: {len(rows)}")
    return len(rows)


def main() -> None:
    for required in (
        DATA_DIR / "areas" / "districts.geojson",
        DATA_DIR / "areas" / "neighbourhoods.geojson",
        DATA_DIR / "pois" / "pois.geojson",
        DATA_DIR / "transit" / "mtr_stations.csv",
    ):
        if not required.exists():
            raise SystemExit(f"ERROR: missing required input {required}; run earlier pipeline steps")

    OFFLINE_SQLITE.parent.mkdir(parents=True, exist_ok=True)
    if OFFLINE_SQLITE.exists():
        OFFLINE_SQLITE.unlink()

    print(f"Building {OFFLINE_SQLITE}")
    conn = sqlite3.connect(str(OFFLINE_SQLITE))
    try:
        conn.executescript(SCHEMA)
        print("Computing area cells...")
        cell_n, sampled = build_areas(conn)
        build_area_photos(conn)
        build_amenities(conn)
        build_mtr(conn)
        build_pois(conn)

        attribution = (
            "District boundaries: Home Affairs Department, HKSAR. "
            "District photos: Wikimedia Commons contributors (credited per photo). "
            "Amenities: Food and Environmental Hygiene Department / DATA.GOV.HK; "
            "curated mall hours (editorial). "
            "MTR stations: curated seed for OpenTrace. "
            "POIs: editorial curated seed (not licensed venue data)."
        )
        meta = {
            "version": BUNDLE_VERSION,
            "built_at": datetime.now(timezone.utc).isoformat(),
            "attribution": attribution,
            "areas_cells_sampled": "1" if sampled else "0",
            "stored_area_cells": str(cell_n),
        }
        conn.executemany(
            "INSERT INTO bundle_meta(key, value) VALUES (?,?)",
            list(meta.items()),
        )
        conn.commit()
    finally:
        conn.close()

    size = OFFLINE_SQLITE.stat().st_size
    print(f"Done: {OFFLINE_SQLITE} ({size:,} bytes)")


if __name__ == "__main__":
    main()
