output "resource_group_name" {
  description = "Resource group holding the stack's Azure resources."
  value       = azurerm_resource_group.this.name
}

output "resource_group_id" {
  description = "Resource ID of the stack's resource group (budget and RBAC scope)."
  value       = azurerm_resource_group.this.id
}

output "location" {
  description = "Region the stack is deployed in."
  value       = azurerm_resource_group.this.location
}

output "key_vault_id" {
  description = "Resource ID of the stack's Key Vault."
  value       = azurerm_key_vault.this.id
}

output "key_vault_uri" {
  description = "Key Vault URI (https://<name>.vault.azure.net/)."
  value       = azurerm_key_vault.this.vault_uri
}

output "managed_services_key" {
  description = "Managed-services CMK: name, versioned ID (current version), versionless ID, and the current version string."
  value = {
    name           = azurerm_key_vault_key.managed_services.name
    id             = azurerm_key_vault_key.managed_services.id
    versionless_id = azurerm_key_vault_key.managed_services.versionless_id
    version        = azurerm_key_vault_key.managed_services.version
  }
}

output "metastore_id" {
  description = "Unity Catalog metastore ID (created here, or the one passed in)."
  value       = local.metastore_id
}

output "metastore_admins_group" {
  description = "Display name of the metastore-owning admins group, or null when metastore_owner is used (or the metastore was passed in)."
  value       = local.create_metastore_admins ? databricks_group.metastore_admins[0].display_name : null
}

output "workspace_resource_id" {
  description = "ARM resource ID of the workspace."
  value       = azapi_resource.workspace.id
}

output "workspace_id" {
  description = "Numeric Databricks workspace ID."
  value       = local.workspace_id
}

output "workspace_url" {
  description = "Workspace URL (https://adb-<id>.<n>.azuredatabricks.net). The workspace layer's provider host."
  value       = local.workspace_url
}

output "catalog_storage" {
  description = "Per catalog: storage account, root container URL (the catalog's storage root) and the access connector the workspace layer registers as a storage credential."
  value = {
    for k in keys(var.catalogs) : k => {
      storage_account_id   = azurerm_storage_account.catalog[k].id
      storage_account_name = azurerm_storage_account.catalog[k].name
      root_url             = "abfss://${azurerm_storage_container.catalog_root[k].name}@${azurerm_storage_account.catalog[k].name}.dfs.core.windows.net/"
      access_connector_id  = azurerm_databricks_access_connector.catalog[k].id
    }
  }
}

output "network_connectivity_config_id" {
  description = "NCC bound to the workspace."
  value       = databricks_mws_network_connectivity_config.this.network_connectivity_config_id
}

output "network_policy_id" {
  description = "Network policy (serverless egress + ingress) bound to the workspace."
  value       = databricks_account_network_policy.this.network_policy_id
}

output "ncc_private_endpoint_rules" {
  description = "NCC private endpoint rules to catalog storage, with their connection state (ESTABLISHED once approved)."
  value = {
    for k, r in databricks_mws_ncc_private_endpoint_rule.catalog_storage : k => {
      rule_id          = r.rule_id
      endpoint_name    = r.endpoint_name
      connection_state = r.connection_state
    }
  }
}

output "extra_ncc_private_endpoint_rules" {
  description = "NCC private endpoint rules to resources outside the stack, with their connection state (ESTABLISHED once the target's owner approves)."
  value = {
    for k, r in databricks_mws_ncc_private_endpoint_rule.extra : k => {
      rule_id          = r.rule_id
      endpoint_name    = r.endpoint_name
      connection_state = r.connection_state
    }
  }
}

output "gateway_access_connector_id" {
  description = "Access connector the workspace layer registers as the Unity Gateway Azure OpenAI service credential. Null when neither azure_openai nor azure_openai_account_id is set."
  value       = one(azurerm_databricks_access_connector.gateway[*].id)
}

output "azure_openai" {
  description = "The account azure_openai created: ID, endpoint (the gateway's base_url) and deployment names. Null when it isn't created here."
  value = var.azure_openai == null ? null : {
    account_id  = azurerm_cognitive_account.openai[0].id
    endpoint    = azurerm_cognitive_account.openai[0].endpoint
    deployments = sort(keys(azurerm_cognitive_deployment.openai))
  }
}

output "azure_openai_ncc_private_endpoint_rule" {
  description = "NCC private endpoint rule to the Azure OpenAI account and its connection state (ESTABLISHED once approved). Null when there is no rule."
  value = one([for r in databricks_mws_ncc_private_endpoint_rule.azure_openai : {
    rule_id          = r.rule_id
    endpoint_name    = r.endpoint_name
    connection_state = r.connection_state
  }])
}

output "deploy_principals" {
  description = "Deploy service principals: application ID (the workflow's DATABRICKS_CLIENT_ID) and federation subject."
  value = {
    for k, p in var.deploy_principals : k => {
      application_id = databricks_service_principal.deploy[k].application_id
      subject        = databricks_service_principal_federation_policy.deploy[k].oidc_policy.subject
      extra_subjects = [for e in p.extra_github_environments : databricks_service_principal_federation_policy.deploy_extra["${k}/${e}"].oidc_policy.subject]
    }
  }
}

output "databricks_account_id" {
  description = "Databricks account ID: the OIDC token audience deploy workflows must request."
  value       = data.databricks_current_config.account.account_id
}

output "catalog_storage_private_endpoints" {
  description = "Per endpoint (catalog-subresource): the storage FQDN it serves and its private IP, for checking that a client's DNS resolves to it."
  value = {
    for k, pe in azurerm_private_endpoint.catalog_storage : k => {
      fqdn       = "${azurerm_storage_account.catalog[local.catalog_pe_targets[k].catalog].name}.${local.catalog_pe_targets[k].group}.core.windows.net"
      private_ip = pe.private_service_connection[0].private_ip_address
    }
  }
}

output "run_as_principals" {
  description = "Run-as service principals by name: application ID (a bundle's run_as.service_principal_name, and the grantee in the workspace layer) and the deploy principal that may act as it."
  value = {
    for k, p in var.run_as_principals : k => {
      application_id = databricks_service_principal.run_as[k].application_id
      deployer       = p.deployer
    }
  }
}
