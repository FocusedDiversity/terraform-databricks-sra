# =============================================================================
# Model services, aliases and their grants.
#
# Inference-table prefixes are fixed when a service is created (the table is
# <prefix>_payload), so they derive from the stable key. If a create fails
# after its inference table was made, the retry fails with "inference table
# ... already exists and is not associated with this service": see README,
# "Recovering a failed create".
# =============================================================================

resource "databricks_ai_gateway_model_service" "model" {
  for_each = local.model_services

  parent           = local.gateway_parent
  model_service_id = each.key
  comment          = "${each.value.hosted_model != null ? "Hosted: ${each.value.hosted_model}" : "External: ${try(each.value.external.provider_service, "?")} / ${try(each.value.external.model, "?")}"}. ${local.managed_by}"

  config = {
    routing = {
      destinations = [{
        name                  = each.key
        destination_type      = local.destinations[each.key].destination_type
        pay_per_token_config  = local.destinations[each.key].pay_per_token_config
        external_model_config = local.destinations[each.key].external_model_config
        traffic_percentage    = 100
      }]
    }

    rate_limits = [{
      key            = "RATE_LIMIT_KEY_USER_DEFAULT"
      renewal_period = "RATE_LIMIT_RENEWAL_PERIOD_HOUR"
      tokens         = each.value.tokens_per_user_hour
    }]

    inference_table = var.inference_tables ? {
      parent            = local.telemetry_parent
      table_name_prefix = replace(each.key, "-", "_")
    } : null
  }

  lifecycle {
    precondition {
      condition     = (each.value.hosted_model != null) != (try(each.value.external, null) != null)
      error_message = "Model service ${each.key}: set exactly one of hosted_model or external."
    }
  }

  depends_on = [databricks_grants.gateway_schema, databricks_grants.telemetry_schema]
}

resource "databricks_ai_gateway_model_service" "alias" {
  for_each = local.alias_services

  parent           = local.gateway_parent
  model_service_id = each.key
  comment          = "Alias: ${join(" -> ", each.value.chain)}. ${local.managed_by}"

  config = {
    routing = {
      destinations = [{
        name                  = each.value.chain[0]
        destination_type      = local.destinations[each.value.chain[0]].destination_type
        pay_per_token_config  = local.destinations[each.value.chain[0]].pay_per_token_config
        external_model_config = local.destinations[each.value.chain[0]].external_model_config
        traffic_percentage    = 100
      }]

      fallback = length(each.value.chain) > 1 ? {
        destinations = [for m in slice(each.value.chain, 1, length(each.value.chain)) : {
          name                  = m
          destination_type      = local.destinations[m].destination_type
          pay_per_token_config  = local.destinations[m].pay_per_token_config
          external_model_config = local.destinations[m].external_model_config
        }]
      } : null
    }

    rate_limits = [{
      key            = "RATE_LIMIT_KEY_USER_DEFAULT"
      renewal_period = "RATE_LIMIT_RENEWAL_PERIOD_HOUR"
      tokens         = each.value.tokens_per_user_hour
    }]

    inference_table = var.inference_tables ? {
      parent            = local.telemetry_parent
      table_name_prefix = "alias_${replace(each.key, "-", "_")}"
    } : null
  }

  lifecycle {
    precondition {
      condition     = !contains(keys(local.model_services), each.key)
      error_message = "Alias ${each.key} has the same name as a model service; rename one."
    }
  }

  depends_on = [databricks_grants.gateway_schema, databricks_grants.telemetry_schema]
}

# Authoritative: the gateway is the model-spend boundary, so grants made in
# the UI are undone on the next apply.
resource "databricks_grants" "model_service" {
  for_each = merge(databricks_ai_gateway_model_service.model, databricks_ai_gateway_model_service.alias)

  model_service = each.value.name

  grant {
    principal  = var.admins_group
    privileges = ["MANAGE", "EXECUTE"]
  }

  # An alias's extra_callers are merged into this one authoritative grant:
  # a second databricks_grants (or grant) on the same service from anywhere
  # else would be wiped on the next apply. The admins group already has its
  # own block above, so it is left out of this one and the readers-only one.
  dynamic "grant" {
    for_each = setsubtract(
      toset(concat(var.caller_principals, try(local.alias_services[each.key].extra_callers, []))),
      toset([var.admins_group]),
    )
    content {
      principal = grant.value
      # A principal that is also a metadata reader gets both privileges in this one
      # block: two blocks for one principal would fight over it.
      privileges = contains(try(local.alias_services[each.key].metadata_readers, []), grant.value) ? ["EXECUTE", "READ_METADATA"] : ["EXECUTE"]
    }
  }

  # READ_METADATA lets a principal list the service with its inference table
  # name (the model-services API, view FULL) without calling it or reading
  # the table. Readers that also have EXECUTE get READ_METADATA in the block above;
  # this one covers the readers that are not callers.
  dynamic "grant" {
    for_each = setsubtract(
      toset(try(local.alias_services[each.key].metadata_readers, [])),
      toset(concat(var.caller_principals, try(local.alias_services[each.key].extra_callers, []), [var.admins_group])),
    )
    content {
      principal  = grant.value
      privileges = ["READ_METADATA"]
    }
  }
}
