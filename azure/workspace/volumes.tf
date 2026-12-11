# =============================================================================
# Managed volumes (var.volumes).
#
# Per volume: a schema on the named catalog (shared by volumes naming the same
# catalog and schema), then the volume. Both are owned by the admins group and
# carry authoritative grants: admins and the applying principal keep
# ALL_PRIVILEGES, and each reader principal gets the minimum for READ_VOLUME
# (USE_SCHEMA here, USE_CATALOG in catalogs.tf, which owns the catalog's
# grants). Manager principals (an app repo's deploy principal) get the same
# USE_* grants plus MANAGE on the volume. Users of the workspace reach the
# volumes through the catalog's
# user_privileges, which the schema and volume inherit.
# =============================================================================

locals {
  volume_schemas = {
    for key in distinct([for v in values(var.volumes) : "${v.catalog}.${v.schema}"]) : key => {
      catalog = split(".", key)[0]
      name    = split(".", key)[1]
      volumes = sort([for n, v in var.volumes : n if "${v.catalog}.${v.schema}" == key])
      principals = toset(flatten([
        for v in values(var.volumes) : concat(v.reader_application_ids, v.manager_application_ids)
        if "${v.catalog}.${v.schema}" == key
      ]))
    }
  }

  catalog_volume_readers = {
    for c in keys(var.catalogs) : c => toset(flatten([
      for v in values(var.volumes) : v.reader_application_ids if v.catalog == c
    ]))
  }

  catalog_volume_managers = {
    for c in keys(var.catalogs) : c => toset(flatten([
      for v in values(var.volumes) : v.manager_application_ids if v.catalog == c
    ]))
  }

  # Run-as job principals (the ingestion job) need USE_CATALOG on the catalog
  # whose schemas they work in; the schema's own grants are made by the deploy that creates it.
  # Skipped for a principal another block already grants on the catalog (one principal, one block).
  catalog_run_as_jobs = {
    for c in keys(var.catalogs) : c => (
      c == var.run_as_job_catalog
      ? setsubtract(
        toset(var.run_as_job_principal_application_ids),
        setunion(local.catalog_volume_readers[c], local.catalog_volume_managers[c]),
      )
      : toset([])
    )
  }
}

resource "databricks_schema" "volumes" {
  for_each = local.volume_schemas

  catalog_name  = databricks_catalog.this[each.value.catalog].name
  name          = each.value.name
  owner         = local.admins_group
  comment       = "Managed volumes: ${join(", ", each.value.volumes)}. Managed by OpenTofu (azure/workspace)."
  force_destroy = false

  # The comment only lists the volumes. The applying principal owns neither the schema (the admins
  # group does) nor holds MANAGE on it (ALL_PRIVILEGES does not include it), so updating the
  # comment fails "User does not have MANAGE on Schema" the first time a volume is added. Its
  # grants below are created after the schema, so MANAGE cannot be granted first either. The
  # comment is set when the schema is created and left alone after.
  lifecycle {
    ignore_changes = [comment]
  }

  depends_on = [
    databricks_workspace_binding.catalog,
    databricks_grants.catalog,
  ]
}

resource "databricks_volume" "this" {
  for_each = var.volumes

  catalog_name = databricks_catalog.this[each.value.catalog].name
  schema_name  = databricks_schema.volumes["${each.value.catalog}.${each.value.schema}"].name
  name         = each.key
  volume_type  = "MANAGED"
  owner        = local.admins_group
  comment      = each.value.comment

  depends_on = [databricks_grants.volume_schema]
}

resource "databricks_grants" "volume_schema" {
  for_each = local.volume_schemas

  schema = databricks_schema.volumes[each.key].id

  grant {
    principal  = local.admins_group
    privileges = ["ALL_PRIVILEGES"]
  }

  grant {
    principal  = var.automation_principal
    privileges = ["ALL_PRIVILEGES"]
  }

  dynamic "grant" {
    for_each = each.value.principals
    content {
      principal  = grant.value
      privileges = ["USE_SCHEMA"]
    }
  }
}

resource "databricks_grants" "volume" {
  for_each = var.volumes

  volume = databricks_volume.this[each.key].id

  grant {
    principal  = local.admins_group
    privileges = ["ALL_PRIVILEGES"]
  }

  grant {
    principal  = var.automation_principal
    privileges = ["ALL_PRIVILEGES"]
  }

  dynamic "grant" {
    for_each = toset(each.value.reader_application_ids)
    content {
      principal  = grant.value
      privileges = ["READ_VOLUME"]
    }
  }

  # MANAGE lets a deploy principal bind the volume to its app: the Apps API
  # checks that the caller may grant READ_VOLUME to the app's principal.
  dynamic "grant" {
    for_each = toset(each.value.manager_application_ids)
    content {
      principal  = grant.value
      privileges = ["MANAGE"]
    }
  }
}
