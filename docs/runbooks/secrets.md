# Secrets runbook

## Never commit

- Supabase service role / secret keys (`sb_secret_…`)
- Azure OpenAI / Content Safety keys
- Apple `.p8` private key and client secret
- Database passwords
- `Config/Secrets.xcconfig` (gitignored), including `OPENROUTER_API_KEY`

## Where secrets live

| Secret | Location |
|--------|----------|
| iOS publishable key | xcconfig / Xcode Cloud env |
| Edge Function Azure + Apple | `supabase secrets` |
| CI deploy | GitHub Actions secrets + Environments |
| Cron HTTP | Vault `edge_functions_url`, `edge_functions_key` |

## GitHub Actions

- `SUPABASE_ACCESS_TOKEN`
- `SUPABASE_DB_PASSWORD`
- `SUPABASE_PROJECT_ID_STAGING`
- `SUPABASE_PROJECT_ID_PROD`

Production deploy uses the `production` Environment (required reviewers).

## Rotation

1. Create new key in provider.
2. `supabase secrets set …` (both staging and prod).
3. Update GitHub secrets.
4. Revoke old key after a successful health check.
5. For Apple Sign in with Apple key rotation, update `APPLE_KEY_ID` + `APPLE_PRIVATE_KEY` together.

## Apple token revocation

`delete-account` signs an ES256 client secret with `APPLE_PRIVATE_KEY`, exchanges the fresh `authorizationCode`, calls Apple revoke, then deletes the user. **Do not store** Apple refresh tokens.
