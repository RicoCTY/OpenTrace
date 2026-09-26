# Data pipeline runbook

Weekly (and on-demand) Python jobs that turn open data and curated seeds into
GeoJSON / CSV outputs under `data/` and the app's bundled
`Packages/WalkTogetherKit/Sources/WTPersistence/Resources/offline.sqlite`.

## Prerequisites

- Python 3.12+ (3.14 works)
- [uv](https://github.com/astral-sh/uv)

```bash
cd data-pipeline
uv sync --extra dev
```

## Curated inputs (committed)

| Path | Purpose |
|------|---------|
| `data/areas/neighbourhood_picks.csv` | ~100 neighbourhood seed points |
| `data/amenities/malls.csv` | Major mall hours / AC indoor |
| `data/pois/curated.yaml` | Editorial POI seed (not licensed venue data) |
| `data/transit/mtr_stations.csv` | Major MTR stations |
| `data/transit/mtr_segments.csv` | Station-to-station minutes |
| `data/transit/mtr_exits.csv` | Sample exits |

## Run order

From `data-pipeline/`:

```bash
uv run python areas/build_areas.py
uv run python amenities/import_amenities.py
uv run python transit/import_transit.py
uv run python pois/import_pois.py
uv run python bundle/build_offline_db.py
uv run pytest tests/test_geohash.py -v
```

### Areas

- Downloads HAD `hksar_18_district_boundary.json` into `data-pipeline/.cache/`
  (gitignored). **Fails hard** if the download is unavailable — district
  borders are never invented.
- Builds Voronoi neighbourhood polygons clipped to each parent district.
- Writes `data/areas/districts.geojson` and `data/areas/neighbourhoods.geojson`.
- **Walkable mask:** by default the district/neighbourhood land polygon itself.
  The LandsD 3D Pedestrian Network (~608 MB) is **optional** and never
  downloaded here. Pass `--pedestrian PATH` to clip to a 25 m buffer of that
  network.

### Amenities

- Fetches FEHD English (and Traditional Chinese if available) facility XML,
  filters toilets and markets, merges `malls.csv`, writes
  `data/amenities/fehd.geojson` and `data/amenities/sources.json`.

### Transit

- Verifies curated MTR CSVs.
- Best-effort fetch of KMB route/stop/route-stop and Citybus routes. On network
  failure the script still exits **0** after writing/verifying MTR files, with
  a warning.

### POIs

- Merges `curated.yaml` → `data/pois/pois.geojson`.

### Offline bundle

- Writes `offline.sqlite` with `bundle_meta`, `areas`, `area_cells` (geohash-7),
  `amenities` + R*Tree `amenities_idx`, `mtr_stations`, `mtr_exits`, `pois`.
- If an area would exceed 8000 cells, stores a deterministic subsample, keeps
  `cell_count` as the **true** count, and sets `bundle_meta.areas_cells_sampled=1`.
  Prefers storing all cells when the total is under 80 000.

## CI

`.github/workflows/data-pipeline.yml` runs weekly (`cron`) and on
`workflow_dispatch`. It uploads `offline.sqlite` as an artifact and does **not**
commit from CI. Commit regenerated `data/**` and `offline.sqlite` from a local
or reviewed run when the bundle should ship with the app.

## Attribution

Credit HAD, FEHD, DATA.GOV.HK, and note that curated mall hours and POIs are
editorial seeds, not licensed restaurant or official hours databases.
