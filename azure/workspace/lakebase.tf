# =============================================================================
# Optional Lakebase project (single-compute scale-to-zero PostgreSQL).
#
# OpenTofu owns only the long-lived pieces: the project and its production
# branch + primary read-write endpoint. Roles, databases, dev branches and
# synced tables belong to the application repo's bundle.
#
# Every project is created with a `production` branch and a `primary`
# endpoint that the API won't let OpenTofu create or delete, so the branch
# and endpoint resources adopt them (replace_existing) and removing them from
# config only drops them from state. The endpoint's size and suspend window
# are set twice on purpose: initial_endpoint_spec applies at creation (the
# default would be 8-16 CU with a 24h suspend), the endpoint resource keeps
# them afterwards.
#
# Encryption: the workspace's managed-services CMK covers every project
# created after the key was bound, which foundation does at workspace
# creation.
#
# The Lakebase Terraform resources are Beta and don't detect drift: change
# them here, never in the UI.
# =============================================================================

locals {
  lakebase_endpoint_spec = var.lakebase == null ? null : {
    autoscaling_limit_min_cu = var.lakebase.min_cu
    autoscaling_limit_max_cu = var.lakebase.max_cu
    suspend_timeout_duration = var.lakebase.suspend_timeout
  }
}

resource "databricks_postgres_project" "this" {
  count = var.lakebase == null ? 0 : 1

  project_id = var.lakebase.project_id

  spec = {
    display_name              = var.lakebase.display_name
    pg_version                = var.lakebase.pg_version
    default_endpoint_settings = local.lakebase_endpoint_spec
    custom_tags               = [for k, v in var.tags : { key = k, value = v }]
  }

  initial_endpoint_spec = local.lakebase_endpoint_spec

  initial_branch_spec = {
    is_protected = true
  }
}

resource "databricks_postgres_branch" "production" {
  count = var.lakebase == null ? 0 : 1

  branch_id = "production"
  parent    = databricks_postgres_project.this[0].name

  spec = {
    no_expiry    = true
    is_protected = true
  }

  replace_existing = true
}

resource "databricks_postgres_endpoint" "primary" {
  count = var.lakebase == null ? 0 : 1

  endpoint_id = "primary"
  parent      = databricks_postgres_branch.production[0].name

  spec = merge(local.lakebase_endpoint_spec, {
    endpoint_type = "ENDPOINT_TYPE_READ_WRITE"
    # One compute, no readable secondaries: HA needs no_suspension, which
    # would defeat scale-to-zero.
    group = { min = 1, max = 1 }
  })

  replace_existing = true
}

resource "databricks_permissions" "lakebase" {
  count = var.lakebase == null ? 0 : 1

  database_project_name = databricks_postgres_project.this[0].project_id

  access_control {
    group_name       = local.admins_group
    permission_level = "CAN_MANAGE"
  }

  access_control {
    group_name       = local.users_group
    permission_level = "CAN_USE"
  }

  # Deploy principals of the apps that use this Lakebase project create
  # their roles and databases through their bundles.
  dynamic "access_control" {
    for_each = toset(var.lakebase_manager_application_ids)
    content {
      service_principal_name = access_control.value
      permission_level       = "CAN_MANAGE"
    }
  }
}
