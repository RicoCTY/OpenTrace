# Moderation runbook

Target response time: **24 hours** for open reports and `moderation_status = review`.

## Moderator access

Set `app_metadata.role = 'moderator'` on the auth user (Dashboard → Users → Raw JSON, or Admin API). `public.is_moderator()` reads that claim.

## Queue

```sql
select public.mod_queue(50);
```

## Actions (all audited in `moderation_events`)

| Action | RPC |
|--------|-----|
| Approve | `mod_approve_route(route_id)` |
| Hide | `mod_hide_route(route_id, reason)` |
| Remove | `mod_remove_route(route_id, reason)` |
| Restrict user | `mod_restrict_user(user_id, kind, days, reason)` |

Kinds: `publish_ban`, `reduced_reach`, `comment_ban`.

## Auto-hide

Three distinct open reports on a route set `status = 'hidden'` automatically.

## Content Safety outcomes (publish-route)

- High severity → rejected to the publisher with a reason.
- Medium → `moderation_status = review`.
- Low → approved.

Validate Cantonese / Traditional Chinese samples before launch — Content Safety is stronger on English.

## Contact

Published support address (App Review 1.2): see `app_config.support_email`.
