#!/usr/bin/env bash
# Prints the exact commands to create / link WalkTogether Supabase projects.
# Exits 0 with a clear message if the CLI is missing or not logged in.
# Never prompts interactively.

set -euo pipefail

echo "==> WalkTogether Supabase setup"
echo

if ! command -v supabase >/dev/null 2>&1; then
  echo "supabase CLI not found."
  echo "Install: https://supabase.com/docs/guides/cli"
  echo "Then re-run: ./scripts/setup-supabase.sh"
  exit 0
fi

if ! supabase projects list >/dev/null 2>&1; then
  echo "supabase CLI is installed but you are not logged in."
  echo "Run: supabase login"
  echo "Then re-run: ./scripts/setup-supabase.sh"
  exit 0
fi

ORG_ID="${SUPABASE_ORG_ID:-<YOUR_ORG_ID>}"
REGION="ap-southeast-1" # Singapore

cat <<EOF
# Create staging (Singapore)
supabase projects create walktogether-staging \\
  --org-id ${ORG_ID} \\
  --db-password "\${STAGING_DB_PASSWORD}" \\
  --region ${REGION}

# Create production (Singapore, Pro plan recommended for PITR)
supabase projects create walktogether-prod \\
  --org-id ${ORG_ID} \\
  --db-password "\${PROD_DB_PASSWORD}" \\
  --region ${REGION}

# Link and push (staging example)
supabase link --project-ref <STAGING_PROJECT_REF>
supabase db push
supabase functions deploy

# Configure Auth in the dashboard:
# - Site URL: https://walktogether.app (or staging link domain)
# - Apple provider client id: io.github.ricocty.walktogether
# - Email OTP enabled; custom SMTP (e.g. Resend) with {{ .Token }} in template

# Set Edge Function secrets (never commit these):
supabase secrets set \\
  AZURE_OPENAI_ENDPOINT=... \\
  AZURE_OPENAI_KEY=... \\
  AZURE_OPENAI_DEPLOYMENT=itinerary-primary \\
  CONTENT_SAFETY_ENDPOINT=... \\
  CONTENT_SAFETY_KEY=... \\
  APPLE_TEAM_ID=... \\
  APPLE_KEY_ID=... \\
  APPLE_CLIENT_ID=io.github.ricocty.walktogether \\
  APPLE_PRIVATE_KEY="\$(cat AuthKey_XXX.p8)"

# Vault secrets for pg_cron (SQL editor):
# select vault.create_secret('https://<ref>.supabase.co/functions/v1', 'edge_functions_url');
# select vault.create_secret('<service_role_or_secret_key>', 'edge_functions_key');

# GitHub Actions secrets:
# SUPABASE_ACCESS_TOKEN, SUPABASE_DB_PASSWORD,
# SUPABASE_PROJECT_ID_STAGING, SUPABASE_PROJECT_ID_PROD
EOF

echo
echo "Printed setup commands. No changes were made."
exit 0
