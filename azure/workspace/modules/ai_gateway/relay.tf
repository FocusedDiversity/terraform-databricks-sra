# =============================================================================
# Anthropic API-compatible relay (var.anthropic_relay).
#
# A model-provider service at /ai-gateway/anthropic with `relayed = {}`: it
# forwards Anthropic Messages API requests to this module's own services
# (e.g. <catalog>.gateway.claude-opus), so their per-user budgets apply and
# no API key is stored anywhere.
#
# Discovery (GET /ai-gateway/anthropic/v1/models) is curated by Databricks and
# lists only the raw system.ai.* models, not these targets. Nothing here can
# change that; clients must name the target explicitly.
# =============================================================================

locals {
  relay_enabled = var.anthropic_relay != null
  relay_targets = local.relay_enabled ? var.anthropic_relay.targets : []
}

resource "databricks_ai_gateway_model_provider_service" "anthropic_relay" {
  count = local.relay_enabled ? 1 : 0

  parent                    = local.gateway_parent
  model_provider_service_id = var.anthropic_relay.service_id
  comment                   = coalesce(var.anthropic_relay.comment, "Anthropic Messages API relay to ${join(", ", local.relay_targets)}. ${local.managed_by}")

  config = {
    provider_type = "EXTERNAL_MODEL_PROVIDER_TYPE_ANTHROPIC"
    anthropic = {
      relayed = {}
    }
    # Explicit false: the provider returns false when this is unset, which
    # tofu reports as a perpetual diff and an "inconsistent result" on apply.
    allow_all_targets = false
    targets = [
      for t in local.relay_targets : {
        model            = "${local.gateway_schema_id}.${t}"
        native_api_types = ["ANTHROPIC_MESSAGES"]
      }
    ]
  }

  lifecycle {
    precondition {
      condition     = alltrue([for t in local.relay_targets : contains(concat(keys(local.model_services), keys(local.alias_services)), t)])
      error_message = "anthropic_relay.targets must be keys of this module's model or alias services (after exclusions and flags)."
    }
  }

  depends_on = [databricks_ai_gateway_model_service.model, databricks_ai_gateway_model_service.alias]
}

resource "databricks_grants" "anthropic_relay" {
  count = local.relay_enabled ? 1 : 0

  model_provider_service = databricks_ai_gateway_model_provider_service.anthropic_relay[0].name

  grant {
    principal  = var.admins_group
    privileges = ["EXECUTE", "MANAGE"]
  }

  dynamic "grant" {
    for_each = var.caller_principals
    content {
      principal  = grant.value
      privileges = ["EXECUTE"]
    }
  }
}
