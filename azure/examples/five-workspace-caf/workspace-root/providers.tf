# Layer 2 authenticates exclusively to the target Databricks workspace
# (via a workspace ADMIN + metastore-admin governance automation principal).
# Zero AzureRM provider or Azure subscription RBAC is required.
provider "databricks" {
  host = var.workspace_url
}
