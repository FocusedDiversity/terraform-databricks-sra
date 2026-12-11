# =============================================================================
# Workspace settings.
#
#   - Personal access tokens off: people sign in with Entra, automation uses
#     OAuth (M2M secrets or workload identity federation).
#   - Verbose audit logs on (system.access.audit).
#   - IP access list, only when var.ip_access_list is set. The list must
#     exist before enforcement turns on, or the empty allowlist blocks every
#     request, OpenTofu's included.
# =============================================================================

resource "databricks_ip_access_list" "allow" {
  count = length(var.ip_access_list) > 0 ? 1 : 0

  label        = "allow"
  list_type    = "ALLOW"
  ip_addresses = var.ip_access_list
}

resource "databricks_workspace_conf" "this" {
  custom_config = {
    enableTokensConfig     = "false"
    enableVerboseAuditLogs = "true"
    enableIpAccessLists    = length(var.ip_access_list) > 0 ? "true" : "false"
  }

  depends_on = [databricks_ip_access_list.allow]
}

# Prevent workspace admins from reassigning job run_as identities to privileged
# service principals, minting tokens on their behalf, or creating ungoverned
# account tags (Databricks SRA baseline).
resource "databricks_restrict_workspace_admins_setting" "this" {
  count = var.restrict_workspace_admins ? 1 : 0

  restrict_workspace_admins {
    status                   = "RESTRICT_TOKENS_AND_JOB_RUN_AS"
    disable_gov_tag_creation = var.disable_gov_tag_creation
  }
}
