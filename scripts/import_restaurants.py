#!/usr/bin/env python3
"""Import FEHD licensed restaurants (CSDI GeoJSON) into public.amenities as kind 'restaurant'.

Writes batched, idempotent SQL files and applies them to the linked Supabase project:
    python3 scripts/import_restaurants.py
Licences no longer in the feed are retired, so running it again keeps the table current.
"""

import json
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FEED = ("https://portal.csdi.gov.hk/csdi-webpage/file-api"
        "?dataset_id=fehd_rcd_1630036390312_58893&format=geojson&layer_name=FEHD_RL")
BATCH = 2500


def sql(value):
    if value is None or value == "":
        return "null"
    return "'" + str(value).replace("'", "''") + "'"


def tidy(text):
    """FEHD addresses are upper case; title-case them for display, keeping floor markers like G/F."""
    if not text:
        return ""
    words = []
    for word in text.split(" "):
        words.append(word if "/" in word or any(ch.isdigit() for ch in word) else word.capitalize())
    return " ".join(words)


def main():
    print("Downloading FEHD restaurant licences…")
    with urllib.request.urlopen(urllib.request.Request(FEED, headers={"User-Agent": "OpenTrace import"}), timeout=180) as r:
        features = json.load(r)["features"]
    rows = {}
    for feature in features:
        props = feature["properties"]
        licence = (props.get("SEARCH02_EN") or "").strip()
        lon, lat = feature["geometry"]["coordinates"]
        name = (props.get("NSEARCH03_EN") or "").strip()
        if not licence or not name or not (22.1 < lat < 22.6 and 113.8 < lon < 114.5):
            continue
        rows[licence] = (
            "('restaurant', {subkind}, {name_en}, {name_zh}, {address_en}, {address_zh}, "
            "extensions.st_setsrid(extensions.st_makepoint({lon}, {lat}), 4326), {district}, "
            "{attrs}::jsonb, 'fehd_restaurants', {ref}, now())"
        ).format(
            subkind=sql(props.get("NAME_EN")), name_en=sql(name), name_zh=sql((props.get("NSEARCH03_TC") or "").strip()),
            address_en=sql(tidy(props.get("ADDRESS_EN"))), address_zh=sql(props.get("ADDRESS_TC")),
            lon=lon, lat=lat, district=sql(props.get("SEARCH01_EN")),
            attrs=sql(json.dumps({"licence_type_zh": props.get("NAME_TC"), "expires": props.get("NSEARCH05_EN"),
                                  "district_zh": props.get("SEARCH01_TC")}, ensure_ascii=False)),
            ref=sql(licence),
        )
    values = list(rows.values())
    print(f"{len(values)} restaurants")
    with tempfile.TemporaryDirectory() as folder:
        files = []
        for start in range(0, len(values), BATCH):
            path = Path(folder) / f"restaurants_{start // BATCH:02d}.sql"
            path.write_text(
                "insert into public.amenities (kind, subkind, name_en, name_zh, address_en, address_zh, geom, "
                "district_code, attrs, source_id, source_ref, fetched_at) values\n"
                + ",\n".join(values[start:start + BATCH])
                + "\non conflict (source_id, source_ref) do update set subkind = excluded.subkind, name_en = excluded.name_en, "
                "name_zh = excluded.name_zh, address_en = excluded.address_en, address_zh = excluded.address_zh, "
                "geom = excluded.geom, district_code = excluded.district_code, attrs = excluded.attrs, "
                "fetched_at = now(), retired_at = null, updated_at = now();\n"
            )
            files.append(path)
        refs = ", ".join(sql(ref) for ref in rows)
        finish = Path(folder) / "restaurants_finish.sql"
        finish.write_text(
            f"update public.amenities set retired_at = now() where source_id = 'fehd_restaurants' "
            f"and retired_at is null and source_ref not in ({refs});\n"
            f"update public.data_sources set last_success_at = now(), last_row_count = {len(values)} where id = 'fehd_restaurants';\n"
        )
        files.append(finish)
        for index, path in enumerate(files, 1):
            print(f"Applying {index}/{len(files)}…", flush=True)
            result = subprocess.run(["supabase", "db", "query", "--linked", "-f", str(path)],
                                    cwd=ROOT, capture_output=True, text=True)
            if result.returncode != 0:
                print(result.stdout[-2000:], result.stderr[-2000:])
                sys.exit(1)
    print("Done.")


if __name__ == "__main__":
    main()
