"""Geohash encode/decode matching the standard public algorithm.

Alphabet: 0123456789bcdefghjkmnpqrstuvwxyz
Reference: encode(57.64911, 10.40744, precision=11) == 'u4pruydqqvj'
"""

from __future__ import annotations

from typing import Iterable

BASE32 = "0123456789bcdefghjkmnpqrstuvwxyz"
BASE32_MAP = {c: i for i, c in enumerate(BASE32)}


def encode(lat: float, lon: float, precision: int = 7) -> str:
    """Encode WGS84 lat/lon to a geohash string of the given precision."""
    if not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
        raise ValueError(f"lat/lon out of range: {lat}, {lon}")
    if precision < 1:
        raise ValueError("precision must be >= 1")

    lat_interval = [-90.0, 90.0]
    lon_interval = [-180.0, 180.0]
    geohash: list[str] = []
    bits = [16, 8, 4, 2, 1]
    bit = 0
    ch = 0
    even = True

    while len(geohash) < precision:
        if even:
            mid = (lon_interval[0] + lon_interval[1]) / 2.0
            if lon >= mid:
                ch |= bits[bit]
                lon_interval[0] = mid
            else:
                lon_interval[1] = mid
        else:
            mid = (lat_interval[0] + lat_interval[1]) / 2.0
            if lat >= mid:
                ch |= bits[bit]
                lat_interval[0] = mid
            else:
                lat_interval[1] = mid
        even = not even
        if bit < 4:
            bit += 1
        else:
            geohash.append(BASE32[ch])
            bit = 0
            ch = 0

    return "".join(geohash)


def decode_exactly(geohash: str) -> tuple[float, float, float, float]:
    """Return (lat, lon, lat_err, lon_err) for the cell centre and half-sizes."""
    lat_interval = [-90.0, 90.0]
    lon_interval = [-180.0, 180.0]
    even = True

    for char in geohash.lower():
        if char not in BASE32_MAP:
            raise ValueError(f"invalid geohash character: {char!r}")
        cd = BASE32_MAP[char]
        for mask in (16, 8, 4, 2, 1):
            if even:
                mid = (lon_interval[0] + lon_interval[1]) / 2.0
                if cd & mask:
                    lon_interval[0] = mid
                else:
                    lon_interval[1] = mid
            else:
                mid = (lat_interval[0] + lat_interval[1]) / 2.0
                if cd & mask:
                    lat_interval[0] = mid
                else:
                    lat_interval[1] = mid
            even = not even

    lat = (lat_interval[0] + lat_interval[1]) / 2.0
    lon = (lon_interval[0] + lon_interval[1]) / 2.0
    lat_err = (lat_interval[1] - lat_interval[0]) / 2.0
    lon_err = (lon_interval[1] - lon_interval[0]) / 2.0
    return lat, lon, lat_err, lon_err


def decode(geohash: str) -> tuple[float, float]:
    """Return (lat, lon) of the geohash cell centre."""
    lat, lon, _, _ = decode_exactly(geohash)
    return lat, lon


def bounds(geohash: str) -> tuple[float, float, float, float]:
    """Return (min_lat, min_lon, max_lat, max_lon) for a geohash cell."""
    lat, lon, lat_err, lon_err = decode_exactly(geohash)
    return lat - lat_err, lon - lon_err, lat + lat_err, lon + lon_err


def cells_covering_bbox(
    min_lat: float,
    min_lon: float,
    max_lat: float,
    max_lon: float,
    precision: int = 7,
) -> list[str]:
    """Return geohash cells whose centres fall inside the axis-aligned bbox.

    Steps by half-cell so neighbouring cells are not skipped.
    """
    # Probe cell size near the bbox centre
    mid_lat = (min_lat + max_lat) / 2.0
    mid_lon = (min_lon + max_lon) / 2.0
    probe = encode(mid_lat, mid_lon, precision)
    _, _, lat_err, lon_err = decode_exactly(probe)
    step_lat = max(lat_err * 1.8, 1e-9)
    step_lon = max(lon_err * 1.8, 1e-9)

    cells: set[str] = set()
    lat = min_lat
    while lat <= max_lat + step_lat * 0.5:
        lon = min_lon
        while lon <= max_lon + step_lon * 0.5:
            if min_lat <= lat <= max_lat and min_lon <= lon <= max_lon:
                cells.add(encode(lat, lon, precision))
            lon += step_lon
        lat += step_lat
    return sorted(cells)


def cells_inside_polygon(polygon, precision: int = 7) -> list[str]:
    """Return geohash-7 (or precision) cells whose centre lies inside polygon.

    ``polygon`` must be a Shapely geometry in WGS84 (lon/lat).
    """
    from shapely.geometry import Point

    min_lon, min_lat, max_lon, max_lat = polygon.bounds
    candidates = cells_covering_bbox(min_lat, min_lon, max_lat, max_lon, precision)
    inside: list[str] = []
    for cell in candidates:
        clat, clon = decode(cell)
        if polygon.contains(Point(clon, clat)):
            inside.append(cell)
    return inside


def subsample_cells(cells: Iterable[str], limit: int) -> list[str]:
    """Deterministic subsample preserving sort order (every N-th after sort)."""
    ordered = sorted(cells)
    n = len(ordered)
    if n <= limit:
        return ordered
    # Evenly spaced indices
    step = n / limit
    return [ordered[int(i * step)] for i in range(limit)]
