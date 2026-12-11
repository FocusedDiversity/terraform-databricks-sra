# -----------------------------------------------------------------------------
# Where the gateway lives, and who governs it
# -----------------------------------------------------------------------------

variable "catalog" {
  description = "Unity Catalog catalog that holds the gateway and telemetry schemas. It must exist, and the applying principal needs USE_CATALOG and CREATE_SCHEMA on it (when create_schemas) or USE_CATALOG (otherwise)."
  type        = string
}

variable "create_schemas" {
  description = "Create the gateway and telemetry schemas and their authoritative grants here. Set false when another root already owns them; that root must then grant the applying principal ALL_PRIVILEGES on both schemas (the telemetry one needs at least USE_SCHEMA + CREATE_TABLE, or every model service fails to create) inside its own authoritative databricks_grants. See README, \"Applying principal\"."
  type        = bool
  default     = true
  nullable    = false
}

variable "gateway_schema_name" {
  description = "Schema for model services and model-provider services. Callers address services as <catalog>.<gateway_schema_name>.<key>."
  type        = string
  default     = "gateway"
  nullable    = false
}

variable "telemetry_schema_name" {
  description = "Schema for inference tables (payloads: admins only)."
  type        = string
  default     = "telemetry"
  nullable    = false
}

variable "admins_group" {
  description = "Group (display name) that owns the schemas and holds ALL_PRIVILEGES on them, MANAGE + EXECUTE on every service, and (grant_system_ai_admins) USE_SCHEMA + EXECUTE + MANAGE on system.ai."
  type        = string
}

variable "caller_principals" {
  description = "Groups or principals that may call the gateway: EXECUTE on every model service and USE_SCHEMA on the gateway schema (when create_schemas). They also need USE_CATALOG on var.catalog, which the caller grants."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "telemetry_readers" {
  description = "Users or groups given standing read access to the inference tables: USE_SCHEMA + SELECT on the telemetry schema (when create_schemas), which covers tables created later. The payloads hold every caller's prompts and completions, so keep this to named people. They also need USE_CATALOG on var.catalog, which the caller grants."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "alias_payload_readers" {
  description = "Alias key => users, groups or service principals given SELECT on that alias's inference table (<catalog>.<telemetry_schema_name>.alias_<key with - as _>_payload) and on nothing else in the telemetry schema: the narrow alternative to telemetry_readers, whose schema-wide SELECT covers every caller's prompts. Each principal also gets USE_SCHEMA on the telemetry schema (inside its authoritative grants, when create_schemas), which shows table names only. They also need USE_CATALOG on var.catalog, which the caller grants. The table must exist when this applies (the alias service creates it with inference_tables), and the applier must own it or hold MANAGE. Recreating the alias service recreates the table and drops the grant until the next apply. An alias missing from the resolved alias set fails the plan."
  type        = map(set(string))
  default     = {}
  nullable    = false
}

variable "applying_principal" {
  description = "Application ID (service principal) or user name of the identity running tofu apply. The schemas are owned by admins_group, and an Entra-synced admins group usually can't have a service principal added to it, so without an explicit grant the applier loses the CREATE TABLE + USE SCHEMA that every model service needs on the telemetry schema. With create_schemas it gets ALL_PRIVILEGES on both schemas inside the authoritative grants. Null skips that grant (only safe if the applier is a member of admins_group)."
  type        = string
  default     = null
}

variable "usage_readers" {
  description = "Users or groups given standing read access to the gateway's usage records: USE_CATALOG on system plus USE_SCHEMA + SELECT on system.ai_gateway, non-authoritatively. The Unity Gateway UI (the Total tokens column, Govern > Usage Dashboard) reads those tables as the viewer, so without this only metastore admins see any usage. The rows are request metadata (who called which service, token counts), not payloads; telemetry_readers covers the payloads. system.ai_gateway holds every workspace on the metastore, not just this one."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "grant_system_ai_admins" {
  description = "Add (non-authoritatively) USE_SCHEMA + EXECUTE + MANAGE on system.ai for admins_group, so admins can govern the Databricks-provided services in the Unity Gateway UI. Workspace ADMIN carries no Unity Catalog privileges. Leaves the default account-users grant alone."
  type        = bool
  default     = true
  nullable    = false
}

variable "managed_by" {
  description = "Appended to every object comment as \"Managed by OpenTofu (<managed_by>).\" Name the calling root or module so people in the UI know where to change things."
  type        = string
  default     = "ai-gateway module"
  nullable    = false
}

# -----------------------------------------------------------------------------
# Models
# -----------------------------------------------------------------------------

variable "hosted_models" {
  description = <<-EOT
    Catalog of Databricks-hosted pay-per-token models, one model service per
    entry: key => { tier, adi, cross_geo, uc_model }. The service is
    <catalog>.<gateway_schema_name>.<key> and routes to the registered model
    system.ai.<uc_model>, where uc_model defaults to "databricks-<key>".
    tier is a key of rate_limit_tokens_per_hour.

    Null (the default) uses the module's built-in catalog (models.tf).
    Pass {} for none, or a full map to replace it. To adjust the built-in
    catalog instead, use hosted_model_overrides and exclude_hosted_models.
  EOT
  type = map(object({
    tier      = string
    adi       = optional(bool, false)
    cross_geo = optional(bool, false)
    uc_model  = optional(string)
  }))
  default = null
}

variable "hosted_model_overrides" {
  description = "Entries merged over the catalog (built-in or hosted_models): add a model, or change one's tier/flags/uc_model. Same shape as hosted_models."
  type = map(object({
    tier      = string
    adi       = optional(bool, false)
    cross_geo = optional(bool, false)
    uc_model  = optional(string)
  }))
  default  = {}
  nullable = false
}

variable "exclude_hosted_models" {
  description = "Catalog keys to skip, e.g. models the region's or workspace's system.ai doesn't carry. A service whose model is missing fails to create, so exclude rather than let apply fail."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "enable_adi_models" {
  description = "Create services for catalog entries flagged adi (models served through ADI Services: GPT, Gemini, GLM, Kimi, DeepSeek). Needs account-team eligibility and \"Integration with ADI Services\" on in each calling workspace under Settings → Advanced."
  type        = bool
  default     = false
  nullable    = false
}

variable "enable_cross_geo_models" {
  description = "Create services for catalog entries flagged cross_geo (global endpoints: Claude Fable, most Gemini; prompts may be processed outside the workspace's geography). Needs \"Enforce data processing within workspace Geography\" off on the calling workspace."
  type        = bool
  default     = false
  nullable    = false
}

variable "rate_limit_tokens_per_hour" {
  description = "Per-user (RATE_LIMIT_KEY_USER_DEFAULT) token budget per clock hour, by tier. Applies to every hosted service and, unless an alias sets its own, to each alias at its primary model's budget. 0 blocks a tier. Coding agents burn mostly cache-read/cache-creation tokens: size from system.ai_gateway.usage, not from request counts."
  type        = map(number)
  default = {
    frontier   = 8000000
    standard   = 20000000
    small      = 40000000
    embeddings = 80000000
  }
  nullable = false
}

variable "model_services" {
  description = <<-EOT
    Extra model services created as-is, key => exactly one of
      hosted_model = "system.ai.<registered model name>"
      external     = { provider_service = "<catalog>.<schema>.<id>", model = "<target>" }
    plus tokens_per_user_hour. A key that is also in the hosted catalog
    replaces the generated entry. external targets a model-provider service
    the caller manages. Azure OpenAI deployments don't need an entry here:
    see azure_openai.
  EOT
  type = map(object({
    hosted_model = optional(string)
    external = optional(object({
      provider_service = string
      model            = string
    }))
    tokens_per_user_hour = number
  }))
  default  = {}
  nullable = false
}

variable "alias_chains" {
  description = "Stable alias services with an ordered fallback list over service keys (hosted catalog or model_services). The first present entry takes 100% of traffic; the rest are fallbacks in order (max 5 in total). Entries that don't resolve to a service are dropped, and an alias left with nothing is skipped. tokens_per_user_hour defaults to the primary's budget. extra_callers are principals granted EXECUTE on this alias only (and USE_SCHEMA on the gateway schema when create_schemas), on top of caller_principals; they are merged into the alias's authoritative grants. metadata_readers are principals granted READ_METADATA on this alias only (they see its details, including its inference table name, without needing EXECUTE or SELECT on the table; a reader that is also a caller gets both privileges in its one grant; they get USE_SCHEMA on the gateway schema like extra_callers). Null uses the built-in set (models.tf); {} for none."
  type = map(object({
    fallback             = list(string)
    tokens_per_user_hour = optional(number)
    extra_callers        = optional(list(string), [])
    metadata_readers     = optional(list(string), [])
  }))
  default = null
}

variable "additional_alias_chains" {
  description = "Aliases merged on top of whatever alias_chains (or the built-in set) resolves to; a key present in both takes this definition. Same shape and semantics as alias_chains, including extra_callers. Use it to add aliases without restating the built-ins."
  type = map(object({
    fallback             = list(string)
    tokens_per_user_hour = optional(number)
    extra_callers        = optional(list(string), [])
    metadata_readers     = optional(list(string), [])
  }))
  default  = {}
  nullable = false
}

variable "inference_tables" {
  description = "Log request/response payloads for every service into <catalog>.<telemetry_schema_name>. Payloads hold whatever callers send. The table prefix is fixed at create time. Zerobus Ingest writes them over the storage account's public endpoint, not private endpoints: behind a storage firewall, put the catalog's storage in ./azure/foundation/modules/storage_perimeter first."
  type        = bool
  default     = false
  nullable    = false
}

# -----------------------------------------------------------------------------
# Anthropic API-compatible surface (no credential)
# -----------------------------------------------------------------------------

variable "anthropic_relay" {
  description = "Optional `anthropic` model-provider service with relayed = {} config, served at /ai-gateway/anthropic. It forwards Anthropic Messages API requests to this module's own services (targets: service or alias keys, e.g. [\"claude-opus\"]), so their rate limits apply and no API key exists. Callers get EXECUTE, admins MANAGE + EXECUTE. Null skips it."
  type = object({
    service_id = optional(string, "anthropic")
    targets    = list(string)
    comment    = optional(string)
  })
  default = null
}

# -----------------------------------------------------------------------------
# Azure OpenAI (no stored key)
# -----------------------------------------------------------------------------

variable "azure_openai" {
  description = <<-EOT
    Azure OpenAI provider, authenticated as an Azure managed identity.
      access_connector_id  Azure Databricks access connector whose identity has
                           Cognitive Services OpenAI User on the account. Its
                           resource ID.
      base_url             The account endpoint, https://<account>.openai.azure.com/.
      deployments          Deployment name => rate-limit tier (a key of
                           rate_limit_tokens_per_hour). Each becomes a service
                           azure-<name, dots as dashes> that targets the
                           deployment of that name.
      credential_name      Name of the UC service credential to create.
    The account should be in the workspace's region, and serverless compute
    must reach it (see README, "Azure OpenAI"). Null skips the provider.
  EOT
  type = object({
    access_connector_id = string
    base_url            = string
    deployments         = map(string)
    credential_name     = optional(string, "gateway-azure-openai")
  })
  default = null

  validation {
    condition     = var.azure_openai == null || alltrue([for t in values(var.azure_openai.deployments) : contains(keys(var.rate_limit_tokens_per_hour), t)])
    error_message = "Every azure_openai.deployments tier must be a key of rate_limit_tokens_per_hour."
  }
}
