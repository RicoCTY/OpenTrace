#!/usr/bin/env python3
"""Import FEHD facility XML (toilets/markets) and merge curated malls."""

from __future__ import annotations

import csv
import json
import sys
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from pathlib import Path

import httpx

_ROOT = Path(__file__).resolve().parents[1]
if str(_ROOT) not in sys.path:
    sys.path.insert(0, str(_ROOT))

from data_pipeline.paths import CACHE_DIR, DATA_DIR, ensure_cache  # noqa: E402

FEHD_EN = "https://www.fehd.gov.hk/english/map/fehd_map_e.xml"
FEHD_TC = "https://www.fehd.gov.hk/tc_chi/map/fehd_map_c.xml"

# FEHD map_type codes for toilets and markets (from map_type_CODE in the XML).
TOILET_TYPES = {"toilet", "portable_toilet", "ap"}
MARKET_TYPES = {"market"}

# Map FEHD districtID quirks onto our short codes.
DISTRICT_MAP = {
    "CW": "CW",
    "E": "E",
    "S": "S",
    "Wch": "WC",
    "WC": "WC",
    "Is": "IS",
    "IS": "IS",
    "YT": "YTM",
    "MK": "YTM",
    "YTM": "YTM",
    "SSP": "SSP",
    "KC": "KC",
    "WTS": "WTS",
    "KT": "KT",
    "TW": "TW",
    "KwT": "KW",
    "KW": "KW",
    "N": "N",
    "TP": "TP",
    "SK": "SK",
    "ST": "ST",
    "TM": "TM",
    "YL": "YL",
}


def _local(tag: str) -> str:
    return tag.split("}")[-1] if "}" in tag else tag


def _text(el: ET.Element | None) -> str:
    if el is None or el.text is None:
        return ""
    return el.text.strip()


def _child(el: ET.Element, name: str) -> str:
    for child in el:
        if _local(child.tag) == name:
            return _text(child)
    return ""


def _fetch(url: str, cache_name: str) -> Path | None:
    ensure_cache()
    dest = CACHE_DIR / cache_name
    try:
        with httpx.Client(timeout=90.0, follow_redirects=True) as client:
            resp = client.get(url)
            resp.raise_for_status()
            dest.write_bytes(resp.content)
            print(f"Downloaded {url} -> {dest} ({len(resp.content)} bytes)")
            return dest
    except Exception as exc:
        print(f"WARN: failed to download {url}: {exc}")
        if dest.exists():
            print(f"Using cached {dest}")
            return dest
        return None


def _parse_fehd(path: Path, lang: str) -> list[dict]:
    try:
        tree = ET.parse(path)
    except ET.ParseError as exc:
        print(f"WARN: XML parse error in {path}: {exc}")
        return []
    root = tree.getroot()
    items: list[dict] = []
    seen: set[str] = set()

    for el in root.iter():
        if _local(el.tag) != "map":
            continue
        map_type = _child(el, "map_type")
        if map_type in TOILET_TYPES:
            kind = "toilet"
        elif map_type in MARKET_TYPES:
            kind = "market"
        else:
            continue

        coord = _child(el, "map_coordinate")
        if "," not in coord:
            continue
        try:
            lat_s, lon_s = coord.split(",", 1)
            lat = float(lat_s.strip())
            lon = float(lon_s.strip())
        except ValueError:
            continue
        if not (22.1 < lat < 22.6 and 113.8 < lon < 114.5):
            continue

        map_id = _child(el, "mapID") or f"{lat:.5f},{lon:.5f}"
        if map_id in seen:
            continue
        seen.add(map_id)

        if lang == "en":
            name = _child(el, "name_e")
            address = _child(el, "address_e")
            hours = _child(el, "openHr_e")
            name_en, name_zh = name, ""
            address_en, address_zh = address, ""
        else:
            name = _child(el, "name_c") or _child(el, "name_e")
            address = _child(el, "address_c") or _child(el, "address_e")
            hours = _child(el, "openHr_c") or _child(el, "openHr_e")
            name_en, name_zh = "", name
            address_en, address_zh = "", address

        district_raw = _child(el, "districtID")
        district = DISTRICT_MAP.get(district_raw, district_raw)

        items.append(
            {
                "external_id": f"fehd:{map_id}",
                "kind": kind,
                "subkind": map_type,
                "name_en": name_en,
                "name_zh": name_zh,
                "address_en": address_en,
                "address_zh": address_zh,
                "lat": lat,
                "lon": lon,
                "district_code": district,
                "attrs": {
                    "opening_hours": hours or None,
                    "map_type": map_type,
                    "remarks": _child(el, "remarks_e") or _child(el, "remarks_c") or None,
                    "update_date": _child(el, "updateDate") or None,
                },
                "source_name": "FEHD",
                "source_updated_at": (_child(el, "updateDate") or "")[:10]
                or datetime.now(timezone.utc).strftime("%Y-%m-%d"),
            }
        )
    return items


def _merge_bilingual(en_items: list[dict], tc_items: list[dict]) -> list[dict]:
    by_id: dict[str, dict] = {it["external_id"]: it for it in en_items}
    for it in tc_items:
        eid = it["external_id"]
        if eid in by_id:
            if it["name_zh"]:
                by_id[eid]["name_zh"] = it["name_zh"]
            if it["address_zh"]:
                by_id[eid]["address_zh"] = it["address_zh"]
            # Prefer TC opening hours text when EN missing
            if not by_id[eid]["attrs"].get("opening_hours") and it["attrs"].get("opening_hours"):
                by_id[eid]["attrs"]["opening_hours"] = it["attrs"]["opening_hours"]
        else:
            by_id[eid] = it
    out = list(by_id.values())
    for it in out:
        if not it["name_zh"]:
            it["name_zh"] = it["name_en"]
        if not it["name_en"]:
            it["name_en"] = it["name_zh"]
    return out


def _load_malls() -> list[dict]:
    path = DATA_DIR / "amenities" / "malls.csv"
    out = []
    with path.open(encoding="utf-8") as f:
        for row in csv.DictReader(f):
            out.append(
                {
                    "external_id": f"mall:{row['name_en']}",
                    "kind": "indoor_ac",
                    "subkind": "mall",
                    "name_en": row["name_en"],
                    "name_zh": row["name_zh"],
                    "address_en": "",
                    "address_zh": "",
                    "lat": float(row["lat"]),
                    "lon": float(row["lon"]),
                    "district_code": row["district_code"],
                    "attrs": {
                        "hours": row.get("hours"),
                        "has_toilet": row.get("has_toilet", "").lower() == "true",
                        "has_seating": row.get("has_seating", "").lower() == "true",
                    },
                    "source_name": "curated_malls",
                    "source_updated_at": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
                }
            )
    return out


def _write_geojson(path: Path, amenities: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    features = []
    for a in amenities:
        features.append(
            {
                "type": "Feature",
                "properties": {
                    "external_id": a["external_id"],
                    "kind": a["kind"],
                    "subkind": a["subkind"],
                    "name_en": a["name_en"],
                    "name_zh": a["name_zh"],
                    "address_en": a["address_en"],
                    "address_zh": a["address_zh"],
                    "district_code": a["district_code"],
                    "attrs": a["attrs"],
                    "source_name": a["source_name"],
                    "source_updated_at": a["source_updated_at"],
                },
                "geometry": {
                    "type": "Point",
                    "coordinates": [a["lon"], a["lat"]],
                },
            }
        )
    path.write_text(
        json.dumps({"type": "FeatureCollection", "features": features}, ensure_ascii=False),
        encoding="utf-8",
    )
    print(f"Wrote {path} ({len(features)} amenities)")


def _write_sources(fehd_ok: bool, fehd_count: int, mall_count: int) -> None:
    path = DATA_DIR / "amenities" / "sources.json"
    sources = [
        {
            "name": "FEHD",
            "licence": "DATA.GOV.HK / FEHD open data terms",
            "attribution": "Food and Environmental Hygiene Department, HKSAR Government; DATA.GOV.HK",
            "url": FEHD_EN,
            "expected_interval_days": 7,
            "last_success_at": datetime.now(timezone.utc).isoformat() if fehd_ok else None,
            "row_count": fehd_count,
        },
        {
            "name": "curated_malls",
            "licence": "Editorial curated list (not official hours data)",
            "attribution": "WalkTogether curated mall hours",
            "url": "data/amenities/malls.csv",
            "expected_interval_days": 90,
            "last_success_at": datetime.now(timezone.utc).isoformat(),
            "row_count": mall_count,
        },
    ]
    path.write_text(json.dumps(sources, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Wrote {path}")


def main() -> None:
    en_path = _fetch(FEHD_EN, "fehd_map_e.xml")
    tc_path = _fetch(FEHD_TC, "fehd_map_c.xml")

    en_items = _parse_fehd(en_path, "en") if en_path else []
    tc_items = _parse_fehd(tc_path, "tc") if tc_path else []
    fehd = _merge_bilingual(en_items, tc_items)
    malls = _load_malls()
    all_amenities = fehd + malls
    _write_geojson(DATA_DIR / "amenities" / "fehd.geojson", all_amenities)
    _write_sources(fehd_ok=bool(fehd), fehd_count=len(fehd), mall_count=len(malls))
    toilets = sum(1 for a in fehd if a["kind"] == "toilet")
    markets = sum(1 for a in fehd if a["kind"] == "market")
    print(f"FEHD: {len(fehd)} (toilets={toilets}, markets={markets}); malls={len(malls)}")


if __name__ == "__main__":
    main()
