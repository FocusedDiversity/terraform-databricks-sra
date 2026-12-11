# Non-Prod Internal workspace (`internal-nonprod`) — CAF Data Landing Zone (`data-platform-nonprod` subscription)
# Hardened tier: context-based ingress (VDI / Zero Trust egress CIDRs), public & synthetic data only.

subscription_id       = "00000000-0000-0000-0000-000000000002"
databricks_account_id = "00000000-0000-0000-0000-000000000000"

name_prefix = "ent-int-nonprod"
location    = "eastus2"
environment = "dev"

key_vault_administrator_principal_ids = ["00000000-0000-0000-0000-000000000010"]
key_vault_allowed_ips                 = ["203.0.113.10/32"] # Replace with CI runner / operator IP
workspace_admin_principal_ids         = { governance_ci = "1000000000000001" }
workspace_user_principal_ids          = { workspace_users = "1000000000000002" }
metastore_id                          = "00000000-0000-0000-0000-000000000099"

workspace_public_network_access = true
ingress_allowed_ip_ranges       = ["203.0.113.0/24"]
ingress_dry_run                 = true

catalogs = {
  internal_nonprod_sandbox = {
    storage_account_name     = "stentintnpsandbox"
    storage_replication_type = "ZRS"
  }
}
