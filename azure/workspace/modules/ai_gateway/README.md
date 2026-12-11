# ai-gateway module

Unity AI Gateway on Databricks-hosted models, for one Unity Catalog
metastore. It creates:

- the gateway and telemetry schemas, with authoritative grants (optional)
- one governed model service per Databricks-hosted model, each with a
  per-user hourly token budget by tier
- stable alias services (`claude-opus`, `claude-sonnet`, ...) with ordered
  fallback chains
- EXECUTE grants for callers, MANAGE + EXECUTE for admins
- optionally, an Anthropic Messages API relay at `/ai-gateway/anthropic`

Hosted models are billed by Databricks and need **no provider API key**. The
module creates no provider service that holds a stored key. To route to your own
provider account, create that provider service in your root and pass
services on it through `model_services` with `external = {...}`.

The module has no backend, no remote state and no deployment-specific
values. It ships inside `azure/`, so it goes with the
stack when consuming the module from a separate repo.

## Usage

The stack's workspace layer (`../../gateway.tf`) calls it
through `var.gateway`, so a stack deployment only sets that variable:

```hcl
module "workspace" {
  source = "./azure/workspace"
  # ...
  gateway = {
    catalog                 = "ai"
    enable_adi_models       = false # true after the workspace activation step
    enable_cross_geo_models = false # true only if data may leave the geography
    exclude_hosted_models   = ["qwen35-122b-a10b"] # models your system.ai lacks
    rate_limit_tokens_per_hour = {
      frontier = 8000000, standard = 20000000, small = 40000000, embeddings = 80000000
    }
    anthropic_relay = { targets = ["claude-opus", "claude-sonnet", "claude-haiku"] }
  }
}
```

Standalone, against an existing catalog:

```hcl
module "ai_gateway" {
  source = "./azure/workspace/modules/ai_gateway"

  catalog            = "ai"
  admins_group       = "db-admins"
  caller_principals  = ["db-users"]
  applying_principal = var.tofu_sp_application_id
  managed_by         = "infra/ai-gateway"
}
```

Callers then use `ai.gateway.<alias or key>` as the model name, for example
`ai.gateway.claude-sonnet`.

## Inputs

| Name | Default | Meaning |
|---|---|---|
| `catalog` | required | Catalog holding the two schemas. Must exist. |
| `admins_group` | required | Owns the schemas; ALL_PRIVILEGES on them, MANAGE + EXECUTE on services. |
| `caller_principals` | `[]` | EXECUTE on every service, USE_SCHEMA on the gateway schema. They also need USE_CATALOG, which you grant. |
| `applying_principal` | `null` | The identity running `tofu apply`; ALL_PRIVILEGES on both schemas. See "Applying principal". |
| `create_schemas` | `true` | `false` if another root owns the schemas and their grants. |
| `telemetry_readers` | `[]` | USE_SCHEMA + SELECT on the telemetry schema (when `create_schemas`): standing read access to the payload tables, no admin group needed. They hold every caller's prompts, so name people. They also need USE_CATALOG, which you grant. |
| `alias_payload_readers` | `{}` | Alias key => principals given SELECT on that alias's inference table only (`alias_<key>_payload`), plus USE_SCHEMA on the telemetry schema (table names only; granted only when `create_schemas` is true): the narrow alternative to `telemetry_readers`. The table must already exist and the applier must own it or hold MANAGE. They also need USE_CATALOG, which you grant. |
| `gateway_schema_name`, `telemetry_schema_name` | `gateway`, `telemetry` | Schema names. |
| `grant_system_ai_admins` | `true` | Additive USE_SCHEMA + EXECUTE + MANAGE on `system.ai` for admins. |
| `usage_readers` | `[]` | Additive USE_CATALOG on `system` + USE_SCHEMA + SELECT on `system.ai_gateway`: the usage records the Unity Gateway UI (Total tokens, Usage Dashboard) and `system.ai_gateway.usage` queries read. Without it only metastore admins see usage. Metadata (caller, service, tokens) for every workspace on the metastore, not payloads. |
| `hosted_models` | `null` | `null` = built-in catalog (`models.tf`); `{}` = none; a map replaces it. |
| `hosted_model_overrides` | `{}` | Add or change catalog entries. |
| `exclude_hosted_models` | `[]` | Catalog keys to skip. |
| `enable_adi_models` | `false` | Include entries flagged `adi`. |
| `enable_cross_geo_models` | `false` | Include entries flagged `cross_geo`. |
| `rate_limit_tokens_per_hour` | 8M / 20M / 40M / 80M | Per-user budget per clock hour, by tier (frontier / standard / small / embeddings). |
| `model_services` | `{}` | Extra services: `hosted_model` or `external`, plus `tokens_per_user_hour`. |
| `alias_chains` | `null` | `null` = built-in aliases; `{}` = none. Each alias is `{ fallback, tokens_per_user_hour = null, extra_callers = [], metadata_readers = [] }`. |
| `additional_alias_chains` | `{}` | Aliases merged on top of `alias_chains` (or the built-ins), same shape; a key in both takes this definition. Add aliases without restating the built-ins. |
| `inference_tables` | `false` | Log payloads to the telemetry schema. |
| `azure_openai` | `null` | `{ access_connector_id, base_url, deployments = { <name> = <tier> }, credential_name }`: a UC service credential, an Azure OpenAI provider service and one `azure-<name>` service per deployment. See "Azure OpenAI". |
| `anthropic_relay` | `null` | `{ targets, service_id = "anthropic", comment }`. |
| `managed_by` | `ai-gateway module` | Suffix for object comments. |

`extra_callers` (per alias, and only that alias) are principals that get EXECUTE on that alias
in addition to `caller_principals`, plus USE_SCHEMA on the gateway schema when `create_schemas`.
They are merged into the service's authoritative `databricks_grants`, so they survive the next
apply; a grant made on the same service anywhere else would not. They still need USE_CATALOG on
`catalog`, which the caller grants. Empty (the default) is the previous behavior. Typical use: an
app's service principal, which is not in any caller group.

`metadata_readers` (per alias, and only that alias) are principals that get READ_METADATA on
that alias, so they can list it with its inference table name (the model-services API, view
FULL), plus USE_SCHEMA on the gateway schema when `create_schemas`. A reader that is also a
caller gets EXECUTE and READ_METADATA in its one grant block; the admins group is never
duplicated. Empty (the default) grants nothing extra.

Catalog entry shape: `{ tier, adi = false, cross_geo = false, uc_model = null }`.

## Outputs

`gateway_schema`, `telemetry_schema`, `azure_openai_provider_service` (name or null), `gateway_parent` (for provider
services you add next to the module's; it resolves after the schema grants),
`model_services` and `alias_services` (key => full name), `alias_chains`
(resolved), `anthropic_relay` (name or null).

## Prerequisites (not managed here)

- **The catalog exists**, and the applying principal has USE_CATALOG and
  CREATE_SCHEMA on it.
- **The applying principal can call `system.ai`.** Services run with their
  owner's rights, and the owner is whoever applied. The default account-users
  grant on `system.ai` covers this. If you ever make `system.ai` grants
  authoritative, keep this principal in them, or every service stops working.
- **ADI models** (GPT, Gemini, GLM, Kimi, DeepSeek): account-team
  eligibility, then "Integration with ADI Services" on in each calling workspace under Settings → Advanced.
  Then set `enable_adi_models = true`. The services can exist before the
  models are served: until then calls return 404 `ENDPOINT_NOT_FOUND`, and
  serving can start on one workspace before another. `gpt-5-5-pro` and
  `gpt-5-3-codex` answer only on the Responses API; chat completions returns
  400.
- **Cross-geo models** (Claude Fable, most Gemini): "Enforce data processing
  within workspace Geography" off on each calling workspace. Prompts may be
  processed outside the geography, and Fable keeps them for 30 days. Then set
  `enable_cross_geo_models = true`.
- **Inference tables**: Zerobus Ingest writes them from serverless over the
  storage account's public endpoint, not through private endpoints. Behind a
  storage firewall, admit the regional `AzureDatabricksServerless.<Region>`
  service tag with a network security perimeter in transition mode:
  [`azure/foundation/modules/storage_perimeter/`](#azure-storage-perimeter-submodule) below.
  Rows can take up to an hour to appear.

## Azure OpenAI

`azure_openai` adds a dedicated Azure OpenAI account as a provider, with no
stored key. The module creates the UC service credential (on the access
connector you pass), the provider service, its grants (admins only), and one
model service per deployment, `azure-<deployment>` with dots as dashes
(`gpt-5.6-sol` becomes `azure-gpt-5-6-sol`), at its tier's budget. The
built-in `gpt` and `gpt-codex` aliases put those services ahead of the hosted
models, so the fallback is automatic when a deployment is missing or fails.

The Azure side is the caller's. The stack's foundation layer
(`azure_openai`) builds the account, deployments, access connector role
assignment and the NCC private endpoint. Common validation pitfalls:

- **Same region.** A service credential expects the service in the
  workspace's region. Run one account per region and give each gateway its
  own; the deployment names should match across regions so aliases behave
  the same.
- **Serverless reach.** Serverless-to-private-Azure-OpenAI is a Public
  Preview. The account's host also needs to be in the workspace network
  policy's allowed egress FQDNs when egress is restricted.
- **Deployment names are the contract.** The service targets the deployment
  by name, so deployment name == the `deployments` key.

## Azure storage perimeter (submodule)

`azure/foundation/modules/storage_perimeter/` lets inference tables land in catalog storage
that sits behind a firewall. It creates a network security perimeter in
transition mode, with an inbound rule for the regional
`AzureDatabricksServerless.<Region>` service tag, and associates the storage
accounts you give it. The accounts' firewalls, private endpoints and
resource-instance rules are untouched. Its `main.tf` header explains what
the rule admits.

It is separate from this module because it is Azure-only (`azurerm`) and
needs Azure rights on the storage, while this module is Databricks-only. Call
it from wherever the storage accounts live, and apply it before setting
`inference_tables = true`:

```hcl
module "gateway_storage_perimeter" {
  source = "../../foundation/modules/storage_perimeter"

  name                = "nsp-acme-dev"
  resource_group_name = "rg-acme-dev"
  location            = "centralus"
  service_tag         = "AzureDatabricksServerless.CentralUS"
  storage_account_ids = { "catalog-ai" = azurerm_storage_account.ai.id }
}
```

The stack wires it up through foundation's `serverless_storage_perimeter`.

## Things that failed an apply before

1. **Applying principal.** Admin groups are often Entra-synced, and a service
   principal can't be added to them. Without its own grant, the applier gets
   "User does not have CREATE TABLE and USE SCHEMA on Schema
   '<catalog>.telemetry'" on every model service. Set `applying_principal`.
   The grant has to sit inside the module's authoritative `databricks_grants`.
   A separate `databricks_grant` on the same schema is removed on the next
   apply. With `create_schemas = false`, the root that owns the schemas has to
   do the same thing in its own grants.
2. **Registered model names.** Routing uses the registered model name in
   `system.ai`, not the serving-endpoint name. `databricks-gte-large-en` is an
   endpoint, and its registered model is `gte_large_en_v1_5`. Set `uc_model`
   for any model not registered as `databricks-<key>`. Check the name before
   adding the entry, because a wrong name only fails at apply:
   `databricks registered-models list --catalog-name system --schema-name ai`.
3. **Regions differ.** Not every region's `system.ai` has every model. Put
   missing ones in `exclude_hosted_models`. A service whose model is missing
   fails to create.
4. **Aliases filter themselves.** A chain member that isn't a service after
   exclusions and flags is dropped. An alias with no members left isn't
   created.
5. **The first apply may need a retry.** Right after the schema is created,
   the gateway can reject services with "Destination model 'system.ai.…' does
   not exist". A plain re-apply a few minutes later succeeds.

## Recovering a failed create

If a model service fails after its inference table was created, the retry
fails with "inference table ... already exists and is not associated with
this service". Check in the Unity Gateway UI whether the service exists:

- **The service doesn't exist:** drop the orphaned, empty table
  (`DROP TABLE <catalog>.<telemetry>.<prefix>_payload`) and apply again. The
  prefix is the service key with `-` replaced by `_` (`alias_` in front for
  aliases).
- **The service exists live but not in state:** import it rather than
  recreate it:
  `tofu import 'module.<path>.databricks_ai_gateway_model_service.model["<key>"]' <id>`.
  The resource's `name` attribute has the form
  `model-services/<catalog>.<schema>.<key>`. Confirm the import ID format in
  the databricks provider docs for your version before running it.

A table prefix is fixed once created, which is why prefixes come from the
stable key.

## Discovery

`GET /ai-gateway/anthropic/v1/models` is curated by Databricks. It lists only
the raw `system.ai.*` models, not this module's services or aliases, and
tofu has no setting that changes it. Clients using the relay must name the
model explicitly, for example `ai.gateway.claude-opus`.

## Moving an existing gateway onto this module

Changing where a resource is declared changes its address. Add `moved {}`
blocks so `tofu plan` shows moves and no destroy/create, and check that plan
before applying. `../../gateway.tf` has the blocks for the stack's
own earlier layout.
