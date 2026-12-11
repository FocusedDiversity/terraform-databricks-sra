# =============================================================================
# Unity Catalog metastore.
#
# One metastore per region per Databricks account. The first environment in a
# region creates it (metastore_id = null); later environments in the same
# region attach to it by passing metastore_id.
#
# It must exist before the workspace is created: a new workspace in a region
# that already has a metastore can be auto-assigned to it, and doing this
# first makes the assignment explicit rather than accidental.
#
# No metastore-level storage root: every catalog gets its own customer-owned
# storage account (see the catalog storage step), which keeps storage and
# encryption per catalog.
#
# Unity Gateway model-provider services and Delta Sharing configuration are
# scoped to the metastore, so everything attached to it shares them.
#
# Metastore admin is simply the owner. A single automation principal as
# owner means no person can reach metastore-admin-only settings in the UI
# (Unity Gateway tracing is one), so metastore_admin_member_ids instead makes
# a group the owner: the automation principal plus a PIM-gated admins group.
# The members are added before ownership moves, so the automation principal
# never loses admin mid-apply.
# =============================================================================

locals {
  create_metastore_admins = var.metastore_id == null && length(var.metastore_admin_member_ids) > 0
}

resource "databricks_group" "metastore_admins" {
  count    = local.create_metastore_admins ? 1 : 0
  provider = databricks.account

  display_name = "${var.name_prefix}-metastore-admins"
}

resource "databricks_group_member" "metastore_admins" {
  for_each = local.create_metastore_admins ? var.metastore_admin_member_ids : {}
  provider = databricks.account

  group_id  = databricks_group.metastore_admins[0].id
  member_id = each.value
}

resource "databricks_metastore" "this" {
  count    = var.metastore_id == null ? 1 : 0
  provider = databricks.account

  name   = coalesce(var.metastore_name, "metastore_${var.location}")
  region = var.location
  owner  = local.create_metastore_admins ? databricks_group.metastore_admins[0].display_name : var.metastore_owner

  delta_sharing_scope                               = var.delta_sharing_scope
  delta_sharing_recipient_token_lifetime_in_seconds = var.delta_sharing_recipient_token_lifetime_in_seconds
  delta_sharing_organization_name                   = var.delta_sharing_organization_name

  force_destroy = false

  depends_on = [databricks_group_member.metastore_admins]

  lifecycle {
    precondition {
      condition     = (var.metastore_owner != null) != (length(var.metastore_admin_member_ids) > 0)
      error_message = "Set exactly one of metastore_owner or metastore_admin_member_ids when creating a metastore (metastore_id = null)."
    }
  }
}

locals {
  metastore_id = var.metastore_id != null ? var.metastore_id : databricks_metastore.this[0].id
}
