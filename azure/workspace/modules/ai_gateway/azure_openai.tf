# =============================================================================
# Azure OpenAI provider (var.azure_openai).
#
# A UC service credential on an Azure access connector's managed identity, a
# model-provider service that calls the account with it, and one model
# service per deployment at its tier's budget. No API key exists anywhere:
# Unity Gateway authenticates to the account as the connector.
#
# The account, its deployments, the connector, and the serverless network
# path to the account are Azure-side and belong to the caller (the stack's
# foundation layer builds them). The account should be in the workspace's
# region: a service credential expects the service there.
#
# Services are keyed azure-<deployment, dots as dashes> and appear in the
# built-in aliases (gpt, gpt-codex) ahead of the hosted models.
# =============================================================================

locals {
  azure_openai_enabled = var.azure_openai != null

  azure_openai_deployments = local.azure_openai_enabled ? var.azure_openai.deployments : {}

  azure_openai_services = {
    for d, tier in local.azure_openai_deployments : "azure-${replace(d, ".", "-")}" => {
      hosted_model = null
      external = {
        provider_service = one(databricks_ai_gateway_model_provider_service.azure_openai[*].name)
        model            = d
      }
      tokens_per_user_hour = var.rate_limit_tokens_per_hour[tier]
    }
  }
}

resource "databricks_credential" "azure_openai" {
  count = local.azure_openai_enabled ? 1 : 0

  name    = var.azure_openai.credential_name
  purpose = "SERVICE"
  comment = "Unity Gateway -> Azure OpenAI, as the access connector's managed identity. ${local.managed_by}"

  azure_managed_identity {
    access_connector_id = var.azure_openai.access_connector_id
  }
}

resource "databricks_ai_gateway_model_provider_service" "azure_openai" {
  count = local.azure_openai_enabled ? 1 : 0

  parent                    = local.gateway_parent
  model_provider_service_id = "azure-openai"
  comment                   = "Azure OpenAI via UC service credential (no stored secret). ${local.managed_by}"

  config = {
    provider_type = "EXTERNAL_MODEL_PROVIDER_TYPE_AZURE_OPENAI"
    azure_openai = {
      direct = {
        base_url           = var.azure_openai.base_url
        service_credential = { name = "credentials/${databricks_credential.azure_openai[0].name}" }
      }
    }
    # Explicit false: the provider returns false when this is unset, which
    # tofu reports as a perpetual diff and an "inconsistent result" on apply.
    allow_all_targets = false
    # Every deployment is a target, whether or not it gets a fixed service.
    # native_api_types is set explicitly: the provider fills it in when unset,
    # which tofu reports as a perpetual diff (same as the relay's targets).
    targets = [
      for d in sort(keys(local.azure_openai_deployments)) : {
        model            = d
        native_api_types = ["openai/v1/chat/completions", "openai/v1/responses"]
      }
    ]
  }

  depends_on = [databricks_grants.gateway_schema, databricks_grants.telemetry_schema]
}

resource "databricks_grants" "azure_openai" {
  count = local.azure_openai_enabled ? 1 : 0

  model_provider_service = databricks_ai_gateway_model_provider_service.azure_openai[0].name

  # Only admins call the provider service directly; users go through model
  # services, which carry the rate limits.
  grant {
    principal  = var.admins_group
    privileges = ["MANAGE", "EXECUTE"]
  }
}
