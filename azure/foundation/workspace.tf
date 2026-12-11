# =============================================================================
# Serverless Azure Databricks workspace.
#
# azapi, not azurerm: azurerm_databricks_workspace has no compute-mode
# argument (hashicorp/terraform-provider-azurerm#31218). computeMode is set at
# creation and can never change — a classic (VNet-injected) workspace is a
# separate, additional workspace on the same metastore.
#
# Serverless workspaces take no VNet parameters and no managed resource group;
# the only customer-managed key that applies is managed services, which also
# encrypts the default-storage workspace catalog. The key is bound at
# creation: the AzureDatabricks application's Crypto User grant on the key
# (key_vault.tf) exists before this runs.
# =============================================================================

locals {
  workspace_name = "dbw-${var.name_prefix}"
  enable_esc = (
    var.compliance_security_profile_standards != null ||
    var.enhanced_security_monitoring_enabled ||
    var.automatic_cluster_update_enabled
  )
}

resource "azapi_resource" "workspace" {
  type      = "Microsoft.Databricks/workspaces@2026-01-01"
  name      = local.workspace_name
  parent_id = azurerm_resource_group.this.id
  location  = azurerm_resource_group.this.location
  tags      = local.tags

  body = {
    sku = {
      name = "premium"
    }
    properties = merge(
      {
        computeMode         = "Serverless"
        publicNetworkAccess = var.workspace_public_network_access ? "Enabled" : "Disabled"
        encryption = {
          entities = {
            managedServices = {
              keySource = "Microsoft.Keyvault"
              keyVaultProperties = {
                keyVaultUri = azurerm_key_vault.this.vault_uri
                keyName     = azurerm_key_vault_key.managed_services.name
                keyVersion  = azurerm_key_vault_key.managed_services.version
              }
            }
          }
        }
      },
      !local.enable_esc ? {} : {
        enhancedSecurityCompliance = {
          automaticClusterUpdate = {
            value = var.automatic_cluster_update_enabled ? "Enabled" : "Disabled"
          }
          complianceSecurityProfile = {
            value               = var.compliance_security_profile_standards != null ? "Enabled" : "Disabled"
            complianceStandards = coalesce(var.compliance_security_profile_standards, [])
          }
          enhancedSecurityMonitoring = {
            value = var.enhanced_security_monitoring_enabled ? "Enabled" : "Disabled"
          }
        }
      }
    )
  }

  response_export_values = ["properties.workspaceId", "properties.workspaceUrl"]

  depends_on = [azurerm_role_assignment.azure_databricks_crypto_user]

}

locals {
  workspace_id  = tostring(azapi_resource.workspace.output.properties.workspaceId)
  workspace_url = "https://${azapi_resource.workspace.output.properties.workspaceUrl}"
}

resource "databricks_metastore_assignment" "workspace" {
  provider = databricks.account

  metastore_id = local.metastore_id
  workspace_id = local.workspace_id
}

# Account-level principals (service principals or groups, by their numeric
# account ID) that get workspace ADMIN. The workspace layer's provider
# authenticates as one of these, so at least the automation principal belongs
# here. Needs identity federation, which the metastore assignment provides.
resource "databricks_mws_permission_assignment" "workspace_admin" {
  for_each = var.workspace_admin_principal_ids
  provider = databricks.account

  workspace_id = local.workspace_id
  principal_id = each.value
  permissions  = ["ADMIN"]

  depends_on = [databricks_metastore_assignment.workspace]
}

# Workspace USER for the groups (by numeric account ID) that work in it.
# Entitlements and data access come from the workspace layer's grants.
resource "databricks_mws_permission_assignment" "workspace_user" {
  for_each = var.workspace_user_principal_ids
  provider = databricks.account

  workspace_id = local.workspace_id
  principal_id = each.value
  permissions  = ["USER"]

  depends_on = [databricks_metastore_assignment.workspace]
}

resource "azurerm_monitor_diagnostic_setting" "workspace" {
  count = var.log_analytics_workspace_id == null ? 0 : 1

  name                       = "to-log-analytics"
  target_resource_id         = azapi_resource.workspace.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "allLogs"
  }
}
