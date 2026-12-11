variable "name_prefix" {
  description = "Prefix for every resource name in this deployment, e.g. \"acme-dev-cus\". Resource groups become rg-<prefix>."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,30}[a-z0-9]$", var.name_prefix))
    error_message = "name_prefix must be 3-32 chars of lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "location" {
  description = "Azure region for every resource in the stack. Also the Unity Catalog metastore region, and Lakebase projects can never leave it."
  type        = string
}

variable "environment" {
  description = "Environment name (dev, prod). Tagged on every resource."
  type        = string

  validation {
    condition     = contains(["dev", "nonprod", "prod", "management"], var.environment)
    error_message = "environment must be dev, nonprod, prod, or management."
  }
}

variable "tags" {
  description = "Extra tags merged onto every resource (cost attribution, ownership)."
  type        = map(string)
  default     = {}
}

variable "resource_group_reader_principal_ids" {
  description = "Entra object IDs (groups preferred) granted Reader on the stack's resource group, so they can see its resources in the Azure portal. Control-plane read only."
  type        = list(string)
  default     = []
}

variable "resource_group_operator_principal_ids" {
  description = "Entra object IDs (groups preferred) that plan and apply this stack's Azure side without subscription-wide rights: Contributor on the resource group, plus Role Based Access Control Administrator there limited to the roles the stack itself assigns. Key Vault data-plane access is separate (key_vault_administrator_principal_ids). These grants are applied by someone who already holds the rights, so the first apply after adding a principal needs a broader identity."
  type        = list(string)
  default     = []
}

variable "log_analytics_workspace_id" {
  description = "Resource ID of a Log Analytics workspace for diagnostic settings (Key Vault audit events, and the workspace). Null disables them; use null where an Azure Policy already deploys diagnostics to the same workspace, since Azure rejects two settings sending one category to one destination."
  type        = string
  default     = null
}

# -----------------------------------------------------------------------------
# Key Vault (customer-managed keys)
# -----------------------------------------------------------------------------

variable "key_vault_name" {
  description = "Key Vault name override. Defaults to kv-<name_prefix>. Must be globally unique, 3-24 chars. With purge protection on, a deleted vault's name stays reserved for the retention period."
  type        = string
  default     = null
}

variable "key_vault_administrator_principal_ids" {
  description = "Entra object IDs (groups preferred) granted Key Vault Crypto Officer: create, rotate and delete keys. The identity running OpenTofu must be covered, directly or through a group (with any PIM membership activated), or key creation fails with 403."
  type        = list(string)
}

variable "key_vault_network_default_action" {
  description = "Key Vault firewall default. \"Deny\" admits only trusted Azure services (which is how the Databricks control plane reaches the CMK) and key_vault_allowed_ips. \"Allow\" leaves the data plane open, with RBAC as the only gate."
  type        = string
  default     = "Deny"

  validation {
    condition     = contains(["Allow", "Deny"], var.key_vault_network_default_action)
    error_message = "key_vault_network_default_action must be Allow or Deny."
  }
}

variable "key_vault_allowed_ips" {
  description = "Public IPs or CIDRs allowed through the Key Vault firewall when the default action is Deny, e.g. operator or CI egress addresses. OpenTofu reads keys on every plan, so the machine running it must be listed."
  type        = list(string)
  default     = []
}

variable "key_vault_soft_delete_retention_days" {
  description = "Soft-delete retention for the vault and its keys (7-90)."
  type        = number
  default     = 90
}

variable "rbac_propagation_wait" {
  description = "Pause after granting Key Vault roles before creating keys. Entra role assignments can take minutes to take effect; too short and the first apply fails with 403 (re-running fixes it)."
  type        = string
  default     = "120s"
}

# -----------------------------------------------------------------------------
# Unity Catalog metastore
# -----------------------------------------------------------------------------

variable "metastore_id" {
  description = "ID of an existing metastore in this region to attach to instead of creating one. There is one metastore per region per account, so the second environment in a region (e.g. prod after dev) passes the first one's ID."
  type        = string
  default     = null
}

variable "metastore_name" {
  description = "Name for a newly created metastore. Defaults to metastore_<location>."
  type        = string
  default     = null
}

variable "metastore_owner" {
  description = "Owner of a newly created metastore: a service principal application ID (UUID) or a group name. Prefer an automation service principal, so no human holds metastore ownership. Set this or metastore_admin_member_ids (not both) when metastore_id is null."
  type        = string
  default     = null
}

variable "metastore_admin_member_ids" {
  description = "Account-level IDs (service principals or groups) to make metastore admins, keyed by a stable name. When set, the stack creates the account group <name_prefix>-metastore-admins with these members and makes it the metastore owner, in place of metastore_owner. Include the automation principal, or it loses metastore admin. Some features (e.g. Unity Gateway tracing) are configured only by a metastore admin in the UI, so add a PIM-gated admins group here rather than a person."
  type        = map(string)
  default     = {}
}

variable "delta_sharing_scope" {
  description = "INTERNAL (Databricks-to-Databricks within the account) or INTERNAL_AND_EXTERNAL (also recipients outside the account). Defaults to INTERNAL (metastore-only sharing); set INTERNAL_AND_EXTERNAL only when external Delta Sharing is required."
  type        = string
  default     = "INTERNAL"

  validation {
    condition     = contains(["INTERNAL", "INTERNAL_AND_EXTERNAL"], var.delta_sharing_scope)
    error_message = "delta_sharing_scope must be INTERNAL or INTERNAL_AND_EXTERNAL."
  }
}

variable "delta_sharing_recipient_token_lifetime_in_seconds" {
  description = "Lifetime of bearer tokens for open-sharing recipients. 0 means tokens never expire; avoid that for external recipients."
  type        = number
  default     = 7776000 # 90 days
}

variable "delta_sharing_organization_name" {
  description = "Organization name shown to Databricks-to-Databricks sharing recipients. Null leaves it unset."
  type        = string
  default     = null
}

# -----------------------------------------------------------------------------
# Workspace
# -----------------------------------------------------------------------------

variable "workspace_public_network_access" {
  description = "Whether the workspace accepts traffic on its public endpoint. Setting false on a serverless workspace needs front-end Private Link, which Microsoft doesn't yet document end to end for serverless — confirm with Databricks first. Narrower options: IP access lists and context-based ingress (workspace layer)."
  type        = bool
  default     = true
}

variable "compliance_security_profile_standards" {
  description = "Null leaves the compliance security profile off. A list (e.g. [\"NONE\"], [\"HIPAA\"]) turns it on with those standards. Effectively irreversible once enabled, and adds a per-DBU surcharge."
  type        = list(string)
  default     = null

  validation {
    condition     = var.compliance_security_profile_standards == null ? true : length(var.compliance_security_profile_standards) > 0
    error_message = "compliance_security_profile_standards must be null (off) or a non-empty list, e.g. [\"NONE\"] or [\"HIPAA\"]."
  }
}

variable "enhanced_security_monitoring_enabled" {
  description = "Enable Databricks Enhanced Security Monitoring (ESM) on the workspace (Databricks SRA baseline for regulated workloads)."
  type        = bool
  default     = false
}

variable "automatic_cluster_update_enabled" {
  description = "Enable Automatic Cluster Update (ACU) under enhancedSecurityCompliance (Databricks SRA baseline)."
  type        = bool
  default     = false
}

variable "key_vault_public_network_access_enabled" {
  description = "Whether the Key Vault accepts traffic on its public endpoint (subject to network_acls). Set false in Isolated-tier deployments once a Key Vault Private Endpoint and VNet-hosted CI runner are in place."
  type        = bool
  default     = true
}

variable "catalog_storage_public_network_access_enabled" {
  description = "Whether catalog ADLS Gen2 accounts accept traffic on their public endpoint (subject to network_rules / resource-instance rules). Set false in Isolated-tier deployments once Private Endpoints and NCC rules are active."
  type        = bool
  default     = true
}

variable "workspace_admin_principal_ids" {
  description = "Map of label => Databricks account-level principal ID (numeric) for service principals or groups to receive workspace ADMIN. Include the automation principal the workspace layer authenticates as."
  type        = map(string)
  default     = {}
}

variable "workspace_user_principal_ids" {
  description = "Map of label => Databricks account-level principal ID (numeric) for groups (or service principals) to receive workspace USER. Data access comes from the workspace layer's grants."
  type        = map(string)
  default     = {}
}

# -----------------------------------------------------------------------------
# Catalog storage (customer-owned ADLS, one account per catalog)
# -----------------------------------------------------------------------------

variable "catalogs" {
  description = "Catalogs that get their own customer-owned ADLS Gen2 account, access connector and root container. Keys are Unity Catalog catalog names (the workspace layer creates the catalogs on these). storage_account_name defaults to st<name_prefix without hyphens><catalog without underscores>, truncated to 24 chars; it must be globally unique."
  type = map(object({
    storage_replication_type = optional(string, "ZRS")
    storage_account_name     = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for k in keys(var.catalogs) : can(regex("^[a-z][a-z0-9_]{0,62}$", k))])
    error_message = "Catalog names must be lowercase letters, digits and underscores, starting with a letter."
  }
}

variable "catalog_storage_network_default_action" {
  description = "Catalog storage firewall default. \"Deny\" admits only the NCC private endpoints, the catalog's access connector (resource-instance rule), trusted Azure services and catalog_storage_allowed_ips."
  type        = string
  default     = "Deny"

  validation {
    condition     = contains(["Allow", "Deny"], var.catalog_storage_network_default_action)
    error_message = "catalog_storage_network_default_action must be Allow or Deny."
  }
}

variable "catalog_storage_allowed_ips" {
  description = "Public IPs or CIDRs allowed through the catalog storage firewall, e.g. for a one-off data upload. OpenTofu itself needs none: it only uses the management plane."
  type        = list(string)
  default     = []
}

variable "catalog_storage_private_endpoints" {
  description = <<-EOT
    Private endpoints from a VNet you own to catalog storage accounts, so
    hosts that resolve through that VNet's private DNS (VPN or Tailscale
    clients, VNet workloads) reach the account. Separate from the NCC's
    Databricks-managed endpoints, which register no DNS record. null (the
    default) creates none.

    catalogs: keys of var.catalogs to expose.
    subnet_id / location: the endpoint subnet and its region (the endpoint
      must live in the subnet's region; the storage account may be elsewhere).
    dns_zone_ids: privatelink zone ID per storage sub-resource, keyed by
      sub-resource (dfs, blob). One endpoint, billed, is created per
      catalog and sub-resource.
  EOT
  type = object({
    catalogs     = list(string)
    subnet_id    = string
    location     = string
    dns_zone_ids = map(string)
  })
  default = null

  validation {
    condition     = var.catalog_storage_private_endpoints == null ? true : alltrue([for c in var.catalog_storage_private_endpoints.catalogs : contains(keys(var.catalogs), c)])
    error_message = "catalog_storage_private_endpoints.catalogs must all be keys of var.catalogs."
  }

  validation {
    condition     = var.catalog_storage_private_endpoints == null ? true : length(var.catalog_storage_private_endpoints.dns_zone_ids) > 0
    error_message = "catalog_storage_private_endpoints.dns_zone_ids needs at least one of dfs, blob."
  }

  validation {
    condition     = var.catalog_storage_private_endpoints == null ? true : alltrue([for g in keys(var.catalog_storage_private_endpoints.dns_zone_ids) : contains(["dfs", "blob"], g)])
    error_message = "catalog_storage_private_endpoints.dns_zone_ids keys must be dfs or blob."
  }
}

variable "catalog_storage_soft_delete_days" {
  description = "Blob and container soft-delete retention on catalog storage (1-365)."
  type        = number
  default     = 30
}

# -----------------------------------------------------------------------------
# Serverless network controls (network.tf)
# -----------------------------------------------------------------------------

variable "catalog_storage_private_endpoint_groups" {
  description = "Storage sub-resources the NCC gets private endpoints to, per catalog account. dfs carries Delta/ADLS traffic; blob covers the Blob API paths (e.g. Delta Sharing, some connectors). Each is a billed private endpoint."
  type        = list(string)
  default     = ["dfs", "blob"]
}

variable "extra_ncc_private_endpoint_rules" {
  description = <<-EOT
    NCC private endpoint rules to Azure resources the stack does not own, keyed
    by a short name. resource_id is the target's ARM ID; group_id its
    sub-resource. Use for a service the workspace's serverless compute must
    reach privately and whose sub-resource Databricks supports (storage: blob,
    dfs). Not storage "web": a rule on it reaches ESTABLISHED, but serverless
    compute still resolves the static-website hostname to its public address.

    The rule starts Pending on the target; its owner approves the connection
    (this stack only approves connections on resources it creates). Add the
    service's host to egress_allowed_fqdns as well: private endpoint traffic is
    still filtered by the network policy.
  EOT
  type = map(object({
    resource_id = string
    group_id    = string
  }))
  default = {}
}

variable "approve_private_endpoint_connections" {
  description = "Approve the NCC's Pending private endpoint connections on the catalog storage accounts through ARM. Set false if another process (or a person) approves them."
  type        = bool
  default     = true
}

variable "serverless_storage_perimeter" {
  description = <<-EOT
    Admit Databricks serverless compute in this region to the listed catalogs'
    storage through an Azure network security perimeter in transition mode
    (storage_perimeter.tf, via ./modules/storage_perimeter).
    Needed where a Databricks service writes over the public endpoint
    instead of the NCC's private endpoints, e.g. Unity Gateway inference
    tables (Zerobus Ingest) in the gateway catalog. catalogs
    are keys of var.catalogs. service_tag is the regional
    AzureDatabricksServerless tag for var.location, e.g.
    "AzureDatabricksServerless.CentralUS" (az network list-service-tags).
    Null (default) creates no perimeter.
  EOT
  type = object({
    catalogs    = list(string)
    service_tag = string
  })
  default = null

  validation {
    condition     = var.serverless_storage_perimeter == null || alltrue([for c in try(var.serverless_storage_perimeter.catalogs, []) : contains(keys(var.catalogs), c)])
    error_message = "serverless_storage_perimeter.catalogs must be keys of var.catalogs."
  }
}

variable "egress_restricted" {
  description = "Deny serverless egress by default (RESTRICTED_ACCESS), allowing only egress_allowed_fqdns and Unity Catalog-registered storage. False leaves egress open (FULL_ACCESS)."
  type        = bool
  default     = true
}

variable "egress_enforcement_mode" {
  description = "ENFORCED blocks disallowed egress; DRY_RUN only logs it (system.access.outbound_network, access_type DRY_RUN_DENIAL), for trialling an allowlist. Databricks recommends DRY_RUN first where SQL or Model Serving already runs; restart serverless compute after switching."
  type        = string
  default     = "ENFORCED"

  validation {
    condition     = contains(["ENFORCED", "DRY_RUN"], var.egress_enforcement_mode)
    error_message = "egress_enforcement_mode must be ENFORCED or DRY_RUN."
  }
}

variable "egress_allowed_fqdns" {
  description = "Internet hosts serverless compute may reach under restricted egress (DNS names; max 100): package registries for app builds, and every model-provider and MCP-server host Unity Gateway calls, e.g. <account>.openai.azure.com. Replaces the default list, so keep the registries."
  type        = list(string)
  default = [
    "pypi.org",
    "files.pythonhosted.org",
    "registry.npmjs.org",
  ]
}

variable "ingress_allowed_ip_ranges" {
  description = "Context-based ingress: when non-empty, the workspace (UI, API, Apps, Lakebase) accepts requests only from these public CIDRs, for every identity. Empty leaves public ingress open, with identity as the gate."
  type        = list(string)
  default     = []
}

variable "ingress_dry_run" {
  description = "Log what ingress_allowed_ip_ranges would deny (system.access.inbound_network) instead of enforcing it. Run in dry-run first: a wrong range locks out users, service principals and OpenTofu alike."
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# Model gateway (gateway.tf)
# -----------------------------------------------------------------------------

variable "azure_openai" {
  description = <<-EOT
    Create the Azure OpenAI account Unity Gateway calls, in this stack's
    region and resource group: the account (Entra auth only, no public
    access), its deployments, an access connector with Cognitive Services
    OpenAI User on it, and an NCC private endpoint rule so serverless
    reaches it (a Public Preview; approved through the ARM API when
    approve_private_endpoint_connections is on). Its host is added to the
    network policy's allowed egress FQDNs.
      account_name  Globally unique; becomes <account_name>.openai.azure.com.
      deployments   Deployment name => model. Keep the name equal to the model
                    name (the gateway routes by it). capacity_tpm is in
                    thousands of tokens per minute and counts against the
                    per-model subscription quota in this region; GlobalStandard
                    bills per token, so it is a ceiling, not a cost. Check
                    quota first: az cognitiveservices usage list --location
                    <region>. Over quota fails at apply, not plan.
      serverless_private_endpoint  Set false to skip the NCC rule (the account
                    is then unreachable from serverless).
    Mutually exclusive with azure_openai_account_id. Null skips it.
  EOT
  type = object({
    account_name = string
    deployments = map(object({
      model        = string
      version      = string
      capacity_tpm = number
      sku          = optional(string, "GlobalStandard")
    }))
    serverless_private_endpoint = optional(bool, true)
  })
  default = null
}

variable "azure_openai_account_id" {
  description = "Resource ID of an existing Azure OpenAI (Cognitive Services) account for Unity Gateway to call instead of creating one (azure_openai). Creates an access connector with Cognitive Services OpenAI User on it. The caller wires reachability: an NCC rule on the account, and its host in egress_allowed_fqdns. A service credential expects the account in the workspace's region. Null skips it."
  type        = string
  default     = null

  validation {
    condition     = var.azure_openai_account_id == null || var.azure_openai == null
    error_message = "Set azure_openai (create the account) or azure_openai_account_id (use an existing one), not both."
  }
}

# -----------------------------------------------------------------------------
# Deploy principals (deploy_principals.tf)
# -----------------------------------------------------------------------------

variable "deploy_principals" {
  description = "Service principals for application-repo CI, each federated to one GitHub repository + environment (no stored secret). github_repository is the repository part of the Actions OIDC subject: <org>/<repo>, or <org>@<org-id>/<repo>@<repo-id> where immutable subjects are on (GitHub Enterprise Cloud with data residency). oidc_issuer is https://token.actions.githubusercontent.com on github.com, or https://token.actions.<subdomain>.ghe.com on GHE.com."
  type = map(object({
    github_repository  = string # "<org>/<repo>" or "<org>@<id>/<repo>@<id>"
    github_environment = string
    oidc_issuer        = optional(string, "https://token.actions.githubusercontent.com")
    # More Environments of the same repository the same principal may deploy from (each gets its own
    # federation policy, `github-<environment>`); for a repo whose previews deploy as its principal.
    extra_github_environments = optional(list(string), [])
  }))
  default = {}

  validation {
    condition     = alltrue([for p in values(var.deploy_principals) : can(regex("^[^/]+/[^/]+$", p.github_repository))])
    error_message = "github_repository must be <org>/<repo> (or <org>@<id>/<repo>@<id>)."
  }
}

# -----------------------------------------------------------------------------
# Run-as principals (run_as_principals.tf)
# -----------------------------------------------------------------------------

variable "run_as_principals" {
  description = <<-EOT
    Service principals that jobs and pipelines run as, by name. Unlike
    deploy_principals they have no federation policy and no secret: nothing can
    sign in as them. A bundle deployed by the principal named in deployer
    declares `run_as: service_principal_name: <application id>`, so the workload
    holds the run-as principal's data grants and the deployer holds none of them.
    deployer is a key of var.deploy_principals; it gets the Service Principal
    User role on this principal (account access control rule set), which is what
    lets it set run_as.
  EOT
  type = map(object({
    deployer = string
  }))
  default = {}

  validation {
    condition     = alltrue([for p in values(var.run_as_principals) : contains(keys(var.deploy_principals), p.deployer)])
    error_message = "run_as_principals.deployer must be a key of var.deploy_principals."
  }
}
