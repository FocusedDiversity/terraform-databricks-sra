# =============================================================================
# Unity Catalog catalogs on customer-owned storage.
#
# Per catalog (storage and access connector from foundation):
#   storage credential -> external location (catalog root) -> catalog
# All three are ISOLATED and bound only to this workspace, so another
# workspace attached to the same metastore later sees none of it unless it
# is bound explicitly.
#
# Ownership sits with the admins group rather than the automation principal
# that creates everything, so ownership survives a principal rotation. The
# automation principal keeps control as metastore admin (owner, or a member
# of the owning group).
#
# Grants are authoritative (databricks_grants): drift from the UI is undone
# on the next apply. The automation principal keeps ALL_PRIVILEGES
# explicitly: metastore ownership lets it manage grants, not create objects
# inside a catalog it no longer owns.
# =============================================================================

locals {
  # USE_CATALOG for the catalog's use_catalog_application_ids, minus principals another grant block
  # on the catalog already covers (one principal, one grant block).
  catalog_use_catalog_only = {
    for c, v in var.catalogs : c => setsubtract(
      toset(v.use_catalog_application_ids),
      setunion(
        local.catalog_volume_readers[c],
        local.catalog_volume_managers[c],
        local.catalog_schema_writers[c],
      ),
    )
  }
}

resource "databricks_storage_credential" "catalog" {
  for_each = var.catalogs

  name  = "${each.key}-cred"
  owner = local.admins_group
  azure_managed_identity {
    access_connector_id = each.value.access_connector_id
  }
  isolation_mode = "ISOLATION_MODE_ISOLATED"
  comment        = "Storage credential for catalog ${each.key}. Managed by OpenTofu (azure/workspace)."
}

resource "databricks_external_location" "catalog" {
  for_each = var.catalogs

  name            = "${each.key}-root"
  owner           = local.admins_group
  url             = each.value.root_url
  credential_name = databricks_storage_credential.catalog[each.key].name
  isolation_mode  = "ISOLATION_MODE_ISOLATED"
  comment         = "Storage root of catalog ${each.key}. Managed by OpenTofu (azure/workspace)."

  # The credential's owner is the admins group from the moment it exists, so
  # the automation principal can only use it once its own grant has landed.
  depends_on = [
    databricks_workspace_binding.storage_credential,
    databricks_grants.storage_credential,
  ]
}

resource "databricks_catalog" "this" {
  for_each = var.catalogs

  name           = each.key
  owner          = local.admins_group
  storage_root   = each.value.root_url
  isolation_mode = "ISOLATED"
  comment        = each.value.comment
  force_destroy  = false

  # Same ownership hand-off as above: the catalog's storage root lives in an
  # external location the automation principal holds rights on only through
  # databricks_grants.external_location.
  depends_on = [
    databricks_external_location.catalog,
    databricks_workspace_binding.external_location,
    databricks_grants.external_location,
  ]
}

resource "databricks_workspace_binding" "storage_credential" {
  for_each = var.catalogs

  workspace_id   = var.workspace_id
  securable_type = "storage_credential"
  securable_name = databricks_storage_credential.catalog[each.key].name
  binding_type   = "BINDING_TYPE_READ_WRITE"
}

resource "databricks_workspace_binding" "external_location" {
  for_each = var.catalogs

  workspace_id   = var.workspace_id
  securable_type = "external_location"
  securable_name = databricks_external_location.catalog[each.key].name
  binding_type   = "BINDING_TYPE_READ_WRITE"
}

resource "databricks_workspace_binding" "catalog" {
  for_each = var.catalogs

  workspace_id   = var.workspace_id
  securable_type = "catalog"
  securable_name = databricks_catalog.this[each.key].name
  binding_type   = "BINDING_TYPE_READ_WRITE"
}

resource "databricks_grants" "catalog" {
  for_each = var.catalogs

  catalog = databricks_catalog.this[each.key].name

  grant {
    principal  = local.admins_group
    privileges = ["ALL_PRIVILEGES"]
  }

  grant {
    principal  = var.automation_principal
    privileges = ["ALL_PRIVILEGES"]
  }

  dynamic "grant" {
    for_each = length(each.value.user_privileges) > 0 ? [1] : []
    content {
      principal  = local.users_group
      privileges = each.value.user_privileges
    }
  }

  # Readers of volumes.tf's volumes: authoritative grants would strip the
  # USE_CATALOG the platform adds for an app on deploy.
  dynamic "grant" {
    for_each = local.catalog_volume_readers[each.key]
    content {
      principal  = grant.value
      privileges = ["USE_CATALOG"]
    }
  }

  # Managers (an app repo's deploy principal) need MANAGE on the catalog, not
  # only the volume: binding a volume to an app makes the platform grant the
  # app's principal USE_CATALOG, and it refuses with 403 unless the deploying
  # principal can MANAGE the catalog.
  dynamic "grant" {
    for_each = local.catalog_volume_managers[each.key]
    content {
      principal  = grant.value
      privileges = concat(["USE_CATALOG", "MANAGE"], contains(local.catalog_schema_creators[each.key], grant.value) ? ["CREATE_SCHEMA"] : [])
    }
  }

  # Run-as job principals: USE_CATALOG so Unity Catalog shows them the catalog. What they may do
  # inside it is granted by the deploy that owns the schema; a grant on
  # the catalog made anywhere else is removed by this authoritative resource.
  dynamic "grant" {
    for_each = local.catalog_run_as_jobs[each.key]
    content {
      principal  = grant.value
      privileges = ["USE_CATALOG"]
    }
  }

  # Writers of schemas.tf's schemas need USE_CATALOG to see the schema at all. Skipped for
  # principals already granted above.
  dynamic "grant" {
    for_each = local.catalog_schema_writers[each.key]
    content {
      principal  = grant.value
      privileges = concat(["USE_CATALOG"], contains(local.catalog_schema_creators[each.key], grant.value) ? ["CREATE_SCHEMA"] : [])
    }
  }

  # Principals named in the catalog's use_catalog_application_ids (an app's own service principal).
  dynamic "grant" {
    for_each = local.catalog_use_catalog_only[each.key]
    content {
      principal  = grant.value
      privileges = ["USE_CATALOG"]
    }
  }

  lifecycle {
    precondition {
      condition = alltrue([
        for p in local.catalog_schema_creators[each.key] :
        contains(local.catalog_volume_managers[each.key], p) || contains(local.catalog_schema_writers[each.key], p)
      ])
      error_message = "schema_creator_application_ids for ${each.key} must each be a volume manager or a schema writer on that catalog (the grant is added to that principal's block)."
    }
  }

  depends_on = [databricks_workspace_binding.catalog]
}

# Admin-only: users reach storage through catalogs, never by path.
resource "databricks_grants" "external_location" {
  for_each = var.catalogs

  external_location = databricks_external_location.catalog[each.key].name

  grant {
    principal  = local.admins_group
    privileges = ["ALL_PRIVILEGES"]
  }

  grant {
    principal  = var.automation_principal
    privileges = ["ALL_PRIVILEGES"]
  }

  depends_on = [databricks_workspace_binding.external_location]
}

resource "databricks_grants" "storage_credential" {
  for_each = var.catalogs

  storage_credential = databricks_storage_credential.catalog[each.key].name

  grant {
    principal  = local.admins_group
    privileges = ["ALL_PRIVILEGES"]
  }

  grant {
    principal  = var.automation_principal
    privileges = ["ALL_PRIVILEGES"]
  }

  depends_on = [databricks_workspace_binding.storage_credential]
}
