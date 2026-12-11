output "gateway_schema" {
  description = "Full name of the gateway schema (<catalog>.<schema>)."
  value       = local.gateway_schema_id
}

output "telemetry_schema" {
  description = "Full name of the telemetry schema (<catalog>.<schema>)."
  value       = local.telemetry_schema_id
}

output "gateway_parent" {
  description = "Parent string (\"schemas/<catalog>.<schema>\") for model-provider services the caller creates next to this module's. Resolves only after the schema grants, so the applier already has standing."
  value       = local.gateway_parent
  depends_on  = [databricks_grants.gateway_schema]
}

output "model_services" {
  description = "Non-alias model services: key => full UC name (callers pass this as the model)."
  value       = { for k, s in databricks_ai_gateway_model_service.model : k => s.name }
}

output "alias_services" {
  description = "Alias services: key => full UC name. Point clients at these."
  value       = { for k, s in databricks_ai_gateway_model_service.alias : k => s.name }
}

output "alias_chains" {
  description = "Resolved alias chains after dropping absent members: key => ordered service keys."
  value       = { for k, v in local.alias_services : k => v.chain }
}

output "anthropic_relay" {
  description = "Full UC name of the Anthropic relay provider service, or null."
  value       = one(databricks_ai_gateway_model_provider_service.anthropic_relay[*].name)
}

output "azure_openai_provider_service" {
  description = "Full UC name of the Azure OpenAI provider service, or null."
  value       = one(databricks_ai_gateway_model_provider_service.azure_openai[*].name)
}
