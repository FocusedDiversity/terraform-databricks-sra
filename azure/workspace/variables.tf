variable "workspace_id" {
  description = "Numeric workspace ID (foundation output workspace_id). Catalogs, external locations and storage credentials are bound to it."
  type        = string
}

variable "admins_group_name" {
  description = "Account group (display name) that owns every securable here and administers the workspace services, e.g. db-<env>-admins."
  type        = string
}

variable "users_group_name" {
  description = "Account group (display name) whose members work in the workspace: catalog privileges per var.catalogs, CAN_USE on the SQL warehouse, EXECUTE on gateway services."
  type        = string
}

variable "tags" {
  description = "Tags applied where Databricks supports them (SQL warehouse, Lakebase project)."
  type        = map(string)
  default     = {}
}

# -----------------------------------------------------------------------------
# Catalogs (catalogs.tf)
# -----------------------------------------------------------------------------

variable "catalogs" {
  description = "Catalogs to create on the foundation's catalog storage. root_url and access_connector_id come from foundation's catalog_storage output. user_privileges are granted to users_group on the catalog (admins get ALL_PRIVILEGES)."
  type = map(object({
    root_url            = string
    access_connector_id = string
    comment             = optional(string, "")
    user_privileges     = optional(list(string), ["USE_CATALOG"])
    # Service principals (application IDs) given USE_CATALOG alone, e.g. a Databricks App whose
    # service principal belongs to no group, so the users group's grant never reaches it.
    use_catalog_application_ids = optional(list(string), [])
  }))
}

# -----------------------------------------------------------------------------
# Workspace settings (workspace_conf.tf)
# -----------------------------------------------------------------------------

variable "default_catalog" {
  description = "Key of var.catalogs to set as the workspace's default catalog (databricks_default_namespace_setting), or null to leave the default alone. Needed when legacy Hive access is off: otherwise sessions start on hive_metastore and are rejected, which breaks databricks_sql_table. Applies to every user and job in the workspace."
  type        = string
  default     = null

  validation {
    condition     = var.default_catalog == null || contains(keys(var.catalogs), coalesce(var.default_catalog, ""))
    error_message = "default_catalog must be a key of var.catalogs."
  }
}

variable "ip_access_list" {
  description = "Workspace IP access list (ALLOW). Empty leaves IP access lists off. Evaluated together with the network policy's context-based ingress (logical AND), so prefer one engine — context-based ingress (foundation ingress_allowed_ip_ranges) is the recommended one. The machine running OpenTofu must be inside the list."
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# SQL warehouse (sql_warehouse.tf)
# -----------------------------------------------------------------------------

variable "sql_warehouse" {
  description = "Serverless SQL warehouse for the data gateway. Null skips it. Serverless warehouses start in seconds, so a short auto-stop keeps idle cost at zero."
  type = object({
    name             = optional(string, "data-gateway")
    cluster_size     = optional(string, "2X-Small")
    max_num_clusters = optional(number, 1)
    auto_stop_mins   = optional(number, 10)
    # Service principals (application IDs) given CAN_USE, e.g. an app that
    # queries through the warehouse. The workspace users group already has it.
    can_use_application_ids = optional(list(string), [])
  })
  default = {}
}

# -----------------------------------------------------------------------------
# Delta Sharing (sharing.tf)
# -----------------------------------------------------------------------------

variable "sharing_recipients" {
  description = "Delta Sharing recipients by name. authentication_type TOKEN is open sharing (activation link); DATABRICKS shares to another Unity Catalog metastore and needs its global_metastore_id (\"<cloud>:<region>:<uuid>\")."
  type = map(object({
    authentication_type  = optional(string, "TOKEN")
    global_metastore_id  = optional(string)
    allowed_ip_addresses = optional(list(string), [])
    comment              = optional(string, "")
  }))
  default = {}

  validation {
    condition     = alltrue([for r in values(var.sharing_recipients) : contains(["TOKEN", "DATABRICKS"], r.authentication_type)])
    error_message = "authentication_type must be TOKEN or DATABRICKS."
  }
}

variable "shares" {
  description = "Delta shares by name: objects are full names (catalog.schema.table|view, or catalog.schema for SCHEMA), recipients are keys of sharing_recipients granted SELECT."
  type = map(object({
    comment = optional(string, "")
    objects = optional(list(object({
      name             = string
      data_object_type = optional(string, "TABLE")
      comment          = optional(string)
    })), [])
    recipients = optional(list(string), [])
  }))
  default = {}
}

variable "automation_principal" {
  description = "Application ID of the principal applying this layer (the workspace provider's identity). It creates every securable, so authoritative grants keep ALL_PRIVILEGES for it on the catalogs and gateway schemas; without that, handing ownership to the admins group would lock it out of later changes."
  type        = string
}

variable "restrict_workspace_admins" {
  description = "Enforce databricks_restrict_workspace_admins_setting (RESTRICT_TOKENS_AND_JOB_RUN_AS) so workspace admins cannot reassign job run_as identities or mint tokens for service principals."
  type        = bool
  default     = true
}

variable "disable_gov_tag_creation" {
  description = "When restrict_workspace_admins is true, also prevent workspace admins from creating new governed tags (reserving tag taxonomy for central data stewards)."
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Lakebase (lakebase.tf)
# -----------------------------------------------------------------------------

variable "lakebase" {
  description = "Optional Lakebase project (single-compute scale-to-zero). Null skips it. Sizes are Lakebase CUs; min 0.5, and max - min must be <= 16. suspend_timeout (60s-604800s) is how long an idle endpoint stays up before scaling to zero."
  type = object({
    project_id      = optional(string, "app")
    display_name    = optional(string, "app")
    pg_version      = optional(number, 18)
    min_cu          = optional(number, 0.5)
    max_cu          = optional(number, 2)
    suspend_timeout = optional(string, "300s")
  })
  default = null
}

variable "deploy_principal_application_ids" {
  description = "Application IDs of the application repos' deploy service principals (foundation output deploy_principals). They get the workspace entitlements a bundle deploy needs."
  type        = list(string)
  default     = []
}

variable "run_as_job_principal_application_ids" {
  description = "Application IDs of run-as service principals whose jobs need only the workspace and nothing else (foundation output run_as_principals). They get the workspace-access entitlement; serverless compute and the gateway's REST API need no SQL entitlement."
  type        = list(string)
  default     = []
}

variable "run_as_job_catalog" {
  description = "The catalog the run_as_job_principal_application_ids work in: each gets USE_CATALOG on it, and nothing else on the catalog. Infra owns every grant on a catalog; a deploy's own job grants only inside the schemas it creates. Required when run_as_job_principal_application_ids is not empty."
  type        = string
  default     = null

  validation {
    condition     = var.run_as_job_catalog == null || contains(keys(var.catalogs), var.run_as_job_catalog)
    error_message = "run_as_job_catalog must be a key of var.catalogs."
  }

  validation {
    condition     = var.run_as_job_catalog != null || length(var.run_as_job_principal_application_ids) == 0
    error_message = "run_as_job_catalog is required when run_as_job_principal_application_ids is not empty."
  }
}

variable "lakebase_manager_application_ids" {
  description = "Application IDs of the deploy service principals of the apps that use the Lakebase project. They get CAN_MANAGE on it to create the app's roles and databases; other deploy principals get no access to it."
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# Volumes (volumes.tf)
# -----------------------------------------------------------------------------

variable "volumes" {
  description = <<-EOT
    Managed Unity Catalog volumes by name, each in a schema this layer creates
    on one of var.catalogs (catalog is a key there). Several volumes may share
    a schema. Admins own them; members of users_group reach them through the
    catalog's user_privileges, so grant READ_VOLUME/WRITE_VOLUME there, not
    here.

    reader_application_ids: service principals (an app's service_principal_client_id)
    that get USE_CATALOG, USE_SCHEMA and READ_VOLUME. A Databricks App's
    principal exists only after its first deploy, so leave this empty until
    then and add the ID in a second apply. Grants on these securables are
    authoritative, so an app's privileges that the platform adds on deploy
    are removed by the next apply unless the principal is listed here.

    manager_application_ids: the deploy service principals (foundation output
    deploy_principals) whose bundle binds the volume to an app as a
    uc_securable resource. They get USE_CATALOG and MANAGE on the catalog, USE_SCHEMA
    on the schema and MANAGE on the volume: without catalog MANAGE the deploy
    fails with 403 "the user does not have MANAGE permission on the catalog to
    grant it to the app's service principal". A deploy principal exists before
    any app does, so this can be set from the start.
  EOT
  type = map(object({
    catalog                 = string
    schema                  = string
    comment                 = optional(string, "")
    reader_application_ids  = optional(list(string), [])
    manager_application_ids = optional(list(string), [])
  }))
  default = {}

  validation {
    condition = alltrue([
      for v in values(var.volumes) :
      length(setintersection(toset(v.reader_application_ids), toset(v.manager_application_ids))) == 0
    ])
    error_message = "A principal may be a reader or a manager of a volume, not both: the grants are authoritative and would list it twice."
  }
}

# -----------------------------------------------------------------------------
# Schemas (schemas.tf)
# -----------------------------------------------------------------------------

variable "schema_creator_application_ids" {
  description = <<-EOT
    Service principals that create schemas in a catalog, by catalog name (a key of var.catalogs;
    a catalog not listed has none). They get CREATE_SCHEMA on the catalog, added to the grant they
    already hold there, so each must be a volume manager or a schema writer on that catalog. For a
    bundle that deploys its own schemas.
  EOT
  type        = map(list(string))
  default     = {}
}

variable "schemas" {
  description = <<-EOT
    Unity Catalog schemas that hold tables an app's job writes, by "catalog.schema"
    (catalog is a key of var.catalogs). Admins own them; members of users_group reach
    them through the catalog's user_privileges, so grant reads there, not here. A schema
    that already exists is brought under management with an import block in the caller.
    Do not list a schema that var.volumes or another module already creates.

    writer_application_ids: the service principals (foundation output deploy_principals)
    whose job creates and replaces tables in the schema. They get USE_CATALOG on the
    catalog (unless another block there already grants it), and USE_SCHEMA, CREATE_TABLE,
    SELECT and MODIFY on the schema. Grants on the schema are authoritative.
  EOT
  type = map(object({
    comment                = optional(string, "")
    writer_application_ids = optional(list(string), [])
  }))
  default = {}

  validation {
    condition = alltrue([
      for k in keys(var.schemas) :
      length(split(".", k)) == 2 && contains(keys(var.catalogs), split(".", k)[0])
    ])
    error_message = "Each schema key must be \"catalog.schema\", where catalog is a key of var.catalogs."
  }
}

# -----------------------------------------------------------------------------
# Model gateway (gateway.tf)
# -----------------------------------------------------------------------------

variable "gateway" {
  description = <<-EOT
    Unity Gateway, built by ./modules/ai_gateway (its README documents
    every field and the prerequisites). Null skips it. catalog is a key of
    var.catalogs that gets the gateway and telemetry schemas.

    hosted_models: null (default) uses the module's built-in catalog of
    Databricks-hosted models; {} for none; a map replaces it. Adjust the
    built-in one with hosted_model_overrides (add/change entries; uc_model
    when system.ai registers the model under a name other than
    "databricks-<key>") and exclude_hosted_models (models your region's
    system.ai lacks). adi/cross_geo entries are skipped unless
    enable_adi_models/enable_cross_geo_models is on; both need one-time
    account-console steps (see the module README).

    model_services: extra services created as-is, key => hosted_model
    ("system.ai.<registered model>") plus a per-user hourly token budget. A key also in the catalog replaces the generated entry.
    (Azure OpenAI deployments get their services from azure_openai.)

    alias_chains: null (default) uses the module's built-in aliases
    (claude-opus, claude-sonnet, ...); {} for none. Members that don't
    resolve to a service are dropped; tokens_per_user_hour defaults to the
    first member's budget.

    rate_limit_tokens_per_hour: per-user budget by tier; null takes the
    module default.

    telemetry_readers: users or groups with standing SELECT on the inference
    tables (ai.telemetry), so reading payloads needs no admin-group
    membership. The tables hold every caller's prompts.

    usage_readers: users or groups with standing SELECT on
    system.ai_gateway, which the Unity Gateway UI's usage views read as
    the viewer. Without it, anyone who is not a metastore admin sees no
    usage. Request metadata only, for every workspace on the metastore.

    anthropic_relay: optional Anthropic Messages API relay
    (/ai-gateway/anthropic) onto the listed service or alias keys. No key.

    azure_openai (optional): foundation's gateway_access_connector_id, the
    account's endpoint, and deployment name => rate-limit tier. Each
    deployment becomes an azure-<name> service, and the built-in gpt and
    gpt-codex aliases try those first (module README, "Azure OpenAI").
  EOT
  type = object({
    catalog           = string
    inference_tables  = optional(bool, false)
    telemetry_readers = optional(list(string), [])
    usage_readers     = optional(list(string), [])
    model_services = optional(map(object({
      hosted_model = optional(string)
      external = optional(object({
        provider_service = string
        model            = string
      }))
      tokens_per_user_hour = number
    })), {})
    hosted_models = optional(map(object({
      tier      = string
      adi       = optional(bool, false)
      cross_geo = optional(bool, false)
      uc_model  = optional(string)
    })))
    hosted_model_overrides = optional(map(object({
      tier      = string
      adi       = optional(bool, false)
      cross_geo = optional(bool, false)
      uc_model  = optional(string)
    })), {})
    exclude_hosted_models      = optional(list(string), [])
    enable_adi_models          = optional(bool, false)
    enable_cross_geo_models    = optional(bool, false)
    rate_limit_tokens_per_hour = optional(map(number))
    alias_chains = optional(map(object({
      fallback             = list(string)
      tokens_per_user_hour = optional(number)
    })))
    anthropic_relay = optional(object({
      service_id = optional(string, "anthropic")
      targets    = list(string)
      comment    = optional(string)
    }))
    azure_openai = optional(object({
      access_connector_id = string
      base_url            = string
      deployments         = map(string)
    }))
  })
  default = null
}


variable "billing_usage_readers" {
  description = "Users or groups given standing read on system.billing (USE_SCHEMA + SELECT, plus USE_CATALOG on system where gateway.usage_readers has not already granted it). Databricks' usage dashboards query those tables as the viewer, so without this only metastore admins see any spend. Metering metadata only — workspace, SKU, run-as principal, tags and list prices — and it covers every workspace on the metastore, not just this one. Empty (default) leaves system.billing admin-only."
  type        = list(string)
  default     = []
}
