variable "subscription_id" {
  description = "Target Azure subscription ID for this workspace landing zone."
  type        = string
}

variable "databricks_account_id" {
  description = "Databricks Account ID (UUID)."
  type        = string
}

variable "name_prefix" {
  type = string
}

variable "location" {
  type = string
}

variable "environment" {
  type = string
}

variable "key_vault_administrator_principal_ids" {
  type = list(string)
}

variable "key_vault_allowed_ips" {
  description = "IPv4 addresses/CIDRs allowed through the Key Vault firewall (must include the CI runner or operator IP applying this stack when default_action is Deny)."
  type        = list(string)
  default     = []
}

variable "key_vault_network_default_action" {
  description = "Key Vault firewall default action (Deny or Allow)."
  type        = string
  default     = "Deny"
}

variable "log_analytics_workspace_id" {
  description = "Optional Azure Log Analytics workspace resource ID for Key Vault, storage, and workspace diagnostic logs."
  type        = string
  default     = null
}

variable "metastore_id" {
  type    = string
  default = null
}

variable "metastore_owner" {
  type    = string
  default = null
}

variable "metastore_admin_member_ids" {
  description = "Map of label => numeric Databricks account principal ID added to <prefix>-metastore-admins."
  type        = map(string)
  default     = {}
}

variable "workspace_admin_principal_ids" {
  description = "Map of label => numeric Databricks account principal ID granted workspace ADMIN."
  type        = map(string)
  default     = {}
}

variable "workspace_user_principal_ids" {
  description = "Map of label => numeric Databricks account principal ID granted workspace USER."
  type        = map(string)
  default     = {}
}

variable "workspace_public_network_access" {
  type    = bool
  default = true
}

variable "key_vault_public_network_access_enabled" {
  type    = bool
  default = true
}

variable "catalog_storage_public_network_access_enabled" {
  type    = bool
  default = true
}

variable "compliance_security_profile_standards" {
  type    = list(string)
  default = null
}

variable "enhanced_security_monitoring_enabled" {
  type    = bool
  default = false
}

variable "automatic_cluster_update_enabled" {
  type    = bool
  default = false
}

variable "egress_allowed_fqdns" {
  type    = list(string)
  default = []
}

variable "ingress_allowed_ip_ranges" {
  type    = list(string)
  default = []
}

variable "ingress_dry_run" {
  type    = bool
  default = true
}

variable "catalogs" {
  type = map(object({
    storage_replication_type = optional(string, "ZRS")
    storage_account_name     = optional(string)
  }))
  default = {}
}

variable "serverless_storage_perimeter" {
  type    = any
  default = null
}

variable "azure_openai" {
  type    = any
  default = null
}

variable "deploy_principals" {
  type    = any
  default = {}
}

variable "run_as_principals" {
  type    = any
  default = {}
}
