# Outputs for Proxmox cluster upgrade module

output "cluster_name" {
  description = "Name of the upgraded cluster"
  value       = var.cluster_name
}

output "upgrade_status" {
  description = "Status of the upgrade process"
  value = {
    cluster_name      = var.cluster_name
    upgrade_triggered = var.enable_auto_upgrade
    execution_mode    = "sequential"
    timestamp         = timestamp()
  }
}

output "nodes_upgraded" {
  description = "List of nodes that were upgraded"
  value       = [for node in var.nodes : node.host_name]
}

output "upgrade_summary" {
  description = "Summary of the upgrade operation"
  value = {
    cluster           = var.cluster_name
    total_nodes       = length(var.nodes)
    auto_upgrade      = var.enable_auto_upgrade
    auto_reboot       = var.auto_reboot
    migration_enabled = !var.skip_vm_migration
    execution_mode    = "sequential"
  }
}

