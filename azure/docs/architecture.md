# Enterprise Azure Databricks Security Reference Architecture — System Design

This document describes the target enterprise system design paired with the OpenTofu/Terraform modules in this repository:

- **Pristine Classic / Hub SRA:** [`azure/tf/`](../tf/) ([upstream guide](../README.md))
- **Layer 1 Serverless & Account Foundation Module:** [`azure/foundation/`](../foundation/)
- **Layer 2 Workspace Governance & Workloads Module:** [`azure/workspace/`](../workspace/)
- **Runnable 5-Workspace CAF Roots:** [`azure/examples/five-workspace-caf/`](../examples/five-workspace-caf/README.md)
- **Live Interactive Visual Explorer (4 views, zoomable, full component inspector):** https://focuseddiversity.github.io/terraform-databricks-sra/ ([HTML source](figures/azure-databricks-sra-explorer.html))
- **Editable PowerPoint Deck (4 slides, native shapes & connectors):** [`azure/docs/figures/azure-databricks-sra-architecture.pptx`](figures/azure-databricks-sra-architecture.pptx)

> **Scope note:** This document describes the full **target reference architecture** (combining classic Hub/Private Link networking from `azure/tf/`, enterprise landing-zone controls such as Entra Private Access / ZTNA and ABAC, and the serverless/governance stack in `azure/foundation/` + `azure/workspace/`). See [`azure/ENTERPRISE.md`](../ENTERPRISE.md#implemented-vs-target-architecture-controls) for the exact breakdown of what is provisioned by HCL today versus what is supplied by your organization's Azure landing zone.

---

## 1. Platform Overview

![Recommended Azure and Databricks platform footprint](figures/databricks-recommended-architecture.svg)

The platform follows **Azure Cloud Adoption Framework (CAF) Landing Zones** and **Databricks Security Best Practices** with a serverless-first posture (reserving classic VNet-injected compute in `azure/tf/` for workloads that require it, such as SQL Server CDC or centralized cross-workspace SAT scanning):

- **Trust-tier workspace separation:** Five workspaces separate **Governance (`admin`, Isolated)**, **Confidential (`confidential-nonprod`, `confidential-prod`, Isolated)**, and **Internal (`internal-nonprod`, `internal-prod`, Hardened)** workloads—never mixing regulated data with sandbox or non-production environments.
- **Dual private user ingress (target posture):** Users reach workspaces and Web Apps privately through either **VDI** over ExpressRoute/VPN + Azure Firewall or **Zero Trust Direct Access** (such as Microsoft Entra Private Access / ZTNA) with Entra ID Conditional Access. In `azure/foundation/`, context-based IP ingress (`network.tf`) enforces CIDR allowlists; front-end Private Link and Hub VNet/Firewall are provided by `azure/tf/` or your enterprise Connectivity Hub.
- **Unified governance and AI control:** Unity Catalog governs analytical tables, volumes, and models, while Unity Catalog AI Gateway ([`azure/workspace/modules/ai_gateway/`](../workspace/modules/ai_gateway/README.md)) fronts LLM traffic with per-user hourly token rate limits, fallback routing, and inference logging.

---

## 2. Azure CAF Subscription & SKU Topology

![Azure and Databricks SKU-level resource topology](figures/azure-databricks-sku-topology.svg)

Resources are organized across five Azure CAF subscriptions under Management Group Azure Policy inheritance:

| Subscription (CAF Group) | Target Azure & Databricks SKUs | Primary Role |
| --- | --- | --- |
| `connectivity` (`Platform`) | ExpressRoute/VPN Gateway (`ErGw2AZ`/`VpnGw2AZ`), Zero Trust Private Access Connector (Entra Private Access / ZTNA), Azure Firewall (`Standard` or `Premium`), 5 Private DNS Zones, Azure DNS Private Resolver | Shared private ingress, centralized classic egress filtering, and private DNS |
| `management` (`Platform`) | Microsoft Entra ID P2 (PIM, Automatic Identity Management), Azure Monitor, Log Analytics, SIEM forwarding, Management Group Azure Policy | Identity lifecycle, central logging, and policy guardrails |
| `data-management` (`Data Management Landing Zone`) | Databricks `Premium` (`admin`, Isolated), dedicated spoke VNet & Private Endpoints, Key Vault `Premium` (`RSA-HSM 4096`) | Dedicated Unity Catalog governance, system tables, audit, and SAT |
| `data-platform-nonprod` (`Data Landing Zone`) | Databricks `Premium` (`internal-nonprod`, `confidential-nonprod`), StorageV2 `Standard_ZRS`, Key Vault `Premium` HSM, scale-to-zero Lakebase | Isolated development, QA, and PR preview workloads using public/synthetic/masked data |
| `data-platform-prod` (`Data Landing Zone`) | Databricks `Premium` + Compliance Security Profile (`confidential-prod`), Azure OpenAI / Microsoft Foundry (`S0` / `PTU`), StorageV2 `ZRS`/`GZRS`, Key Vault `Premium` HSM, Azure Network Security Perimeter (NSP), Serverless Apps, Lakebase (target HA; single-compute scale-to-zero in current `lakebase.tf`) | Regulated production workloads, AI Gateway, and Data Pipelines |

---

## 3. Network & Isolation Topology

![Network and isolation topology](figures/databricks-network-topology.svg)

- **Dual Private Ingress (target):**
  - **VDI Path:** Regional VDI sessions traverse ExpressRoute or Site-to-Site VPN → Connectivity Hub VNet (Azure Firewall + Private DNS) → Front-end Private Link (`databricks_ui_api` + `browser_authentication` Private Endpoints).
  - **Zero Trust Direct Access Path:** Compliant, Entra-joined / Intune-managed endpoints connect directly via a **Zero Trust Private Access** broker (Microsoft Entra Private Access or enterprise ZTNA) with Entra ID Conditional Access, MFA, and device posture verification → Front-end Private Link without requiring VDI or legacy VPN.
- **Spoke Isolation:** Classic Isolated workspaces (`azure/tf/`) sit in dedicated spoke VNets (no spoke-to-spoke peering) with VNet encryption enabled (`AllowUnencrypted` enforcement for non-supporting VM SKUs) and Simplified Back-end Private Link.
- **Explicit Egress & Storage Controls (`azure/foundation/`):** Serverless compute enforces a deny-all Network Connectivity Configuration (NCC) egress policy (`RESTRICTED_ACCESS`) with auto-approved Private Endpoints to catalog ADLS Gen2 and private Azure OpenAI. Catalog storage uses a default-Deny firewall with Access Connector resource-instance rules, and Zerobus inference storage uses an **Azure Network Security Perimeter (NSP)** in Transition/Learning mode ([`azure/foundation/modules/storage_perimeter/`](../foundation/modules/storage_perimeter/main.tf)).

---

## 4. Unity Catalog Administration & Governance Isolation

![Governance, data access boundaries, and administrative separation](figures/databricks-governance-isolation.svg)

Five controls close administrative escalation paths to regulated data:

1. **No Standing Admins & Scoped Metastore Admin:** Human account and workspace administrators use just-in-time **Entra PIM** elevation on separate admin accounts. Personal access tokens are disabled (`enableTokensConfig = "false"`). Where `azure/workspace/` creates catalogs on a shared metastore, restrict `<prefix>-metastore-admins` strictly to the **central governance CI principal** (never non-prod or workload CI principals), or set `metastore_owner` to a dedicated governance group.
2. **`RestrictWorkspaceAdmins` Enforced (`azure/workspace/workspace_conf.tf`):** Sets `RESTRICT_TOKENS_AND_JOB_RUN_AS` and `disable_gov_tag_creation = true` so workspace admins cannot reassign job `run_as` identities to privileged service principals, mint tokens on their behalf, or alter governed tag taxonomies.
3. **Group Catalog Ownership (`azure/workspace/catalogs.tf`, `azure/foundation/metastore.tf`):** Production catalogs, external locations, and storage credentials are owned by an account-level Entra governance group (`var.admins_group_name`) rather than individual human users; `delta_sharing_scope` defaults to `INTERNAL` in `azure/foundation/variables.tf` / `metastore.tf`.
4. **Isolated Workspace–Catalog Bindings & Per-Catalog Storage (`azure/foundation/catalog_storage.tf`, `azure/foundation/key_vault.tf`):** Every regulated catalog uses `ISOLATION_MODE_ISOLATED` bindings, its own ADLS Gen2 account with a dedicated Databricks Access Connector, and `RSA-HSM 4096` CMK encryption with automated rotation. Note: if human operators hold Azure RBAC Administrator, scope or gate their elevation via PIM so they cannot self-assign `Storage Blob Data Contributor`.
5. **Continuous Posture Monitoring (SAT & Audit Logs):** Verbose audit logs (`system.access.audit`) stream to Azure Monitor / SIEM alongside **Security Analysis Tool (SAT)** scans (`azure/tf/modules/sat`). Because serverless SAT inspects only its own workspace, cross-workspace scanning requires classic compute (`run_on_serverless = false` in `azure/tf/`) or per-workspace serverless SAT jobs writing to a shared governance catalog.

---

## 5. Terraform Module ↔ Architecture Traceability

Every Terraform root and module under `azure/` maps directly to a component in the four architecture views:

| Terraform Root / Module | Architecture Component(s) | Views |
| --- | --- | --- |
| [`azure/tf/modules/hub/`](../tf/modules/hub/main.tf) | Azure Connectivity Hub VNet, Azure Firewall, Private DNS, Hub Key Vault | Platform Overview, SKU Topology, Network Topology |
| [`azure/tf/modules/virtual_network/`](../tf/modules/virtual_network/main.tf) | Classic spoke VNets, delegated subnets, VNet encryption | Platform Overview, SKU Topology, Network Topology |
| [`azure/tf/modules/workspace/`](../tf/modules/workspace/main.tf) | Classic VNet-injected Databricks workspaces & Simplified Private Link (`backend`, `dbfs`, `browser_authentication`) | Platform Overview, SKU Topology, Network Topology |
| [`azure/tf/modules/serverless_workspace/`](../tf/modules/serverless_workspace/main.tf) | Upstream serverless hub (`browser_authentication` / webauth) workspace | Platform Overview, SKU Topology |
| [`azure/tf/modules/catalog/`](../tf/modules/catalog/main.tf) | Classic spoke catalog, ADLS Gen2 & Access Connector | Platform Overview, Governance & Isolation |
| [`azure/tf/modules/self-approving-pe/`](../tf/modules/self-approving-pe/main.tf) | Auto-approved Private Endpoint connections | Network Topology |
| [`azure/tf/modules/sat/`](../tf/modules/sat/main.tf) | Databricks Security Analysis Tool (centralized classic compute or per-workspace serverless) | Platform Overview, SKU Topology, Governance & Isolation |
| [`azure/foundation/`](../foundation/main.tf) | Layer 1 serverless workspaces (`workspace.tf`), regional metastore (`metastore.tf`, `delta_sharing_scope = "INTERNAL"`), per-catalog ADLS + Access Connectors (`catalog_storage.tf`), `RSA-HSM 4096` Key Vault CMK (`key_vault.tf`), Serverless NCC + `RESTRICTED_ACCESS` egress + context-based ingress (`network.tf`), OIDC deploy/`run_as` principals (`deploy_principals.tf`, `run_as_principals.tf`), private Azure OpenAI (`gateway.tf`) | Platform Overview, SKU Topology, Network Topology, Governance & Isolation |
| [`azure/foundation/modules/storage_perimeter/`](../foundation/modules/storage_perimeter/main.tf) | Azure Network Security Perimeter (Transition/Learning mode) for Zerobus / PaaS storage | Platform Overview, SKU Topology |
| [`azure/workspace/`](../workspace/main.tf) | Layer 2 workspace hardening (`workspace_conf.tf`: PATs off, verbose audit, `RestrictWorkspaceAdmins`), multi-catalog `ISOLATED` bindings (`catalogs.tf`, `default_namespace.tf`), governed schemas & volumes (`schemas.tf`, `volumes.tf`), Entra entitlements (`entitlements.tf`), optional scale-to-zero Lakebase (`lakebase.tf`), Serverless SQL Warehouses (`sql_warehouse.tf`), Delta Sharing (`sharing.tf`), billing monitoring (`system_billing.tf`) | Platform Overview, SKU Topology, Governance & Isolation |
| [`azure/workspace/modules/ai_gateway/`](../workspace/modules/ai_gateway/README.md) | Unity Catalog AI Gateway model services, fallback aliases, per-user hourly token rate limits, inference tables & grants | Platform Overview, SKU Topology |
| [`azure/examples/five-workspace-caf/`](../examples/five-workspace-caf/README.md) | Runnable caller roots (`foundation-root/`, `workspace-root/`) & `.example.tfvars` for all 5 CAF workspaces (`admin`, `internal-nonprod`, `confidential-nonprod`, `internal-prod`, `confidential-prod`) | Platform Overview, SKU Topology, Governance & Isolation |

---

## 6. Key Terms

| Term | Meaning |
| --- | --- |
| **ABAC** | Attribute-Based Access Control: Unity Catalog row filters and column masks driven by governed tags and Entra groups (target data-layer control; not yet provisioned in HCL). |
| **CAF** | Microsoft Cloud Adoption Framework: reference architecture for Azure management groups, subscriptions, and landing zones. |
| **CMK / HSM** | Customer-Managed Encryption Key (`RSA-HSM 4096`) stored in Azure Key Vault Premium with purge protection and automated rotation. |
| **CSP / ESM** | Compliance Security Profile and Enhanced Security Monitoring for regulated Databricks workloads. |
| **NCC** | Network Connectivity Configuration: Databricks private endpoint and egress policy layer for serverless compute. |
| **NSP** | Azure Network Security Perimeter: logical boundary protecting PaaS storage (deployed in Transition/Learning mode in `modules/storage_perimeter/`). |
| **PIM** | Microsoft Entra Privileged Identity Management: just-in-time administrative elevation with zero standing membership. |
| **Private Endpoint / Private Link** | Private Azure IP interface routing workspace, storage, Key Vault, and model traffic over Microsoft's backbone. |
| **SAT** | Databricks Security Analysis Tool: automated workspace and cloud security posture scanner. |
| **ZTNA** | Zero Trust Network Access (e.g., Microsoft Entra Private Access): direct private access from compliant managed devices without VDI or legacy VPN, gated by Entra ID Conditional Access. |
