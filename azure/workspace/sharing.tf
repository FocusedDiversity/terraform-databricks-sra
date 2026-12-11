# =============================================================================
# Data gateway: Delta Sharing to external recipients.
#
# The metastore's sharing scope (INTERNAL (set INTERNAL_AND_EXTERNAL only if external TOKEN sharing is required)) and token lifetime
# are set in foundation. Here: shares (what is shared) and recipients (who
# receives it). Both default to empty; add them as datasets are published.
#
# ABAC-filtered tables (row filters, column masks) can't be shared directly:
# share a dynamic view over them instead.
#
# TOKEN recipients (open sharing, non-Databricks consumers) get an
# activation link, readable from this module's state (sharing_recipient_activation_urls
# output) and valid once. DATABRICKS recipients (another Unity Catalog
# metastore) need that metastore's sharing identifier instead.
# =============================================================================

resource "databricks_recipient" "this" {
  for_each = var.sharing_recipients

  name                               = each.key
  owner                              = local.admins_group
  authentication_type                = each.value.authentication_type
  data_recipient_global_metastore_id = each.value.global_metastore_id
  comment                            = each.value.comment

  dynamic "ip_access_list" {
    for_each = length(each.value.allowed_ip_addresses) > 0 ? [1] : []
    content {
      allowed_ip_addresses = each.value.allowed_ip_addresses
    }
  }

  lifecycle {
    precondition {
      condition     = each.value.authentication_type == "TOKEN" || each.value.global_metastore_id != null
      error_message = "Recipient ${each.key}: DATABRICKS recipients need global_metastore_id (the recipient metastore's sharing identifier)."
    }
  }
}

resource "databricks_share" "this" {
  for_each = var.shares

  name    = each.key
  owner   = local.admins_group
  comment = each.value.comment

  dynamic "object" {
    for_each = each.value.objects
    content {
      name             = object.value.name
      data_object_type = object.value.data_object_type
      comment          = object.value.comment
    }
  }

  depends_on = [databricks_grants.catalog]
}

resource "databricks_grants" "share" {
  for_each = { for k, s in var.shares : k => s if length(s.recipients) > 0 }

  share = databricks_share.this[each.key].name

  dynamic "grant" {
    for_each = toset(each.value.recipients)
    content {
      principal  = databricks_recipient.this[grant.value].name
      privileges = ["SELECT"]
    }
  }
}
