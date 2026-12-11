# =============================================================================
# Serverless network controls: NCC (private egress to catalog storage) and
# the workspace's network policy (serverless egress + context-based ingress).
#
# NCC — network connectivity config. Account-level, regional, bound to the
# workspace. Its private endpoint rules put Databricks-managed private
# endpoints into each catalog storage account (dfs for Delta, blob for the
# Blob API paths Databricks also uses). A rule starts Pending on the storage
# side; this file approves it through the ARM API so no one has to click
# through the portal. Rules become ESTABLISHED a few minutes after approval.
#
# Network policy — every workspace is bound to exactly one, and the policy
# carries BOTH serverless egress and ingress. An unbound workspace uses the
# account's default-policy (egress FULL_ACCESS), so binding this policy is
# what turns egress control on.
#
#   Egress: deny by default (RESTRICTED_ACCESS). Allowed:
#     - var.egress_allowed_fqdns: package registries for app builds, and
#       every model-provider host Unity Gateway calls (external-model
#       traffic is filtered like any other serverless egress). The host of
#       the account var.azure_openai creates is added automatically.
#     - storage registered in Unity Catalog (the catalogs' external
#       locations), implicitly: UC locations in the metastore's region need
#       no entry. Private endpoint traffic is still policy-filtered, so a
#       storage account reached through the NCC but NOT registered in UC
#       would need one.
#     Apps are only partially covered by the policy, so
#     app dependencies are vendored at build time. Code that reads storage
#     outside UC needs that account listed.
#
#   Ingress: open unless var.ingress_allowed_ip_ranges is set. With ranges,
#   every identity is admitted only from those ranges, to every destination
#   (UI, API, Apps, Lakebase). var.ingress_dry_run logs denials to
#   system.access.inbound_network instead of enforcing them — use it first.
#   Workspace IP access lists (workspace layer) are ANDed with this; pick one
#   engine, and Databricks recommends this one.
#
# Changes to the policy take 10-15 minutes to propagate.
# =============================================================================

resource "databricks_mws_network_connectivity_config" "this" {
  provider = databricks.account

  name   = "ncc-${var.name_prefix}"
  region = var.location
}

resource "databricks_mws_ncc_binding" "workspace" {
  provider = databricks.account

  network_connectivity_config_id = databricks_mws_network_connectivity_config.this.network_connectivity_config_id
  workspace_id                   = tonumber(local.workspace_id)
}

locals {
  ncc_storage_rules = merge([
    for k in keys(var.catalogs) : {
      for g in var.catalog_storage_private_endpoint_groups : "${k}-${g}" => {
        catalog  = k
        group_id = g
      }
    }
  ]...)
}

resource "databricks_mws_ncc_private_endpoint_rule" "catalog_storage" {
  for_each = local.ncc_storage_rules
  provider = databricks.account

  network_connectivity_config_id = databricks_mws_network_connectivity_config.this.network_connectivity_config_id
  resource_id                    = azurerm_storage_account.catalog[each.value.catalog].id
  group_id                       = each.value.group_id
}

# Rules to resources outside the stack (var.extra_ncc_private_endpoint_rules).
# The target's owner approves the Pending connection.
resource "databricks_mws_ncc_private_endpoint_rule" "extra" {
  for_each = var.extra_ncc_private_endpoint_rules
  provider = databricks.account

  network_connectivity_config_id = databricks_mws_network_connectivity_config.this.network_connectivity_config_id
  resource_id                    = each.value.resource_id
  group_id                       = each.value.group_id
}

# Approve the Pending connections the NCC rules created. The connection's
# name on the storage side isn't known in advance, so list the account's
# connections and match on the private endpoint the rule reports.
data "azapi_resource_list" "catalog_storage_pe_connections" {
  for_each = var.approve_private_endpoint_connections ? var.catalogs : {}

  type                   = "Microsoft.Storage/storageAccounts/privateEndpointConnections@2023-05-01"
  parent_id              = azurerm_storage_account.catalog[each.key].id
  response_export_values = ["value"]

  depends_on = [databricks_mws_ncc_private_endpoint_rule.catalog_storage]
}

locals {
  ncc_storage_connection_ids = var.approve_private_endpoint_connections ? {
    for k, r in local.ncc_storage_rules : k => one([
      for c in data.azapi_resource_list.catalog_storage_pe_connections[r.catalog].output.value : c.id
      if endswith(lower(c.properties.privateEndpoint.id), "/${lower(databricks_mws_ncc_private_endpoint_rule.catalog_storage[k].endpoint_name)}")
    ])
  } : {}
}

resource "azapi_update_resource" "catalog_storage_pe_approval" {
  for_each = local.ncc_storage_connection_ids

  type        = "Microsoft.Storage/storageAccounts/privateEndpointConnections@2023-05-01"
  resource_id = each.value

  body = {
    properties = {
      privateLinkServiceConnectionState = {
        status      = "Approved"
        description = "Databricks NCC ncc-${var.name_prefix} (serverless egress to catalog storage)"
      }
    }
  }

  lifecycle {
    precondition {
      condition     = each.value != null
      error_message = "No private endpoint connection on the storage account matches NCC rule ${each.key}. The rule may still be provisioning; re-run apply in a few minutes."
    }
  }
}

# -----------------------------------------------------------------------------
# Network policy (egress + ingress) and its binding to the workspace.
# -----------------------------------------------------------------------------

locals {
  ingress_restricted_public_access = {
    restriction_mode = "RESTRICTED_ACCESS"
    allow_rules = [{
      # authentication unset = every user and service principal.
      label = "allowed-ip-ranges"
      origin = {
        included_ip_ranges = {
          ip_ranges = var.ingress_allowed_ip_ranges
        }
      }
      destination = {
        all_destinations = true
      }
    }]
  }

  ingress_open_public_access = {
    restriction_mode = "FULL_ACCESS"
    allow_rules      = null
  }

  ingress_enforce = length(var.ingress_allowed_ip_ranges) > 0 && !var.ingress_dry_run
  ingress_log     = length(var.ingress_allowed_ip_ranges) > 0 && var.ingress_dry_run
}

resource "databricks_account_network_policy" "this" {
  provider = databricks.account

  network_policy_id = "${var.name_prefix}-policy"

  egress = {
    network_access = var.egress_restricted ? {
      restriction_mode = "RESTRICTED_ACCESS"

      allowed_internet_destinations = [
        for d in concat(var.egress_allowed_fqdns, compact([local.azure_openai_host])) : {
          destination               = d
          internet_destination_type = "DNS_NAME"
        }
      ]

      policy_enforcement = {
        enforcement_mode = var.egress_enforcement_mode
      }
      } : {
      restriction_mode              = "FULL_ACCESS"
      allowed_internet_destinations = null
      policy_enforcement = {
        enforcement_mode = "ENFORCED"
      }
    }
  }

  ingress = {
    public_access = local.ingress_enforce ? local.ingress_restricted_public_access : local.ingress_open_public_access

    # The account API fills this default in when it is omitted, and the
    # provider then plans to replace the policy. Declare it explicitly.
    private_access = {
      restriction_mode = "ALLOW_ALL_REGISTERED_ENDPOINTS"
    }
  }

  ingress_dry_run = local.ingress_log ? {
    public_access = local.ingress_restricted_public_access
  } : null

  # Provider 1.134.0 plans account_id as unknown after any edit and so
  # replaces the policy, which the API refuses while a workspace is bound
  # to it. Ignoring it makes edits update in place.
  lifecycle {
    ignore_changes = [account_id]
  }
}

resource "databricks_workspace_network_option" "this" {
  provider = databricks.account

  workspace_id      = tonumber(local.workspace_id)
  network_policy_id = databricks_account_network_policy.this.network_policy_id

  # Restricted egress only admits catalog storage over the private path, so
  # bind once the NCC is attached and its endpoints are approved.
  depends_on = [
    databricks_mws_ncc_binding.workspace,
    azapi_update_resource.catalog_storage_pe_approval,
    azapi_update_resource.azure_openai_pe_approval,
  ]
}
