module "foundation" {
  source = "../../../foundation"

  providers = {
    databricks.account = databricks.account
  }

  name_prefix                                   = var.name_prefix
  location                                      = var.location
  environment                                   = var.environment
  key_vault_administrator_principal_ids         = var.key_vault_administrator_principal_ids
  key_vault_allowed_ips                         = var.key_vault_allowed_ips
  key_vault_network_default_action              = var.key_vault_network_default_action
  log_analytics_workspace_id                    = var.log_analytics_workspace_id
  metastore_id                                  = var.metastore_id
  metastore_owner                               = var.metastore_owner
  metastore_admin_member_ids                    = var.metastore_admin_member_ids
  workspace_admin_principal_ids                 = var.workspace_admin_principal_ids
  workspace_user_principal_ids                  = var.workspace_user_principal_ids
  workspace_public_network_access               = var.workspace_public_network_access
  key_vault_public_network_access_enabled       = var.key_vault_public_network_access_enabled
  catalog_storage_public_network_access_enabled = var.catalog_storage_public_network_access_enabled
  compliance_security_profile_standards         = var.compliance_security_profile_standards
  enhanced_security_monitoring_enabled          = var.enhanced_security_monitoring_enabled
  automatic_cluster_update_enabled              = var.automatic_cluster_update_enabled
  egress_allowed_fqdns                          = var.egress_allowed_fqdns
  ingress_allowed_ip_ranges                     = var.ingress_allowed_ip_ranges
  ingress_dry_run                               = var.ingress_dry_run
  catalogs                                      = var.catalogs
  serverless_storage_perimeter                  = var.serverless_storage_perimeter
  azure_openai                                  = var.azure_openai
  deploy_principals                             = var.deploy_principals
  run_as_principals                             = var.run_as_principals
}
