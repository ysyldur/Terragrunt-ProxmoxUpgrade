# Root Terragrunt configuration
# This file orchestrates the upgrade process across all Proxmox clusters

locals {
  # Common configuration for all clusters
  common_vars = {
    pm_user      = get_env("PM_USER", "")
    pm_password  = get_env("PM_PASSWORD", "")
    pm_api_url   = get_env("PM_API_URL", "")
    
    # Upgrade settings
    upgrade_timeout        = 3600  # 1 hour timeout for upgrades
    migration_timeout      = 1800  # 30 minutes for VM migrations
    reboot_check_interval  = 30    # Check every 30 seconds after reboot
    max_reboot_wait        = 600   # Maximum 10 minutes wait for reboot
  }
}

# Remote state configuration (adjust based on your backend)
remote_state {
  backend = "local"
  config = {
    path = "${path_relative_to_include()}/terraform.tfstate"
  }
}

# Generate provider configuration for all child modules
generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOF
terraform {
  required_version = ">= 1.12.2"
  
  backend "local" {}
  
  required_providers {
    proxmox = {
      source  = "Telmate/proxmox"
      version = "3.0.2-rc05"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.0"
    }
  }
}

provider "proxmox" {
  pm_api_url      = var.pm_api_url
  pm_user         = var.pm_user
  pm_password     = var.pm_password
  pm_tls_insecure = true
}
EOF
}

# Inputs that will be passed to all child configurations
inputs = merge(
  local.common_vars,
  {}
)
