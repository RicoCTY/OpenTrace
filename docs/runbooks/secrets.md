# Secrets runbook

## Never commit

- Supabase service role / secret keys (`sb_secret_…`)
- Apple `.p8` private key and client secret
- Database passwords
- `Config/Secrets.xcconfig` (gitignored), including `DEEPSEEK_API_KEY`

## Where secrets live

| Secret | Location |
|--------|----------|
| iOS publishable key and DeepSeek key | `Config/Secrets.xcconfig` |
| Edge Function Apple key | `supabase secrets` |
| Cron HTTP | Vault `edge_functions_url`, `edge_functions_key` |

## Rotation

1. Create new key in the provider.
2. `supabase secrets set …` for Edge Function secrets (both staging and prod).
3. Update `Config/Secrets.xcconfig` for the DeepSeek key.
4. Revoke the old key after a successful check.
5. For Sign in with Apple key rotation, update `APPLE_KEY_ID` + `APPLE_PRIVATE_KEY` together.

## Apple token revocation

`delete-account` signs an ES256 client secret with `APPLE_PRIVATE_KEY`, exchanges the fresh `authorizationCode`, calls Apple revoke, then deletes the user. **Do not store** Apple refresh tokens.
