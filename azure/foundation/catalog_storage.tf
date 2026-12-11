# =============================================================================
# Catalog storage: one customer-owned ADLS Gen2 account per catalog.
#
# Regulated data never lands in Databricks default storage: classic
# compute and external engines can't read it, and partitioned tables on it
# can't be shared. Each catalog gets:
#   - a storage account + root container
#   - an access connector whose managed identity is the catalog's only data
#     path (Storage Blob Data Contributor; shared keys off)
#   - encryption with the stack's catalog-storage CMK (key_vault.tf's vault)
#
# The Unity Catalog objects on top (storage credential, external location,
# catalog, workspace binding) belong to the workspace layer; this file only
# outputs what it needs.
#
# Network: the storage firewall denies by default. Serverless compute reaches
# the account through the NCC's private endpoints (network.tf), and the
# access connector is admitted as a resource instance so Unity Catalog can
# validate credentials and locations from the control plane. OpenTofu only
# touches the management plane (the container is created through ARM), so
# the operator needs no data-plane path. Catalogs in
# var.serverless_storage_perimeter also admit serverless by service tag
# (storage_perimeter.tf), for services that don't use the private endpoints.
# =============================================================================

locals {
  catalog_storage_account_names = {
    for k, c in var.catalogs :
    k => coalesce(c.storage_account_name, substr("st${replace(var.name_prefix, "-", "")}${replace(k, "_", "")}", 0, 24))
  }
}

# One identity for every catalog account's CMK: it can only wrap/unwrap with
# the catalog-storage key, and has no data access.
resource "azurerm_user_assigned_identity" "catalog_storage_cmk" {
  count = length(var.catalogs) > 0 ? 1 : 0

  name                = "id-${var.name_prefix}-catalog-cmk"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tags                = local.tags
}

# Same shape as the managed-services key: RSA-HSM 4096, yearly rotation.
# Storage tracks the versionless ID, so rotation needs no apply.
resource "azurerm_key_vault_key" "catalog_storage" {
  count = length(var.catalogs) > 0 ? 1 : 0

  name         = "cmk-catalog-storage"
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

  tags = merge(local.tags, { purpose = "catalog-storage-cmk" })

  depends_on = [time_sleep.key_vault_rbac]
}

resource "azurerm_role_assignment" "catalog_storage_cmk" {
  count = length(var.catalogs) > 0 ? 1 : 0

  scope                = azurerm_key_vault_key.catalog_storage[0].resource_versionless_id
  role_definition_name = "Key Vault Crypto Service Encryption User"
  principal_id         = azurerm_user_assigned_identity.catalog_storage_cmk[0].principal_id
}

# Storage validates the key at create time; give the grant time to land.
resource "time_sleep" "catalog_storage_cmk_rbac" {
  count = length(var.catalogs) > 0 ? 1 : 0

  create_duration = var.rbac_propagation_wait

  triggers = {
    principal = azurerm_user_assigned_identity.catalog_storage_cmk[0].principal_id
  }

  depends_on = [azurerm_role_assignment.catalog_storage_cmk]
}

resource "azurerm_databricks_access_connector" "catalog" {
  for_each = var.catalogs

  name                = "dbac-${var.name_prefix}-${replace(each.key, "_", "-")}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location

  identity {
    type = "SystemAssigned"
  }

  tags = merge(local.tags, { catalog = each.key })
}

resource "azurerm_storage_account" "catalog" {
  for_each = var.catalogs

  name                = local.catalog_storage_account_names[each.key]
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location

  account_tier             = "Standard"
  account_replication_type = each.value.storage_replication_type
  account_kind             = "StorageV2"
  is_hns_enabled           = true # ADLS Gen2

  https_traffic_only_enabled        = true
  min_tls_version                   = "TLS1_2"
  shared_access_key_enabled         = false # Entra only: the access connector MI
  default_to_oauth_authentication   = true
  allow_nested_items_to_be_public   = false
  cross_tenant_replication_enabled  = false
  infrastructure_encryption_enabled = true
  local_user_enabled                = false
  sftp_enabled                      = false

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.catalog_storage_cmk[0].id]
  }

  customer_managed_key {
    key_vault_key_id          = azurerm_key_vault_key.catalog_storage[0].versionless_id
    user_assigned_identity_id = azurerm_user_assigned_identity.catalog_storage_cmk[0].id
  }

  # Resource-instance rules and private endpoints both need the public
  # endpoint enabled with a Deny default; disabling it outright would also
  # cut the access connector's resource-instance path.
  public_network_access_enabled = var.catalog_storage_public_network_access_enabled

  network_rules {
    default_action = var.catalog_storage_network_default_action
    bypass         = ["AzureServices"]
    ip_rules       = var.catalog_storage_allowed_ips

    private_link_access {
      endpoint_resource_id = azurerm_databricks_access_connector.catalog[each.key].id
    }
  }

  # Soft delete is the accidental-deletion backstop (Delta time travel is
  # bounded by VACUUM retention and isn't a backup). Blob versioning isn't
  # supported on HNS accounts.
  blob_properties {
    delete_retention_policy {
      days = var.catalog_storage_soft_delete_days
    }
    container_delete_retention_policy {
      days = var.catalog_storage_soft_delete_days
    }
  }

  tags = merge(local.tags, { catalog = each.key })

  lifecycle {
    precondition {
      condition     = can(regex("^[a-z0-9]{3,24}$", local.catalog_storage_account_names[each.key]))
      error_message = "Storage account name '${local.catalog_storage_account_names[each.key]}' must be 3-24 lowercase letters and digits. Set catalogs.${each.key}.storage_account_name."
    }
    precondition {
      condition     = length(distinct(values(local.catalog_storage_account_names))) == length(var.catalogs)
      error_message = "Derived storage account names collide after 24-character truncation (${join(", ", values(local.catalog_storage_account_names))}). Set explicit storage_account_name per catalog."
    }
  }

  depends_on = [time_sleep.catalog_storage_cmk_rbac]
}

# Private endpoints for hosts that resolve through the caller's VNet DNS
# (var.catalog_storage_private_endpoints). Auto-approved when the applier can approve
# connections on the account, and the zone group registers the A record the privatelink zone needs.
locals {
  catalog_pe_targets = var.catalog_storage_private_endpoints == null ? {} : merge([
    for c in var.catalog_storage_private_endpoints.catalogs : {
      for g, zone_id in var.catalog_storage_private_endpoints.dns_zone_ids : "${c}-${g}" => {
        catalog = c
        group   = g
        zone_id = zone_id
      }
    }
  ]...)
}

resource "azurerm_private_endpoint" "catalog_storage" {
  for_each = local.catalog_pe_targets

  name                = "pe-${azurerm_storage_account.catalog[each.value.catalog].name}-${each.value.group}"
  resource_group_name = azurerm_resource_group.this.name
  location            = var.catalog_storage_private_endpoints.location
  subnet_id           = var.catalog_storage_private_endpoints.subnet_id

  private_service_connection {
    name                           = "psc-${azurerm_storage_account.catalog[each.value.catalog].name}-${each.value.group}"
    private_connection_resource_id = azurerm_storage_account.catalog[each.value.catalog].id
    is_manual_connection           = false
    subresource_names              = [each.value.group]
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [each.value.zone_id]
  }

  tags = merge(local.tags, { catalog = each.value.catalog })
}

resource "azurerm_storage_container" "catalog_root" {
  for_each = var.catalogs

  name                  = "${replace(each.key, "_", "-")}-root"
  storage_account_id    = azurerm_storage_account.catalog[each.key].id
  container_access_type = "private"
}

resource "azurerm_role_assignment" "catalog_access_connector" {
  for_each = var.catalogs

  scope                = azurerm_storage_account.catalog[each.key].id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_databricks_access_connector.catalog[each.key].identity[0].principal_id
}

resource "azurerm_monitor_diagnostic_setting" "catalog_storage_blob" {
  for_each = var.log_analytics_workspace_id == null ? {} : var.catalogs

  name                       = "to-log-analytics"
  target_resource_id         = "${azurerm_storage_account.catalog[each.key].id}/blobServices/default"
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "audit"
  }
}
