terraform {
  required_version = ">= 1.10"

  # Minimums only — the consuming root pins exact versions. No backend block:
  # this is a module; the root that calls it owns state.
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.71.0"
    }
    azapi = {
      source  = "Azure/azapi"
      version = ">= 2.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = ">= 3.0"
    }
    time = {
      source  = "hashicorp/time"
      version = ">= 0.11"
    }
    # Every Databricks object in this layer is account-level; the caller
    # passes an account-scoped provider (host accounts.azuredatabricks.net).
    databricks = {
      source                = "databricks/databricks"
      version               = ">= 1.134.0"
      configuration_aliases = [databricks.account]
    }
  }
}
