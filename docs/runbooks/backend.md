# Backend runbook (Supabase)

## Environments

| Env | Project | Region |
|-----|---------|--------|
| Staging | `opentrace-staging` | Singapore (`ap-southeast-1`) |
| Production | `opentrace-prod` | Singapore (`ap-southeast-1`) |

Apply database changes yourself with the Supabase CLI. There is no GitHub Actions deploy.

## Migrations

- Expand-then-contract. Never rename/drop columns the shipping app still reads.
- Local: `supabase db reset` (applies migrations + `seed.sql`).
- Remote: `supabase db push`.

## Edge Functions

The app plans routes with DeepSeek on the device. These functions remain for account and data jobs:

- `delete-account`
- `export-data`
- `verify-purchase`
- `appstore-notifications`
- `ingest-amenities`

```bash
supabase functions deploy --project-ref <ref>
supabase secrets set KEY=value --project-ref <ref>
```

Required secrets: `APPLE_*` for `delete-account`. `SUPABASE_SERVICE_ROLE_KEY` and `SUPABASE_ANON_KEY` are provided by Supabase.

## pg_cron

Vault secrets `edge_functions_url` and `edge_functions_key` must exist or the amenity ingest job skips with a warning. Rankings refresh every 10 minutes in the database.

## Feature flags / force update

- `get_client_config(app_version, install_id)` returns public `app_config` + bucketing on `feature_flags`.
- Kill switch: set flag `enabled = false` or `rollout_percent = 0`.
- Force update: raise `min_supported_version` in `app_config`.

The current app does not call `get_client_config`.

## RLS regression

```bash
supabase test db
```
