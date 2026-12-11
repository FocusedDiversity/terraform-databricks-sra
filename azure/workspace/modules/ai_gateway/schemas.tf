# =============================================================================
# Gateway and telemetry schemas (var.create_schemas).
#
# Owned by the admins group. The applying principal is granted ALL_PRIVILEGES
# on both INSIDE the authoritative grants: a separate databricks_grant on the
# same schema would be stripped by these on the next apply, and without the
# grant every model service fails with "User does not have CREATE TABLE and
# USE SCHEMA on Schema '<catalog>.telemetry'" (the admins group, usually
# Entra-synced, can't take a service principal as a member).
# =============================================================================

resource "databricks_schema" "gateway" {
  count = var.create_schemas ? 1 : 0

  catalog_name  = var.catalog
  name          = var.gateway_schema_name
  owner         = var.admins_group
  comment       = "Unity Gateway model services and model-provider services. ${local.managed_by}"
  force_destroy = false
}

resource "databricks_schema" "telemetry" {
  count = var.create_schemas ? 1 : 0

  catalog_name  = var.catalog
  name          = var.telemetry_schema_name
  owner         = var.admins_group
  comment       = "Unity Gateway inference tables. Holds prompt and completion payloads: admins only."
  force_destroy = false
}

resource "databricks_grants" "gateway_schema" {
  count = var.create_schemas ? 1 : 0

  schema = databricks_schema.gateway[0].id

  grant {
    principal  = var.admins_group
    privileges = ["ALL_PRIVILEGES"]
  }

  dynamic "grant" {
    for_each = var.applying_principal != null ? [var.applying_principal] : []
    content {
      principal  = grant.value
      privileges = ["ALL_PRIVILEGES"]
    }
  }

  dynamic "grant" {
    for_each = distinct(concat(var.caller_principals, local.alias_extra_callers))
    content {
      principal  = grant.value
      privileges = ["USE_SCHEMA"]
    }
  }
}

locals {
  # One grant block per principal, so principals already in telemetry_readers
  # (USE_SCHEMA + SELECT on everything) are left out of the USE_SCHEMA block.
  payload_reader_principals = setsubtract(
    toset(flatten([for p in values(var.alias_payload_readers) : tolist(p)])),
    toset(var.telemetry_readers),
  )

  payload_table_grants = merge([
    for alias, principals in var.alias_payload_readers : {
      for p in principals : "${alias}/${p}" => { alias = alias, principal = p }
    }
  ]...)
}

resource "databricks_grants" "telemetry_schema" {
  count = var.create_schemas ? 1 : 0

  schema = databricks_schema.telemetry[0].id

  grant {
    principal  = var.admins_group
    privileges = ["ALL_PRIVILEGES"]
  }

  dynamic "grant" {
    for_each = var.applying_principal != null ? [var.applying_principal] : []
    content {
      principal  = grant.value
      privileges = ["ALL_PRIVILEGES"]
    }
  }

  dynamic "grant" {
    for_each = toset(var.telemetry_readers)
    content {
      principal  = grant.value
      privileges = ["USE_SCHEMA", "SELECT"]
    }
  }

  # Readers of single tables (alias_payload_readers) need USE_SCHEMA only.
  dynamic "grant" {
    for_each = local.payload_reader_principals
    content {
      principal  = grant.value
      privileges = ["USE_SCHEMA"]
    }
  }
}

# SELECT on single inference tables, additive (databricks_grant): the tables
# are written by the gateway, not created here, so an authoritative grant on
# them would fight whatever it sets.
resource "databricks_grant" "alias_payload_readers" {
  for_each = local.payload_table_grants

  table      = "${var.catalog}.${var.telemetry_schema_name}.alias_${replace(each.value.alias, "-", "_")}_payload"
  principal  = each.value.principal
  privileges = ["SELECT"]

  depends_on = [databricks_ai_gateway_model_service.alias, databricks_grants.telemetry_schema]

  lifecycle {
    precondition {
      condition     = contains(keys(local.alias_services), each.value.alias)
      error_message = "alias_payload_readers names ${each.value.alias}, which is not in the resolved alias set."
    }
  }
}

# Databricks owns system.ai and grants every account user EXECUTE on it.
# Workspace ADMIN carries no Unity Catalog privileges, so without this the
# admins group can call the default models but can't govern them (rate
# limits, guardrails, disabling one) in the Unity Gateway UI. Additive
# (databricks_grant), so the default account-users grant stays.
resource "databricks_grant" "system_ai_admins" {
  count = var.grant_system_ai_admins ? 1 : 0

  schema     = "system.ai"
  principal  = var.admins_group
  privileges = ["USE_SCHEMA", "EXECUTE", "MANAGE"]
}

# The gateway writes a row per request to system.ai_gateway.usage, and the
# Unity Gateway UI (Total tokens column, Govern > Usage Dashboard) queries it
# as the person looking. System tables are readable only by metastore admins
# unless granted, so for everyone else the UI shows no usage at all even
# while the table fills. Additive per principal, like system_ai_admins: the
# system catalog carries grants from elsewhere that must survive. Both
# grants are needed; USE_CATALOG alone exposes nothing.
resource "databricks_grant" "system_catalog_usage_readers" {
  for_each = toset(var.usage_readers)

  catalog    = "system"
  principal  = each.value
  privileges = ["USE_CATALOG"]
}

resource "databricks_grant" "system_ai_gateway_usage_readers" {
  for_each = toset(var.usage_readers)

  schema     = "system.ai_gateway"
  principal  = each.value
  privileges = ["USE_SCHEMA", "SELECT"]

  depends_on = [databricks_grant.system_catalog_usage_readers]
}
