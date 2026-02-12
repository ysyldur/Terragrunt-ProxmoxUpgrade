# Terragrunt configuration template for new Proxmox cluster
#
# To create a new cluster configuration:
# 1. Copy this file to clusters/<cluster-name>/terragrunt.hcl
# 2. Replace all <PLACEHOLDER> values with your actual values
# 3. Update the nodes list with your cluster's nodes
# 4. Adjust timeouts and settings as needed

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
  # ============================================
  # REQUIRED: Cluster identification
  # ============================================
  cluster_name = "<CLUSTER_NAME>"  # e.g., "prodCluster", "devCluster"
  
  # ============================================
  # REQUIRED: Node definitions
  # ============================================
  nodes = [
    {
      host_name = "<HOSTNAME_1>"  # e.g., "pve-node-01" or "192.168.1.101"
      ssh_user  = "root"          # Optional: defaults to "root"
    },
    {
      host_name = "<HOSTNAME_2>"
      ssh_user  = "root"          # Optional: defaults to "root"
    },
    {
      host_name = "<HOSTNAME_3>"
      ssh_user  = "root"          # Optional: defaults to "root"
    }
    # Add more nodes as needed
    # Clusters typically have 3+ nodes for quorum
    # Note: SSH port defaults to 22 (standard SSH port)
  ]
  
  # ============================================
  # REQUIRED: Proxmox API configuration
  # ============================================
  # API URL should point to any node in the cluster
  pm_api_url = "<PROXMOX_API_URL>"  # e.g., "https://192.168.1.101:8006/api2/json"
  
  # ============================================
  # Upgrade control settings
  # ============================================
  
  # Enable/disable automatic upgrade
  # Set to false for planning, true for execution
  enable_auto_upgrade = false
  
  # Enable/disable automatic reboot
  # If false, only packages are upgraded without reboot or VM migration
  # You must manually reboot nodes when kernel updates are installed
  auto_reboot = true
  
  # Skip VM migration (DANGER: only for dev/test clusters)
  # If true, VMs will NOT be migrated and may be stopped during reboot
  skip_vm_migration = false
  
  # Number of nodes to upgrade in parallel
  # 1 = sequential (safest)
  # 2+ = parallel (requires sufficient cluster capacity)
  parallel_upgrades = 1
  
  # ============================================
  # Timeout settings
  # ============================================
  
  # Maximum time for system upgrade (seconds)
  # Increase if your nodes have slow internet or many packages
  upgrade_timeout = 3600  # 1 hour
  
  # Maximum time for VM migration (seconds)
  # Increase if you have large VMs or slow storage
  migration_timeout = 1800  # 30 minutes
  
  # Interval to check node availability after reboot (seconds)
  # How often to check if node is back online
  reboot_check_interval = 30
  
  # Maximum time to wait for node to come back after reboot (seconds)
  # Increase if your nodes take long to boot
  max_reboot_wait = 600  # 10 minutes
  
  # ============================================
  # Optional: Advanced settings
  # ============================================
  
  # These settings are inherited from root configuration
  # but can be overridden here if needed:
  
  # proxmox_api_token_id     = "custom_token@pam!custom"
  # proxmox_api_token_secret = "custom-secret"
}

# ============================================
# Usage Instructions
# ============================================
#
# 1. Initialize:
#    cd clusters/<cluster-name>
#    terragrunt init
#
# 2. Plan (dry run):
#    terragrunt plan
#
# 3. Enable auto-upgrade:
#    Edit this file: enable_auto_upgrade = true
#
# 4. Apply:
#    terragrunt apply
#
# 5. Verify:
#    terragrunt output
#    ssh root@<node> "pveversion"
#
# ============================================
# Important Notes
# ============================================
#
# - Always run 'terragrunt plan' before 'apply'
# - Ensure SSH key-based authentication is configured
# - Test on non-production clusters first
# - Verify backups are current before upgrading
# - Monitor the upgrade process actively
# - Keep parallel_upgrades = 1 for production
# - Don't set skip_vm_migration = true in production
#
# For more information, see:
# - README.md for complete documentation
# - QUICKSTART.md for step-by-step guide
# - EXAMPLES.md for common scenarios

