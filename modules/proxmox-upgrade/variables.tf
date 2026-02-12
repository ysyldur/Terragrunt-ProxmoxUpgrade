# Variables for Proxmox cluster upgrade module

variable "cluster_name" {
  description = "Name of the Proxmox cluster to upgrade"
  type        = string
}

variable "pm_user" {
  description = "Proxmox user (format: user@realm)"
  type        = string
  sensitive   = true
}

variable "pm_password" {
  description = "Proxmox password"
  type        = string
  sensitive   = true
}

variable "pm_api_url" {
  description = "Proxmox API URL"
  type        = string
}

variable "nodes" {
  description = "List of nodes in the cluster with their details"
  type = list(object({
    host_name = string
    ssh_user  = optional(string, "root")
  }))
}

variable "upgrade_timeout" {
  description = "Timeout for upgrade operations in seconds"
  type        = number
  default     = 3600
}

variable "migration_timeout" {
  description = "Timeout for VM migration operations in seconds"
  type        = number
  default     = 1800
}

variable "reboot_check_interval" {
  description = "Interval to check node availability after reboot in seconds"
  type        = number
  default     = 30
}

variable "max_reboot_wait" {
  description = "Maximum time to wait for node reboot in seconds"
  type        = number
  default     = 600
}

variable "enable_auto_upgrade" {
  description = "Enable automatic upgrade process"
  type        = bool
  default     = false
}

variable "auto_reboot" {
  description = "Enable automatic reboot and VM migration when required. If false, only performs package upgrades without reboot or VM migration"
  type        = bool
  default     = true
}

variable "skip_vm_migration" {
  description = "Skip VM migration (use with caution)"
  type        = bool
  default     = false
}

variable "parallel_upgrades" {
  description = "Number of nodes to upgrade in parallel"
  type        = number
  default     = 1
}

