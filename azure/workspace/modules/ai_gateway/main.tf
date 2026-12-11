# =============================================================================
# Unity AI Gateway on Databricks-hosted models.
#
# Model services are the governed call surface: each routes to a
# Databricks-hosted pay-per-token model (system.ai.*) or to a caller-managed
# model-provider service, and carries a per-user hourly token budget.
# Callers need EXECUTE on the service plus USE on its catalog and schema.
#
# Services execute with their OWNER's rights, and the owner is the principal
# applying this module: it must keep EXECUTE on system.ai (the default
# account-users grant gives it that) and standing on both schemas (see
# var.applying_principal).
#
#   schemas.tf    gateway + telemetry schemas, authoritative grants (optional)
#   services.tf   hosted services, extra services, aliases, their grants
#   relay.tf      optional Anthropic API-compatible relay (no credential)
#   azure_openai.tf  optional Azure OpenAI provider: credential, provider
#                 service, one service per deployment (no stored key)
#   models.tf     built-in hosted-model catalog and alias set
# =============================================================================

locals {
  gateway_schema_id   = var.create_schemas ? databricks_schema.gateway[0].id : "${var.catalog}.${var.gateway_schema_name}"
  telemetry_schema_id = var.create_schemas ? databricks_schema.telemetry[0].id : "${var.catalog}.${var.telemetry_schema_name}"

  gateway_parent   = "schemas/${local.gateway_schema_id}"
  telemetry_parent = "schemas/${local.telemetry_schema_id}"

  managed_by = "Managed by OpenTofu (${var.managed_by})."

  # Catalog: built-in unless replaced, then overrides, then exclusions, then
  # the two account-console-gated flags.
  # (The built-in entries are normalised to the variable's shape first.)
  builtin_catalog = {
    for k, v in local.builtin_hosted_models : k => {
      tier      = v.tier
      adi       = try(v.adi, false)
      cross_geo = try(v.cross_geo, false)
      uc_model  = try(v.uc_model, null)
    }
  }

  catalog_models = merge(var.hosted_models != null ? var.hosted_models : local.builtin_catalog, var.hosted_model_overrides)

  hosted_models = {
    for k, v in local.catalog_models : k => v
    if !contains(var.exclude_hosted_models, k)
    && (var.enable_adi_models || !v.adi)
    && (var.enable_cross_geo_models || !v.cross_geo)
  }

  # One service per enabled hosted model at its tier's budget; an explicit
  # var.model_services entry with the same key replaces it. Azure OpenAI
  # deployments (azure_openai.tf) sit between the two.
  generated_services = {
    for k, v in local.hosted_models : k => {
      hosted_model         = "system.ai.${v.uc_model != null ? v.uc_model : "databricks-${k}"}"
      external             = null
      tokens_per_user_hour = var.rate_limit_tokens_per_hour[v.tier]
    }
  }

  model_services = merge(local.generated_services, local.azure_openai_services, var.model_services)

  # Every routable destination, by service key. Aliases may mix hosted and
  # external destinations.
  destinations = {
    for k, v in local.model_services : k => {
      destination_type      = v.hosted_model != null ? "DESTINATION_TYPE_PAY_PER_TOKEN_FOUNDATION_MODEL" : "DESTINATION_TYPE_EXTERNAL_FOUNDATION_MODEL"
      pay_per_token_config  = v.hosted_model != null ? { model = "models/${v.hosted_model}" } : null
      external_model_config = v.hosted_model != null ? null : try({ model_provider_service = v.external.provider_service, target = { model = v.external.model } }, null)
    }
  }

  # Aliases keep only members that resolve to a service; an alias left with
  # nothing is dropped. Budget defaults to the primary's.
  raw_alias_chains = merge(
    var.alias_chains != null ? var.alias_chains : {
      for k, v in local.builtin_alias_chains : k => { fallback = v.fallback, tokens_per_user_hour = null, extra_callers = [], metadata_readers = [] }
    },
    var.additional_alias_chains,
  )

  alias_members = {
    for alias, cfg in local.raw_alias_chains : alias => [for m in cfg.fallback : m if contains(keys(local.destinations), m)]
  }

  alias_services = {
    for alias, chain in local.alias_members : alias => {
      chain                = chain
      tokens_per_user_hour = local.raw_alias_chains[alias].tokens_per_user_hour != null ? local.raw_alias_chains[alias].tokens_per_user_hour : local.model_services[chain[0]].tokens_per_user_hour
      extra_callers        = distinct(local.raw_alias_chains[alias].extra_callers)
      metadata_readers     = distinct(local.raw_alias_chains[alias].metadata_readers)
    } if length(chain) > 0
  }

  # Principals that hold EXECUTE on at least one alias beyond caller_principals;
  # they also need USE_SCHEMA on the gateway schema to reach it. Read from the
  # raw definitions, not alias_services: that depends on the provider service,
  # which depends on the schema grants this feeds. An alias that ends up
  # dropped still leaves its callers with USE_SCHEMA, which is harmless.
  alias_extra_callers = distinct(flatten([for a in values(local.raw_alias_chains) : concat(a.extra_callers, a.metadata_readers)]))
}
