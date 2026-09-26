#!/usr/bin/env bash
# Prints the exact commands to deploy WalkTogether Azure resources.
# Exits 0 with a clear message if az is missing or not logged in.
# Never prompts interactively.

set -euo pipefail

echo "==> WalkTogether Azure setup"
echo

if ! command -v az >/dev/null 2>&1; then
  echo "Azure CLI (az) not found."
  echo "Install: https://learn.microsoft.com/cli/azure/install-azure-cli"
  echo "Then re-run: ./scripts/setup-azure.sh"
  exit 0
fi

if ! az account show >/dev/null 2>&1; then
  echo "Azure CLI is installed but you are not logged in."
  echo "Run: az login"
  echo "Then re-run: ./scripts/setup-azure.sh"
  exit 0
fi

ENV_NAME="${WT_ENV:-staging}"
RG="walktogether-${ENV_NAME}-sea"
LOCATION="southeastasia"
OPENAI_NAME="wt-${ENV_NAME}-openai"
SAFETY_NAME="wt-${ENV_NAME}-safety"

cat <<EOF
# Create resource group (Southeast Asia / Singapore)
az group create --name ${RG} --location ${LOCATION}

# Deploy Bicep (gpt-4.1-mini if subscription allows; else change modelName to gpt-5.4-mini)
az deployment group create \\
  --resource-group ${RG} \\
  --template-file infra/azure/main.bicep \\
  --parameters \\
    resourceGroupName=${RG} \\
    location=${LOCATION} \\
    contentSafetyLocation=eastus \\
    openAiAccountName=${OPENAI_NAME} \\
    contentSafetyAccountName=${SAFETY_NAME} \\
    deploymentName=itinerary-primary \\
    modelName=gpt-4.1-mini \\
    modelVersion=2025-04-14 \\
    modelSkuName=GlobalStandard \\
    modelCapacity=30

# Fetch keys (do not print in CI logs)
az cognitiveservices account keys list -g ${RG} -n ${OPENAI_NAME}
az cognitiveservices account keys list -g ${RG} -n ${SAFETY_NAME}

# Budget alerts (50/80/100) — requires a billing scope; see docs/runbooks/azure.md
# Example (replace BILLING_ACCOUNT_ID / SUBSCRIPTION_ID):
# az rest --method put \\
#   --url "https://management.azure.com/subscriptions/\${SUBSCRIPTION_ID}/providers/Microsoft.Consumption/budgets/wt-ai-\${ENV_NAME}?api-version=2023-05-01" \\
#   --body @docs/runbooks/azure-budget.example.json

# Push endpoints + keys into Supabase secrets (staging/prod projects)
supabase secrets set \\
  AZURE_OPENAI_ENDPOINT="https://${OPENAI_NAME}.openai.azure.com" \\
  AZURE_OPENAI_KEY="\${OPENAI_KEY}" \\
  AZURE_OPENAI_DEPLOYMENT=itinerary-primary \\
  CONTENT_SAFETY_ENDPOINT="https://${SAFETY_NAME}.cognitiveservices.azure.com" \\
  CONTENT_SAFETY_KEY="\${SAFETY_KEY}"
EOF

echo
echo "Printed setup commands. No changes were made."
exit 0
