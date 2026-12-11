variable "name" {
  description = "Network security perimeter name, e.g. nsp-<prefix>."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group for the perimeter."
  type        = string
}

variable "location" {
  description = "Azure region: the workspace's and the storage accounts' region."
  type        = string
}

variable "service_tag" {
  description = "Regional AzureDatabricksServerless tag for location, e.g. \"AzureDatabricksServerless.CentralUS\" (az network list-service-tags). The global tag would admit every region's serverless."
  type        = string

  validation {
    condition     = can(regex("^AzureDatabricksServerless\\.[A-Za-z0-9]+$", var.service_tag))
    error_message = "service_tag must be a regional tag, AzureDatabricksServerless.<Region>."
  }
}

variable "storage_account_ids" {
  description = "Map of label => storage account resource ID to associate (in transition mode). Labels name the associations; use the catalog name."
  type        = map(string)
}

variable "log_analytics_workspace_id" {
  description = "Log Analytics workspace for the perimeter's access logs. Null skips the diagnostic setting."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags for the perimeter."
  type        = map(string)
  default     = {}
}
