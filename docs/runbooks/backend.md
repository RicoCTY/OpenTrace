# Backend runbook (Supabase)

## Environments

| Env | Branch | Project | Region |
|-----|--------|---------|--------|
| Staging | `develop` | `walktogether-staging` | Singapore (`ap-southeast-1`) |
| Production | `main` | `walktogether-prod` | Singapore (`ap-southeast-1`) |

Deploy is automatic via `.github/workflows/backend-deploy.yml` with GitHub Environment protection on production.

## Migrations

- Expand-then-contract. Never rename/drop columns the shipping app still reads.
- Local: `supabase db reset` (applies migrations + `seed.sql`).
- Remote: `supabase db push` (CI does this).

## Edge Functions

```bash
supabase functions deploy --project-ref <ref>
supabase secrets set KEY=value --project-ref <ref>
```

Required secrets: `AZURE_OPENAI_*`, `CONTENT_SAFETY_*`, `APPLE_*`, `SUPABASE_SERVICE_ROLE_KEY` (auto), `SUPABASE_ANON_KEY` (auto).

## pg_cron

Vault secrets `edge_functions_url` and `edge_functions_key` must exist or cron HTTP jobs no-op with a warning. Rankings refresh every 10 minutes in-process (no HTTP).

## Feature flags / force update

- `get_client_config(app_version, install_id)` returns public `app_config` + bucketing on `feature_flags`.
- Kill switch: set flag `enabled = false` or `rollout_percent = 0`.
- Force update: raise `min_supported_version` in `app_config`.

## Incident: AI budget

1. Check `app_config.ai_spend_today_usd` vs `ai_daily_budget_usd`.
2. Budget cut-off already switches to the fallback planner (no charge).
3. Optionally set `ai_enabled` rollout to 0.

## Incident: moderation backlog > 24h

1. `select public.mod_queue(100);` as a moderator JWT.
2. Follow `docs/runbooks/moderation.md`.
3. Auto-hide already triggers at 3 distinct reports.

## RLS regression

```bash
supabase test db
```
