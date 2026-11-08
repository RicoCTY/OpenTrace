#!/usr/bin/env python3
"""Resolve a freely licensed photo for every place in places.json.

Tries, in order: the lead photo of the place's English Wikipedia article, the place's Wikidata main image
(both need the same name and to be within 3 km), then a Wikimedia Commons photo taken within 500 m,
preferring files named after the place. Only JPEG photos under CC BY, CC BY-SA, CC0 or public domain are accepted.

Writes Packages/OpenTraceKit/Sources/AppFeature/Resources/place_photos.json.
Run again whenever places.json changes:  python3 scripts/build_place_photos.py
Re-resolve places that only have a nearby Commons photo:  python3 scripts/build_place_photos.py --refresh
"""

import json
import math
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Packages/OpenTraceKit/Sources/AppFeature/Resources"
USER_AGENT = "OpenTrace/1.0 (iOS app; place photo index)"
IGNORED = {"hong", "kong", "the", "of", "and", "a", "an", "in", "at"}
FREE = re.compile(r"^(cc[ -]by(-sa)?( \d\.\d)?|cc0|public domain|pd\b)", re.I)


def get(api, **params):
    params.update(format="json", formatversion=2)
    url = f"https://{api}/w/api.php?" + urllib.parse.urlencode(params)
    for attempt in range(5):
        try:
            request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(request, timeout=30) as response:
                time.sleep(0.6)
                return json.load(response)
        except urllib.error.HTTPError as error:
            if error.code != 429:
                raise
            time.sleep(5 * (attempt + 1))
    raise RuntimeError("rate limited")


def keywords(text):
    words = re.split(r"[^a-z]+", text.lower())
    return {w[:-1] if len(w) > 3 and w.endswith("s") else w for w in words if len(w) > 1 and w not in IGNORED}


def distance(lat1, lon1, lat2, lon2):
    p = math.pi / 180
    x = (lon2 - lon1) * p * math.cos((lat1 + lat2) / 2 * p)
    return 6_371_000 * math.hypot(x, (lat2 - lat1) * p)


def plain(html):
    text = re.sub(r"<[^>]+>", "", html or "").replace("&amp;", "&").replace("&nbsp;", " ").strip()
    return re.sub(r"\s+", " ", text)


def file_info(api, titles):
    """Thumbnail URLs and credit for files, keeping only free-licence JPEG photos."""
    result = {}
    for width in (500, 960):
        data = get(api, action="query", titles="|".join(titles), prop="imageinfo",
                   iiprop="url|extmetadata|mime", iiurlwidth=width,
                   iiextmetadatafilter="Artist|LicenseShortName|NonFree")
        for page in data.get("query", {}).get("pages", []):
            info = (page.get("imageinfo") or [None])[0]
            if not info or info.get("mime") != "image/jpeg":
                continue
            meta = info.get("extmetadata", {})
            license_name = plain(meta.get("LicenseShortName", {}).get("value", ""))
            if meta.get("NonFree", {}).get("value") or not FREE.match(license_name):
                continue
            entry = result.setdefault(page["title"], {
                "author": plain(meta.get("Artist", {}).get("value", ""))[:60] or "Wikimedia Commons",
                "license": license_name,
                "page": info.get("descriptionurl", ""),
            })
            entry["small" if width == 500 else "large"] = info.get("thumburl") or info.get("url")
    return result


def from_wikipedia(place):
    name = place["nameEn"]
    data = get("en.wikipedia.org", action="query", generator="search", gsrsearch=f"{name} Hong Kong",
               gsrlimit=5, prop="pageimages|coordinates", piprop="name", pilicense="free")
    wanted = keywords(name)
    pages = sorted(data.get("query", {}).get("pages", []), key=lambda p: p.get("index", 0))
    for page in pages:
        image, points = page.get("pageimage"), page.get("coordinates")
        if not image or not image.lower().endswith((".jpg", ".jpeg")) or not points:
            continue
        if distance(place["latitude"], place["longitude"], points[0]["lat"], points[0]["lon"]) > 3_000:
            continue
        if wanted and len(wanted & keywords(page["title"])) / len(wanted) < 0.75:
            continue
        info = file_info("en.wikipedia.org", [f"File:{image}"])
        if info:
            return dict(next(iter(info.values())), source="wikipedia")
    return None


def from_wikidata(place):
    name = place["nameEn"]
    found = get("www.wikidata.org", action="wbsearchentities", search=name, language="en", type="item", limit=7)
    ids = [hit["id"] for hit in found.get("search", [])]
    if not ids:
        return None
    entities = get("www.wikidata.org", action="wbgetentities", ids="|".join(ids), props="claims|labels", languages="en")["entities"]
    wanted = keywords(name)
    for item_id in ids:
        entity = entities.get(item_id, {})
        claims = entity.get("claims", {})
        try:
            image = claims["P18"][0]["mainsnak"]["datavalue"]["value"]
            point = claims["P625"][0]["mainsnak"]["datavalue"]["value"]
        except (KeyError, IndexError, TypeError):
            continue
        if distance(place["latitude"], place["longitude"], point["latitude"], point["longitude"]) > 3_000:
            continue
        label = entity.get("labels", {}).get("en", {}).get("value", "")
        if wanted and len(wanted & keywords(label)) / len(wanted) < 0.75:
            continue
        info = file_info("commons.wikimedia.org", [f"File:{image}"])
        if info:
            return dict(next(iter(info.values())), source="wikidata")
    return None


def from_commons(place):
    data = get("commons.wikimedia.org", action="query", list="geosearch", gsnamespace=6,
               gscoord=f"{place['latitude']}|{place['longitude']}", gsradius=500, gslimit=20)
    hits = data.get("query", {}).get("geosearch", [])
    hits = [h for h in hits if h["title"].lower().endswith((".jpg", ".jpeg"))]
    if not hits:
        return None
    wanted = keywords(place["nameEn"])
    hits.sort(key=lambda h: (-len(wanted & keywords(h["title"])), h["dist"]))
    info = file_info("commons.wikimedia.org", [h["title"] for h in hits[:10]])
    for hit in hits[:10]:
        if hit["title"] in info:
            return dict(info[hit["title"]], source="commons")
    return None


def main():
    places = json.loads((RESOURCES / "places.json").read_text())
    out_path = RESOURCES / "place_photos.json"
    photos = json.loads(out_path.read_text()) if out_path.exists() else {}
    refresh = "--refresh" in sys.argv
    missing = []
    for index, place in enumerate(places, 1):
        existing = photos.get(place["id"])
        if existing and not (refresh and existing.get("source") not in ("wikipedia", "wikidata")):
            continue
        photo = from_wikipedia(place) or from_wikidata(place)
        if not photo and existing and refresh:
            existing["source"] = "commons"
            continue
        photo = photo or from_commons(place)
        if photo and photo.get("small") and photo.get("large"):
            photos[place["id"]] = photo
            print(f"{index:3}/{len(places)} {place['nameEn'][:40]:40} {photo['license']}")
        else:
            missing.append(place["nameEn"])
            print(f"{index:3}/{len(places)} {place['nameEn'][:40]:40} MISSING")
        out_path.write_text(json.dumps(photos, ensure_ascii=False, indent=1, sort_keys=True))
    print(f"\n{len(photos)} of {len(places)} places have a photo.")
    if missing:
        print("Missing:", ", ".join(missing))
        sys.exit(1)


if __name__ == "__main__":
    main()
