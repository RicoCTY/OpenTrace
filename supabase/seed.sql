-- Seed remote config and feature flags for local / staging resets.

insert into public.app_config (key, value, is_public, description) values
  ('min_supported_version', '"1.0.0"'::jsonb, true, 'Force-update below this semver'),
  ('free_monthly_ai_plans', '10'::jsonb, true, 'Free AI plans per calendar month (HKT)'),
  ('ai_daily_budget_usd', '25'::jsonb, false, 'Global daily AI spend cut-off (USD)'),
  ('tier_thresholds', '{"visited": 0, "explorer": 0.10, "local": 0.30, "legend": 0.60}'::jsonb, true, 'Progress tier cut-offs'),
  ('link_domain', '"walktogether.app"'::jsonb, true, 'Universal link host'),
  ('support_email', '"support@walktogether.app"'::jsonb, true, 'Published contact for App Review 1.2')
on conflict (key) do update
  set value = excluded.value,
      is_public = excluded.is_public,
      description = excluded.description,
      updated_at = now();

insert into public.feature_flags (key, enabled, rollout_percent, description) values
  ('routes_enabled', true, 100, 'Routes tab and feed'),
  ('together_enabled', true, 100, 'Together / groups tab'),
  ('ai_enabled', true, 100, 'AI itinerary planner'),
  ('ai_apple_poi_candidates', false, 100, 'Allow on-device Apple POI candidates in AI prompts')
on conflict (key) do update
  set enabled = excluded.enabled,
      rollout_percent = excluded.rollout_percent,
      description = excluded.description,
      updated_at = now();

insert into public.data_sources (id, name_en, name_zh, licence, attribution_en, attribution_zh, expected_interval_hours)
values
  (
    'fehd',
    'FEHD facility and service locations',
    '食物環境衞生署設施及服務地點',
    'DATA.GOV.HK',
    'Contains information provided by the Food and Environmental Hygiene Department and DATA.GOV.HK.',
    '載有食物環境衞生署及資料一線通（DATA.GOV.HK）提供的資料。',
    24
  ),
  (
    'igeocom',
    'iGeoCom',
    '地理資訊站',
    'Lands Department / CSDI',
    'Contains information provided by the Lands Department via the Common Spatial Data Infrastructure (CSDI) Portal.',
    '載有地政總署透過共通空間數據基建（CSDI）門戶提供的資料。',
    168
  ),
  (
    'hko',
    'Hong Kong Observatory open data',
    '香港天文台開放數據',
    'DATA.GOV.HK',
    'Contains information provided by the Hong Kong Observatory and DATA.GOV.HK.',
    '載有香港天文台及資料一線通（DATA.GOV.HK）提供的資料。',
    1
  )
on conflict (id) do nothing;
