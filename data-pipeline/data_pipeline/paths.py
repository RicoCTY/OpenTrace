"""Repo-relative paths shared by pipeline scripts."""

from __future__ import annotations

from pathlib import Path

PIPELINE_ROOT = Path(__file__).resolve().parents[1]
REPO_ROOT = PIPELINE_ROOT.parent
CACHE_DIR = PIPELINE_ROOT / ".cache"
DATA_DIR = REPO_ROOT / "data"
OFFLINE_SQLITE = (
    REPO_ROOT
    / "Packages"
    / "WalkTogetherKit"
    / "Sources"
    / "WTPersistence"
    / "Resources"
    / "offline.sqlite"
)


def ensure_cache() -> Path:
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    return CACHE_DIR
