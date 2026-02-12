# Architecture Documentation - Proxmox VE 9 Cluster Upgrade System

Deep dive into the technical architecture, design decisions, and implementation details.

## Table of Contents

1. [System Architecture](#system-architecture)
2. [Component Design](#component-design)
3. [Data Flow](#data-flow)
4. [Execution Model](#execution-model)
5. [State Management](#state-management)
6. [Security Architecture](#security-architecture)
7. [Error Handling & Recovery](#error-handling--recovery)
8. [Performance Considerations](#performance-considerations)
9. [Design Decisions](#design-decisions)
10. [Deployment Patterns](#deployment-patterns)

---

## System Architecture

### Layered Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                     PRESENTATION LAYER                           │
│                                                                   │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │  CLI (Terragrunt Commands)                                │   │
│  │  - terragrunt apply                                        │   │
│  │  - terragrunt plan                                         │   │
│  │  - Helper scripts (./helpers/*)                            │   │
│  └──────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                   ORCHESTRATION LAYER                            │
│                                                                   │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │  Terragrunt (DRY Configuration)                           │   │
│  │  ├── root.hcl (Global settings)                           │   │
│  │  ├── clusters/dc1/terragrunt.hcl                       │   │
│  │  └── clusters/dc2/terragrunt.hcl                       │   │
│  └──────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                    EXECUTION LAYER                               │
│                                                                   │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │  Terraform (State Management & Provisioning)              │   │
│  │  ├── null_resource.upgrade_node (per node)                │   │
│  │  ├── local-exec provisioners                              │   │
│  │  └── outputs (status tracking)                            │   │
│  └──────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                     AUTOMATION LAYER                             │
│                                                                   │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │  Bash Scripts (Operation Implementation)                  │   │
│  │  ├── upgrade.sh (Package management)                      │   │
│  │  ├── check-reboot-required.sh (Detection)                 │   │
│  │  ├── migrate-vms.sh (VM orchestration)                    │   │
│  │  └── generate-report.sh (Reporting)                       │   │
│  └──────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────┐
│                    INFRASTRUCTURE LAYER                          │
│                                                                   │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │  Proxmox VE Cluster                                        │   │
│  │  ├── Corosync (Cluster communication)                     │   │
│  │  ├── pve-manager (Management daemon)                      │   │
│  │  ├── QEMU/KVM (Virtualization)                            │   │
│  │  └── Storage (Shared VM storage)                          │   │
│  └──────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
```

### Network Architecture

```
                        Workstation
                    ┌─────────────────┐
                    │  Terragrunt/    │
                    │  Terraform      │
                    └────────┬────────┘
                             │
                    ┌────────┴─────────┐
                    │                  │
            SSH (22)│          HTTPS (8006)
                    │          Proxmox API
                    │                  │
     ┌──────────────┼──────────────────┼──────────────────┐
     │   Proxmox    │    Cluster       │                   │
     │   Cluster    │    Network       │                   │
     │   Network    │                  │                   │
     │              │                  │                   │
     │  ┌───────────▼──────────┐  ┌───▼──────────────┐    │
     │  │ hypersor001           │  │ hypersor002        │    │
     │  │ ┌─────────┐          │  │ ┌─────────┐      │    │
     │  │ │ SSH     │          │  │ │ SSH     │      │    │
     │  │ │ Daemon  │          │  │ │ Daemon  │      │    │
     │  │ └─────────┘          │  │ └─────────┘      │    │
     │  │ ┌─────────┐          │  │ ┌─────────┐      │    │
     │  │ │ Proxmox │          │  │ │ Proxmox │      │    │
     │  │ │ API     │          │  │ │ API     │      │    │
     │  │ └─────────┘          │  │ └─────────┘      │    │
     │  │ ┌─────┐ ┌─────┐     │  │ ┌─────┐ ┌─────┐  │    │
     │  │ │ VM1 │ │ VM2 │     │  │ │ VM3 │ │ VM4 │  │    │
     │  │ └─────┘ └─────┘     │  │ └─────┘ └─────┘  │    │
     │  └──────────┬───────────┘  └──────────┬───────┘    │
     │             │                         │            │
     │             └────────────┬────────────┘            │
     │                          │                         │
     │                   ┌──────▼──────┐                  │
     │                   │   Shared    │                  │
     │                   │   Storage   │                  │
     │                   │  (Ceph/NFS) │                  │
     │                   └─────────────┘                  │
     │                                                     │
     └─────────────────────────────────────────────────────┘

Legend:
─ Management communication (SSH, HTTPS)
═ VM migration path (Live migration network)
```

### Process Architecture

```
Main Process (Terragrunt)
    │
    ├─ Initialize Backend
    │  └─ Load state from terraform.tfstate
    │
    ├─ Generate provider.tf
    │  ├─ Terraform version constraints
    │  ├─ Provider configurations
    │  └─ Backend configuration
    │
    ├─ Execute Terraform Plan
    │  └─ Determine resources to create/update
    │
    └─ Execute Terraform Apply
       │
       └─ FOR EACH node in cluster
          │
          ├─ Create null_resource.upgrade_node["<node>"]
          │  │
          │  ├─ Provisioner 1: Pre-check
          │  │  └─ SSH: pveversion
          │  │
          │  ├─ Provisioner 2: Upgrade packages
          │  │  └─ Execute: scripts/upgrade.sh
          │  │     ├─ apt update
          │  │     ├─ apt list --upgradable
          │  │     └─ apt dist-upgrade
          │  │
          │  ├─ Provisioner 3: Check reboot required
          │  │  └─ Execute: scripts/check-reboot-required.sh
          │  │     ├─ Check /var/run/reboot-required
          │  │     ├─ Compare kernel versions
          │  │     └─ Check deleted libraries
          │  │
          │  ├─ Provisioner 4: Conditional migration/reboot
          │  │  │
          │  │  └─ IF reboot_required AND auto_reboot
          │  │     │
          │  │     ├─ Execute: scripts/migrate-vms.sh --action migrate-out
          │  │     │  ├─ qm list (enumerate VMs)
          │  │     │  ├─ FOR EACH VM
          │  │     │  │  └─ qm migrate --online
          │  │     │  └─ Save state JSON
          │  │     │
          │  │     ├─ SSH: reboot
          │  │     │
          │  │     ├─ Wait loop (check every 30s)
          │  │     │  └─ UNTIL: SSH connection succeeds
          │  │     │
          │  │     └─ Execute: scripts/migrate-vms.sh --action migrate-back
          │  │        ├─ Read state JSON
          │  │        └─ FOR EACH VM
          │  │           └─ qm migrate --online
          │  │
          │  ├─ Provisioner 5: Final verification
          │  │  └─ SSH: pveversion && pvecm status
          │  │
          │  └─ Provisioner 6: Generate report
          │     └─ Execute: scripts/generate-report.sh
          │        ├─ Read logs
          │        ├─ Query node status
          │        └─ Write report file
          │
          └─ Update Terraform state
```

---

## Component Design

### Terragrunt Layer

#### root.hcl Structure

```hcl
locals {
  # Variable computation
  common_vars = {
    pm_user     = get_env("PM_USER", "")
    pm_password = get_env("PM_PASSWORD", "")
    pm_api_url  = get_env("PM_API_URL", "")
    # Timeout configurations
    upgrade_timeout       = 3600
    migration_timeout     = 1800
    reboot_check_interval = 30
    max_reboot_wait       = 600
  }
}

# State backend configuration
remote_state {
  backend = "local"
  config = {
    path = "${path_relative_to_include()}/terraform.tfstate"
  }
}

# Dynamic provider generation
generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOF
    terraform {
      required_version = ">= 1.12.2"
      backend "local" {}
      required_providers {
        proxmox = { ... }
        null = { ... }
      }
    }
    provider "proxmox" {
      pm_api_url  = var.pm_api_url
      pm_user     = var.pm_user
      pm_password = var.pm_password
    }
  EOF
}

# Merge and pass to children
inputs = merge(local.common_vars, {})
```

**Design Rationale:**

- **DRY Principle**: Define once, use everywhere
- **Environment Separation**: Credentials from environment, not code
- **Provider Abstraction**: Generated providers ensure consistency
- **State Locality**: Each cluster maintains its own state

#### Cluster Configuration

```hcl
# clusters/dc1/terragrunt.hcl

include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "../../modules/proxmox-upgrade"
}

inputs = {
  # Cluster identity
  cluster_name = "dc1"
  
  # Node topology
  nodes = [
    { host_name = "hypersor001" },
    { host_name = "hypersor002" },
    { host_name = "hypersor003" },
    { host_name = "hypersor004" }
  ]
  
  # Cluster-specific API endpoint
  pm_api_url = "https://hypersor001.lapin.net:8006/api2/json"
  
  # Operation flags
  enable_auto_upgrade = false  # Safety: explicit enable required
  auto_reboot         = true   # Default: automatic reboot
  skip_vm_migration   = false  # Default: migrate VMs
  parallel_upgrades   = 1      # Default: sequential
  
  # Overrides (optional)
  upgrade_timeout   = 3600
  migration_timeout = 1800
}
```

**Configuration Philosophy:**

- **Explicit over Implicit**: Upgrades disabled by default
- **Override Capability**: Command-line trumps config file
- **Cluster Isolation**: Each cluster is independent
- **Topology Simplicity**: Minimal node definition (hostname only)

### Terraform Layer

#### Null Resource Pattern

```hcl
resource "null_resource" "upgrade_node" {
  # Conditional resource creation
  for_each = var.enable_auto_upgrade ? local.nodes_map : {}
  
  # Trigger management
  triggers = {
    cluster_name     = var.cluster_name
    node_host_name   = each.value.host_name
    upgrade_trigger  = timestamp()  # Always triggers on apply
    skip_migration   = var.skip_vm_migration
    auto_reboot      = var.auto_reboot
  }
  
  # Execution provisioners (multiple, sequential)
  provisioner "local-exec" { ... }  # Step 1: Pre-check
  provisioner "local-exec" { ... }  # Step 2: Upgrade
  provisioner "local-exec" { ... }  # Step 3: Reboot check
  provisioner "local-exec" { ... }  # Step 4: Verification
  provisioner "local-exec" { ... }  # Step 5: Report
}
```

**Why Null Resources?**

1. **No Infrastructure**: Don't need to manage cloud resources
2. **Trigger-Based**: Execute based on change detection
3. **Local Execution**: Run commands from workstation
4. **State Tracking**: Terraform tracks execution status
5. **Idempotency**: Can be re-run safely

**Alternative Considered:**

- **Real Resources**: Would require managing actual infrastructure (VMs, networks)
  - ❌ Overkill for operation-only tasks
  - ❌ State drift concerns
  - ❌ Dependency management complexity

### Script Layer

#### upgrade.sh Architecture

```bash
#!/bin/bash
# Script: upgrade.sh
# Purpose: Execute system package upgrades

# ┌─────────────────────────────────────┐
# │ 1. INITIALIZATION                    │
# │    - Parse arguments                 │
# │    - Validate parameters             │
# │    - Setup logging                   │
# └─────────────────────────────────────┘
#          │
#          ▼
# ┌─────────────────────────────────────┐
# │ 2. PRE-FLIGHT CHECKS                 │
# │    - Test SSH connectivity           │
# │    - Verify node accessibility       │
# └─────────────────────────────────────┘
#          │
#          ▼
# ┌─────────────────────────────────────┐
# │ 3. PACKAGE LIST UPDATE               │
# │    - apt update                      │
# │    - Handle repo errors              │
# └─────────────────────────────────────┘
#          │
#          ▼
# ┌─────────────────────────────────────┐
# │ 4. UPGRADE ENUMERATION               │
# │    - apt list --upgradable           │
# │    - Count packages                  │
# │    - Log package list                │
# └─────────────────────────────────────┘
#          │
#          ├─ IF count = 0
#          │  └─ EXIT 0 (success, no work)
#          │
#          ├─ IF count > 0
#          │  ▼
#          └─────────────────────────────┐
# ┌─────────────────────────────────────┐│
# │ 5. EXECUTE UPGRADE                   ││
# │    - WITH timeout (if available)     ││
# │      └─ timeout $TIMEOUT apt ...     ││
# │    - WITHOUT timeout (fallback)      ││
# │      └─ apt dist-upgrade             ││
# │    - Handle exit codes               ││
# │      124 = timeout                   ││
# │      0   = success                   ││
# │      *   = error                     ││
# └─────────────────────────────────────┘│
#          │                              │
#          ▼                              │
# ┌─────────────────────────────────────┐│
# │ 6. POST-UPGRADE CLEANUP              ││
# │    - apt autoremove                  ││
# │    - apt autoclean                   ││
# └─────────────────────────────────────┘│
#          │◀──────────────────────────────┘
#          ▼
# ┌─────────────────────────────────────┐
# │ 7. FINALIZATION                      │
# │    - Flush logs                      │
# │    - Exit with status                │
# └─────────────────────────────────────┘
```

**Key Features:**

1. **Timeout Handling**:
   ```bash
   if command -v timeout >/dev/null 2>&1; then
     timeout $TIMEOUT apt dist-upgrade ...
   else
     echo "Warning: timeout not available"
     apt dist-upgrade ...
   fi
   ```

2. **Comprehensive Logging**:
   ```bash
   LOG_FILE="/tmp/proxmox-upgrade-${NODE}.log"
   apt list --upgradable | tee -a "$LOG_FILE"
   ```

3. **Error Propagation**:
   ```bash
   EXIT_CODE=$?
   if [ $EXIT_CODE -eq 124 ]; then
     echo "Error: Timeout"
     exit 1
   fi
   ```

#### check-reboot-required.sh Logic

```bash
#!/bin/bash
# Script: check-reboot-required.sh
# Purpose: Detect reboot necessity

REBOOT_REQUIRED=false
REBOOT_REASON=""

# ┌─────────────────────────────────────┐
# │ METHOD 1: File-Based Detection       │
# └─────────────────────────────────────┘
if ssh $NODE "[ -f /var/run/reboot-required ]"; then
  REBOOT_REQUIRED=true
  REBOOT_REASON="System reboot flag set"
fi

# ┌─────────────────────────────────────┐
# │ METHOD 2: Kernel Version Comparison  │
# └─────────────────────────────────────┘
RUNNING_KERNEL=$(ssh $NODE "uname -r")
INSTALLED_KERNEL=$(ssh $NODE "dpkg -l | grep linux-image-$(uname -r) | ...")

if [ "$RUNNING_KERNEL" != "$INSTALLED_KERNEL" ]; then
  REBOOT_REQUIRED=true
  REBOOT_REASON="Kernel updated from $RUNNING_KERNEL to $INSTALLED_KERNEL"
fi

# ┌─────────────────────────────────────┐
# │ METHOD 3: Deleted Libraries          │
# └─────────────────────────────────────┘
DELETED_LIBS=$(ssh $NODE "lsof | grep '(deleted)' | wc -l")
if [ "$DELETED_LIBS" -gt 10 ]; then
  REBOOT_REQUIRED=true
  REBOOT_REASON="$DELETED_LIBS processes using deleted libraries"
fi

# ┌─────────────────────────────────────┐
# │ OUTPUT                               │
# └─────────────────────────────────────┘
echo $REBOOT_REQUIRED  # stdout: true/false

# Create flag file for report generation
if [ "$REBOOT_REQUIRED" = true ]; then
  echo "$REBOOT_REASON" > "/tmp/proxmox-reboot-${NODE}.flag"
fi
```

**Detection Priority:**

1. System flag (most reliable)
2. Kernel version (critical updates)
3. Deleted libraries (service restarts needed)

#### migrate-vms.sh Flow

```
migrate-vms.sh --action migrate-out
    │
    ├─ Query VMs on source node
    │  └─ ssh $NODE "qm list" | parse VMID
    │
    ├─ FOR EACH VM on node
    │  │
    │  ├─ Get VM details
    │  │  └─ qm config $VMID
    │  │
    │  ├─ Find best target node
    │  │  ├─ Query all cluster nodes
    │  │  ├─ Exclude source node
    │  │  ├─ Check available resources
    │  │  └─ Select node with most free RAM
    │  │
    │  ├─ Perform live migration
    │  │  └─ qm migrate $VMID $TARGET --online
    │  │     ├─ Transfer memory state
    │  │     ├─ Transfer storage (if local)
    │  │     └─ Switch execution
    │  │
    │  └─ Record migration in state
    │     └─ Append to JSON array
    │        {
    │          "vmid": "100",
    │          "name": "web-server",
    │          "original_node": "hypersor001",
    │          "target_node": "hypersor002"
    │        }
    │
    └─ Save state file
       └─ /tmp/proxmox-vm-migration-state-$NODE.json


migrate-vms.sh --action migrate-back
    │
    ├─ Read state file
    │  └─ Parse JSON array
    │
    ├─ FOR EACH migrated VM
    │  │
    │  ├─ Extract original node
    │  │
    │  └─ Migrate back
    │     └─ qm migrate $VMID $ORIGINAL --online
    │
    └─ Clean up state file
       └─ rm /tmp/proxmox-vm-migration-state-$NODE.json
```

**Migration State Format:**

```json
[
  {
    "vmid": "100",
    "name": "web-server",
    "original_node": "hypersor001",
    "target_node": "hypersor002",
    "migration_time": "2025-11-15T10:05:30Z"
  },
  {
    "vmid": "101",
    "name": "database-server",
    "original_node": "hypersor001",
    "target_node": "hypersor003",
    "migration_time": "2025-11-15T10:07:15Z"
  }
]
```

**Node Selection Algorithm:**

```bash
# Simplified example
select_target_node() {
  local source_node=$1
  local best_node=""
  local max_free_memory=0
  
  # Get all cluster nodes
  nodes=$(pvecm nodes | grep "online" | awk '{print $1}')
  
  for node in $nodes; do
    # Skip source node
    [ "$node" = "$source_node" ] && continue
    
    # Get free memory
    free_mem=$(ssh $node "free -m | grep Mem | awk '{print \$7}'")
    
    # Track best option
    if [ $free_mem -gt $max_free_memory ]; then
      max_free_memory=$free_mem
      best_node=$node
    fi
  done
  
  echo $best_node
}
```

---

## Data Flow

### Complete Upgrade Cycle

```
User Command
    │
    └─▶ terragrunt apply -var="enable_auto_upgrade=true"
           │
           ▼
    ┌────────────────────┐
    │ Terragrunt         │
    │ ├─ Load root.hcl   │
    │ ├─ Load cluster    │
    │ └─ Generate        │
    │    provider.tf     │
    └──────┬─────────────┘
           │
           ▼
    ┌────────────────────┐
    │ Terraform Init     │
    │ ├─ Download        │
    │ │  providers       │
    │ └─ Initialize      │
    │    backend         │
    └──────┬─────────────┘
           │
           ▼
    ┌────────────────────┐
    │ Terraform Plan     │
    │ ├─ Evaluate        │
    │ │  variables       │
    │ ├─ Check           │
    │ │  enable_auto     │
    │ │  _upgrade        │
    │ └─ Calculate       │
    │    changes         │
    └──────┬─────────────┘
           │
           ▼
    ┌────────────────────┐
    │ Terraform Apply    │
    │ FOR EACH node:     │
    │                    │
    │ ┌────────────────┐ │
    │ │ Pre-Check      │ │
    │ └───────┬────────┘ │
    │         │          │
    │         ▼          │
    │ ┌────────────────┐ │
    │ │ upgrade.sh     │ │◀─── apt update
    │ │                │ │     apt dist-upgrade
    │ └───────┬────────┘ │     Logs to /tmp/
    │         │          │
    │         ▼          │
    │ ┌────────────────┐ │
    │ │ check-reboot   │ │◀─── Check /var/run/
    │ │ -required.sh   │ │     Compare kernels
    │ └───────┬────────┘ │     Create flag file
    │         │          │
    │    ┌────┴─────┐    │
    │    │          │    │
    │  REBOOT    NO REBOOT
    │  NEEDED    NEEDED  │
    │    │          │    │
    │    │          └────┼───▶ Skip to
    │    │               │     Verification
    │    ▼               │
    │ ┌────────────────┐ │
    │ │ migrate-vms.sh │ │
    │ │ migrate-out    │ │◀─── qm list
    │ └───────┬────────┘ │     qm migrate
    │         │          │     Save state JSON
    │         ▼          │
    │ ┌────────────────┐ │
    │ │ SSH: reboot    │ │◀─── Reboot command
    │ └───────┬────────┘ │
    │         │          │
    │         ▼          │
    │ ┌────────────────┐ │
    │ │ Wait Loop      │ │◀─── Poll SSH
    │ │ (max 600s)     │ │     Every 30s
    │ └───────┬────────┘ │
    │         │          │
    │         ▼          │
    │ ┌────────────────┐ │
    │ │ migrate-vms.sh │ │
    │ │ migrate-back   │ │◀─── Read state JSON
    │ └───────┬────────┘ │     qm migrate
    │         │          │     Delete state
    │         ▼          │
    │ ┌────────────────┐ │
    │ │ Verification   │ │◀─── pveversion
    │ └───────┬────────┘ │     pvecm status
    │         │          │
    │         ▼          │
    │ ┌────────────────┐ │
    │ │ generate-      │ │◀─── Read logs
    │ │ report.sh      │ │     Query cluster
    │ └───────┬────────┘ │     Write report
    │         │          │
    └─────────┼──────────┘
              │
              ▼
    ┌────────────────────┐
    │ Terraform State    │
    │ Update             │
    │ ├─ execution_time  │
    │ ├─ upgrade_status  │
    │ └─ nodes_upgraded  │
    └──────┬─────────────┘
           │
           ▼
    ┌────────────────────┐
    │ User Output        │
    │ ├─ Console logs    │
    │ └─ Report files    │
    └────────────────────┘
```

### State File Interactions

```
Terraform State (.tfstate)
    ├─ Cluster metadata
    ├─ Node resources
    │  └─ null_resource.upgrade_node["node"]
    │     ├─ id
    │     ├─ triggers
    │     └─ timestamps
    └─ Outputs
       ├─ cluster_name
       ├─ upgrade_status
       └─ upgrade_summary

Temporary State Files (/tmp/)
    ├─ proxmox-upgrade-<node>.log
    │  └─ Package upgrade details
    │
    ├─ proxmox-reboot-<node>.flag
    │  └─ Reboot reason string
    │
    ├─ proxmox-vm-migration-state-<node>.json
    │  └─ VM migration mappings
    │
    └─ proxmox-upgrade-reports/
       └─ upgrade-report-<node>.txt
          └─ Final summary report
```

---

## Execution Model

### Sequential Node Processing

```
Cluster with 4 nodes
    │
    ├─ Node 1 ────────────────────────────────▶ Complete
    │  └─ Drain → Upgrade → Reboot → Restore
    │                                            │
    ├─ Node 2 ───────────────────────────────────────▶ Complete
    │  └─ Drain → Upgrade → Reboot → Restore          │
    │                                                   │
    ├─ Node 3 ────────────────────────────────────────────▶ Complete
    │  └─ Drain → Upgrade → Reboot → Restore               │
    │                                                        │
    └─ Node 4 ─────────────────────────────────────────────────▶ Complete
       └─ Drain → Upgrade → Reboot → Restore

Timeline:
[──────────────────────────────────────────────────────────────▶
 0min     30min    60min    90min    120min   150min   180min
```

**Why Sequential?**

1. **Quorum Maintenance**: Always maintain cluster majority
2. **Resource Availability**: Ensure capacity for VM migrations
3. **Failure Isolation**: Easier to identify and recover from issues
4. **Predictable Behavior**: Consistent upgrade patterns

### Parallel Processing (Optional)

```
parallel_upgrades = 2

Cluster with 4 nodes
    │
    ├─ Node 1 ──────────────────▶ Complete
    │  └─ Drain → Upgrade → ...    │
    │                               │
    ├─ Node 2 ──────────────────▶ Complete
    │  └─ Drain → Upgrade → ...
    │  (Parallel with Node 1)
    │
    ├─ Node 3 ───────────────────────────▶ Complete
    │  └─ Drain → Upgrade → ...            │
    │                                       │
    └─ Node 4 ───────────────────────────▶ Complete
       └─ Drain → Upgrade → ...
       (Parallel with Node 3)
```

**Risks:**

- ⚠️ Quorum loss if > half nodes fail
- ⚠️ Resource exhaustion for VM migrations
- ⚠️ Complex failure recovery

**Recommendation:** Keep `parallel_upgrades = 1` unless cluster has 6+ nodes

---

## State Management

### Terraform State Schema

```json
{
  "version": 4,
  "terraform_version": "1.12.2",
  "serial": 5,
  "lineage": "abc123...",
  "outputs": {
    "cluster_name": {
      "value": "dc1",
      "type": "string"
    },
    "upgrade_status": {
      "value": {
        "hypersor001": {
          "host_name": "hypersor001",
          "upgrade_triggered": true,
          "timestamp": "2025-11-15T10:00:00Z"
        }
      },
      "type": ["map", "object"]
    }
  },
  "resources": [
    {
      "mode": "managed",
      "type": "null_resource",
      "name": "upgrade_node",
      "each": "map",
      "instances": [
        {
          "index_key": "hypersor001",
          "schema_version": 0,
          "attributes": {
            "id": "8762548572859265",
            "triggers": {
              "cluster_name": "dc1",
              "node_host_name": "hypersor001",
              "upgrade_trigger": "2025-11-15T10:00:00Z"
            }
          }
        }
      ]
    }
  ]
}
```

### State Locking

**Local Backend:**
```
clusters/dc1/
├── terraform.tfstate
└── .terraform/
    └── terraform.tfstate.lock.info  # Lock file
```

**Lock Acquisition:**
1. Terragrunt starts operation
2. Creates lock file with PID and timestamp
3. Performs operation
4. Releases lock on completion

**Race Condition Prevention:**
- Only one Terragrunt process per cluster
- Prevents concurrent modifications
- Automatic timeout after 10 minutes

---

## Security Architecture

### Authentication Flow

```
┌─────────────────────────────────────────────────────────┐
│ Workstation                                              │
│                                                           │
│ ┌──────────────┐      ┌──────────────┐                  │
│ │ .env file    │      │ ssh-agent    │                  │
│ │              │      │              │                  │
│ │ PM_USER      │      │ ┌──────────┐ │                  │
│ │ PM_PASSWORD  │      │ │ id_rsa   │ │                  │
│ │ PM_API_URL   │      │ │ (loaded) │ │                  │
│ └──────┬───────┘      │ └──────────┘ │                  │
│        │              └──────┬───────┘                  │
│        │                     │                          │
└────────┼─────────────────────┼──────────────────────────┘
         │                     │
         │ HTTPS API           │ SSH
         │ (port 8006)         │ (port 22)
         │                     │
┌────────▼─────────────────────▼──────────────────────────┐
│ Proxmox Node                                             │
│                                                           │
│ ┌──────────────┐      ┌──────────────┐                  │
│ │ Proxmox API  │      │ SSH Daemon   │                  │
│ │              │      │              │                  │
│ │ ✓ Validate   │      │ ✓ Check      │                  │
│ │   user@realm │      │   authorized │                  │
│ │ ✓ Verify     │      │   _keys      │                  │
│ │   password   │      │ ✓ Grant      │                  │
│ │ ✓ Issue      │      │   shell      │                  │
│ │   ticket     │      │   access     │                  │
│ └──────────────┘      └──────────────┘                  │
└─────────────────────────────────────────────────────────┘
```

### Credential Isolation

```
Environment Variables (Runtime)
    ├─ PM_USER
    ├─ PM_PASSWORD
    └─ PM_API_URL
          │
          └──▶ Passed to Terraform as input variables
                │
                ├─ Marked as sensitive = true
                │  └─ Redacted in logs and output
                │
                └─ Used only in provider configuration
                   └─ Never written to state file (provider handles)

SSH Keys
    ├─ Private key (~/.ssh/id_rsa)
    │  └─ Permissions: 600 (owner read/write only)
    │     Never in code, never in state
    │
    └─ Loaded into ssh-agent
       └─ Agent manages key usage
          ├─ No explicit key paths in commands
          └─ Compatible with hardware tokens
```

### Network Security

**Firewall Rules (Proxmox):**

```
# Management access
allow tcp 22 from workstation_ip  # SSH
allow tcp 8006 from workstation_ip  # Proxmox API

# Cluster communication
allow all from cluster_subnet  # Corosync, storage, migration

# Default deny
deny all
```

**TLS Considerations:**

```hcl
provider "proxmox" {
  pm_tls_insecure = true  # ← Development/testing only
  # For production:
  # pm_tls_insecure = false
  # Requires valid TLS certificate on Proxmox
}
```

---

## Error Handling & Recovery

### Error Handling Strategy

```
┌───────────────────────────────────────────────────────┐
│ Error Classification                                   │
│                                                         │
│ ┌────────────────────────────────────────────────┐   │
│ │ 1. PRE-FLIGHT ERRORS (fail fast)                │   │
│ │    - SSH connection failure                      │   │
│ │    - Missing dependencies                        │   │
│ │    - Invalid credentials                         │   │
│ │    └─▶ EXIT immediately with error               │   │
│ └────────────────────────────────────────────────┘   │
│                                                         │
│ ┌────────────────────────────────────────────────┐   │
│ │ 2. OPERATION ERRORS (retry/skip)                │   │
│ │    - VM migration failure                        │   │
│ │    - Temporary network issue                     │   │
│ │    - Timeout                                     │   │
│ │    └─▶ LOG error, attempt next VM/node          │   │
│ └────────────────────────────────────────────────┘   │
│                                                         │
│ ┌────────────────────────────────────────────────┐   │
│ │ 3. DEGRADED OPERATIONS (warn/continue)          │   │
│ │    - Missing timeout command                     │   │
│ │    - Non-critical tool unavailable               │   │
│ │    └─▶ WARN user, continue with fallback        │   │
│ └────────────────────────────────────────────────┘   │
└───────────────────────────────────────────────────────┘
```

### Recovery Procedures

**Scenario 1: Node doesn't return after reboot**

```bash
# Manual intervention required

# 1. Check node console (physical or virtual)
# Look for:
#   - Kernel panic
#   - Filesystem errors
#   - Network configuration issues

# 2. If node is accessible but SSH fails
systemctl restart sshd

# 3. If network is misconfigured
nano /etc/network/interfaces
systemctl restart networking

# 4. Once node is back
# Terraform will have timed out, but VMs are safe on other nodes
# Manually migrate VMs back:
cat /tmp/proxmox-vm-migration-state-hypersor001.json
qm migrate 100 hypersor001 --online
qm migrate 101 hypersor001 --online
```

**Scenario 2: VM migration fails mid-upgrade**

```bash
# VMs that failed to migrate remain on source node

# Option A: Complete upgrade without migration
# Set skip_vm_migration = true temporarily
terragrunt apply -var="enable_auto_upgrade=true" -var="skip_vm_migration=true"

# Option B: Manual migration
# Identify stuck VMs
ssh hypersor001 "qm list"

# Migrate manually
qm migrate 100 hypersor002 --online

# Then retry upgrade
terragrunt apply -var="enable_auto_upgrade=true"
```

**Scenario 3: Terraform state corruption**

```bash
# Backup current state
cp terraform.tfstate terraform.tfstate.backup

# Option A: Pull clean state
terragrunt state pull > clean.tfstate

# Option B: Rebuild state
terragrunt state rm 'null_resource.upgrade_node["hypersor001"]'
terragrunt apply  # Recreates resource

# Option C: Manual state edit (last resort)
nano terraform.tfstate
terragrunt state push terraform.tfstate
```

---

## Performance Considerations

### Bottlenecks

1. **VM Migration Speed**
   - Dependent on: Storage I/O, Network bandwidth, VM memory size
   - Typical: 1-5 minutes per VM
   - Optimization: Use 10GbE migration network

2. **Package Download**
   - Dependent on: Internet connection, Debian mirror speed
   - Typical: 5-15 minutes
   - Optimization: Use local APT mirror

3. **Node Reboot**
   - Dependent on: Hardware, BIOS/UEFI, Filesystem checks
   - Typical: 2-5 minutes
   - No optimization available

### Scalability

**Single Cluster:**
- Tested with: 4 nodes
- Theoretical max: 50+ nodes (Corosync limit)
- Sequential processing: ~30 min/node
- Cluster time: nodes × 30 minutes

**Multiple Clusters:**
- No theoretical limit
- Each cluster is independent
- Can be upgraded in parallel with `terragrunt run-all`

**Optimization Strategies:**

1. **Parallel Upgrades** (use cautiously):
   ```hcl
   parallel_upgrades = 2  # For 6+ node clusters
   ```

2. **Faster Mirrors**:
   ```bash
   # On Proxmox nodes
   nano /etc/apt/sources.list
   # Use geographically closer mirror
   ```

3. **Dedicated Migration Network**:
   ```
   # 10GbE network for migrations
   # Separate from management network
   ```

---

## Design Decisions

### Why Terragrunt Instead of Pure Terraform?

| Aspect | Terraform Alone | Terragrunt |
|--------|----------------|-----------|
| **Configuration** | Duplicate configs per cluster | DRY - shared root config |
| **Provider Management** | Manual per module | Auto-generated |
| **Variable Passing** | Complex `-var-file` chains | Automatic merging |
| **State Management** | Manual configuration | Automatic per cluster |
| **Multi-Cluster** | Complex orchestration | Built-in `run-all` |

**Decision**: Terragrunt reduces boilerplate and improves maintainability

### Why Bash Scripts Instead of Python/Go?

| Consideration | Bash | Python/Go |
|---------------|------|-----------|
| **Dependencies** | None (built-in) | Requires installation |
| **Proxmox Tools** | Direct CLI access | Requires API library |
| **SSH Integration** | Native | Requires paramiko/ssh lib |
| **Learning Curve** | Low for sysadmins | Moderate |
| **Maintenance** | Simple scripts | Compiled binaries |

**Decision**: Bash is most pragmatic for Proxmox operations

### Why Null Resources Instead of External Providers?

| Approach | Null Resource | External Provider |
|----------|--------------|-------------------|
| **Simplicity** | Built-in Terraform | Custom development |
| **Flexibility** | Execute any command | Limited to provider API |
| **State Management** | Native | Complex |
| **Triggers** | Simple timestamp | Custom logic |

**Decision**: Null resources are sufficient and simpler

### Why Local State Instead of Remote?

| State Type | Local | Remote (S3/TF Cloud) |
|------------|-------|---------------------|
| **Setup Complexity** | None | S3 bucket + IAM |
| **Cost** | Free | $0.023/GB-month |
| **Speed** | Instant | Network latency |
| **Collaboration** | Single operator | Team support |
| **Lock Management** | File-based | DynamoDB required |

**Decision**: Local is adequate for single-operator use. Can migrate to remote if team grows.

---

## Deployment Patterns

### Pattern 1: Single Operator Workstation

```
Operator Workstation
    ├─ proxmoxUpgrade/ (project)
    ├─ .env (credentials)
    └─ ~/.ssh/id_rsa (SSH key)
           │
           └─▶ SSH to all nodes
           └─▶ Manage all clusters
```

**Use Case:**
- Individual sysadmin
- Small deployment (2-3 clusters)
- Direct workstation access

### Pattern 2: Jump Host / Bastion

```
Internet
    │
    ▼
Bastion Host
    ├─ proxmoxUpgrade/
    └─ SSH keys loaded
           │
           └─────▶ Private Network
                      ├─ Cluster 1 (dc1)
                      └─ Cluster 2 (dc2)
```

**Configuration:**

```bash
# On bastion
ssh-add ~/.ssh/id_rsa
eval $(ssh-agent -s)

# SSH config for forwarding
Host bastion
  HostName bastion.example.com
  ForwardAgent yes

Host hypersor*
  ProxyJump bastion
```

**Use Case:**
- Secure environment
- Clusters in private network
- Centralized management

### Pattern 3: CI/CD Pipeline

```
GitLab CI / GitHub Actions
    │
    ├─ On: push to main
    ├─ Environment: secrets from vault
    │
    └─▶ Run: terragrunt apply
           ├─ Cluster: production
           └─ Auto-approve: true (with caution!)
```

**GitLab CI Example:**

```yaml
# .gitlab-ci.yml
upgrade-proxmox:
  stage: deploy
  only:
    - schedules  # Run on schedule only
  script:
    - eval $(ssh-agent -s)
    - ssh-add <(echo "$SSH_PRIVATE_KEY")
    - export PM_USER="$PROXMOX_USER"
    - export PM_PASSWORD="$PROXMOX_PASSWORD"
    - export PM_API_URL="$PROXMOX_API_URL"
    - cd clusters/dc1
    - terragrunt apply -var="enable_auto_upgrade=true" -auto-approve
  artifacts:
    paths:
      - /tmp/proxmox-upgrade-reports/
```

**Use Case:**
- Automated weekly/monthly upgrades
- Scheduled maintenance windows
- Audit trail via Git history

### Pattern 4: Multi-Datacenter

```
Region 1 (us-east)
    ├─ dc1-east
    └─ dc2-east

Region 2 (eu-west)
    ├─ dc1-west
    └─ dc2-west

Orchestration:
    ├─ Upgrade Region 1 (sequential)
    ├─ Verify applications
    └─ Upgrade Region 2 (sequential)
```

**Orchestration Script:**

```bash
#!/bin/bash
# upgrade-all-regions.sh

regions=("us-east" "eu-west")

for region in "${regions[@]}"; do
  echo "Upgrading region: $region"
  
  cd "clusters/${region}-dc1"
  terragrunt apply -var="enable_auto_upgrade=true" -auto-approve
  
  cd "../${region}-dc2"
  terragrunt apply -var="enable_auto_upgrade=true" -auto-approve
  
  echo "✅ Completed $region"
  echo "⏳ Waiting 1 hour before next region..."
  sleep 3600
done
```

---

## Conclusion

This architecture provides:

- ✅ **Robust Automation**: Multi-layer error handling
- ✅ **Zero Downtime**: Intelligent VM orchestration
- ✅ **Scalability**: From single cluster to enterprise
- ✅ **Security**: Multi-factor authentication model
- ✅ **Flexibility**: Command-line overrides, extensible scripts
- ✅ **Maintainability**: Clear separation of concerns
- ✅ **Observability**: Comprehensive logging and reporting

**Design Philosophy:**

> "Make the simple things simple, and the complex things possible"

The architecture balances **automation** with **control**, **safety** with **efficiency**, and **simplicity** with **power**.

---

*For implementation details, see [PROJECT_OVERVIEW.md](PROJECT_OVERVIEW.md)*
*For practical usage, see [QUICKSTART.md](QUICKSTART.md)*
*For general information, see [README.md](README.md)*

