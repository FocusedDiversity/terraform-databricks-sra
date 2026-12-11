# =============================================================================
# Data gateway: serverless SQL warehouse.
#
# The query surface for BI tools, ODBC/JDBC clients and any API wrapper app.
# Serverless only (this is a serverless workspace); Pro type so it can use
# serverless features such as query federation and Lakeflow Connect's
# query-based connectors. Auto-stop keeps it free when idle.
# =============================================================================

resource "databricks_sql_endpoint" "this" {
  count = var.sql_warehouse == null ? 0 : 1

  name                      = var.sql_warehouse.name
  cluster_size              = var.sql_warehouse.cluster_size
  min_num_clusters          = 1
  max_num_clusters          = var.sql_warehouse.max_num_clusters
  auto_stop_mins            = var.sql_warehouse.auto_stop_mins
  enable_serverless_compute = true
  warehouse_type            = "PRO"
  enable_photon             = true

  dynamic "tags" {
    for_each = length(var.tags) > 0 ? [1] : []
    content {
      dynamic "custom_tags" {
        for_each = var.tags
        content {
          key   = custom_tags.key
          value = custom_tags.value
        }
      }
    }
  }
}

resource "databricks_permissions" "sql_warehouse" {
  count = var.sql_warehouse == null ? 0 : 1

  sql_endpoint_id = databricks_sql_endpoint.this[0].id

  access_control {
    group_name       = local.admins_group
    permission_level = "CAN_MANAGE"
  }

  access_control {
    group_name       = local.users_group
    permission_level = "CAN_USE"
  }

  dynamic "access_control" {
    for_each = toset(var.sql_warehouse.can_use_application_ids)
    content {
      service_principal_name = access_control.value
      permission_level       = "CAN_USE"
    }
  }
}
