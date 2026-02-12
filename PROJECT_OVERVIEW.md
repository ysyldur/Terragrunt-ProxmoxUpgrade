# Project Overview - Proxmox VE 9 Cluster Upgrade Automation

Comprehensive technical overview of the automated Proxmox cluster upgrade system.

## Table of Contents

1. [Project Goals](#project-goals)
2. [Architecture Overview](#architecture-overview)
3. [Technology Stack](#technology-stack)
4. [Core Concepts](#core-concepts)
5. [Upgrade Workflow](#upgrade-workflow)
6. [Component Details](#component-details)
7. [State Management](#state-management)
8. [Security Model](#security-model)
9. [Error Handling](#error-handling)
10. [Extensibility](#extensibility)

---

## Project Goals

### Primary Objectives

1. **Zero-Downtime Upgrades**
   - Achieve system updates without VM interruption
   - Live migrate VMs before node maintenance
   - Restore VMs to maintain cluster balance

2. **Intelligent Automation**
   - Detect when reboots are actually necessary
   - Skip unnecessary reboots for user-space updates
   - Sequential node processing to maintain quorum

3. **Multi-Cluster Management**
   - Manage unlimited Proxmox clusters
   - Consistent configuration across clusters
   - Selective cluster upgrades

4. **Safety and Reliability**
   - Fail-safe defaults (upgrades disabled by default)
   - Comprehensive error handling
   - Detailed logging and reporting

5. **Operational Flexibility**
   - Command-line overrides for one-time operations
   - Individual node targeting
   - Optional automatic reboot control

### Non-Goals

- ❌ Real-time monitoring/dashboards (use Proxmox Web UI)
- ❌ Backup management (use Proxmox Backup Server)
- ❌ VM provisioning (out of scope)
- ❌ Cluster creation/destruction (management only)

---

## Architecture Overview

### High-Level Design

```
┌─────────────────────────────────────────────────────────────────┐
│                         Workstation                              │
│                                                                   │
│  ┌───────────────┐      ┌────────────────┐                      │
│  │  Terragrunt   │─────▶│   Terraform    │                      │
│  │  Orchestrator │      │   Execution    │                      │
│  └───────────────┘      └────────────────┘                      │
│         │                       │                                │
│         │                       ▼                                │
│         │              ┌─────────────────┐                       │
│         │              │ Bash Scripts    │                       │
│         │              │ (via local-exec)│                       │
│         │              └─────────────────┘                       │
│         │                       │                                │
└─────────┼───────────────────────┼────────────────────────────────┘
          │                       │
          │ SSH                   │ SSH & API
          │                       │
          ▼                       ▼
┌─────────────────────────────────────────────────────────────────┐
│                     Proxmox VE 9 Cluster                         │
│                                                                   │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌──────────┐        │
│  │  Node 1  │  │  Node 2  │  │  Node 3  │  │  Node 4  │        │
│  │          │  │          │  │          │  │          │        │
│  │ ┌──┐┌──┐│  │ ┌──┐┌──┐│  │ ┌──┐┌──┐│  │ ┌──┐┌──┐│        │
│  │ │VM││VM││  │ │VM││VM││  │ │VM││VM││  │ │VM││VM││        │
│  │ └──┘└──┘│  │ └──┘└──┘│  │ └──┘└──┘│  │ └──┘└──┘│        │
│  └──────────┘  └──────────┘  └──────────┘  └──────────┘        │
│                                                                   │
│  Shared Storage: VMs can migrate between nodes                   │
└─────────────────────────────────────────────────────────────────┘
```

### Component Hierarchy

```
root.hcl (Global Configuration)
    │
    ├─── clusters/dc1/terragrunt.hcl
    │         │
    │         └─── modules/proxmox-upgrade/
    │                   ├── main.tf
    │                   ├── variables.tf
    │                   ├── outputs.tf
    │                   └── scripts/
    │                         ├── upgrade.sh
    │                         ├── check-reboot-required.sh
    │                         ├── migrate-vms.sh
    │                         └── generate-report.sh
    │
    └─── clusters/dc2/terragrunt.hcl
              │
              └─── modules/proxmox-upgrade/ (same as above)
```

---

## Technology Stack

### Infrastructure as Code

| Component | Version | Purpose |
|-----------|---------|---------|
| **Terragrunt** | >= 0.50.0 | Orchestration layer, DRY configuration |
| **Terraform** | >= 1.12.2 | Infrastructure provisioning engine |
| **Proxmox Provider** | 3.0.2-rc05 | Terraform provider for Proxmox API |
| **Null Provider** | ~> 3.0 | Local execution provisioner |

### Scripting & Utilities

| Tool | Purpose |
|------|---------|
| **Bash** | Automation scripts for Proxmox operations |
| **SSH** | Remote command execution on nodes |
| **jq** | JSON parsing for VM data and state files |
| **curl** (optional) | API testing and troubleshooting |

### Proxmox Stack

| Component | Version | Purpose |
|-----------|---------|---------|
| **Proxmox VE** | 9.x | Virtualization platform |
| **Debian** | 13 (Trixie) | Base operating system |
| **Corosync** | Included | Cluster membership and communication |
| **pve-manager** | 9.0.11+ | Proxmox management daemon |

---

## Core Concepts

### 1. Infrastructure as Code (IaC)

All cluster configurations are declarative code:

```hcl
# Desired state
inputs = {
  cluster_name = "dc1"
  nodes = [
    { host_name = "hypersor001" },
    { host_name = "hypersor002" }
  ]
}
```

**Benefits:**
- Version controlled configuration
- Reproducible deployments
- Audit trail of changes
- Easy rollback capability

### 2. DRY Principle (Don't Repeat Yourself)

Terragrunt eliminates configuration duplication:

```
root.hcl (common settings)
    ├── Applied to all clusters
    ├── Provider configuration
    └── Global variables

clusters/*/terragrunt.hcl (cluster-specific)
    └── Overrides and extensions only
```

### 3. Null Resources

Uses `null_resource` for operation triggers:

```hcl
resource "null_resource" "upgrade_node" {
  for_each = var.enable_auto_upgrade ? local.nodes_map : {}
  
  triggers = {
    node_host_name = each.value.host_name
    upgrade_trigger = timestamp()
  }
  
  provisioner "local-exec" {
    command = "..."  # Executes bash scripts
  }
}
```

**Why null resources?**
- No actual infrastructure to manage
- Trigger-based execution
- Local command execution
- State tracking without cloud resources

### 4. SSH Agent Authentication

Secure, key-based authentication:

```
Workstation                Proxmox Node
    │                           │
    │ ssh-agent                 │
    │   └── id_rsa (loaded)     │
    │                           │
    │ ─────SSH connection─────▶ │
    │   (no key in command)     │
    │                           │
    │ ◀────authenticated────────│
```

**Benefits:**
- No private keys in configuration
- Secure credential storage
- Compatible with hardware keys (YubiKey, etc.)
- Easy multi-key management

### 5. Idempotent Operations

Scripts can be run multiple times safely:

- Re-running upgrades on current system = no changes
- Migration scripts check current state first
- Reboot checks verify actual necessity

---

## Upgrade Workflow

### Detailed Step-by-Step Process

```
┌─────────────────────────────────────────────────────────────┐
│ 1. PRE-CHECK                                                 │
│    - Verify node SSH accessibility                           │
│    - Check current PVE version                               │
│    - Validate cluster membership                             │
└─────────────────┬───────────────────────────────────────────┘
                  │
                  ▼
┌─────────────────────────────────────────────────────────────┐
│ 2. PACKAGE UPGRADE                                           │
│    - apt update (refresh package lists)                      │
│    - apt list --upgradable (identify packages)               │
│    - apt dist-upgrade -y (perform upgrade)                   │
│    - Log all packages upgraded                               │
└─────────────────┬───────────────────────────────────────────┘
                  │
                  ▼
┌─────────────────────────────────────────────────────────────┐
│ 3. REBOOT DETECTION                                          │
│    - Check /var/run/reboot-required                          │
│    - Detect kernel updates (compare versions)                │
│    - Identify processes using deleted libraries              │
│    - Set reboot flag if necessary                            │
└─────────────────┬───────────────────────────────────────────┘
                  │
           ┌──────┴──────┐
           │             │
      REBOOT         NO REBOOT
      REQUIRED       REQUIRED
           │             │
           ▼             ▼
┌────────────────┐  ┌─────────────────────────────────┐
│ 4a. MIGRATE    │  │ 4b. SKIP TO VERIFICATION        │
│     VMs OUT    │  │     (Zero Downtime!)            │
│                │  │                                 │
│ IF auto_reboot │  └─────────────────────────────────┘
│ = true:        │
│ - List VMs     │
│ - Find targets │
│ - Migrate each │
│ - Save state   │
└───────┬────────┘
        │
        ▼
┌────────────────┐
│ 5. REBOOT NODE │
│    - Execute   │
│    - Wait      │
│    - Verify    │
└───────┬────────┘
        │
        ▼
┌────────────────┐
│ 6. RESTORE VMs │
│    - Read state│
│    - Migrate   │
│      back      │
└───────┬────────┘
        │
        └──────┬─────────────────────────────────────┐
               │                                     │
               ▼                                     ▼
┌─────────────────────────────────────────────────────────────┐
│ 7. VERIFICATION                                              │
│    - Check PVE version                                       │
│    - Verify cluster status                                   │
│    - Confirm node health                                     │
└─────────────────┬───────────────────────────────────────────┘
                  │
                  ▼
┌─────────────────────────────────────────────────────────────┐
│ 8. REPORT GENERATION                                         │
│    - Collect upgrade data                                    │
│    - Format report                                           │
│    - Save to /tmp/proxmox-upgrade-reports/                   │
└─────────────────────────────────────────────────────────────┘
```

### Conditional Logic

**Key Decision Points:**

1. **Enable Auto Upgrade?**
   - `false` → No resources created, no execution
   - `true` → Proceed with upgrade

2. **Reboot Required?**
   - `true` → Migrate VMs, reboot, restore
   - `false` → Skip directly to verification

3. **Auto Reboot Enabled?**
   - `true` → Automatic VM migration and reboot
   - `false` → Stop after upgrade, print manual instructions

4. **Skip VM Migration?**
   - `false` → Migrate VMs (recommended)
   - `true` → Reboot without migration (⚠️ VMs interrupted)

---

## Component Details

### Root Configuration (`root.hcl`)

**Purpose:** Global settings and provider generation

**Key Functions:**

1. **Environment Variable Loading**
   ```hcl
   locals {
     common_vars = {
       pm_user     = get_env("PM_USER", "")
       pm_password = get_env("PM_PASSWORD", "")
     }
   }
   ```

2. **Provider Generation**
   - Creates `provider.tf` in each module
   - Configures Terraform version constraints
   - Sets up Proxmox and null providers

3. **State Management**
   - Configures local backend
   - State file location per cluster

4. **Common Variables**
   - Timeouts
   - Check intervals
   - Default behaviors

### Cluster Configuration (`clusters/*/terragrunt.hcl`)

**Purpose:** Cluster-specific settings

**Includes:**
- Cluster name
- Node list (hostnames)
- API URL
- Upgrade flags
- Timeout overrides

**Example:**
```hcl
inputs = {
  cluster_name = "dc1"
  nodes = [
    { host_name = "hypersor001" },
    { host_name = "hypersor002" }
  ]
  pm_api_url          = "https://hypersor001.lapin.net:8006/api2/json"
  enable_auto_upgrade = false
  auto_reboot         = true
}
```

### Terraform Module (`modules/proxmox-upgrade/`)

#### main.tf

**Core Terraform logic:**

- `null_resource.upgrade_node` - One resource per node
- `for_each` loop over nodes (when enabled)
- Multiple `provisioner "local-exec"` blocks for each step
- Conditional shell logic for reboot decisions

#### variables.tf

**Input variables:**

| Variable | Type | Purpose |
|----------|------|---------|
| `cluster_name` | string | Cluster identifier |
| `pm_user` | string | Proxmox user (sensitive) |
| `pm_password` | string | Proxmox password (sensitive) |
| `pm_api_url` | string | API endpoint |
| `nodes` | list(object) | Node definitions |
| `enable_auto_upgrade` | bool | Upgrade execution flag |
| `auto_reboot` | bool | Automatic reboot flag |
| `skip_vm_migration` | bool | Migration bypass flag |
| `parallel_upgrades` | number | Concurrent node count |
| Various timeouts | number | Operation limits |

#### outputs.tf

**Output values:**

- `cluster_name` - Identifier
- `upgrade_status` - Per-node status map
- `nodes_upgraded` - List of node hostnames
- `upgrade_summary` - Aggregate statistics

### Bash Scripts (`modules/proxmox-upgrade/scripts/`)

#### upgrade.sh

**Purpose:** Execute system package upgrades

**Process:**
1. Update package lists
2. Count available upgrades
3. Display packages to be upgraded
4. Execute `apt dist-upgrade`
5. Log upgraded packages
6. Handle timeout (if available)

**Key Features:**
- Timeout protection (optional)
- Comprehensive logging
- Package list preservation
- Exit code handling

#### check-reboot-required.sh

**Purpose:** Detect if node reboot is necessary

**Detection Methods:**
1. `/var/run/reboot-required` file existence
2. Kernel version comparison (running vs installed)
3. Processes using deleted libraries (`checkrestart`)

**Output:**
- Prints "true" or "false" to stdout
- Creates flag file at `/tmp/proxmox-reboot-<node>.flag`
- Flag file contains reboot reason

#### migrate-vms.sh

**Purpose:** Orchestrate VM live migrations

**Two Modes:**

1. **migrate-out** - Drain node
   - List all VMs on node
   - Find best target node for each VM
   - Perform live migration (`qm migrate --online`)
   - Save migration state to JSON

2. **migrate-back** - Restore node
   - Read migration state JSON
   - Migrate VMs back to original node
   - Clean up state file

**State File Format:**
```json
[
  {
    "vmid": "100",
    "name": "web-server",
    "original_node": "hypersor001",
    "target_node": "hypersor002"
  }
]
```

#### generate-report.sh

**Purpose:** Create detailed upgrade summary

**Data Sources:**
- `/tmp/proxmox-upgrade-<node>.log` - Upgrade log
- `/tmp/proxmox-reboot-<node>.flag` - Reboot flag
- `/tmp/proxmox-vm-migration-state-<node>.json` - Migration state
- SSH queries to node (version, cluster status)

**Report Sections:**
1. Current version (PVE and kernel)
2. Packages upgraded (count and list)
3. Reboot status (performed/required/not needed)
4. VM migration status (migrated VMs list)
5. Cluster health (pvecm status)
6. Summary (one-line overview)

### Helper Scripts (`helpers/`)

#### add-cluster.sh

**Purpose:** Interactive new cluster setup

**Process:**
1. Prompt for cluster name
2. Prompt for node count and details
3. Generate `terragrunt.hcl` from template
4. Save to `clusters/<name>/`

#### check-compatibility.sh

**Purpose:** Validate environment before operations

**Checks:**
- Terragrunt installation and version
- Terraform installation and version
- jq installation
- SSH agent running
- SSH keys loaded
- Environment variables set

**Output:**
- ✅ or ❌ for each check
- Remediation suggestions for failures

#### cleanup-logs.sh

**Purpose:** Remove old log and state files

**Removes:**
- `/tmp/proxmox-upgrade-*.log`
- `/tmp/proxmox-reboot-*.flag`
- `/tmp/proxmox-vm-migration-state-*.json`

**Use Case:** Clean slate before new upgrade cycle for accurate reporting

---

## State Management

### Terraform State

**Location:**
```
clusters/<cluster-name>/terraform.tfstate
```

**Contents:**
- Resource metadata (null_resource triggers)
- Output values
- Node status tracking

**Why Local Backend:**
- Simple setup (no remote storage required)
- Fast access
- Suitable for single-operator use

**Migration to Remote State:**

For team environments, consider:
```hcl
# In root.hcl
remote_state {
  backend = "s3"
  config = {
    bucket = "terraform-state"
    key    = "${path_relative_to_include()}/terraform.tfstate"
    region = "us-east-1"
  }
}
```

### Operation State Files

**Temporary state in `/tmp/`:**

1. **Upgrade Logs** (`proxmox-upgrade-<node>.log`)
   - Package lists
   - Upgrade output
   - Timestamps

2. **Reboot Flags** (`proxmox-reboot-<node>.flag`)
   - Indicates reboot necessity
   - Contains reason string

3. **Migration State** (`proxmox-vm-migration-state-<node>.json`)
   - VM migration mappings
   - Used for restoration

4. **Upgrade Reports** (`proxmox-upgrade-reports/upgrade-report-<node>.txt`)
   - Final summary reports
   - Preserved after operations

**Lifecycle:**
- Created during operations
- Read by subsequent steps
- Optionally cleaned by `cleanup-logs.sh`

---

## Security Model

### Authentication

**Two-Layer Approach:**

1. **Proxmox API** - Username/password
   - Stored in environment variables
   - Never in code or state
   - Marked as sensitive in Terraform

2. **SSH** - Key-based via agent
   - Private keys never embedded
   - Agent manages key access
   - Supports hardware tokens

### Credential Storage

**Environment Variables (.env):**
```bash
export PM_USER="root@pam"
export PM_PASSWORD="secure-password"
export PM_API_URL="https://..."
```

**Protection:**
- `.env` in `.gitignore`
- Sourced per-session
- Not persisted in shell history

### Network Security

**Considerations:**

- **TLS Verification:** Currently `pm_tls_insecure = true` for testing
  - Production: Use valid certificates and set `false`
- **API Access:** Restrict by IP if possible
- **SSH Access:** Key-based only, disable password auth
- **Firewall:** Ensure ports 22, 8006 are protected

### Principle of Least Privilege

**Recommendations:**

1. **Create Dedicated User:**
   ```bash
   pveum user add upgrade@pam
   pveum aclmod / -user upgrade@pam -role Administrator
   ```

2. **Limited SSH Access:**
   - Create upgrade-specific user
   - Grant sudo for specific commands only

3. **API Token Alternative:**
   ```bash
   pveum user token add upgrade@pam upgrade-token --privsep 0
   ```

---

## Error Handling

### Timeout Protection

All long-running operations have timeouts:

| Operation | Default Timeout | Purpose |
|-----------|----------------|---------|
| Package upgrade | 3600s (1 hour) | Prevent hang on repo issues |
| VM migration | 1800s (30 min) | Prevent hang on slow storage |
| Node reboot | 600s (10 min) | Detect failed reboots |

### Graceful Degradation

**Missing Tools:**

- `timeout` command missing → Continue without timeout (with warning)
- `jq` missing → Fail fast with clear error
- `glow` missing → Use `cat` for reports

**Failed Operations:**

- VM migration fails → Log error, continue with next VM
- Node unreachable → Fail fast, don't proceed to reboot
- API authentication fails → Immediate error with remediation

### Rollback Capability

**VM Restoration:**

If upgrade is interrupted, VMs can be manually restored:

```bash
# Read state file
cat /tmp/proxmox-vm-migration-state-hypersor001.json

# Manually migrate back
qm migrate 100 hypersor001 --online
```

**Terraform State:**

```bash
# Rollback to previous state
terragrunt state pull > backup.tfstate
# Restore if needed
terragrunt state push backup.tfstate
```

---

## Extensibility

### Adding New Clusters

1. **Automated:**
   ```bash
   ./helpers/add-cluster.sh
   ```

2. **Manual:**
   ```bash
   cp templates/cluster-template.hcl clusters/newCluster/terragrunt.hcl
   # Edit configuration
   ```

### Customizing Scripts

All scripts in `modules/proxmox-upgrade/scripts/` can be modified:

**Example: Add pre-upgrade snapshot:**

```bash
# In upgrade.sh, before apt dist-upgrade:
echo "[$(date)] Creating snapshot..."
ssh $USER@$HOST "vzdump --dumpdir /var/lib/vz/dump --mode snapshot --all 1"
```

**Example: Custom notification:**

```bash
# In generate-report.sh, at the end:
echo "[$(date)] Sending notification..."
curl -X POST https://hooks.slack.com/... -d "{"text": "Upgrade completed for $NODE"}"
```

### Extending Variables

Add new variables in `modules/proxmox-upgrade/variables.tf`:

```hcl
variable "post_upgrade_script" {
  description = "Custom script to run after upgrade"
  type        = string
  default     = ""
}
```

Use in `main.tf`:

```hcl
provisioner "local-exec" {
  command = var.post_upgrade_script != "" ? var.post_upgrade_script : "echo 'No post script'"
}
```

### Multiple Clusters at Scale

For managing 10+ clusters:

1. **Use remote state backend** (S3, Terraform Cloud)
2. **Implement cluster tagging** (environment, region, etc.)
3. **Create wrapper scripts** for bulk operations
4. **Consider CI/CD integration** (GitLab CI, GitHub Actions)

Example wrapper:

```bash
#!/bin/bash
# upgrade-all-production.sh

for cluster in clusters/prod-*; do
  echo "Upgrading $cluster..."
  (cd $cluster && terragrunt apply -var="enable_auto_upgrade=true" -auto-approve)
done
```

---

## Future Enhancements

### Potential Features

1. **Pre-Upgrade Snapshots**
   - Automatic snapshot before upgrades
   - Rollback capability on failure

2. **Notification System**
   - Email/Slack notifications
   - Webhook support
   - Integration with monitoring systems

3. **Upgrade Scheduling**
   - Cron integration
   - Maintenance window enforcement
   - Automated weekly upgrades

4. **Advanced Reporting**
   - HTML report generation
   - Historical tracking database
   - Compliance reports

5. **Multi-Datacenter Support**
   - Cross-datacenter coordination
   - Synchronized upgrades
   - Dependency management

6. **Backup Integration**
   - Pre-upgrade backup verification
   - Post-upgrade backup validation

---

## Conclusion

This project provides a robust, secure, and extensible framework for managing Proxmox VE cluster upgrades. By combining Infrastructure as Code principles with intelligent automation, it achieves zero-downtime upgrades while maintaining operational safety and flexibility.

**Key Strengths:**

- ✅ Proven zero-downtime capability
- ✅ Intelligent reboot detection
- ✅ Comprehensive error handling
- ✅ Detailed reporting and logging
- ✅ Secure credential management
- ✅ Extensible architecture
- ✅ Multi-cluster scalability

**Next Steps:**

- See [QUICKSTART.md](QUICKSTART.md) for hands-on guide
- See [ARCHITECTURE.md](ARCHITECTURE.md) for deep technical details
- Explore [templates/](templates/) for customization examples

---

*This document provides a technical overview. For architectural diagrams and low-level implementation details, see [ARCHITECTURE.md](ARCHITECTURE.md).*

