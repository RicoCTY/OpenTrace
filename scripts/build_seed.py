#!/usr/bin/env python3
"""Generate supabase/seed/content.sql: the place catalog, guide accounts with their routes,
and a demo account with follows, likes, saves and its own routes.

The SQL is idempotent, so it can be applied again after editing the content below:
    python3 scripts/build_seed.py
    supabase db query --linked -f supabase/seed/content.sql
"""

import json
import math
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "supabase/seed/data"
OUT = ROOT / "supabase/seed/content.sql"

NAMESPACE = uuid.UUID("6f1d3c2a-5b7e-4c1a-9d3e-0a1b2c3d4e5f")

DEMO = {
    "key": "demo",
    "email": "demo@opentrace.app",
    "password": "OpenTrace-demo-2026",
    "name": "Alex Chan",
    "handle": "alexwalks",
    "tint": "#0B78C2",
    "bio": "Weekend walker. Collecting Hong Kong's quiet corners.",
    "bio_zh": "週末愛散步，收集香港的寧靜角落。",
}

GUIDES = [
    ("mandy", "Mandy Walks", "mandywalks", "#1D9BF0",
     "Covered walkways, quiet cafés, rain-proof routes.", "有蓋行人道、寧靜的咖啡店，雨天也能出行的路線。"),
    ("kowloon", "Kowloon Eats", "kowlooneats", "#E8830C",
     "Street food loops across Sham Shui Po and Mong Kok.", "深水埗和旺角的街頭小食路線。"),
    ("harbour", "Harbour Hours", "harbourhours", "#5B6CFF",
     "Golden hour, ferries and the harbour at night.", "黃金時段、天星小輪與維港夜色。"),
    ("trail", "Trail Mix HK", "trailmixhk", "#2E9D6A",
     "Weekend hikes with a bus home and a beer at the end.", "週末遠足，結束後乘巴士回家。"),
    ("little", "Little Explorers", "littleexplorershk", "#D62976",
     "Air-conditioned, buggy-friendly days out with kids.", "有空調、方便嬰兒車的親子行程。"),
    ("island", "Island Days", "islanddays", "#00A3A3",
     "Ferries, fishing villages and slow island afternoons.", "渡輪、漁村與悠閒的離島午後。"),
    ("frame", "Frame by Frame", "framebyframehk", "#7E57C2",
     "Photo walks for blue hour and city lines.", "藍調時刻與城市線條的攝影路線。"),
]

# (key, guide, hours ago, topic, title, title_zh, text, text_zh, stops, likes, saves, remixes)
POSTS = [
    ("rain-central", "mandy", 2, "rainy", "Rain-proof Central", "雨天也能走的中環",
     "Rainy Sunday? This one stays under cover almost the whole way. IFC footbridges to Central Market, then tea at Tai Kwun.",
     "下雨的星期日？這條路線幾乎全程有蓋。由 IFC 經天橋步行至中環街市，再到大館喝杯茶。",
     ["poi-ifc-roof", "poi-central-market", "poi-tai-kwun", "poi-pacific-place"], 1284, 642, 87),
    ("ssp-eats", "kowloon", 5, "food", "Sham Shui Po in one loop", "一圈走遍深水埗",
     "Fabric street, Apliu flea market, then Mei Ho House to rest your feet. Bring cash for the stalls.",
     "布行街、鴨寮街，最後到美荷樓稍作休息。記得帶備現金。",
     ["poi-sham-shui-po-fabric", "poi-apliu-street", "poi-mei-ho-house"], 2031, 1120, 143),
    ("harbour-gold", "harbour", 9, "night", "Golden hour to the light show", "從黃金時段走到幻彩詠香江",
     "Star Ferry over at sunset, along the TST promenade, then the 8pm light show from the viewpoint.",
     "日落時乘天星小輪過海，沿尖沙咀海濱漫步，八時欣賞幻彩詠香江。",
     ["poi-star-ferry-central", "poi-star-ferry", "poi-symphony", "poi-symphony-of-lights"], 3412, 1876, 201),
    ("dragon-stanley", "trail", 14, "hiking", "Dragon's Back, then Stanley", "走完龍脊再到赤柱",
     "Dragon's Back gets busy on weekends. Start before 9, then bus to Stanley for lunch by the water.",
     "週末龍脊人多，建議九時前出發，完成後乘巴士到赤柱海邊午膳。",
     ["poi-dragon-back", "poi-stanley-promenade", "poi-stanley-market"], 958, 704, 39),
    ("tst-kids", "little", 20, "family", "Cool museums for small legs", "小朋友也能輕鬆遊覽的空調博物館",
     "All air-conditioned with lifts and toilets: Science Museum, History Museum, then the promenade once it cools down.",
     "全程有空調、電梯和廁所：科學館、歷史博物館，天氣轉涼後再到海濱。",
     ["poi-science-museum", "poi-museum-of-history", "poi-symphony"], 612, 455, 22),
    ("lantau-day", "island", 26, "islands", "Tai O to the Big Buddha", "從大澳到大佛",
     "Tai O first thing, then Ngong Ping and the Big Buddha. Take the cable car down if the queue is short.",
     "早上先到大澳，再上昂坪參觀大佛。如果排隊人不多，可乘纜車下山。",
     ["poi-tai-o", "poi-ngong-ping-360", "poi-big-buddha"], 1507, 990, 64),
    ("wk-blue", "frame", 31, "photo", "West Kowloon at blue hour", "藍調時刻的西九",
     "M+ terrace, the Palace Museum facade, then the Art Park lawn as the skyline lights up.",
     "M+ 平台、故宮外牆，再到藝術公園草地欣賞天際線亮燈。",
     ["poi-mplus", "poi-palace-museum", "poi-jordan-road-ferry"], 2276, 1302, 118),
]

# The demo account's own routes: (key, title, text, stops, shared)
DEMO_ROUTES = [
    ("demo-sheung-wan", "Sunday in Sheung Wan",
     "Man Mo Temple first while it is quiet, PMQ for the shops, then down the steps to Central.",
     ["poi-man-mo-temple", "poi-pmq", "poi-tai-kwun"], True),
    ("demo-harbour-evening", "After-work harbour walk",
     "Star Ferry across, then along the promenade to catch the lights.",
     ["poi-star-ferry-central", "poi-star-ferry", "poi-symphony-of-lights"], False),
]

DEMO_FOLLOWS = ["mandy", "harbour", "frame"]
DEMO_LIKES = ["rain-central", "harbour-gold", "wk-blue"]
DEMO_SAVES = ["harbour-gold", "ssp-eats"]


def uid(key):
    return str(uuid.uuid5(NAMESPACE, key))


def sql(value):
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return repr(value)
    if isinstance(value, (dict, list)):
        return sql(json.dumps(value, ensure_ascii=False)) + "::jsonb"
    return "'" + str(value).replace("'", "''") + "'"


def distance(a, b):
    p = math.pi / 180
    x = (b["longitude"] - a["longitude"]) * p * math.cos((a["latitude"] + b["latitude"]) / 2 * p)
    return 6_371_000 * math.hypot(x, (b["latitude"] - a["latitude"]) * p)


def itinerary(places, stop_ids):
    stops = [{
        "id": places[s]["id"], "nameEn": places[s]["nameEn"], "nameZh": places[s]["nameZh"],
        "latitude": places[s]["latitude"], "longitude": places[s]["longitude"],
        "dwellMin": 40, "why": "", "tip": "", "amenityIDs": [],
    } for s in stop_ids]
    legs = []
    for a, b in zip(stops, stops[1:]):
        meters = distance(a, b)
        transit = meters > 3_000
        legs.append({
            "id": f"{a['id']}>{b['id']}", "mode": "mtr" if transit else "walk", "instruction": "",
            "minutes": int(meters / 500) + 10 if transit else max(3, round(meters * 1.3 / 75)),
            "distanceMeters": int(meters * (1 if transit else 1.3)),
            "fromName": a["nameEn"], "toName": b["nameEn"],
        })
    total = sum(leg["distanceMeters"] for leg in legs)
    duration = sum(s["dwellMin"] for s in stops) + sum(leg["minutes"] for leg in legs)
    return stops, legs, total, duration


def user_sql(key, email, password_sql, name, handle, tint, bio, bio_zh, guide):
    user_id = uid(f"user:{key}")
    return f"""
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change)
values ('00000000-0000-0000-0000-000000000000', {sql(user_id)}, 'authenticated', 'authenticated', {sql(email)},
  extensions.crypt({password_sql}, extensions.gen_salt('bf')), now(),
  '{{"provider":"email","providers":["email"]}}'::jsonb, {sql({"display_name": name})},
  now() - interval '60 days', now(), '', '', '', '')
on conflict (id) do nothing;

insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
values ({sql(uid(f"identity:{key}"))}, {sql(user_id)}, {sql(user_id)},
  {sql({"sub": user_id, "email": email, "email_verified": True})}, 'email', now(), now(), now())
on conflict do nothing;

insert into public.profiles (id, handle, display_name, bio, bio_zh, avatar_tint, is_guide, guidelines_accepted_at)
values ({sql(user_id)}, {sql(handle)}, {sql(name)}, {sql(bio)}, {sql(bio_zh)}, {sql(tint)}, {sql(guide)}, now())
on conflict (id) do update set handle = excluded.handle, display_name = excluded.display_name, bio = excluded.bio,
  bio_zh = excluded.bio_zh, avatar_tint = excluded.avatar_tint, is_guide = excluded.is_guide;
"""


def cover_for(photos, stop_ids):
    """The published cover is the first stop's catalog photo, stored on the route itself."""
    if not stop_ids:
        return None
    photo = photos.get(stop_ids[0])
    if not photo:
        return None
    return {key: photo[key] for key in ("small", "large", "author", "license", "page") if key in photo}


def route_sql(route_key, owner_key, places, photos, stop_ids, title, title_zh, text, text_zh, tags,
              published, hours_ago, likes=0, saves=0, remixes=0):
    route_id = uid(f"route:{route_key}")
    version_id = uid(f"version:{route_key}")
    stops, legs, meters, minutes = itinerary(places, stop_ids)
    cover = cover_for(photos, stop_ids)
    visibility = "public" if published else "private"
    status = "published" if published else "draft"
    published_at = f"now() - interval '{hours_ago} hours'" if published else "null"
    return f"""
insert into public.routes (id, owner_id, visibility, status, like_count, save_count, remix_count, published_at, created_at, updated_at)
values ({sql(route_id)}, {sql(uid(f"user:{owner_key}"))}, '{visibility}', '{status}', {likes}, {saves}, {remixes},
  {published_at}, now() - interval '{hours_ago + 1} hours', now() - interval '{hours_ago} hours')
on conflict (id) do update set visibility = excluded.visibility, status = excluded.status,
  like_count = excluded.like_count, save_count = excluded.save_count, remix_count = excluded.remix_count,
  published_at = excluded.published_at;

insert into public.route_versions (id, route_id, version_no, title, title_zh, description, description_zh,
  stops, legs, distance_m, duration_min, tags, cover, moderation_status, created_by)
values ({sql(version_id)}, {sql(route_id)}, 1, {sql(title)}, {sql(title_zh)}, {sql(text)}, {sql(text_zh)},
  {sql(stops)}, {sql(legs)}, {meters}, {minutes}, array[{", ".join(sql(t) for t in tags)}]::text[], {sql(cover)}, 'approved',
  {sql(uid(f"user:{owner_key}"))})
on conflict (id) do update set title = excluded.title, title_zh = excluded.title_zh,
  description = excluded.description, description_zh = excluded.description_zh, stops = excluded.stops,
  legs = excluded.legs, distance_m = excluded.distance_m, duration_min = excluded.duration_min,
  tags = excluded.tags, cover = excluded.cover, moderation_status = excluded.moderation_status;

update public.routes set current_version_id = {sql(version_id)} where id = {sql(route_id)};
"""


def main():
    catalog = json.loads((RESOURCES / "places.json").read_text())
    photos = json.loads((RESOURCES / "place_photos.json").read_text())
    places = {p["id"]: p for p in catalog}
    parts = ["-- Generated by scripts/build_seed.py. Safe to apply more than once.", "begin;"]

    parts.append("\n-- Place catalog")
    for p in catalog:
        photo = photos.get(p["id"])
        photo_json = {k: photo[k] for k in ("small", "large", "author", "license", "page") if k in photo} if photo else None
        parts.append(f"""insert into public.pois (slug, category, tags, name_en, name_zh, geom, source, photo)
values ({sql(p['id'])}, {sql(p['category'])}, array[{sql(p['category'])}]::text[], {sql(p['nameEn'])}, {sql(p['nameZh'])},
  extensions.st_setsrid(extensions.st_makepoint({p['longitude']}, {p['latitude']}), 4326)::extensions.geography,
  'opentrace_catalog', {sql(photo_json)})
on conflict (slug) where slug is not null do update set category = excluded.category, tags = excluded.tags,
  name_en = excluded.name_en, name_zh = excluded.name_zh, geom = excluded.geom, photo = excluded.photo,
  retired_at = null, updated_at = now();""")

    parts.append("\n-- Guide accounts (random passwords; nobody signs in as them)")
    for key, name, handle, tint, bio, bio_zh in GUIDES:
        parts.append(user_sql(key, f"{handle}@guides.opentrace.app", "gen_random_uuid()::text", name, handle, tint, bio, bio_zh, True))

    parts.append("\n-- Demo account")
    parts.append(user_sql("demo", DEMO["email"], sql(DEMO["password"]), DEMO["name"], DEMO["handle"], DEMO["tint"],
                          DEMO["bio"], DEMO["bio_zh"], False))

    parts.append("\n-- Guide routes")
    for key, guide, hours, topic, title, title_zh, text, text_zh, stops, likes, saves, remixes in POSTS:
        parts.append(route_sql(key, guide, places, photos, stops, title, title_zh, text, text_zh, [topic], True, hours, likes, saves, remixes))

    parts.append("\n-- Demo account's own routes")
    for index, (key, title, text, stops, shared) in enumerate(DEMO_ROUTES):
        parts.append(route_sql(key, "demo", places, photos, stops, title, None, text, None, [], shared, 40 + index * 30))

    parts.append("\n-- Demo account's follows, likes and saves (counts above already include them)")
    for guide in DEMO_FOLLOWS:
        parts.append(f"insert into public.follows (follower_id, following_id) values ({sql(uid('user:demo'))}, {sql(uid(f'user:{guide}'))}) on conflict do nothing;")
    parts.append("alter table public.route_likes disable trigger route_likes_count;")
    parts.append("alter table public.route_saves disable trigger route_saves_count;")
    for key in DEMO_LIKES:
        parts.append(f"insert into public.route_likes (route_id, user_id) values ({sql(uid(f'route:{key}'))}, {sql(uid('user:demo'))}) on conflict do nothing;")
    for key in DEMO_SAVES:
        parts.append(f"insert into public.route_saves (route_id, user_id) values ({sql(uid(f'route:{key}'))}, {sql(uid('user:demo'))}) on conflict do nothing;")
    parts.append("alter table public.route_likes enable trigger route_likes_count;")
    parts.append("alter table public.route_saves enable trigger route_saves_count;")

    parts.append("\ncommit;")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("\n".join(parts) + "\n")
    print(f"Wrote {OUT.relative_to(ROOT)}: {len(catalog)} places, {len(GUIDES)} guides, {len(POSTS)} routes, demo account {DEMO['email']}")


if __name__ == "__main__":
    main()
