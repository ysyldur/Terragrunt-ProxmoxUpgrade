# Proxmox VE 9 Cluster Upgrade Automation

**Automated, zero-downtime cluster upgrade management for Proxmox VE 9 using Terragrunt**

[![Proxmox VE](https://img.shields.io/badge/Proxmox%20VE-9.0-orange.svg)](https://www.proxmox.com/)
[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.12.2-623CE4.svg)](https://www.terraform.io/)
[![Terragrunt](https://img.shields.io/badge/Terragrunt-%3E%3D0.50.0-00ADD8.svg)](https://terragrunt.gruntwork.io/)

## 🎯 Overview

This project provides a complete Infrastructure as Code (IaC) solution for managing Proxmox VE 9 cluster upgrades with intelligent automation. It eliminates manual intervention while ensuring zero VM downtime through live migration orchestration.

### 🆕 Recent Updates (November 2025)

**Critical improvements implemented:**
- ✅ **Native Proxmox Commands**: Uses `pvenode migrateall` with 10 parallel workers for **10x faster** VM migrations
- ✅ **Correct Kernel Detection**: Fixed to detect `proxmox-kernel-*` packages (not `linux-image-*`)
- ✅ **Complete VM Migration**: All VMs now migrate successfully (bug fix: bash loop with SSH)
- ✅ **Accurate Reboot Detection**: Detects manual reboots by comparing running vs installed kernels
- ✅ **Sequential Node Processing**: Guaranteed one-node-at-a-time execution

**Performance gains:**
- 10 VMs migrate in ~2 minutes (was 20 minutes)
- Zero VM interruptions during upgrades
- Automatic restoration to original nodes

See [CHANGELOG.md](CHANGELOG.md) and [CRITICAL_FIXES.md](CRITICAL_FIXES.md) for complete details.

### Key Features

- ✅ **Zero-Downtime Upgrades** - Live VM migration before node maintenance
- ✅ **Intelligent Reboot Detection** - Only reboots when necessary (kernel/critical updates)
- ✅ **Multi-Cluster Management** - Manage unlimited clusters from a single codebase
- ✅ **Granular Control** - Upgrade entire clusters, specific clusters, or individual nodes
- ✅ **Automatic VM Restoration** - Returns VMs to their original nodes post-upgrade
- ✅ **Sequential Processing** - One node at a time, fully drained and restored before proceeding
- ✅ **Comprehensive Reporting** - Detailed upgrade reports per node with package lists and actions taken
- ✅ **Flexible Reboot Control** - Optional automatic reboot with `auto_reboot` flag
- ✅ **SSH Agent Integration** - Secure authentication without embedded keys
- ✅ **Extensible Architecture** - Easy to add new clusters using templates

## 🚀 Quick Start

### Prerequisites

```bash
# Required tools
- Terragrunt >= 0.50.0
- Terraform >= 1.12.2
- jq (JSON processor)
- SSH access to all Proxmox nodes (with SSH agent)

# Proxmox requirements
- Proxmox VE 9.x clusters
- User credentials with administrative privileges
```

### Installation

```bash
# Clone or create the project structure
cd proxmoxUpgrade

# Configure environment variables
cp env.example .env
nano .env  # Edit with your credentials

# Load environment
source .env

# Verify compatibility
./helpers/check-compatibility.sh
```

### Basic Usage

```bash
# Navigate to a cluster
cd clusters/dc1

# Initialize
terragrunt init

# Preview changes
terragrunt plan -var="enable_auto_upgrade=true"

# Upgrade entire cluster
terragrunt apply -var="enable_auto_upgrade=true"

# Upgrade single node
terragrunt apply -var="enable_auto_upgrade=true" \
  -target='null_resource.upgrade_node["hypersor001"]'
```

### View Upgrade Reports

```bash
# Reports are saved to /tmp/proxmox-upgrade-reports/
cat /tmp/proxmox-upgrade-reports/upgrade-report-hypersor001.txt
```

## 📚 Documentation

### 📖 Documentation Overview
- **[SUMMARY.md](SUMMARY.md)** - 📋 Complete documentation index and guide

### Getting Started
- **[README.md](README.md)** - You are here! Main documentation
- **[QUICKSTART.md](QUICKSTART.md)** - Complete step-by-step setup and usage guide
- **[STATUS.md](STATUS.md)** - Current project status and test results

### Technical Documentation
- **[PROJECT_OVERVIEW.md](PROJECT_OVERVIEW.md)** - Technical overview and concepts
- **[ARCHITECTURE.md](ARCHITECTURE.md)** - Detailed architecture and design decisions

### Configuration & Operations
- **[env.example](env.example)** - Environment configuration template
- **[templates/cluster-template.hcl](templates/cluster-template.hcl)** - Cluster configuration template
- **[helpers/README.md](helpers/README.md)** - Helper scripts documentation

### Change History & Bug Fixes
- **[CHANGELOG.md](CHANGELOG.md)** - Complete change history and version information
- **[CRITICAL_FIXES.md](CRITICAL_FIXES.md)** - Critical bug fixes and their resolutions

### Troubleshooting & Advanced
- See QUICKSTART.md for common issues and solutions
- See CRITICAL_FIXES.md for resolved critical issues
- Check `/tmp/` for operation logs and state files

## 📁 Project Structure

```
proxmoxUpgrade/
├── root.hcl                      # Root Terragrunt configuration
├── env.example                   # Environment variables template
│
├── modules/
│   └── proxmox-upgrade/          # Reusable Terraform module
│       ├── main.tf               # Core upgrade orchestration logic
│       ├── variables.tf          # Input variable definitions
│       ├── outputs.tf            # Output value definitions
│       └── scripts/
│           ├── upgrade.sh                # System package upgrade
│           ├── check-reboot-required.sh  # Reboot necessity detection
│           ├── migrate-vms.sh            # VM migration orchestration
│           └── generate-report.sh        # Upgrade summary generation
│
├── clusters/                     # Cluster-specific configurations
│   ├── dc1/
│   │   └── terragrunt.hcl       # dc1 cluster config
│   └── dc2/
│       └── terragrunt.hcl       # dc2 cluster config
│
├── templates/
│   └── cluster-template.hcl     # Template for new clusters
│
└── helpers/                      # Utility scripts
    ├── add-cluster.sh           # Interactive cluster addition
    ├── check-compatibility.sh   # Environment validation
    └── cleanup-logs.sh          # Log file cleanup
```

## 🔧 Configuration

### Environment Variables

Create `.env` file from template:

```bash
export PM_USER="root@pam"
export PM_PASSWORD="your-secure-password"
export PM_API_URL="https://proxmox-node:8006/api2/json"
```

### Cluster Configuration

Each cluster has a `terragrunt.hcl` file defining:

```hcl
inputs = {
  cluster_name = "dc1"
  
  nodes = [
    { host_name = "hypersor001" },
    { host_name = "hypersor002" },
    # ... more nodes
  ]
  
  pm_api_url          = "https://hypersor001.lapin.net:8006/api2/json"
  enable_auto_upgrade = false  # Safety default
  auto_reboot         = true   # Enable automatic reboots
  skip_vm_migration   = false  # Always migrate VMs
  parallel_upgrades   = 1      # Sequential (recommended)
}
```

### Key Variables

| Variable | Description | Default | Override |
|----------|-------------|---------|----------|
| `enable_auto_upgrade` | Enable upgrade execution | `false` | `-var="enable_auto_upgrade=true"` |
| `auto_reboot` | Enable automatic node reboots | `true` | `-var="auto_reboot=false"` |
| `skip_vm_migration` | Skip VM migration (⚠️ dangerous) | `false` | Not recommended |
| `parallel_upgrades` | Nodes to upgrade simultaneously | `1` | Set in config |

## 🔄 Upgrade Process Flow

For each node in the cluster:

1. **Pre-Check** - Verify node accessibility and current state
2. **Package Upgrade** - Update all system packages (`apt dist-upgrade`)
3. **Reboot Detection** - Check if kernel/critical libraries were updated
4. **Conditional Migration & Reboot** (only if reboot required):
   - Drain node (migrate all VMs to other nodes)
   - Reboot node
   - Wait for node to return online
   - Restore VMs to original node
5. **Verification** - Confirm upgrade success and cluster health
6. **Report Generation** - Create detailed upgrade summary

**If no reboot required**: Process completes at step 3 with zero downtime! ✨

## 📊 Upgrade Reports

After each node upgrade, a detailed report is generated:

```
/tmp/proxmox-upgrade-reports/upgrade-report-<node>.txt
```

**Report Contents:**
- Current PVE version and kernel
- List of packages upgraded
- Reboot status (performed / required / not needed)
- VM migration status
- Cluster health status
- Summary of actions taken

**View a report:**
```bash
cat /tmp/proxmox-upgrade-reports/upgrade-report-hypersor001.txt
# Or with formatting
glow /tmp/proxmox-upgrade-reports/upgrade-report-hypersor001.txt
```

## 💡 Usage Examples

### Upgrade Entire Cluster (Recommended)

```bash
cd clusters/dc1
terragrunt apply -var="enable_auto_upgrade=true"
```

### Progressive Node Upgrade (Maximum Safety)

```bash
cd clusters/dc1

# Clean logs for accurate reporting
./helpers/cleanup-logs.sh

# Upgrade nodes one by one
terragrunt apply -var="enable_auto_upgrade=true" \
  -target='null_resource.upgrade_node["hypersor001"]'
# ⏳ Wait and verify report

terragrunt apply -var="enable_auto_upgrade=true" \
  -target='null_resource.upgrade_node["hypersor002"]'
# ⏳ Wait and verify report

# Continue with remaining nodes...
```

### Upgrade Without Automatic Reboot

```bash
# Upgrades packages only, manual reboot required
cd clusters/dc1
terragrunt apply \
  -var="enable_auto_upgrade=true" \
  -var="auto_reboot=false"
```

### Upgrade Multiple Clusters

```bash
# From project root
export TF_VAR_enable_auto_upgrade=true
terragrunt run-all apply
```

### List Available Nodes

```bash
cd clusters/dc1
terragrunt state list

# Output:
# null_resource.upgrade_node["hypersor001"]
# null_resource.upgrade_node["hypersor002"]
# null_resource.upgrade_node["hypersor003"]
# null_resource.upgrade_node["hypersor004"]
```

## 🛡️ Safety Features

### Zero-Downtime Architecture
- Live VM migration before any node maintenance
- VMs continue running during hypervisor upgrades
- Automatic VM restoration to maintain cluster balance

### Intelligent Decision Making
- Reboot only when kernel or critical libraries are updated
- Skip unnecessary reboots for user-space package updates
- Preserves uptime when possible

### Error Resilience
- Timeout protection prevents indefinite hangs
- Failed migrations are logged and don't block other VMs
- State files track operations for recovery

### Sequential Processing
- One node upgraded at a time (default)
- Node fully drained, upgraded, and restored before next node
- Maintains cluster stability and quorum

## 🔐 Security Considerations

- ✅ **Credentials via Environment Variables** - Never commit secrets
- ✅ **SSH Agent Authentication** - No embedded private keys
- ✅ **Sensitive Variable Marking** - Terraform masks passwords in logs
- ✅ **TLS Verification** - Enable `pm_tls_insecure = false` in production
- ✅ **Minimal Privileges** - Use dedicated user accounts when possible
- ✅ **Audit Logs** - All operations logged to `/tmp/` for review

## 🚦 Best Practices

### Before Upgrading

1. ✅ **Backup Everything** - VM backups, cluster config, state files
2. ✅ **Test in Non-Production** - Validate on test cluster first
3. ✅ **Check Cluster Health** - Ensure quorum, storage, and network are healthy
4. ✅ **Plan Maintenance Window** - Inform stakeholders, even for "zero-downtime"
5. ✅ **Verify SSH Access** - Test SSH to all nodes via agent

### During Upgrades

1. ✅ **Monitor Actively** - Watch Terragrunt output for errors
2. ✅ **One Node at a Time** - Use `-target` for maximum control
3. ✅ **Verify Reports** - Check upgrade reports before proceeding
4. ✅ **Check Cluster Status** - Confirm cluster health between nodes

### After Upgrades

1. ✅ **Verify Versions** - SSH to nodes and run `pveversion`
2. ✅ **Check VM Status** - Ensure all VMs are running normally
3. ✅ **Review Logs** - Check for warnings in `/tmp/proxmox-upgrade-*.log`
4. ✅ **Test Applications** - Verify services are functioning correctly
5. ✅ **Clean Up** - Optionally remove old logs with `./helpers/cleanup-logs.sh`

## 🆘 Troubleshooting

### SSH Connection Failures

```bash
# Test SSH access
ssh root@hypersor001

# Ensure SSH agent is running
eval $(ssh-agent -s)
ssh-add ~/.ssh/id_rsa

# Verify key is loaded
ssh-add -l
```

### Terragrunt Init Errors

```bash
# Clear cache and retry
rm -rf .terragrunt-cache/
terragrunt init
```

### VM Migration Failures

- Ensure sufficient resources on target nodes
- Check shared storage accessibility
- Verify network connectivity between nodes
- Increase `migration_timeout` if needed

### Upgrade Reports Show Incorrect Data

```bash
# Clean old logs before upgrading
./helpers/cleanup-logs.sh

# Re-run upgrade
terragrunt apply -var="enable_auto_upgrade=true"
```

### No Packages Updated (Already Current)

This is normal! If `apt list --upgradable` returns no packages, the upgrade completes immediately with "No upgrades available" message.

## 🔮 Advanced Features

### Adding New Clusters

```bash
# Interactive helper
./helpers/add-cluster.sh

# Or manually
mkdir -p clusters/newCluster
cp templates/cluster-template.hcl clusters/newCluster/terragrunt.hcl
# Edit the new terragrunt.hcl file
```

### Parallel Node Upgrades

⚠️ **Use with caution** - Ensure cluster has sufficient capacity:

```hcl
# In cluster terragrunt.hcl
inputs = {
  parallel_upgrades = 2  # Upgrade 2 nodes simultaneously
}
```

### Custom Script Modifications

All scripts in `modules/proxmox-upgrade/scripts/` can be customized:
- `upgrade.sh` - Modify APT commands, add pre/post hooks
- `migrate-vms.sh` - Change migration logic, add delays
- `check-reboot-required.sh` - Adjust reboot detection criteria
- `generate-report.sh` - Customize report format and content

## 📝 Version Compatibility

- **Proxmox VE**: 9.x (tested with 9.0.11+)
- **Terraform**: >= 1.12.2
- **Terragrunt**: >= 0.50.0
- **Proxmox Provider (Telmate)**: 3.0.2-rc05
- **Operating System**: Debian 13 (Trixie)

## 🤝 Contributing

Contributions are welcome! Please:

1. Test changes on non-production clusters
2. Update relevant documentation
3. Follow existing code style and patterns
4. Add error handling for edge cases

## 📄 License

This project is provided as-is under the [LICENSE](LICENSE) file.

## 🙏 Acknowledgments

- **Proxmox Team** - For the excellent virtualization platform
- **Telmate** - For the Terraform Proxmox provider
- **Gruntwork** - For Terragrunt orchestration tool

## 📧 Support

For issues or questions:

1. Check the [QUICKSTART.md](QUICKSTART.md) troubleshooting section
2. Review logs in `/tmp/proxmox-upgrade-*.log`
3. Consult [Proxmox VE documentation](https://pve.proxmox.com/wiki/Main_Page)
4. Check [Terragrunt documentation](https://terragrunt.gruntwork.io/docs/)

---

**⚡ Happy Upgrading! Keep your Proxmox clusters current and secure with zero downtime.**

