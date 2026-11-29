#!/usr/bin/env python3
"""Fetch bus route-stop data and ensure curated MTR files are present.

KMB/LWB and Citybus APIs are fetched when the network is available. On failure,
curated MTR station/segment/exit CSVs are still written/verified and the script
exits 0 with a warning (bus data is best-effort for the weekly job).
"""

from __future__ import annotations

import csv
import json
import shutil
import sys
import warnings
from pathlib import Path

import httpx

_ROOT = Path(__file__).resolve().parents[1]
if str(_ROOT) not in sys.path:
    sys.path.insert(0, str(_ROOT))

from data_pipeline.paths import CACHE_DIR, DATA_DIR, ensure_cache  # noqa: E402

KMB_ROUTE = "https://data.etabus.gov.hk/v1/transport/kmb/route"
KMB_STOP = "https://data.etabus.gov.hk/v1/transport/kmb/stop"
KMB_ROUTE_STOP = "https://data.etabus.gov.hk/v1/transport/kmb/route-stop"
CTB_ROUTE = "https://rt.data.gov.hk/v2/transport/citybus/route/CTB"


def _ensure_mtr_files() -> None:
    """Copy curated MTR CSVs into data/transit if missing (they are authored there)."""
    transit = DATA_DIR / "transit"
    transit.mkdir(parents=True, exist_ok=True)
    for name in ("mtr_stations.csv", "mtr_segments.csv", "mtr_exits.csv"):
        path = transit / name
        if not path.exists():
            raise SystemExit(f"ERROR: required curated file missing: {path}")
        # Rewrite to normalise line endings / ensure committed form
        rows = list(csv.DictReader(path.open(encoding="utf-8")))
        if not rows:
            raise SystemExit(f"ERROR: empty curated file: {path}")
        with path.open("w", encoding="utf-8", newline="") as f:
            writer = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
            writer.writeheader()
            writer.writerows(rows)
        print(f"Verified {path} ({len(rows)} rows)")


def _get_json(url: str) -> dict | list | None:
    try:
        with httpx.Client(timeout=60.0, follow_redirects=True) as client:
            resp = client.get(url)
            resp.raise_for_status()
            return resp.json()
    except Exception as exc:
        print(f"WARN: bus fetch failed for {url}: {exc}")
        return None


def _write_bus_snapshot(name: str, payload) -> bool:
    if payload is None:
        return False
    ensure_cache()
    out = DATA_DIR / "transit" / name
    # Keep network dumps under cache; only a slim summary goes to data/
    cache_path = CACHE_DIR / name
    cache_path.write_text(json.dumps(payload), encoding="utf-8")
    # Slim public summary for the repo
    if isinstance(payload, dict) and "data" in payload:
        data = payload["data"]
        count = len(data) if isinstance(data, list) else 1
    elif isinstance(payload, list):
        count = len(payload)
        data = payload
    else:
        count = 1
        data = payload
    summary = {"source": name, "count": count, "sample": (data[:3] if isinstance(data, list) else data)}
    out.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote bus summary {out} (count={count}); raw cached at {cache_path}")
    return True


def main() -> None:
    _ensure_mtr_files()

    bus_ok = True
    if not _write_bus_snapshot("kmb_routes.json", _get_json(KMB_ROUTE)):
        bus_ok = False
    if not _write_bus_snapshot("kmb_stops.json", _get_json(KMB_STOP)):
        bus_ok = False
    if not _write_bus_snapshot("kmb_route_stops.json", _get_json(KMB_ROUTE_STOP)):
        bus_ok = False
    if not _write_bus_snapshot("ctb_routes.json", _get_json(CTB_ROUTE)):
        bus_ok = False

    if not bus_ok:
        warnings.warn(
            "One or more bus API fetches failed; curated MTR files were written. "
            "Re-run when network is available.",
            stacklevel=1,
        )
        print("WARN: bus data incomplete; exiting 0 with curated MTR only.")
    else:
        print("Transit import complete (MTR + bus).")


if __name__ == "__main__":
    main()
