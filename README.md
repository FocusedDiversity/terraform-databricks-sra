# Security Reference Architectures (SRA) — Enterprise Azure Fork

This repository forks [`databricks/terraform-databricks-sra`](https://github.com/databricks/terraform-databricks-sra) while keeping **`azure/tf/`, `azure/README.md`, `aws/`, and `gcp/` 100% untouched** from upstream so pulling future Databricks SRA releases stays conflict-free.

All enterprise serverless, 5-workspace CAF, governance, and AI Gateway extensions live cleanly alongside upstream SRA under [`azure/foundation/`](azure/foundation/), [`azure/workspace/`](azure/workspace/), [`azure/examples/five-workspace-caf/`](azure/examples/five-workspace-caf/), and [`azure/docs/`](azure/docs/).

- **Enterprise Two-Layer Guide:** [`azure/ENTERPRISE.md`](azure/ENTERPRISE.md)
- **System Design Document:** [`azure/docs/architecture.md`](azure/docs/architecture.md)
- **Live Interactive 4-View Visual Explorer:** https://focuseddiversity.github.io/terraform-databricks-sra/
- **Editable Architecture Deck (PowerPoint):** [`azure/docs/figures/azure-databricks-sra-architecture.pptx`](azure/docs/figures/azure-databricks-sra-architecture.pptx)
- **Runnable 5-Workspace CAF Examples:** [`azure/examples/five-workspace-caf/`](azure/examples/five-workspace-caf/README.md)
- **Upstream Guides (unchanged):** [Azure Classic SRA (`azure/tf/`)](azure/README.md) · [AWS / GovCloud](https://databricks.github.io/terraform-databricks-sra/docs/usage/AWS/) · [GCP](https://databricks.github.io/terraform-databricks-sra/docs/usage/GCP/)

---

## Architecture Views

| View | Live Interactive Link | Static SVG | Focus |
| --- | --- | --- | --- |
| **Platform Overview** | [Open](https://focuseddiversity.github.io/terraform-databricks-sra/?view=databricks-recommended-architecture) | [`databricks-recommended-architecture.svg`](azure/docs/figures/databricks-recommended-architecture.svg) | Azure CAF landing zone, dual ingress (VDI + Zero Trust target), 5 trust-tier workspaces, Unity Catalog & AI Gateway |
| **Azure + Databricks SKUs** | [Open](https://focuseddiversity.github.io/terraform-databricks-sra/?view=azure-databricks-sku-topology) | [`azure-databricks-sku-topology.svg`](azure/docs/figures/azure-databricks-sku-topology.svg) | 5 CAF subscriptions (`connectivity`, `management`, `data-management`, `data-platform-nonprod`, `data-platform-prod`) & ARM SKUs |
| **Network Topology** | [Open](https://focuseddiversity.github.io/terraform-databricks-sra/?view=databricks-network-topology) | [`databricks-network-topology.svg`](azure/docs/figures/databricks-network-topology.svg) | VDI + Zero Trust Private Access (target), Simplified Private Link (`azure/tf/`), Hub Firewall UDR egress, Serverless NCC, Azure NSP |
| **Governance & Isolation** | [Open](https://focuseddiversity.github.io/terraform-databricks-sra/?view=databricks-governance-isolation) | [`databricks-governance-isolation.svg`](azure/docs/figures/databricks-governance-isolation.svg) | PIM-only admins, Metastore Admin isolation, `RestrictWorkspaceAdmins`, prod vs. non-prod `ISOLATED` bindings & ABAC (target) |

![Recommended Azure and Databricks platform footprint](azure/docs/figures/databricks-recommended-architecture.svg)

---

## Repository Layout (`azure/`)

| Directory | Upstream Status | Responsibility |
| --- | --- | --- |
| [`azure/tf/`](azure/tf/) & [`azure/README.md`](azure/README.md) | **100% pristine upstream SRA** | Classic VNet-injected spokes, Hub VNet, Azure Firewall, Simplified Private Link, Private DNS, SAT, Azure Gov. Zero local edits. |
| [`azure/foundation/`](azure/foundation/) | **New (Layer 1 module)** | Serverless workspace (`computeMode = "Serverless"`), regional Unity Catalog metastore, per-catalog ADLS Gen2 + Access Connectors, `RSA-HSM 4096` Key Vault CMK, Serverless NCC + `RESTRICTED_ACCESS` egress policy, OIDC deploy & `run_as` principals, private Azure OpenAI (`kind = "OpenAI"` S0), and Azure NSP ([`modules/storage_perimeter/`](azure/foundation/modules/storage_perimeter/main.tf)). |
| [`azure/workspace/`](azure/workspace/) | **New (Layer 2 module)** | Zero Azure RBAC (`databricks` provider only). Workspace hardening (`PATs off`, verbose audit, `RestrictWorkspaceAdmins`, IP allowlists), multi-catalog `ISOLATED` bindings, governed schemas, volumes, Entra entitlements, optional scale-to-zero Lakebase, Serverless SQL Warehouses, Delta Sharing, billing monitoring, and Unity Catalog AI Gateway ([`modules/ai_gateway/`](azure/workspace/modules/ai_gateway/README.md)). |
| [`azure/examples/five-workspace-caf/`](azure/examples/five-workspace-caf/README.md) | **New (Runnable roots)** | Working caller roots (`foundation-root/` and `workspace-root/`) with provider blocks and `.example.tfvars` for all 5 CAF workspaces. |
| [`azure/docs/`](azure/docs/) | **New (System Design & Explorer)** | Enterprise architecture white paper, 4 static SVGs, 4-view interactive HTML explorer (published to GitHub Pages via [`.github/workflows/explorer-pages.yml`](.github/workflows/explorer-pages.yml)), and editable 4-slide PPTX deck. |

---

## License & Support

Provided **AS-IS** under the upstream Databricks [LICENSE](LICENSE) with no formal Databricks SLA; do not open Databricks support tickets for issues in this fork. Report fork issues via [GitHub Issues](https://github.com/FocusedDiversity/terraform-databricks-sra/issues).
