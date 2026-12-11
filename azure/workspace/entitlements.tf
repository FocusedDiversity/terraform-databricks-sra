# =============================================================================
# Workspace entitlements.
#
# A USER permission assignment (foundation) grants workspace membership only.
# Since Databricks' system-group change the workspace
# `users` group carries no entitlements and `admins` carries all of them, so
# every principal assigned USER needs its entitlements set here, or its
# members can sign in to nothing ("This API is disabled for users without
# the databricks-sql-access or workspace-access ... entitlements").
#
# databricks_entitlements is authoritative on the principal, so every flag is
# set explicitly. Serverless workspace: no classic clusters or pools to allow.
# The admins group needs nothing here; `admins` holds every entitlement.
# =============================================================================

data "databricks_group" "users" {
  display_name = local.users_group
}

resource "databricks_entitlements" "users" {
  group_id                   = data.databricks_group.users.id
  workspace_access           = true
  databricks_sql_access      = true
  allow_cluster_create       = false
  allow_instance_pool_create = false
}

# Deploy principals (the application repo's CI) need the workspace to deploy
# bundles and apps; they don't need Databricks SQL.
data "databricks_service_principal" "deploy" {
  for_each = toset(var.deploy_principal_application_ids)

  application_id = each.value
}

resource "databricks_entitlements" "deploy" {
  for_each = data.databricks_service_principal.deploy

  service_principal_id       = each.value.id
  workspace_access           = true
  databricks_sql_access      = false
  allow_cluster_create       = false
  allow_instance_pool_create = false
}

# Run-as principals whose jobs need only the workspace. The
# USER permission assignment (foundation) is membership only; without workspace-access Databricks
# refuses the job's run ("user does not have workspace access") and the deploy principal's bundle
# cannot start it as this principal.
data "databricks_service_principal" "run_as_job" {
  for_each = toset(var.run_as_job_principal_application_ids)

  application_id = each.value
}

resource "databricks_entitlements" "run_as_job" {
  for_each = data.databricks_service_principal.run_as_job

  service_principal_id       = each.value.id
  workspace_access           = true
  databricks_sql_access      = false
  allow_cluster_create       = false
  allow_instance_pool_create = false
}
