# =============================================================================
# Deploy principals for application repos (e.g. the application CI/CD's
# bundle), authenticating from GitHub Actions with OIDC workload identity
# federation: the workflow exchanges its GitHub token for a Databricks
# token, so no secret exists to leak or rotate.
#
# Each principal is an account-level service principal with workspace USER.
# Its federation policy trusts exactly one repository + GitHub environment
# (subject repo:<org>/<repo>:environment:<env>), so protecting that
# environment in GitHub (required reviewers, branch rules) is what gates a
# deploy. The audience is the Databricks account ID; the workflow sets
# DATABRICKS_TOKEN_AUDIENCE to the same value.
#
# What a principal may touch inside the workspace comes from the workspace
# layer (e.g. CAN_MANAGE on the Lakebase project).
# =============================================================================

data "databricks_current_config" "account" {
  provider = databricks.account
}

resource "databricks_service_principal" "deploy" {
  for_each = var.deploy_principals
  provider = databricks.account

  display_name = "sp-${var.name_prefix}-${each.key}"
}

resource "databricks_mws_permission_assignment" "deploy" {
  for_each = var.deploy_principals
  provider = databricks.account

  workspace_id = local.workspace_id
  principal_id = databricks_service_principal.deploy[each.key].id
  permissions  = ["USER"]

  depends_on = [databricks_metastore_assignment.workspace]
}

resource "databricks_service_principal_federation_policy" "deploy" {
  for_each = var.deploy_principals
  provider = databricks.account

  service_principal_id = tonumber(databricks_service_principal.deploy[each.key].id)
  policy_id            = "github-${each.value.github_environment}"
  description          = "GitHub Actions OIDC: ${each.value.github_repository}, environment ${each.value.github_environment}."

  oidc_policy = {
    issuer    = each.value.oidc_issuer
    audiences = [data.databricks_current_config.account.account_id]
    subject   = "repo:${each.value.github_repository}:environment:${each.value.github_environment}"
  }
}

# A principal may also deploy from further Environments of its repository (extra_github_environments),
# each with a policy of its own: the subject names exactly one Environment, so the one above cannot
# cover them. Pull-request preview slots use this.
locals {
  extra_deploy_environments = merge([
    for k, p in var.deploy_principals : {
      for env in p.extra_github_environments : "${k}/${env}" => { principal = k, environment = env }
    }
  ]...)
}

resource "databricks_service_principal_federation_policy" "deploy_extra" {
  for_each = local.extra_deploy_environments
  provider = databricks.account

  service_principal_id = tonumber(databricks_service_principal.deploy[each.value.principal].id)
  policy_id            = "github-${each.value.environment}"
  description          = "GitHub Actions OIDC: ${var.deploy_principals[each.value.principal].github_repository}, environment ${each.value.environment}."

  oidc_policy = {
    issuer    = var.deploy_principals[each.value.principal].oidc_issuer
    audiences = [data.databricks_current_config.account.account_id]
    subject   = "repo:${var.deploy_principals[each.value.principal].github_repository}:environment:${each.value.environment}"
  }
}
