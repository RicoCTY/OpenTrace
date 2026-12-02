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

## Publish check

`publish_route` strips links, emails and phone numbers. `private.post_needs_review` holds a post for a moderator when the text matches a blocked word. There is no external content-safety service.

## Contact

Published support address (App Review 1.2): see `app_config.support_email`.
