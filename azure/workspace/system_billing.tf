# =============================================================================
# Cost visibility: standing read on system.billing.
#
# Databricks bills this stack's serverless compute through the cloud
# subscription, so the dollar total is already visible in the cloud
# provider's own cost tooling. What that tooling cannot answer is which
# workload spent it: system.billing.usage carries a row per billable unit
# with the workspace, SKU, run-as principal and custom tags, and
# system.billing.list_prices carries the rate to multiply it by. Together
# they are what Databricks' own usage dashboards query.
#
# System tables are readable only by metastore admins until granted, so
# without this a workspace user opening a usage dashboard sees an empty
# result, not an error. Grants are additive (databricks_grant, per
# principal): the system catalog carries grants made elsewhere, and they
# must survive.
#
# Reading these rows does not expose any catalog data — usage is metering
# metadata. It does cover every workspace on the metastore, not just this
# one, the same caveat as the gateway's usage_readers.
# =============================================================================

locals {
  # USE_CATALOG on `system` is a prerequisite for any schema grant below it,
  # but gateway.usage_readers already grants it to its own principals
  # (modules/ai_gateway/schemas.tf). Two databricks_grant resources naming
  # the same principal on the same securable would overwrite each other on
  # every apply, so grant it only for the principals the gateway has not
  # already covered.
  billing_system_catalog_grantees = setsubtract(
    toset(var.billing_usage_readers),
    toset(local.gateway_enabled ? var.gateway.usage_readers : []),
  )
}

resource "databricks_grant" "system_catalog_billing_readers" {
  for_each = local.billing_system_catalog_grantees

  catalog    = "system"
  principal  = each.value
  privileges = ["USE_CATALOG"]
}

resource "databricks_grant" "system_billing_readers" {
  for_each = toset(var.billing_usage_readers)

  schema     = "system.billing"
  principal  = each.value
  privileges = ["USE_SCHEMA", "SELECT"]

  depends_on = [databricks_grant.system_catalog_billing_readers]
}
