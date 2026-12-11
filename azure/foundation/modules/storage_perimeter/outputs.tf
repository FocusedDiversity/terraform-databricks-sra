output "network_security_perimeter_id" {
  description = "Resource ID of the perimeter."
  value       = azurerm_network_security_perimeter.this.id
}

output "profile_id" {
  description = "Resource ID of the perimeter profile holding the serverless rule. Associate further resources to it."
  value       = azurerm_network_security_perimeter_profile.databricks_serverless.id
}

output "associated_storage_account_ids" {
  description = "Storage accounts in the perimeter, by label. Depend on this before turning on inference tables."
  value       = { for k, a in azurerm_network_security_perimeter_association.storage : k => a.resource_id }
}
