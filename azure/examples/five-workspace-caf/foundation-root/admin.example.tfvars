# Governance workspace (`admin`) — CAF Data Management Landing Zone (`data-management` subscription)
# Creates the regional Unity Catalog metastore; hosts system tables and governance automation.
# Note: Cross-workspace SAT requires classic compute (deploy from azure/tf/).

subscription_id       = "00000000-0000-0000-0000-000000000001"
databricks_account_id = "00000000-0000-0000-0000-000000000000"

name_prefix = "ent-admin"
location    = "eastus2"
environment = "management"

# Replace with Entra object ID of the Key Vault Crypto Officer automation principal / PIM group
key_vault_administrator_principal_ids = ["00000000-0000-0000-0000-000000000010"]
# Include the CI runner or operator IP so Key Vault key creation succeeds under default_action = Deny
key_vault_allowed_ips = ["203.0.113.10/32"]

# Creates the regional metastore when metastore_id is null.
# Restrict metastore_admin_member_ids strictly to the central governance CI principal
# (never add non-prod or workload CI principals here).
metastore_id = null
metastore_admin_member_ids = {
  governance_ci = "1000000000000001" # Numeric Databricks account principal ID
}

workspace_admin_principal_ids = {
  governance_ci = "1000000000000001"
}

# Network posture: storage & Key Vault enforce default-Deny firewall + resource-instance rules.
# Set public_network_access flags to false only after attaching Hub Private Endpoints (azure/tf/).
workspace_public_network_access               = true
key_vault_public_network_access_enabled       = true
catalog_storage_public_network_access_enabled = true
ingress_allowed_ip_ranges                     = ["203.0.113.0/24"] # Replace with VDI / Zero Trust egress CIDRs
ingress_dry_run                               = true

catalogs = {
  governance = {
    storage_account_name     = "stentadmingovernance"
    storage_replication_type = "ZRS"
  }
}
