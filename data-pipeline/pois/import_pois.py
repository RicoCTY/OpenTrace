#!/usr/bin/env python3
"""Merge curated.yaml POIs into data/pois/pois.geojson."""

from __future__ import annotations

import json
import sys
from pathlib import Path

_ROOT = Path(__file__).resolve().parents[1]
if str(_ROOT) not in sys.path:
    sys.path.insert(0, str(_ROOT))

from data_pipeline.paths import DATA_DIR  # noqa: E402

try:
    import yaml
except ImportError:
    yaml = None


def _parse_simple_yaml(text: str) -> list[dict]:
    """Minimal YAML subset parser for our curated POI list (no PyYAML required).

    Supports the structure written in data/pois/curated.yaml: a top-level
    ``pois:`` list of mappings with scalar values and simple tag lists.
    """
    pois: list[dict] = []
    current: dict | None = None
    in_pois = False

    for raw in text.splitlines():
        line = raw.rstrip()
        if not line or line.lstrip().startswith("#"):
            continue
        if line.strip() == "pois:":
            in_pois = True
            continue
        if not in_pois:
            continue
        if line.startswith("  - "):
            if current:
                pois.append(current)
            current = {}
            rest = line[4:].strip()
            if rest and ":" in rest:
                k, v = rest.split(":", 1)
                current[k.strip()] = _scalar(v.strip())
            continue
        if current is None:
            continue
        if line.startswith("    ") and ":" in line:
            k, v = line.strip().split(":", 1)
            v = v.strip()
            if v.startswith("[") and v.endswith("]"):
                inner = v[1:-1].strip()
                if not inner:
                    current[k] = []
                else:
                    current[k] = [
                        _scalar(p.strip()) for p in inner.split(",") if p.strip()
                    ]
            else:
                current[k] = _scalar(v)
    if current:
        pois.append(current)
    return pois


def _scalar(v: str):
    if v == "null" or v == "~" or v == "":
        return None
    if v in ("true", "True"):
        return True
    if v in ("false", "False"):
        return False
    if (v.startswith('"') and v.endswith('"')) or (v.startswith("'") and v.endswith("'")):
        return v[1:-1]
    try:
        if "." in v:
            return float(v)
        return int(v)
    except ValueError:
        return v


def load_pois(path: Path) -> list[dict]:
    text = path.read_text(encoding="utf-8")
    if yaml is not None:
        data = yaml.safe_load(text)
        return list(data.get("pois") or [])
    return _parse_simple_yaml(text)


def main() -> None:
    curated = DATA_DIR / "pois" / "curated.yaml"
    pois = load_pois(curated)
    if len(pois) < 40:
        raise SystemExit(f"ERROR: expected at least 40 curated POIs, got {len(pois)}")

    features = []
    for p in pois:
        tags = p.get("tags") or []
        if isinstance(tags, str):
            tags = [t.strip() for t in tags.split(",") if t.strip()]
        features.append(
            {
                "type": "Feature",
                "id": p["id"],
                "properties": {
                    "id": p["id"],
                    "category": p.get("category"),
                    "name_en": p.get("name_en"),
                    "name_zh": p.get("name_zh"),
                    "blurb_en": p.get("blurb_en"),
                    "blurb_zh": p.get("blurb_zh"),
                    "district_code": p.get("district_code"),
                    "tags": tags,
                    "indoor": bool(p.get("indoor")),
                    "kid_friendly": bool(p.get("kid_friendly")),
                    "step_free": bool(p.get("step_free")),
                    "typical_dwell_min": int(p.get("typical_dwell_min") or 30),
                    "opening_hours": p.get("opening_hours"),
                    "apple_place_id": p.get("apple_place_id") or "",
                    "source": "curated_editorial",
                },
                "geometry": {
                    "type": "Point",
                    "coordinates": [float(p["lon"]), float(p["lat"])],
                },
            }
        )

    out = DATA_DIR / "pois" / "pois.geojson"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(
        json.dumps({"type": "FeatureCollection", "features": features}, ensure_ascii=False),
        encoding="utf-8",
    )
    print(f"Wrote {out} ({len(features)} POIs)")


if __name__ == "__main__":
    main()
