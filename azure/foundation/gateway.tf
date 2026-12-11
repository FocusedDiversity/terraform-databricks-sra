# =============================================================================
# Model gateway, Azure side: the Azure OpenAI account Unity Gateway calls, and
# the identity it uses.
#
# var.azure_openai builds the account in this stack's region and resource
# group: Entra auth only (no keys), public access off, GlobalStandard
# deployments. Serverless reaches it through an NCC private endpoint rule
# (Public Preview), approved here through the ARM API like the catalog
# storage rules. var.azure_openai_account_id points at an account built
# elsewhere instead.
#
# The workspace layer registers the access connector below as a Unity
# Catalog service credential and points an Azure OpenAI model-provider
# service at the account, so no API key exists anywhere: Unity Gateway
# authenticates to the account as this managed identity. All of it is skipped
# when both variables are null.
#
# One account per region: a service credential expects the service in the
# workspace's region, and a mirrored second stack gets its own account with
# the same deployment names.
# =============================================================================

locals {
  azure_openai_enabled    = var.azure_openai != null || var.azure_openai_account_id != null
  azure_openai_account_id = var.azure_openai != null ? azurerm_cognitive_account.openai[0].id : var.azure_openai_account_id
  azure_openai_host       = var.azure_openai != null ? "${var.azure_openai.account_name}.openai.azure.com" : null
  azure_openai_ncc_rule   = var.azure_openai != null && var.azure_openai.serverless_private_endpoint
}

resource "azurerm_cognitive_account" "openai" {
  count = var.azure_openai != null ? 1 : 0

  name                = var.azure_openai.account_name
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  kind                = "OpenAI"
  sku_name            = "S0"

  custom_subdomain_name         = var.azure_openai.account_name
  public_network_access_enabled = false
  local_auth_enabled            = false

  network_acls {
    default_action = "Deny"
  }

  tags = merge(local.tags, { purpose = "unity-gateway-azure-openai" })
}

# The deployment name is the map key and is what the gateway sends as the
# model, so keep it equal to the model name.
resource "azurerm_cognitive_deployment" "openai" {
  for_each = var.azure_openai != null ? var.azure_openai.deployments : {}

  name                 = each.key
  cognitive_account_id = azurerm_cognitive_account.openai[0].id

  model {
    format  = "OpenAI"
    name    = each.value.model
    version = each.value.version
  }

  sku {
    name     = each.value.sku
    capacity = each.value.capacity_tpm
  }
}

resource "azurerm_databricks_access_connector" "gateway" {
  count = local.azure_openai_enabled ? 1 : 0

  name                = "dbac-${var.name_prefix}-gateway"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location

  identity {
    type = "SystemAssigned"
  }

  tags = merge(local.tags, { purpose = "unity-gateway-azure-openai" })
}

# Cognitive Services OpenAI User: inference only. No deployment, model or
# key management.
resource "azurerm_role_assignment" "gateway_azure_openai_user" {
  count = local.azure_openai_enabled ? 1 : 0

  scope                = local.azure_openai_account_id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = azurerm_databricks_access_connector.gateway[0].identity[0].principal_id
}

# -----------------------------------------------------------------------------
# Serverless private path to the account (NCC rule, then approval).
# -----------------------------------------------------------------------------

resource "databricks_mws_ncc_private_endpoint_rule" "azure_openai" {
  count    = local.azure_openai_ncc_rule ? 1 : 0
  provider = databricks.account

  network_connectivity_config_id = databricks_mws_network_connectivity_config.this.network_connectivity_config_id
  resource_id                    = azurerm_cognitive_account.openai[0].id
  group_id                       = "account"

  depends_on = [azurerm_cognitive_deployment.openai]
}

data "azapi_resource_list" "azure_openai_pe_connections" {
  count = local.azure_openai_ncc_rule && var.approve_private_endpoint_connections ? 1 : 0

  type                   = "Microsoft.CognitiveServices/accounts/privateEndpointConnections@2024-10-01"
  parent_id              = azurerm_cognitive_account.openai[0].id
  response_export_values = ["value"]

  depends_on = [databricks_mws_ncc_private_endpoint_rule.azure_openai]
}

locals {
  azure_openai_connection_id = local.azure_openai_ncc_rule && var.approve_private_endpoint_connections ? one([
    for c in data.azapi_resource_list.azure_openai_pe_connections[0].output.value : c.id
    if endswith(lower(c.properties.privateEndpoint.id), "/${lower(databricks_mws_ncc_private_endpoint_rule.azure_openai[0].endpoint_name)}")
  ]) : null
}

resource "azapi_update_resource" "azure_openai_pe_approval" {
  count = local.azure_openai_ncc_rule && var.approve_private_endpoint_connections ? 1 : 0

  type        = "Microsoft.CognitiveServices/accounts/privateEndpointConnections@2024-10-01"
  resource_id = local.azure_openai_connection_id

  body = {
    properties = {
      privateLinkServiceConnectionState = {
        status      = "Approved"
        description = "Databricks NCC ncc-${var.name_prefix} (serverless egress to Azure OpenAI)"
      }
    }
  }

  lifecycle {
    precondition {
      condition     = local.azure_openai_connection_id != null
      error_message = "No private endpoint connection on the Azure OpenAI account matches the NCC rule. The rule may still be provisioning; re-run apply in a few minutes."
    }
  }
}
