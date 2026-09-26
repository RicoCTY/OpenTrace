# Azure runbook

## Resources

- Resource group per environment in **Southeast Asia** (`southeastasia`).
- Azure OpenAI account + deployment `itinerary-primary`.
  - Preferred model: `gpt-4.1-mini` version `2025-04-14`, SKU `GlobalStandard`, auto-upgrade **off**.
  - If the subscription cannot create `gpt-4.1-mini` (deprecated / existing customers only), use `gpt-5.4-mini` instead — the app talks only to the deployment name.
- Azure AI Content Safety: **East Asia is not a Content Safety region**. Try `southeastasia` first; if creation fails, use `eastus` (parameter `contentSafetyLocation` in `infra/azure/main.bicep`).

## Deploy

```bash
./scripts/setup-azure.sh   # prints commands; exits 0 if az missing / not logged in
```

Or:

```bash
az deployment group create \
  --resource-group walktogether-staging-sea \
  --template-file infra/azure/main.bicep \
  --parameters openAiAccountName=wt-staging-openai contentSafetyAccountName=wt-staging-safety
```

Bicep outputs **endpoints only** — never keys.

## Budget alerts (50 / 80 / 100%)

Cost Management budgets cannot be fully expressed in Bicep without a billing scope. Create them with Azure CLI / REST after deploy.

```bash
SUBSCRIPTION_ID=$(az account show --query id -o tsv)
ENV=staging
AMOUNT=100   # USD monthly AI budget for this env

az rest --method put \
  --url "https://management.azure.com/subscriptions/${SUBSCRIPTION_ID}/providers/Microsoft.Consumption/budgets/wt-ai-${ENV}?api-version=2023-05-01" \
  --body "{
    \"properties\": {
      \"category\": \"Cost\",
      \"amount\": ${AMOUNT},
      \"timeGrain\": \"Monthly\",
      \"timePeriod\": { \"startDate\": \"$(date -u +%Y-%m-01)T00:00:00Z\" },
      \"notifications\": {
        \"Actual_GreaterThan_50\": {
          \"enabled\": true, \"operator\": \"GreaterThan\", \"threshold\": 50,
          \"contactEmails\": [\"ops@walktogether.app\"], \"thresholdType\": \"Actual\"
        },
        \"Actual_GreaterThan_80\": {
          \"enabled\": true, \"operator\": \"GreaterThan\", \"threshold\": 80,
          \"contactEmails\": [\"ops@walktogether.app\"], \"thresholdType\": \"Actual\"
        },
        \"Actual_GreaterThan_100\": {
          \"enabled\": true, \"operator\": \"GreaterThan\", \"threshold\": 100,
          \"contactEmails\": [\"ops@walktogether.app\"], \"thresholdType\": \"Actual\"
        }
      }
    }
  }"
```

Azure budgets only **alert** (often with 8–24 h lag). The real limit is `ai_daily_budget_usd` in Supabase, which switches generate-itinerary to the fallback planner.

## Model retirement

Calendar reminder: move off `gpt-4.1-mini` before **2027-04-14** if still in use. Swap by creating a new deployment version and updating `AZURE_OPENAI_DEPLOYMENT` / model env; run `deno task eval` before promoting.
