# Opinionated 5-Workspace Azure CAF Example (Runnable Roots)

This directory provides runnable caller roots for **Layer 1** (`foundation-root/` → `azure/foundation/`) and **Layer 2** (`workspace-root/` → `azure/workspace/`) across five trust-tiered workspaces:

| Workspace | CAF Subscription | `environment` | CSP / ESM | Example `.tfvars` |
| --- | --- | --- | --- | --- |
| `admin` | `data-management` | `management` | Off | [`foundation-root/admin.example.tfvars`](foundation-root/admin.example.tfvars) |
| `internal-nonprod` | `data-platform-nonprod` | `dev` | Off | [`foundation-root/internal-nonprod.example.tfvars`](foundation-root/internal-nonprod.example.tfvars) |
| `confidential-nonprod` | `data-platform-nonprod` | `nonprod` | Off | [`foundation-root/confidential-nonprod.example.tfvars`](foundation-root/confidential-nonprod.example.tfvars) |
| `internal-prod` | `data-platform-prod` | `prod` | Off | [`foundation-root/internal-prod.example.tfvars`](foundation-root/internal-prod.example.tfvars) |
| `confidential-prod` | `data-platform-prod` | `prod` | **On** | [`foundation-root/confidential-prod.example.tfvars`](foundation-root/confidential-prod.example.tfvars) |

### Metastore Admin Isolation Note
- Apply `admin.example.tfvars` first so it creates the single regional Unity Catalog metastore.
- Assign `metastore_admin_member_ids` (numeric Databricks account principal IDs) **only to the central governance automation principal**, or pass `metastore_owner`. Never place `internal-nonprod` or other workload CI principals in `<prefix>-metastore-admins`, because `ISOLATED` workspace bindings do not restrict metastore admins across catalogs.

### Layer 1 → Layer 2 Handoff (Separate State per Workspace)
1. In `foundation-root/`, create a dedicated state per workspace (`tofu workspace new admin`, then `tofu workspace new confidential-prod`, etc.) and set `key_vault_allowed_ips` to include your CI runner/operator IP before running `tofu apply -var-file=<workspace>.example.tfvars`.
2. Ensure `admins_group_name` and `users_group_name` already exist as account-level Entra groups, then copy `workspace_url`, `workspace_id`, and `catalog_storage` from `tofu output` into `workspace-root/confidential-prod.example.tfvars`.
3. In `workspace-root/`, run `tofu workspace new confidential-prod && tofu apply -var-file=confidential-prod.example.tfvars` (requires zero Azure subscription RBAC).
