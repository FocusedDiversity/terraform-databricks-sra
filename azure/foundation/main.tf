# =============================================================================
# Foundation layer: Azure resources and Databricks account-level objects.
#
# Build-out order (each layer applies independently):
#   1. Resource group                                   (main.tf)
#   2. Key Vault + managed-services CMK key             (key_vault.tf)
#   3. Unity Catalog metastore, created before the      (metastore.tf)
#      workspace so assignment is explicit
#   4. Serverless workspace (azapi, computeMode = "Serverless" —   (workspace.tf)
#      irreversible) + metastore assignment + workspace admins
#   5. Catalog storage account + access connector (customer-owned ADLS, not
#      Databricks default storage)
#   6. NCC + private endpoint rules + deny-by-default network policy
#
# Workspace-level objects (catalogs, grants, SQL warehouse, Lakebase, Unity
# Gateway) belong to the workspace layer, which runs after this one.
# =============================================================================

locals {
  tags = merge(var.tags, {
    stack       = "databricks-enterprise"
    layer       = "foundation"
    environment = var.environment
  })
}

resource "azurerm_resource_group" "this" {
  name     = "rg-${var.name_prefix}"
  location = var.location
  tags     = local.tags
}

# Portal visibility for the people who work in the stack: Reader on the
# resource group. Control-plane read only: it can't list storage keys (shared
# keys are off anyway), read Key Vault keys or secrets, or reach catalog data.
resource "azurerm_role_assignment" "resource_group_reader" {
  for_each = toset(var.resource_group_reader_principal_ids)

  scope                = azurerm_resource_group.this.id
  role_definition_name = "Reader"
  principal_id         = each.value
}

# Operators run this layer with rights on the resource group only. Contributor
# covers every Azure resource here; it has no data actions (Key Vault keys come
# from key_vault_administrator_principal_ids) and can't write role
# assignments. Those come from RBAC Administrator, conditioned to the built-in
# roles this layer assigns inside the group, so an operator can't grant
# Contributor, Owner or RBAC Administrator on to anyone, themselves included.
# The gateway's Cognitive Services OpenAI User grant is on the Azure OpenAI
# account: inside the group when var.azure_openai creates it, otherwise
# (var.azure_openai_account_id) outside, where it needs rights there.
locals {
  operator_assignable_role_ids = [
    "acdd72a7-3385-48ef-bd42-f606fba81ae7", # Reader
    "5e0bd9bd-7b93-4f28-af87-19fc36ad61bd", # Cognitive Services OpenAI User
    "14b46e9e-c2b7-41b4-b07b-48a6ebf60603", # Key Vault Crypto Officer
    "12338af0-0e69-4776-bea7-57ae8d297424", # Key Vault Crypto User
    "e147488a-f6f5-4113-8e2d-b22465e65bf6", # Key Vault Crypto Service Encryption User
    "ba92f5b4-2d11-453d-a403-e96b0029c9fe", # Storage Blob Data Contributor
  ]
  operator_assignable_roles = join(", ", local.operator_assignable_role_ids)
}

resource "azurerm_role_assignment" "resource_group_operator_contributor" {
  for_each = toset(var.resource_group_operator_principal_ids)

  scope                = azurerm_resource_group.this.id
  role_definition_name = "Contributor"
  principal_id         = each.value
}

resource "azurerm_role_assignment" "resource_group_operator_rbac_admin" {
  for_each = toset(var.resource_group_operator_principal_ids)

  scope                = azurerm_resource_group.this.id
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = each.value

  condition_version = "2.0"
  condition         = <<-EOT
    (
     (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})
     )
     OR
     (
      @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.operator_assignable_roles}}
     )
    )
    AND
    (
     (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})
     )
     OR
     (
      @Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.operator_assignable_roles}}
     )
    )
  EOT
}
