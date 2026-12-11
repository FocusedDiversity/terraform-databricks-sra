variable "workspace_url" {
  description = "Target Databricks workspace URL (from foundation-root output workspace_url)."
  type        = string
}

variable "workspace_id" {
  description = "Numeric Databricks workspace ID (from foundation-root output workspace_id)."
  type        = string
}

variable "admins_group_name" {
  description = "Existing account-level Entra group name that owns catalogs and manages workspace resources."
  type        = string
}

variable "users_group_name" {
  description = "Existing account-level Entra group name granted standard user access."
  type        = string
}

variable "automation_principal" {
  description = "Application ID (UUID) of the principal applying this Layer 2 stack."
  type        = string
}

variable "default_catalog" {
  type    = string
  default = null
}

variable "restrict_workspace_admins" {
  type    = bool
  default = true
}

variable "disable_gov_tag_creation" {
  type    = bool
  default = true
}

variable "ip_access_list" {
  type    = list(string)
  default = []
}

variable "catalogs" {
  description = "Map of catalog_name => { access_connector_id, root_url } from foundation-root output catalog_storage."
  type = map(object({
    access_connector_id = string
    root_url            = string
  }))
}

variable "sql_warehouse" {
  type    = any
  default = null
}

variable "lakebase" {
  type    = any
  default = null
}

variable "gateway" {
  type    = any
  default = null
}

variable "schemas" {
  type    = any
  default = {}
}

variable "volumes" {
  type    = any
  default = {}
}

variable "billing_usage_readers" {
  type    = list(string)
  default = []
}

variable "sharing_recipients" {
  type    = any
  default = {}
}

variable "shares" {
  type    = any
  default = {}
}
