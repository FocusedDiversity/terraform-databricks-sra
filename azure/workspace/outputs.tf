output "catalogs" {
  description = "Catalog names created by this layer."
  value       = [for c in databricks_catalog.this : c.name]
}

output "volumes" {
  description = "Full names (catalog.schema.volume) of the managed volumes, by key of var.volumes. The path is /Volumes/<catalog>/<schema>/<volume>."
  value       = { for k, v in databricks_volume.this : k => v.id }
}

output "sql_warehouse" {
  description = "Serverless SQL warehouse: ID and JDBC URL. Null when sql_warehouse is null."
  value = var.sql_warehouse == null ? null : {
    id       = databricks_sql_endpoint.this[0].id
    jdbc_url = databricks_sql_endpoint.this[0].jdbc_url
  }
}

output "lakebase" {
  description = "Lakebase project name and the primary endpoint's hosts. Null when lakebase is null."
  value = var.lakebase == null ? null : {
    project  = databricks_postgres_project.this[0].name
    branch   = databricks_postgres_branch.production[0].name
    endpoint = databricks_postgres_endpoint.primary[0].name
    host     = try(databricks_postgres_endpoint.primary[0].status.hosts.host, null)
  }
}

output "gateway_model_services" {
  description = "Full names of the gateway's model services (callers pass these as the model)."
  value       = try(module.ai_gateway[0].model_services, {})
}

output "gateway_alias_services" {
  description = "Full names of the gateway's alias services (stable names to point clients at)."
  value       = try(module.ai_gateway[0].alias_services, {})
}

output "sharing_recipient_activation_urls" {
  description = "Activation links for TOKEN recipients. Each works once; send it over a trusted channel."
  value       = { for k, r in databricks_recipient.this : k => r.activation_url if r.authentication_type == "TOKEN" }
  sensitive   = true
}
