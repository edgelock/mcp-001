# output "acr_login_server" {
#   value = azurerm_container_registry.main.login_server
# }

# output "container_app_url" {
#   value = "https://${azurerm_container_app.mcp_server.latest_revision_fqdn}"
# }

# output "key_vault_uri" {
#   value = azurerm_key_vault.main.vault_uri
# }

# output "app_insights_connection_string" {
#   value     = azurerm_application_insights.main.connection_string
#   sensitive = true
# }

# output "resource_group_name" {
#   value = azurerm_resource_group.main.name
# }

# output "managed_identity_principal_id" {
#   value = azurerm_container_app.mcp_server.identity[0].principal_id
# }
