# Layer 2 example for `confidential-prod`
# Populate workspace_url, workspace_id, and catalogs from foundation-root outputs.

workspace_url = "https://adb-0000000000000000.0.azuredatabricks.net"
workspace_id  = "0000000000000000"

admins_group_name    = "dbx-conf-prod-admins"
users_group_name     = "dbx-conf-prod-users"
automation_principal = "00000000-0000-0000-0000-000000000020"

default_catalog           = "confidential_prod_domain"
restrict_workspace_admins = true
disable_gov_tag_creation  = true

catalogs = {
  confidential_prod_domain = {
    access_connector_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-ent-conf-prod/providers/Microsoft.Databricks/accessConnectors/dbac-ent-conf-prod-confidential-prod-domain"
    root_url            = "abfss://confidential-prod-domain-root@stentconfproddomain.dfs.core.windows.net/"
  }
  confidential_prod_apps = {
    access_connector_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-ent-conf-prod/providers/Microsoft.Databricks/accessConnectors/dbac-ent-conf-prod-confidential-prod-apps"
    root_url            = "abfss://confidential-prod-apps-root@stentconfprodapps.dfs.core.windows.net/"
  }
}
