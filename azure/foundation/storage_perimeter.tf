# =============================================================================
# Serverless storage perimeter (var.serverless_storage_perimeter): admits
# Databricks serverless in this region to the listed catalogs' storage by
# service tag, through ./modules/storage_perimeter (its
# header explains why and what it admits). Needed for Unity Gateway
# inference tables, which Zerobus Ingest writes over the storage account's
# public endpoint instead of the NCC's private endpoints.
# =============================================================================

module "serverless_storage_perimeter" {
  source = "./modules/storage_perimeter"
  count  = var.serverless_storage_perimeter == null ? 0 : 1

  name                = "nsp-${var.name_prefix}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  service_tag         = var.serverless_storage_perimeter.service_tag
  storage_account_ids = {
    for c in var.serverless_storage_perimeter.catalogs : "catalog-${c}" => azurerm_storage_account.catalog[c].id
  }
  log_analytics_workspace_id = var.log_analytics_workspace_id
  tags                       = local.tags
}
