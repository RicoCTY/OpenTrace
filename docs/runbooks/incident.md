# Incident response

## Severity

| SEV | Example | Response |
|-----|---------|----------|
| 1 | Auth outage, data breach, mass PII exposure | Page on-call, freeze deploys, preserve logs |
| 2 | AI error rate spike, feed down, RLS bug | Fix-forward or flag kill switch |
| 3 | Stale amenity source, single-function 5xx | Ticket + next business day |

## Quick kill switches

```sql
update public.feature_flags set enabled = false where key = 'ai_enabled';
update public.feature_flags set enabled = false where key = 'routes_enabled';
update public.feature_flags set enabled = false where key = 'together_enabled';
update public.app_config set value = '"9.9.9"' where key = 'min_supported_version'; -- force update only if needed
```

## AI spend

If spend approaches budget: lower `ai_daily_budget_usd` or disable `ai_enabled`. Fallback planner continues without charging.

## Suspected location abuse

Inspect `user_cell_anomalies` (>1000 cells/day). Restrict account via `mod_restrict_user`. Cells are geohash-7 + day only — no GPS traces on the server.

## Comms

- Status notes for TestFlight / App Store if user-visible.
- Privacy incidents: follow PDPO notification duties; see `docs/compliance/privacy-policy-en.md`.
