@description WalkTogether Azure OpenAI + Content Safety (Southeast Asia)
@param resourceGroupName string
@param location string = 'southeastasia'
@description Content Safety is not available in every region. East Asia is not a Content Safety region — try southeastasia first; fall back to eastus if the subscription cannot create Content Safety in Southeast Asia.
@param contentSafetyLocation string = 'eastus'
@param openAiAccountName string
@param contentSafetyAccountName string
@param deploymentName string = 'itinerary-primary'
@param modelName string = 'gpt-4.1-mini'
@param modelVersion string = '2025-04-14'
@param modelSkuName string = 'GlobalStandard'
@param modelCapacity int = 30
@param tags object = {}

resource openAi 'Microsoft.CognitiveServices/accounts@2024-10-01' = {
  name: openAiAccountName
  location: location
  tags: tags
  kind: 'OpenAI'
  sku: {
    name: 'S0'
  }
  properties: {
    customSubDomainName: openAiAccountName
    publicNetworkAccess: 'Enabled'
  }
}

resource itineraryDeployment 'Microsoft.CognitiveServices/accounts/deployments@2024-10-01' = {
  parent: openAi
  name: deploymentName
  sku: {
    name: modelSkuName
    capacity: modelCapacity
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: modelName
      version: modelVersion
    }
    versionUpgradeOption: 'NoAutoUpgrade'
  }
}

// Content Safety: East Asia is not a supported region. Prefer southeastasia when
// the subscription allows it; otherwise use contentSafetyLocation (default eastus).
resource contentSafety 'Microsoft.CognitiveServices/accounts@2024-10-01' = {
  name: contentSafetyAccountName
  location: contentSafetyLocation
  tags: tags
  kind: 'ContentSafety'
  sku: {
    name: 'S0'
  }
  properties: {
    customSubDomainName: contentSafetyAccountName
    publicNetworkAccess: 'Enabled'
  }
}

output azureOpenAiEndpoint string = openAi.properties.endpoint
output azureOpenAiDeployment string = itineraryDeployment.name
output contentSafetyEndpoint string = contentSafety.properties.endpoint
// Keys are NOT emitted — retrieve via `az cognitiveservices account keys list`.
