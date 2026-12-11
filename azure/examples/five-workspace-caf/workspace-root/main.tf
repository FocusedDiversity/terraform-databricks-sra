module "workspace" {
  source = "../../../workspace"

  workspace_id              = var.workspace_id
  admins_group_name         = var.admins_group_name
  users_group_name          = var.users_group_name
  automation_principal      = var.automation_principal
  default_catalog           = var.default_catalog
  restrict_workspace_admins = var.restrict_workspace_admins
  disable_gov_tag_creation  = var.disable_gov_tag_creation
  ip_access_list            = var.ip_access_list
  catalogs                  = var.catalogs
  sql_warehouse             = var.sql_warehouse
  lakebase                  = var.lakebase
  gateway                   = var.gateway
  schemas                   = var.schemas
  volumes                   = var.volumes
  billing_usage_readers     = var.billing_usage_readers
  sharing_recipients        = var.sharing_recipients
  shares                    = var.shares
}
