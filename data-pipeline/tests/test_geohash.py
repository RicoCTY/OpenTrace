"""Geohash encode/decode tests."""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from areas.geohash import decode, encode  # noqa: E402


def test_encode_reference_vector():
    assert encode(57.64911, 10.40744, precision=11) == "u4pruydqqvj"


def test_encode_hong_kong_precision_7():
    gh = encode(22.2810, 114.1580, precision=7)
    assert len(gh) == 7
    assert all(c in "0123456789bcdefghjkmnpqrstuvwxyz" for c in gh)
    lat, lon = decode(gh)
    assert abs(lat - 22.2810) < 0.01
    assert abs(lon - 114.1580) < 0.01


def test_roundtrip_centre():
    lat, lon = 22.3193, 114.1694
    gh = encode(lat, lon, 7)
    dlat, dlon = decode(gh)
    # Re-encoding the cell centre must yield the same hash
    assert encode(dlat, dlon, 7) == gh


if __name__ == "__main__":
    raise SystemExit(pytest.main([__file__, "-v"]))
