# =============================================================================
# Azure storage perimeter for Unity Gateway inference tables: an Azure network
# security perimeter (NSP) that admits Databricks serverless compute in one
# region to the given storage accounts by service tag.
#
# Why: inference tables are written by Zerobus Ingest, which reaches storage
# from serverless over the account's public endpoint, not through NCC private
# endpoints. Behind a storage firewall it fails with 403
# AuthorizationFailure ("Zerobus doesn't support storage behind a Private
# Endpoint yet"). Azure Databricks' documented way to let serverless through
# a same-region storage firewall is an NSP in transition mode with an inbound
# rule for AzureDatabricksServerless.<Region>; the NCC stable-subnet
# allowlists it replaces were retired in June 2026.
#
# Transition mode ("Learning") evaluates the perimeter's rules first and falls
# back to each account's own firewall, so private endpoints, resource-instance
# rules and a default Deny keep working. Don't switch to Enforced, and leave
# public network access on "selected networks" rather than "Secured by
# Perimeter": Databricks documents that either breaks serverless access to
# external locations.
#
# The rule admits every serverless workload in the region, any tenant's, at
# the network layer; Entra RBAC stays the only data-plane gate, so the
# accounts should have shared keys off. Associate only the accounts that
# need it (the gateway catalog's).
#
# Separate from the calling foundation module because it is Azure-only and needs Azure
# rights on the storage, where the parent is Databricks-only. Call it from
# the root (or layer) that owns the storage accounts, before turning on the
# parent's catalog_storage.
# =============================================================================

resource "azurerm_network_security_perimeter" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_network_security_perimeter_profile" "databricks_serverless" {
  name                          = "databricks-serverless"
  network_security_perimeter_id = azurerm_network_security_perimeter.this.id
}

resource "azurerm_network_security_perimeter_access_rule" "databricks_serverless" {
  name                                  = "allow-databricks-serverless"
  network_security_perimeter_profile_id = azurerm_network_security_perimeter_profile.databricks_serverless.id
  direction                             = "Inbound"
  service_tags                          = [var.service_tag]
}

resource "azurerm_network_security_perimeter_association" "storage" {
  for_each = var.storage_account_ids

  name                                  = replace(each.key, "_", "-")
  network_security_perimeter_profile_id = azurerm_network_security_perimeter_profile.databricks_serverless.id
  resource_id                           = each.value
  access_mode                           = "Learning" # transition mode: see the header

  depends_on = [azurerm_network_security_perimeter_access_rule.databricks_serverless]
}

# Rule evaluations (allowed, denied, fallbacks to the account firewall) are
# logged on the perimeter, not on the storage account.
resource "azurerm_monitor_diagnostic_setting" "this" {
  count = var.log_analytics_workspace_id == null ? 0 : 1

  name                       = "to-log-analytics"
  target_resource_id         = azurerm_network_security_perimeter.this.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "allLogs"
  }
}
