# =============================================================================
# Run-as principals for application repos' jobs and pipelines (e.g. a data
# pipeline that writes its own schema). Each is an account-level service
# principal with workspace USER and no way to sign in: no federation policy, no
# secret. Only the deploy principal named in var.run_as_principals[*].deployer
# can act as it, through the Service Principal User role below.
#
# What it may touch inside the workspace comes from the workspace layer.
# =============================================================================

resource "databricks_service_principal" "run_as" {
  for_each = var.run_as_principals
  provider = databricks.account

  display_name = "sp-${var.name_prefix}-${each.key}"
}

resource "databricks_mws_permission_assignment" "run_as" {
  for_each = var.run_as_principals
  provider = databricks.account

  workspace_id = local.workspace_id
  principal_id = databricks_service_principal.run_as[each.key].id
  permissions  = ["USER"]

  depends_on = [databricks_metastore_assignment.workspace]
}

# Authoritative for the principal's rule set, which holds nothing else: it exists
# only to say who may run as it.
resource "databricks_access_control_rule_set" "run_as" {
  for_each = var.run_as_principals
  provider = databricks.account

  name = "accounts/${data.databricks_current_config.account.account_id}/servicePrincipals/${databricks_service_principal.run_as[each.key].application_id}/ruleSets/default"

  grant_rules {
    role       = "roles/servicePrincipal.user"
    principals = ["servicePrincipals/${databricks_service_principal.deploy[each.value.deployer].application_id}"]
  }
}
