#!/bin/sh
# Xcode Cloud writes Config/Secrets.xcconfig from environment variables.
set -eu
cd "$CI_PRIMARY_REPOSITORY_PATH"

escape_url() {
  printf '%s' "$1" | sed 's,//,/$()/,g'
}

cat > Config/Secrets.xcconfig <<EOF
SUPABASE_URL = $(escape_url "${SUPABASE_URL:-https://placeholder.supabase.co}")
SUPABASE_PUBLISHABLE_KEY = ${SUPABASE_PUBLISHABLE_KEY:-sb_publishable_placeholder}
SENTRY_DSN = $(escape_url "${SENTRY_DSN:-https://placeholder@placeholder.ingest.sentry.io/0}")
TELEMETRYDECK_APP_ID = ${TELEMETRYDECK_APP_ID:-00000000-0000-0000-0000-000000000000}
LINK_DOMAIN = ${LINK_DOMAIN:-walktogether.example}
EOF

echo "Wrote Config/Secrets.xcconfig for ${CI_XCODE_SCHEME:-unknown}."
