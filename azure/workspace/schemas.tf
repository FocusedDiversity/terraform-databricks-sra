# =============================================================================
# Schemas for tables an app's job writes (var.schemas).
#
# Per schema: the schema, owned by the admins group like the volume schemas in volumes.tf, and
# an authoritative grant block: admins and the applying principal keep ALL_PRIVILEGES, and each
# writer principal gets what a job needs to create and replace tables. Users of the workspace
# reach the tables through the catalog's user_privileges, which the schema inherits.
# =============================================================================

locals {
  schema_writers = {
    for k, v in var.schemas : k => toset(v.writer_application_ids)
  }

  catalog_schema_creators = {
    for c in keys(var.catalogs) : c => toset(lookup(var.schema_creator_application_ids, c, []))
  }

  # Catalog-level USE_CATALOG for writers (catalogs.tf), minus principals another block there
  # already grants (one principal, one grant block).
  catalog_schema_writers = {
    for c in keys(var.catalogs) : c => setsubtract(
      toset(flatten([for k, v in var.schemas : v.writer_application_ids if split(".", k)[0] == c])),
      setunion(
        local.catalog_volume_readers[c],
        local.catalog_volume_managers[c],
      ),
    )
  }
}

resource "databricks_schema" "schemas" {
  for_each = var.schemas

  catalog_name  = databricks_catalog.this[split(".", each.key)[0]].name
  name          = split(".", each.key)[1]
  owner         = local.admins_group
  comment       = "${each.value.comment} Managed by OpenTofu (azure/workspace)."
  force_destroy = false

  depends_on = [
    databricks_workspace_binding.catalog,
    databricks_grants.catalog,
  ]
}

resource "databricks_grants" "schemas" {
  for_each = var.schemas

  schema = databricks_schema.schemas[each.key].id

  grant {
    principal  = local.admins_group
    privileges = ["ALL_PRIVILEGES"]
  }

  grant {
    principal  = var.automation_principal
    privileges = ["ALL_PRIVILEGES"]
  }

  dynamic "grant" {
    for_each = local.schema_writers[each.key]
    content {
      principal  = grant.value
      privileges = ["USE_SCHEMA", "CREATE_TABLE", "SELECT", "MODIFY"]
    }
  }
}
