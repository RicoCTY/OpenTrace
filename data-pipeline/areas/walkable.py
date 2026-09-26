"""Walkable mask helpers for area cell generation.

By default the walkable mask is the district (or neighbourhood) land polygon
itself. The Lands Department 3D Pedestrian Network (~608 MB) is optional and
is never downloaded by this pipeline. Pass ``--pedestrian PATH`` to
``build_areas.py`` to clip cells to a 25 m buffer of that network instead.
"""

from __future__ import annotations

import json
from pathlib import Path

from shapely.geometry import mapping, shape
from shapely.ops import unary_union
from shapely.geometry.base import BaseGeometry


def land_mask(geom: BaseGeometry) -> BaseGeometry:
    """Default walkable mask: the land polygon as-is."""
    return geom


def load_pedestrian_mask(path: Path, buffer_m: float = 25.0) -> BaseGeometry:
    """Load a GeoJSON pedestrian network and buffer it by ``buffer_m`` metres.

    Coordinates are assumed WGS84. Buffering uses a simple degree approximation
    (~111_320 m per degree latitude) suitable for Hong Kong extents.
    """
    data = json.loads(path.read_text(encoding="utf-8"))
    geoms = [shape(f["geometry"]) for f in data["features"] if f.get("geometry")]
    if not geoms:
        raise ValueError(f"no geometries in pedestrian network: {path}")
    merged = unary_union(geoms)
    # ~ metres to degrees at HK latitude (~22.3°)
    deg = buffer_m / 111_320.0
    return merged.buffer(deg)


def apply_mask(area_geom: BaseGeometry, mask: BaseGeometry | None) -> BaseGeometry:
    """Intersect area geometry with an optional walkable mask."""
    if mask is None:
        return land_mask(area_geom)
    clipped = area_geom.intersection(mask)
    if clipped.is_empty:
        return area_geom  # fall back so areas still get some cells
    return clipped


def mask_to_geojson(mask: BaseGeometry) -> dict:
    return {"type": "Feature", "properties": {}, "geometry": mapping(mask)}
