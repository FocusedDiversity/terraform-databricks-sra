# =============================================================================
# Workspace layer: Unity Catalog objects and workspace services, applied
# after foundation (the provider needs foundation's workspace_url).
#
#   catalogs.tf      storage credentials, external locations, ISOLATED
#                    catalogs bound to this workspace, grants
#   volumes.tf       managed volumes in schemas on those catalogs, with
#                    read grants for app service principals
#   entitlements.tf  workspace entitlements for the users group and deploy
#                    principals (a USER assignment grants none)
#   workspace_conf.tf  PATs off, verbose audit logs, RestrictWorkspaceAdmins, optional IP access list
#   default_namespace.tf  Default Unity Catalog namespace
#   schemas.tf         Governed schemas & grants
#   system_billing.tf  Billing system-table read grants
#   sql_warehouse.tf serverless SQL warehouse (auto-stop)
#   lakebase.tf      Lakebase project + production branch (application)
#   gateway.tf       Unity Gateway via ./modules/ai_gateway (model services
#                    with rate limits, aliases, inference tables), plus the
#                    optional Azure OpenAI provider service
#   sharing.tf       Delta Sharing recipients
#
# Objects here are long-lived infrastructure. Apps, their deployments, dev
# branches, synced tables and jobs belong to the application repo's bundle;
# never manage one object from both.
# =============================================================================

locals {
  admins_group = var.admins_group_name
  users_group  = var.users_group_name
}
