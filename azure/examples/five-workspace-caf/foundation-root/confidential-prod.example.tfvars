# Production Confidential workspace (`confidential-prod`) — CAF Data Landing Zone (`data-platform-prod` subscription)
# Regulated production baseline: RSA-HSM 4096 CMK, CSP + ESM + ACU enabled, per-catalog ADLS + NCC.

subscription_id       = "00000000-0000-0000-0000-000000000003"
databricks_account_id = "00000000-0000-0000-0000-000000000000"

name_prefix = "ent-conf-prod"
location    = "eastus2"
environment = "prod"

key_vault_administrator_principal_ids = ["00000000-0000-0000-0000-000000000010"]
key_vault_allowed_ips                 = ["203.0.113.10/32"] # Replace with CI runner / operator IP

# Attach to the regional metastore created by the `admin` workspace
metastore_id = "00000000-0000-0000-0000-000000000099"

# Grant workspace ADMIN to the Layer 2 governance automation principal (numeric account ID)
workspace_admin_principal_ids = {
  governance_ci = "1000000000000001"
}
workspace_user_principal_ids = {
  conf_prod_users = "1000000000000002"
}

# Regulated workload compliance baseline (enable before loading regulated data)
compliance_security_profile_standards = ["NONE"]
enhanced_security_monitoring_enabled  = true
automatic_cluster_update_enabled      = true

# Network posture: storage & Key Vault enforce default-Deny firewall + NCC Private Endpoints.
# Flip workspace_public_network_access to false only when front-end Private Link is provisioned.
workspace_public_network_access               = true
key_vault_public_network_access_enabled       = true
catalog_storage_public_network_access_enabled = true
ingress_allowed_ip_ranges                     = ["203.0.113.0/24"] # Replace with VDI / Zero Trust egress CIDRs
ingress_dry_run                               = false

# Explicit globally unique <=24-char storage account names per catalog
catalogs = {
  confidential_prod_domain = {
    storage_account_name     = "stentconfproddomain"
    storage_replication_type = "ZRS"
  }
  confidential_prod_apps = {
    storage_account_name     = "stentconfprodapps"
    storage_replication_type = "ZRS"
  }
}
