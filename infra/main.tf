terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 2.0"
    }
  }
}

provider "azurerm" {
  features {}
}

provider "azuread" {
}

data "azurerm_client_config" "current" {}


resource "azurerm_resource_group" "main" {
  name     = "rg-mcp-lab-${var.yourname}"
  location = var.location
  tags     = var.tags
}

resource "azurerm_container_registry" "main" {
  name                = "acrmcp${var.yourname}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = var.tags
}

resource "azurerm_log_analytics_workspace" "main" {
  name                = "law-mcp-${var.yourname}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = var.tags
}

resource "azurerm_application_insights" "main" {
  name                = "ai-mcp-${var.yourname}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  workspace_id        = azurerm_log_analytics_workspace.main.id
  application_type    = "web"
  tags                = var.tags
}

resource "azurerm_key_vault" "main" {
  name                       = "kv-mcp-${var.yourname}"
  location                   = azurerm_resource_group.main.location
  resource_group_name        = azurerm_resource_group.main.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  enable_rbac_authorization  = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false
  tags                       = var.tags
}

# Grant yourself admin access to manage secrets
resource "azurerm_role_assignment" "kv_admin_self" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Administrator"
  principal_id         = data.azurerm_client_config.current.object_id
}

# Store the three secrets
resource "azurerm_key_vault_secret" "weather_api_key" {
  name         = "WEATHER-API-KEY"
  value        = var.weather_api_key
  key_vault_id = azurerm_key_vault.main.id
  depends_on   = [azurerm_role_assignment.kv_admin_self]
}

resource "azurerm_key_vault_secret" "search_api_key" {
  name         = "SEARCH-API-KEY"
  value        = var.search_api_key
  key_vault_id = azurerm_key_vault.main.id
  depends_on   = [azurerm_role_assignment.kv_admin_self]
}

resource "azurerm_key_vault_secret" "mcp_signing_secret" {
  name         = "MCP-SIGNING-SECRET"
  value        = var.mcp_signing_secret
  key_vault_id = azurerm_key_vault.main.id
  depends_on   = [azurerm_role_assignment.kv_admin_self]
}

resource "azurerm_container_app_environment" "main" {
  name                       = "cae-mcp-${var.yourname}"
  location                   = azurerm_resource_group.main.location
  resource_group_name        = azurerm_resource_group.main.name
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  tags                       = var.tags
}

resource "azurerm_container_app" "mcp_server" {
  name                         = "ca-mcp-${var.yourname}"
  container_app_environment_id = azurerm_container_app_environment.main.id
  resource_group_name          = azurerm_resource_group.main.name
  revision_mode                = "Multiple"
  tags                         = var.tags

  # System-assigned Managed Identity — used to read from Key Vault
  identity {
    type = "SystemAssigned"
  }

  ingress {
    external_enabled = true
    target_port      = 3000
    transport        = "http"

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    # Scale to zero when no requests — min_replicas = 0 means no idle cost
    min_replicas = 0
    max_replicas = 10

    # Scale up when concurrent HTTP requests exceed 10
    http_scale_rule {
      name                = "http-scaler"
      concurrent_requests = 10
    }

    container {
      name   = "mcp-server"
      image  = "${azurerm_container_registry.main.login_server}/mcp-server:latest"
      cpu    = 0.5
      memory = "1Gi"

      # Pass Key Vault URI so the app knows where to fetch secrets
      env {
        name  = "KEY_VAULT_URI"
        value = azurerm_key_vault.main.vault_uri
      }
      env {
        name  = "APPLICATIONINSIGHTS_CONNECTION_STRING"
        value = azurerm_application_insights.main.connection_string
      }

      liveness_probe {
        transport               = "HTTP"
        path                    = "/health"
        port                    = 3000
        initial_delay           = 15
        interval_seconds        = 10
        failure_count_threshold = 3
      }

      readiness_probe {
        transport        = "HTTP"
        path             = "/ready"
        port             = 3000
        interval_seconds = 5
      }
    }
  }

  # Registry credentials — Managed Identity pulls from ACR
  registry {
    server   = azurerm_container_registry.main.login_server
    identity = "System"
  }
}

# Grant Managed Identity: pull images from ACR
resource "azurerm_role_assignment" "acr_pull" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_container_app.mcp_server.identity[0].principal_id
}

# Grant Managed Identity: read secrets from Key Vault
resource "azurerm_role_assignment" "kv_secrets_user" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_container_app.mcp_server.identity[0].principal_id
}

# resource "azurerm_monitor_action_group" "main" {
#   name                = "ag-mcp-${var.yourname}"
#   resource_group_name = azurerm_resource_group.main.name
#   short_name          = "mcplab"
# }

# # Alert when HTTP 5xx error rate exceeds 5%
# resource "azurerm_monitor_metric_alert" "error_rate" {
#   name                = "alert-mcp-error-rate"
#   resource_group_name = azurerm_resource_group.main.name
#   scopes              = [azurerm_container_app.mcp_server.id]
#   severity            = 2
#   frequency           = "PT5M"
#   window_size         = "PT15M"

#   criteria {
#     metric_namespace = "Microsoft.App/containerApps"
#     metric_name      = "Requests"
#     aggregation      = "Total"
#     operator         = "GreaterThan"
#     threshold        = 10
#     dimension {
#       name     = "statusCodeCategory"
#       operator = "Include"
#       values   = ["5xx"]
#     }
#   }

#   action {
#     action_group_id = azurerm_monitor_action_group.main.id
#   }
# }
