# Terragrunt configuration for dc1 cluster

# Include root configuration
include "root" {
  path = find_in_parent_folders("root.hcl")
}

# Use the proxmox-upgrade module
terraform {
  source = "../../modules/proxmox-upgrade"
}

# Cluster-specific inputs
inputs = {
  cluster_name = "dc1"
  
  # Define nodes in the dc1 cluster
  nodes = [
    {
      host_name = "hypersor001"
    },
    {
      host_name = "hypersor002"
    },
    {
      host_name = "hypersor003"
    },
    {
      host_name = "hypersor004"
    }
  ]
  
  # Proxmox API configuration
  pm_api_url = "https://hypersor001.lapin.net:8006/api2/json"  # Replace with actual API URL
  
  # Upgrade settings
  enable_auto_upgrade = true  # Set to true to enable automatic upgrade
  auto_reboot         = true   # Set to false to disable automatic reboot (manual reboot required)
  skip_vm_migration   = false  # Set to true to skip VM migration (NOT RECOMMENDED)
  parallel_upgrades   = 1      # Number of nodes to upgrade in parallel (1 = sequential)
  
  # Timeouts
  upgrade_timeout       = 3600  # 1 hour
  migration_timeout     = 1800  # 30 minutes
  reboot_check_interval = 30
  max_reboot_wait       = 600
}

