terraform {
  required_version = ">= 1.10"

  # Minimums only — the consuming root pins exact versions. No backend block:
  # this is a module; the root that calls it owns state.
  required_providers {
    # Every object in this layer is workspace-level: the caller passes a
    # provider pointed at the foundation's workspace_url, authenticated as a
    # principal in foundation's workspace_admin_principal_ids.
    databricks = {
      source  = "databricks/databricks"
      version = ">= 1.134.0"
    }
  }
}
