# =============================================================================
# Model gateway: Unity Gateway on this stack's metastore, through the
# reusable ./modules/ai_gateway module (schemas, hosted-model catalog, model
# services with per-user budgets, aliases, grants, optional Anthropic
# relay). This file adds only what belongs to this stack: which catalog and
# groups and the Azure OpenAI account to use.
#
# Unity Gateway services are metastore-wide securables. They live in
# <gateway catalog>.gateway, and their inference tables in
# <gateway catalog>.telemetry (admins only: payloads hold whatever callers
# send). Services execute with their owner's rights, and the owner is the
# principal applying this layer (var.automation_principal), so it must keep
# EXECUTE on system.ai; the module gives it ALL_PRIVILEGES on both schemas.
#
# Azure OpenAI (optional, gateway.azure_openai): the module registers
# foundation's gateway access connector as a UC service credential, so no API
# key exists, and creates a provider service and one azure-<deployment>
# service per deployment. Serverless reaches the account through foundation's
# NCC private endpoint rule (a Public Preview), and a service credential
# expects the service in the workspace's region: each region's gateway uses
# its own account.
#
# Inference tables are written by Zerobus Ingest, which reaches the gateway
# catalog's storage from serverless over the public endpoint, not the NCC's
# private endpoints. Turn them on only with the gateway catalog in
# foundation's serverless_storage_perimeter.
# =============================================================================

locals {
  gateway_enabled = var.gateway != null
}

module "ai_gateway" {
  source = "./modules/ai_gateway"
  count  = local.gateway_enabled ? 1 : 0

  catalog            = databricks_catalog.this[var.gateway.catalog].name
  admins_group       = local.admins_group
  caller_principals  = [local.users_group]
  telemetry_readers  = var.gateway.telemetry_readers
  usage_readers      = var.gateway.usage_readers
  applying_principal = var.automation_principal
  managed_by         = "azure/workspace"

  hosted_models              = var.gateway.hosted_models
  hosted_model_overrides     = var.gateway.hosted_model_overrides
  exclude_hosted_models      = var.gateway.exclude_hosted_models
  enable_adi_models          = var.gateway.enable_adi_models
  enable_cross_geo_models    = var.gateway.enable_cross_geo_models
  rate_limit_tokens_per_hour = var.gateway.rate_limit_tokens_per_hour
  model_services             = local.gateway_enabled ? var.gateway.model_services : {}
  alias_chains               = var.gateway.alias_chains
  additional_alias_chains    = {}
  alias_payload_readers      = {}
  inference_tables           = var.gateway.inference_tables
  anthropic_relay            = var.gateway.anthropic_relay
  azure_openai               = var.gateway.azure_openai

  # The applier needs its catalog-level grants before it can create the
  # schemas.
  depends_on = [databricks_grants.catalog]
}
