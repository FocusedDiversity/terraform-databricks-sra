terraform {
  required_version = ">= 1.10"

  # Minimums only: the calling root pins exact versions. No backend block and
  # no remote state: this is a module; the root that calls it owns state and
  # supplies every deployment-specific value as a variable.
  required_providers {
    # >= 1.134.0: databricks_ai_gateway_* resources landed in 1.124.0, grants
    # on model_service / model_provider_service securables in 1.127.0 (fixed
    # in 1.133.0), and the Anthropic `relayed` provider config is what
    # 1.134.0 was verified against.
    databricks = {
      source  = "databricks/databricks"
      version = ">= 1.134.0"
    }
  }
}
