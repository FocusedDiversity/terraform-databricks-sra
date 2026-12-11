# =============================================================================
# Workspace default catalog (optional, var.default_catalog).
#
# A workspace with legacy Hive access off still starts every SQL session on
# hive_metastore unless a default catalog is set, and Databricks rejects the
# session (UC_HIVE_METASTORE_DISABLED_EXCEPTION) even for fully qualified
# statements. The provider's databricks_sql_table runs its CREATE through such
# a session, causing table creation to fail. Pointing the default
# at a Unity Catalog catalog takes Hive out of the path for everything that
# does not name a catalog. Applies workspace-wide.
# =============================================================================

resource "databricks_default_namespace_setting" "this" {
  count = var.default_catalog == null ? 0 : 1

  namespace {
    value = databricks_catalog.this[var.default_catalog].name
  }

  depends_on = [databricks_workspace_binding.catalog]
}
