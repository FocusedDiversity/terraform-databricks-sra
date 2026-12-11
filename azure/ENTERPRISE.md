# Enterprise Azure Databricks Two-Layer Stack (`azure/foundation/` + `azure/workspace/`)

This guide covers the **two-layer serverless & governance modules** added alongside pristine upstream Azure SRA ([`azure/tf/`](tf/) and [`azure/README.md`](README.md)).

- **System Design Document:** [`docs/architecture.md`](docs/architecture.md)
- **Live Interactive 4-View Visual Explorer:** https://focuseddiversity.github.io/terraform-databricks-sra/
- **Runnable 5-Workspace CAF Roots:** [`examples/five-workspace-caf/`](examples/five-workspace-caf/README.md)

---

## Layer Boundaries & RBAC

Both [`foundation/`](foundation/) and [`workspace/`](workspace/) are **reusable child modules** (they declare `required_providers` without `provider` blocks) meant to be called from your own root module—or directly from the runnable examples in [`examples/five-workspace-caf/`](examples/five-workspace-caf/README.md):

| Layer | Module | Providers Required | What It Provisions |
| --- | --- | --- | --- |
| **Classic / Hub SRA** | [`tf/`](tf/) *(pristine upstream)* | `azurerm ~> 5.5`, `azuread`, `azapi`, `databricks` | Hub VNet, Azure Firewall + UDRs, VNet-injected classic workspaces, Simplified Private Link (`backend`, `dbfs`, `browser_authentication`), Private DNS zones, centralized classic SAT, Azure Gov. |
| **Layer 1 (Serverless & Account Foundation)** | [`foundation/`](foundation/) | `azurerm >= 4.71.0`, `azuread`, `azapi`, `time`, `databricks.account` | Serverless workspaces (`Microsoft.Databricks/workspaces@2026-01-01`, `computeMode = "Serverless"`), regional Unity Catalog metastore (`delta_sharing_scope = "INTERNAL"` by default), per-catalog ADLS Gen2 + Access Connectors, Key Vault `Premium` `RSA-HSM 4096` CMK with auto-rotation, Serverless NCC + `RESTRICTED_ACCESS` egress policy + context-based ingress, OIDC deploy & `run_as` principals, private Azure OpenAI (`kind = "OpenAI"` S0), and Azure NSP in Transition/Learning mode (`modules/storage_perimeter/`). |
| **Layer 2 (Workspace Governance & Workloads)** | [`workspace/`](workspace/) | `databricks` **only** (zero Azure RBAC) | Workspace hardening (`enableTokensConfig = "false"`, `enableVerboseAuditLogs = "true"`, `databricks_restrict_workspace_admins_setting`, optional IP allowlist), multi-catalog `ISOLATED` bindings & authoritative grants, governed schemas, managed volumes, Entra group entitlements, optional single-compute scale-to-zero Lakebase (`lakebase = null` by default), Serverless SQL Warehouses, Delta Sharing, billing monitoring, and Unity Catalog AI Gateway (`modules/ai_gateway/`). |

---

## Implemented vs. Target Architecture Controls

To keep expectations exact:
- **Implemented in `foundation/` + `workspace/`:** Serverless workspace creation, `RSA-HSM 4096` CMK + rotation, `RestrictWorkspaceAdmins`, PATs disabled, verbose audit logs, CSP/ESM/ACU toggles, per-catalog ADLS Gen2 + Access Connectors + `ISOLATED` bindings, Serverless NCC + `RESTRICTED_ACCESS` egress + context-based IP ingress, Azure NSP (Transition/Learning mode), OIDC deploy/`run_as` principals, single-compute scale-to-zero Lakebase, and Unity Catalog AI Gateway.
- **Requires classic `azure/tf/` or organization landing zone:** Hub VNet, Azure Firewall + UDRs, front-end/back-end/`browser_authentication` Private Link, Key Vault Private Endpoint, VDI / Zero Trust Private Access (Entra Private Access) broker, centralized cross-workspace SAT (classic compute), Unity Catalog ABAC row/column policies, ADLS immutability policies, and Lakebase Provisioned HA.

---

## Quick Start (Runnable Examples)

### 1. Register Azure Resource Providers (once per subscription)
`Microsoft.Databricks`, `Microsoft.Network`, `Microsoft.Storage`, `Microsoft.KeyVault`, and `Microsoft.CognitiveServices` (if using `azure_openai`).

### 2. Apply Layer 1 (`foundation-root/`) — one state per workspace
Use a separate OpenTofu workspace (or remote backend state key) for **each** of the five Databricks workspaces so applies never overwrite each other, and set `key_vault_allowed_ips` to include your CI runner/operator IP:
```shell
cd azure/examples/five-workspace-caf/foundation-root
tofu init
tofu workspace new admin
tofu validate
tofu plan -var-file=admin.example.tfvars
```
Apply `admin` first so it creates the regional Unity Catalog metastore, then repeat with `tofu workspace new <name>` for each workload workspace (`internal-nonprod`, `confidential-nonprod`, `internal-prod`, `confidential-prod`) passing `metastore_id`.

> **Metastore Admin isolation:** Grant `metastore_admin_member_ids` only to the **central governance automation principal** (or set `metastore_owner` to a dedicated governance group). Never add `internal-nonprod` or other workload CI principals to `<prefix>-metastore-admins`, because `ISOLATED` workspace bindings do not restrict metastore admins.

### 3. Apply Layer 2 (`workspace-root/`) — one state per workspace
Layer 2 must authenticate as a **workspace `ADMIN` + metastore-admin** governance principal (granted via `workspace_admin_principal_ids` in Layer 1; Layer 1's `deploy_principals` are workspace `USER` only for app bundle deploys). Ensure `admins_group_name` and `users_group_name` already exist as account-level Entra groups, populate `workspace_url`, `workspace_id`, and `catalogs` from `foundation-root` outputs, and use a dedicated OpenTofu workspace per target workspace:
```shell
cd azure/examples/five-workspace-caf/workspace-root
tofu init
tofu workspace new confidential-prod
tofu validate
tofu plan -var-file=confidential-prod.example.tfvars
```
