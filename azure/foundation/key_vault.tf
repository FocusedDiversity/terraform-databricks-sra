# =============================================================================
# Key Vault holding the stack's customer-managed keys.
#
# Keys:
#   - managed-services — encrypts workspace control-plane data (notebooks,
#     queries, secrets) and, on a serverless workspace, the default-storage
#     workspace catalog. Bound to the workspace in the workspace step.
# Customer-managed keys for Databricks managed services and catalog storage.
#
# Networking: a serverless workspace has no VNet, so there is no private
# endpoint path to this vault. It stays on the public endpoint behind the
# vault firewall. With default_action = "Deny", only trusted Azure services
# (the Databricks control plane reaches managed-services keys this way) and
# key_vault_allowed_ips get through. A later VNet-injected workspace can add a
# private endpoint and turn public access off.
#
# Purge protection is on and cannot be turned off: a deleted vault or key is
# recoverable for the retention period, and the vault's name stays reserved.
# =============================================================================

data "azurerm_client_config" "current" {}

# The first-party Azure Databricks application. Its client ID is the same in
# every tenant; its object ID differs, so it is looked up.
data "azuread_service_principal" "azure_databricks" {
  client_id = "2ff814a6-3304-4ab8-85cb-cd0e6f879c1d"
}

locals {
  key_vault_name = coalesce(var.key_vault_name, "kv-${var.name_prefix}")
}

resource "azurerm_key_vault" "this" {
  name                       = local.key_vault_name
  resource_group_name        = azurerm_resource_group.this.name
  location                   = azurerm_resource_group.this.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "premium" # HSM-backed keys
  rbac_authorization_enabled = true
  soft_delete_retention_days = var.key_vault_soft_delete_retention_days
  purge_protection_enabled   = true

  public_network_access_enabled = var.key_vault_public_network_access_enabled

  network_acls {
    default_action = var.key_vault_network_default_action
    bypass         = "AzureServices"
    ip_rules       = var.key_vault_allowed_ips
  }

  tags = local.tags

  lifecycle {
    precondition {
      condition     = can(regex("^[a-zA-Z][a-zA-Z0-9-]{1,22}[a-zA-Z0-9]$", local.key_vault_name))
      error_message = "Key Vault name '${local.key_vault_name}' must be 3-24 alphanumerics/hyphens. Set key_vault_name when name_prefix is too long."
    }
  }
}

resource "azurerm_role_assignment" "key_vault_crypto_officer" {
  for_each = toset(var.key_vault_administrator_principal_ids)

  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Crypto Officer"
  principal_id         = each.value
}

resource "time_sleep" "key_vault_rbac" {
  create_duration = var.rbac_propagation_wait

  triggers = {
    principals = join(",", sort(var.key_vault_administrator_principal_ids))
  }

  depends_on = [azurerm_role_assignment.key_vault_crypto_officer]
}

# RSA-HSM 4096, rotated yearly. Rotation only creates a new version: the
# workspace pins a key version, and the workspace step derives that version
# from this resource's `id`, so the next apply after a rotation moves the
# workspace to the new version. Old versions stay valid until expire_after,
# which leaves a year to run that apply.
resource "azurerm_key_vault_key" "managed_services" {
  name         = "cmk-managed-services"
  key_vault_id = azurerm_key_vault.this.id
  key_type     = "RSA-HSM"
  key_size     = 4096
  key_opts     = ["unwrapKey", "wrapKey"]

  rotation_policy {
    automatic {
      time_after_creation = "P365D"
    }
    expire_after         = "P730D"
    notify_before_expiry = "P30D"
  }

  tags = merge(local.tags, { purpose = "databricks-managed-services-cmk" })

  depends_on = [time_sleep.key_vault_rbac]
}

# The Databricks control plane wraps and unwraps managed-services data with
# this key as the first-party AzureDatabricks application.
resource "azurerm_role_assignment" "azure_databricks_crypto_user" {
  scope                = azurerm_key_vault_key.managed_services.resource_versionless_id
  role_definition_name = "Key Vault Crypto User"
  principal_id         = data.azuread_service_principal.azure_databricks.object_id
}

resource "azurerm_monitor_diagnostic_setting" "key_vault" {
  count = var.log_analytics_workspace_id == null ? 0 : 1

  name                       = "to-log-analytics"
  target_resource_id         = azurerm_key_vault.this.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "audit"
  }
}
