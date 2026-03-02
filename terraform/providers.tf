locals {
  proxmox_endpoint_trimmed = trimsuffix(var.proxmox_endpoint, "/")
  proxmox_api_url          = endswith(local.proxmox_endpoint_trimmed, "/api2/json") ? local.proxmox_endpoint_trimmed : "${local.proxmox_endpoint_trimmed}/api2/json"
}

provider "proxmox" {
  pm_api_url          = local.proxmox_api_url
  pm_api_token_id     = var.proxmox_api_token_id
  pm_api_token_secret = var.proxmox_api_token_secret
  pm_tls_insecure     = var.proxmox_tls_insecure
}

provider "local" {}
