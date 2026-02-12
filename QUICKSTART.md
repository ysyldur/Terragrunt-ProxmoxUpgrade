# Quick Start Guide - Proxmox VE 9 Cluster Upgrade

Complete step-by-step guide to get up and running with automated Proxmox cluster upgrades.

## Table of Contents

1. [Prerequisites](#1-prerequisites)
2. [Project Setup](#2-project-setup)
3. [SSH Configuration](#3-ssh-configuration)
4. [Environment Configuration](#4-environment-configuration)
5. [Cluster Configuration](#5-cluster-configuration)
6. [Initialize Terragrunt](#6-initialize-terragrunt)
7. [Verification](#7-verification)
8. [Your First Upgrade](#8-your-first-upgrade)
9. [Understanding the Output](#9-understanding-the-output)
10. [Viewing Upgrade Reports](#10-viewing-upgrade-reports)
11. [Common Operations](#11-common-operations)
12. [Troubleshooting](#12-troubleshooting)

---

## 1. Prerequisites

### Required Tools

Install the following tools on your workstation:

```bash
# macOS (using Homebrew)
brew install terragrunt terraform jq

# Linux (Debian/Ubuntu)
# Terragrunt
curl -L https://github.com/gruntwork-io/terragrunt/releases/download/v0.50.0/terragrunt_linux_amd64 -o /usr/local/bin/terragrunt
chmod +x /usr/local/bin/terragrunt

# Terraform
wget https://releases.hashicorp.com/terraform/1.12.2/terraform_1.12.2_linux_amd64.zip
unzip terraform_1.12.2_linux_amd64.zip
sudo mv terraform /usr/local/bin/

# jq
sudo apt-get update && sudo apt-get install -y jq
```

### Verify Installations

```bash
terragrunt --version   # Should be >= 0.50.0
terraform --version    # Should be >= 1.12.2
jq --version           # Any recent version
```

### Proxmox Requirements

- ✅ Proxmox VE 9.x cluster(s)
- ✅ Root or administrative access to all nodes
- ✅ SSH access to all nodes (port 22)
- ✅ Shared storage configured (for VM migrations)
- ✅ Healthy cluster with quorum
- ✅ Network connectivity between all nodes

---

## 2. Project Setup

### Clone or Create Project Structure

If you're starting fresh, ensure you have this structure:

```bash
proxmoxUpgrade/
├── root.hcl
├── env.example
├── modules/
│   └── proxmox-upgrade/
├── clusters/
│   ├── dc1/
│   └── dc2/
├── templates/
└── helpers/
```

### Navigate to Project Root

```bash
cd /path/to/proxmoxUpgrade
```

---

## 3. SSH Configuration

### Setup SSH Agent

Ensure SSH agent is running and your key is loaded:

```bash
# Start SSH agent (if not already running)
eval $(ssh-agent -s)

# Add your SSH key
ssh-add ~/.ssh/id_rsa

# Verify key is loaded
ssh-add -l
```

### Test SSH Access

Verify you can SSH to all Proxmox nodes **without password prompts**:

```bash
# Test connection to each node
ssh root@hypersor001 "pveversion"
ssh root@hypersor002 "pveversion"
ssh root@hypersor003 "pveversion"
ssh root@hypersor004 "pveversion"
```

If you get "Permission denied" or password prompts:

```bash
# Copy your SSH key to each node
ssh-copy-id root@hypersor001
ssh-copy-id root@hypersor002
# ... repeat for all nodes
```

**Important**: All operations rely on SSH agent authentication. Never embed private keys in configuration files.

---

## 4. Environment Configuration

### Create .env File

```bash
# Copy the template
cp env.example .env

# Edit with your credentials
nano .env
```

### Configure Variables

Edit `.env` with your actual Proxmox credentials:

```bash
# Proxmox User (format: user@realm)
export PM_USER="root@pam"

# Proxmox Password
export PM_PASSWORD="your-actual-password-here"

# Proxmox API URL (any node in cluster works)
export PM_API_URL="https://hypersor001.lapin.net:8006/api2/json"
```

**Security Note**: Never commit the `.env` file to version control!

### Load Environment

```bash
# Load variables into current shell
source .env

# Verify they're set
echo $PM_USER
echo $PM_API_URL
```

**Important**: You must run `source .env` in every new terminal session!

---

## 5. Cluster Configuration

### Configure dc1 Cluster

Edit the dc1 cluster configuration:

```bash
nano clusters/dc1/terragrunt.hcl
```

Update these sections:

```hcl
inputs = {
  cluster_name = "dc1"
  
  # Update with your actual node hostnames/IPs
  nodes = [
    { host_name = "hypersor001" },  # Use hostname or IP
    { host_name = "hypersor002" },
    { host_name = "hypersor003" },
    { host_name = "hypersor004" }
  ]
  
  # Update with your cluster's API URL (any node works)
  pm_api_url = "https://hypersor001.lapin.net:8006/api2/json"
  
  # Safety defaults (don't change yet)
  enable_auto_upgrade = false
  auto_reboot         = true
  skip_vm_migration   = false
  parallel_upgrades   = 1
}
```

**Node Configuration Notes:**
- `host_name` can be an IP address or resolvable hostname
- Must be accessible via SSH from your workstation
- Must match the name used for SSH access
- Optional: Add `ssh_user = "root"` if using a different user

### Configure dc2 Cluster (if applicable)

Repeat the same process for the dc2 cluster:

```bash
nano clusters/dc2/terragrunt.hcl
```

Update similarly with your dc2 node information.

---

## 6. Initialize Terragrunt

### Verify Environment

First, ensure everything is properly configured:

```bash
# Run compatibility check
./helpers/check-compatibility.sh
```

This checks:
- ✅ Terragrunt installation
- ✅ Terraform version
- ✅ Environment variables
- ✅ SSH agent status
- ✅ jq availability

### Initialize dc1 Cluster

```bash
cd clusters/dc1
terragrunt init
```

Expected output:
```
Initializing the backend...
Initializing provider plugins...
- Finding telmate/proxmox versions matching "3.0.2-rc05"...
- Installing telmate/proxmox v3.0.2-rc05...
Terraform has been successfully initialized!
```

### Initialize dc2 Cluster (if applicable)

```bash
cd ../dc2
terragrunt init
cd ../..
```

---

## 7. Verification

### Test Configuration

From the cluster directory, run a plan to verify configuration:

```bash
cd clusters/dc1

# Dry-run to see what would happen (nothing will execute)
terragrunt plan
```

Expected output:
```
Changes to Outputs:
  + cluster_name    = "dc1"
  + upgrade_summary = {
      + auto_upgrade      = false  # ← Note: disabled by default
      + cluster           = "dc1"
      + total_nodes       = 4
    }
```

**Important**: `auto_upgrade = false` is the safety default. Upgrades will only execute when explicitly enabled.

### List Available Resources

```bash
# After first apply (creates state), you can list nodes
terragrunt state list

# Output (if state exists):
# null_resource.upgrade_node["hypersor001"]
# null_resource.upgrade_node["hypersor002"]
# null_resource.upgrade_node["hypersor003"]
# null_resource.upgrade_node["hypersor004"]
```

---

## 8. Your First Upgrade

### Option A: Single Node Upgrade (Recommended for First Time)

Test with a single node first:

```bash
cd clusters/dc1

# Clean old logs for accurate reporting
../../helpers/cleanup-logs.sh

# Upgrade first node only
terragrunt apply \
  -var="enable_auto_upgrade=true" \
  -target='null_resource.upgrade_node["hypersor001"]'
```

**What happens:**
1. Pre-check node status
2. Update package lists (`apt update`)
3. Upgrade packages (`apt dist-upgrade`)
4. Check if reboot is required
5. **If reboot required:**
   - Migrate all VMs from node to other nodes
   - Reboot node
   - Wait for node to come back online
   - Migrate VMs back to original node
6. **If no reboot required:**
   - Complete immediately (zero downtime!)
7. Generate upgrade report

### Option B: Entire Cluster Upgrade

After testing a single node, upgrade the whole cluster:

```bash
cd clusters/dc1

# Preview what will happen
terragrunt plan -var="enable_auto_upgrade=true"

# Execute upgrade (sequential, one node at a time)
terragrunt apply -var="enable_auto_upgrade=true"
```

**Timeline Estimate:**
- Per node without reboot: 5-15 minutes
- Per node with reboot: 15-30 minutes
- 4-node cluster: 1-2 hours total

### Option C: Progressive Cluster Upgrade (Maximum Control)

For maximum safety, upgrade nodes one at a time with verification between each:

```bash
cd clusters/dc1

# Node 1
terragrunt apply -var="enable_auto_upgrade=true" \
  -target='null_resource.upgrade_node["hypersor001"]'
# ⏳ Wait for completion
# 📊 Review report: cat /tmp/proxmox-upgrade-reports/upgrade-report-hypersor001.txt
# ✅ Verify cluster health

# Node 2
terragrunt apply -var="enable_auto_upgrade=true" \
  -target='null_resource.upgrade_node["hypersor002"]'
# ⏳ Wait for completion
# 📊 Review report
# ✅ Verify cluster health

# Node 3
terragrunt apply -var="enable_auto_upgrade=true" \
  -target='null_resource.upgrade_node["hypersor003"]'

# Node 4
terragrunt apply -var="enable_auto_upgrade=true" \
  -target='null_resource.upgrade_node["hypersor004"]'
```

---

## 9. Understanding the Output

### Normal Upgrade Flow Output

```
null_resource.upgrade_node["hypersor001"]: Creating...
null_resource.upgrade_node["hypersor001"]: Provisioning with 'local-exec'...

=====================================
Pre-check for hypersor001
=====================================
pve-manager/9.0.11/3bf5476b8a4699e2 (running kernel: 6.14.11-4-pve)
Node is accessible

=====================================
Upgrading packages on hypersor001
=====================================
[2025-11-15 10:00:00] Starting upgrade process for node: hypersor001
[2025-11-15 10:00:05] Updating package lists...
[2025-11-15 10:00:15] Found 23 package(s) to upgrade
[2025-11-15 10:05:30] Upgrade completed successfully

=====================================
Checking if reboot is required for hypersor001
=====================================
✅ No reboot required for hypersor001 - Upgrade completed without downtime

=====================================
Final verification for hypersor001
=====================================
pve-manager/9.0.11/3bf5476b8a4699e2 (running kernel: 6.14.11-4-pve)
Cluster status:
... cluster details ...

✅ Upgrade completed successfully for hypersor001
```

### With Reboot Required

If kernel was updated:

```
⚠️  Reboot required for hypersor001

=====================================
Draining hypersor001 - Migrating all VMs out
=====================================
[2025-11-15 10:05:35] Found 3 VMs on hypersor001
[2025-11-15 10:05:40] Migrating VM 100 (web-server) to hypersor002
[2025-11-15 10:07:00] Migrating VM 101 (database) to hypersor003
[2025-11-15 10:09:00] Migrating VM 102 (app-server) to hypersor002
✅ Node hypersor001 is now drained (no VMs running)

=====================================
Rebooting hypersor001...
=====================================
Waiting for hypersor001 to come back online...
⏳ Still waiting... (30/600 seconds)
⏳ Still waiting... (60/600 seconds)
✅ hypersor001 is back online after 120 seconds

=====================================
Restoring VMs back to hypersor001
=====================================
[2025-11-15 10:12:00] Migrating VM 100 back to hypersor001
[2025-11-15 10:13:30] Migrating VM 101 back to hypersor001
[2025-11-15 10:15:00] Migrating VM 102 back to hypersor001
✅ VMs restored to hypersor001
```

---

## 10. Viewing Upgrade Reports

### Report Location

After each node upgrade, a detailed report is saved:

```bash
/tmp/proxmox-upgrade-reports/upgrade-report-<node>.txt
```

### View Report

```bash
# Basic view
cat /tmp/proxmox-upgrade-reports/upgrade-report-hypersor001.txt

# Pretty view (if glow is installed)
glow /tmp/proxmox-upgrade-reports/upgrade-report-hypersor001.txt

# List all reports
ls -lh /tmp/proxmox-upgrade-reports/
```

### Report Contents

Each report includes:

1. **Current Version** - PVE version and kernel
2. **Packages Upgraded** - List of all updated packages
3. **Reboot Status** - Whether reboot was performed/required/not needed
4. **VM Migration Status** - Details of VMs migrated (if any)
5. **Cluster Status** - Current cluster health
6. **Summary** - Quick overview of actions taken

### Example Report

```
==========================================
  PROXMOX UPGRADE REPORT
==========================================

Node: hypersor001
Cluster: dc1
Date: 2025-11-15 10:15:30

==========================================
CURRENT VERSION
==========================================
pve-manager/9.0.11/3bf5476b8a4699e2 (running kernel: 6.14.11-4-pve)
Kernel: 6.14.11-4-pve

==========================================
PACKAGES UPGRADED
==========================================
Total packages upgraded: 23

Packages that were upgraded:
base-files/stable 13.8+deb13u2 amd64 [upgradable from: 13.8+deb13u1]
curl/stable 8.14.1-2+deb13u2 amd64 [upgradable from: 8.14.1-2]
...

==========================================
REBOOT STATUS
==========================================
✅ NO REBOOT REQUIRED - Upgrade completed without downtime

==========================================
VM MIGRATION STATUS
==========================================
❌ NO - No VM migration performed
Reason: No reboot required

==========================================
CLUSTER STATUS
==========================================
Cluster information
-------------------
Name:             dc1
Config Version:   5
Quorate:          Yes
...

==========================================
SUMMARY
==========================================
Upgrade completed for hypersor001 without downtime (no reboot required)

Report generated: 2025-11-15 10:15:35
==========================================
```

---

## 11. Common Operations

### Clean Old Logs

Before starting a new upgrade cycle:

```bash
./helpers/cleanup-logs.sh
```

This removes:
- Old upgrade logs (`/tmp/proxmox-upgrade-*.log`)
- Reboot flag files (`/tmp/proxmox-reboot-*.flag`)
- VM migration state files (`/tmp/proxmox-vm-migration-state-*.json`)

### Add a New Cluster

```bash
# Interactive helper
./helpers/add-cluster.sh

# Follow the prompts:
# - Cluster name
# - Node count and details
# - API URL
```

Or manually:

```bash
mkdir -p clusters/newCluster
cp templates/cluster-template.hcl clusters/newCluster/terragrunt.hcl
nano clusters/newCluster/terragrunt.hcl  # Edit configuration
```

### Upgrade Multiple Clusters

```bash
# Set environment variable for all clusters
export TF_VAR_enable_auto_upgrade=true

# Upgrade all clusters
terragrunt run-all apply
```

### Upgrade Without Automatic Reboot

Upgrade packages only, skip reboot and VM migration:

```bash
cd clusters/dc1
terragrunt apply \
  -var="enable_auto_upgrade=true" \
  -var="auto_reboot=false"
```

**Use case**: When you want to manually reboot nodes later during a specific maintenance window.

### Check Cluster Status

Verify cluster health at any time:

```bash
ssh root@hypersor001 "pvecm status"
```

### View Terraform State

```bash
cd clusters/dc1
terragrunt state list    # List all resources
terragrunt state show null_resource.upgrade_node[\"hypersor001\"]  # Show details
```

---

## 12. Troubleshooting

### Issue: SSH Connection Failures

**Error:**
```
ssh: connect to host hypersor001 port 22: Connection refused
```

**Solutions:**

1. Verify node is online:
   ```bash
   ping hypersor001
   ```

2. Check SSH service:
   ```bash
   # From Proxmox web UI or physical console
   systemctl status sshd
   ```

3. Test SSH manually:
   ```bash
   ssh -v root@hypersor001
   ```

4. Verify SSH agent:
   ```bash
   ssh-add -l
   # If empty, add key:
   ssh-add ~/.ssh/id_rsa
   ```

### Issue: Terragrunt Init Fails

**Error:**
```
Could not find a root.hcl in any of the parent folders
```

**Solution:**

Ensure you have `root.hcl` at project root:

```bash
ls -la /path/to/proxmoxUpgrade/root.hcl
```

If missing, recreate from project files or Git.

### Issue: Permission Denied (Proxmox API)

**Error:**
```
Error: authentication failure
```

**Solutions:**

1. Verify environment variables are loaded:
   ```bash
   echo $PM_USER
   echo $PM_PASSWORD
   echo $PM_API_URL
   ```

2. If empty, reload:
   ```bash
   source .env
   ```

3. Test API access:
   ```bash
   curl -k -d "username=$PM_USER&password=$PM_PASSWORD" \
     "https://hypersor001:8006/api2/json/access/ticket"
   ```

### Issue: VM Migration Fails

**Error:**
```
Error: VM migration failed for VM 100
```

**Possible Causes & Solutions:**

1. **Insufficient resources on target node:**
   ```bash
   # Check available memory/CPU on all nodes
   ssh root@hypersor002 "pvesh get /nodes/hypersor002/status"
   ```

2. **Shared storage not accessible:**
   ```bash
   # Verify storage status
   ssh root@hypersor001 "pvesm status"
   ```

3. **Network connectivity issues:**
   ```bash
   # Test migration network
   ssh root@hypersor001 "ping hypersor002"
   ```

4. **Increase timeout:**
   Edit `clusters/dc1/terragrunt.hcl`:
   ```hcl
   migration_timeout = 3600  # Increase to 1 hour
   ```

### Issue: Timeout Command Not Found

**Error:**
```
timeout: command not found
```

**Solution:**

This is handled automatically. The script detects if `timeout` is missing and proceeds without it. To install `timeout`:

```bash
# On Proxmox nodes
apt-get install coreutils
```

### Issue: Upgrade Report Shows Wrong Data

**Problem:**
Report shows reboot performed when it wasn't, or wrong package count.

**Solution:**

Clean old state files before upgrading:

```bash
./helpers/cleanup-logs.sh
```

Then re-run the upgrade.

### Issue: Node Doesn't Come Back After Reboot

**Error:**
```
Waited 600 seconds, node still not responding
```

**Solutions:**

1. **Check physical/virtual console** - Node may be waiting for user input
2. **Verify network configuration** - DHCP issues, IP changes
3. **Check for boot errors** - Kernel panic, filesystem errors
4. **Manual intervention may be required** - Access console directly

### Issue: No Packages to Upgrade

**Output:**
```
[2025-11-15 10:00:00] No upgrades available for hypersor001
```

**This is normal!** It means your nodes are already current. The operation completes successfully with no changes.

### Issue: Terraform State Lock

**Error:**
```
Error: Error acquiring the state lock
```

**Solution:**

```bash
cd clusters/dc1

# Force unlock (use with caution!)
terragrunt force-unlock <LOCK_ID>

# Or remove stale lock file
rm -f terraform.tfstate.lock.info
```

---

## Next Steps

After successfully completing your first upgrade:

1. ✅ **Review Reports** - Check `/tmp/proxmox-upgrade-reports/` for all nodes
2. ✅ **Verify Cluster Health** - SSH to nodes and run `pvecm status`
3. ✅ **Test Applications** - Ensure VMs and services are functioning
4. ✅ **Schedule Regular Upgrades** - Consider weekly or monthly maintenance windows
5. ✅ **Explore Advanced Features** - See [README.md](README.md) for more options

---

## Quick Reference

### Essential Commands

```bash
# Initialize
cd clusters/dc1 && terragrunt init

# Plan (dry-run)
terragrunt plan -var="enable_auto_upgrade=true"

# Upgrade entire cluster
terragrunt apply -var="enable_auto_upgrade=true"

# Upgrade single node
terragrunt apply -var="enable_auto_upgrade=true" \
  -target='null_resource.upgrade_node["hypersor001"]'

# View report
cat /tmp/proxmox-upgrade-reports/upgrade-report-hypersor001.txt

# Clean logs
./helpers/cleanup-logs.sh

# Check environment
./helpers/check-compatibility.sh
```

### Important Files

- `root.hcl` - Root Terragrunt configuration
- `.env` - Environment variables (credentials)
- `clusters/*/terragrunt.hcl` - Cluster configurations
- `/tmp/proxmox-upgrade-reports/` - Upgrade reports

### Safety Reminders

- ✅ Always run `terragrunt plan` before `apply`
- ✅ Test on non-production clusters first
- ✅ Upgrade one node at a time for maximum safety
- ✅ Review reports before proceeding to next node
- ✅ Keep `enable_auto_upgrade = false` as default
- ✅ Never commit `.env` file to version control

---

**🎉 You're ready to manage Proxmox cluster upgrades with confidence!**

For more details, see:
- [README.md](README.md) - Main documentation
- [PROJECT_OVERVIEW.md](PROJECT_OVERVIEW.md) - Technical overview
- [ARCHITECTURE.md](ARCHITECTURE.md) - Detailed architecture

