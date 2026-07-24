variable "yourname" {
  description = "Your name suffix for all resource names. Lowercase, no spaces."
  type        = string
}

variable "location" {
  type    = string
  default = "eastus"
}

variable "weather_api_key" {
  description = "API key for the weather tool. Get a free key at openweathermap.org"
  type        = string
  sensitive   = true
}

variable "search_api_key" {
  description = "API key for web search. Get a free key at api.search.brave.com"
  type        = string
  sensitive   = true
}

variable "mcp_signing_secret" {
  description = "Random secret used to sign MCP session tokens. Generate with: openssl rand -hex 32"
  type        = string
  sensitive   = true
}

variable "tags" {
  type = map(string)
  default = {
    project    = "mcp-lab"
    managed_by = "terraform"
  }
}
