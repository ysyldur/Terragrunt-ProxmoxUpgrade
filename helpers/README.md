# Helper Scripts Documentation

Utility scripts to simplify common operations and environment management.

## Overview

The `helpers/` directory contains standalone scripts that assist with:

- Environment validation
- New cluster setup
- Log maintenance
- Troubleshooting

These scripts are optional but recommended for operational efficiency.

---

## Scripts

### add-cluster.sh

**Purpose:** Interactive wizard to add a new Proxmox cluster configuration

**Usage:**

```bash
./helpers/add-cluster.sh
```

**Interactive Prompts:**

1. **Cluster Name**: Identifier for the new cluster (e.g., `prodCluster`)
2. **Number of Nodes**: How many nodes in the cluster (e.g., `4`)
3. **For Each Node**:
   - Hostname or IP address
   - SSH user (default: `root`)
4. **Proxmox API URL**: Full API endpoint (e.g., `https://node1:8006/api2/json`)

**Output:**

Creates a new cluster configuration at:
```
clusters/<cluster-name>/terragrunt.hcl
```

**Example Session:**

```bash
$ ./helpers/add-cluster.sh

================================================
   Proxmox Cluster Configuration Generator
================================================

Enter cluster name: prodEast
Enter number of nodes: 3

Node 1:
  Hostname/IP: pe1shvp001.example.com
  SSH user [root]: root

Node 2:
  Hostname/IP: pe1shvp002.example.com
  SSH user [root]: root

Node 3:
  Hostname/IP: pe1shvp003.example.com
  SSH user [root]: root

Proxmox API URL: https://pe1shvp001.example.com:8006/api2/json

✅ Configuration created at: clusters/prodEast/terragrunt.hcl

Next steps:
  1. Review and edit: nano clusters/prodEast/terragrunt.hcl
  2. Initialize: cd clusters/prodEast && terragrunt init
  3. Plan: terragrunt plan -var="enable_auto_upgrade=true"
  4. Apply: terragrunt apply -var="enable_auto_upgrade=true"
```

**Generated Configuration:**

```hcl
# Terragrunt configuration for prodEast cluster

include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "../../modules/proxmox-upgrade"
}

inputs = {
  cluster_name = "prodEast"
  
  nodes = [
    { host_name = "pe1shvp001.example.com" },
    { host_name = "pe1shvp002.example.com" },
    { host_name = "pe1shvp003.example.com" }
  ]
  
  pm_api_url = "https://pe1shvp001.example.com:8006/api2/json"
  
  enable_auto_upgrade = false
  auto_reboot         = true
  skip_vm_migration   = false
  parallel_upgrades   = 1
  
  upgrade_timeout       = 3600
  migration_timeout     = 1800
  reboot_check_interval = 30
  max_reboot_wait       = 600
}
```

**Notes:**

- Always review generated configuration before use
- Edit `pm_api_url` if not using first node
- Customize timeouts based on your environment

---

### check-compatibility.sh

**Purpose:** Validate environment and dependencies before operations

**Usage:**

```bash
./helpers/check-compatibility.sh
```

**Checks Performed:**

| Check | Requirement | Failure Impact |
|-------|-------------|---------------|
| **Terragrunt** | >= 0.50.0 | Cannot run operations |
| **Terraform** | >= 1.12.2 | Provider compatibility issues |
| **jq** | Any version | Cannot parse JSON state |
| **SSH Agent** | Running | Cannot authenticate to nodes |
| **SSH Keys** | At least one loaded | Cannot connect to nodes |
| **Environment Variables** | PM_USER, PM_PASSWORD, PM_API_URL | Cannot authenticate to Proxmox API |

**Example Output - All Passing:**

```bash
$ ./helpers/check-compatibility.sh

================================================
   Proxmox Upgrade Environment Compatibility Check
================================================

✅ Terragrunt: 0.50.0 (>= 0.50.0 required)
✅ Terraform: 1.12.2 (>= 1.12.2 required)
✅ jq: 1.6 (required for JSON parsing)
✅ SSH agent: Running (PID 12345)
✅ SSH keys: 2 key(s) loaded
✅ PM_USER: Set (root@pam)
✅ PM_PASSWORD: Set (hidden)
✅ PM_API_URL: Set (https://hypersor001.lapin.net:8006/api2/json)

================================================
✅ ALL CHECKS PASSED - Environment is ready!
================================================
```

**Example Output - Some Failures:**

```bash
$ ./helpers/check-compatibility.sh

================================================
   Proxmox Upgrade Environment Compatibility Check
================================================

✅ Terragrunt: 0.50.0 (>= 0.50.0 required)
✅ Terraform: 1.12.2 (>= 1.12.2 required)
✅ jq: 1.6 (required for JSON parsing)
❌ SSH agent: Not running

   To fix: eval $(ssh-agent -s)
           ssh-add ~/.ssh/id_rsa

❌ Environment variable PM_USER: Not set

   To fix: export PM_USER="root@pam"
   Or: source .env

❌ Environment variable PM_PASSWORD: Not set

   To fix: export PM_PASSWORD="your-password"
   Or: source .env

✅ PM_API_URL: Set (https://hypersor001.lapin.net:8006/api2/json)

================================================
❌ CHECKS FAILED - Fix the issues above before proceeding
================================================
```

**When to Run:**

- Before first use
- After system updates
- When troubleshooting connection issues
- In CI/CD pipelines as a pre-check

**Exit Codes:**

- `0` - All checks passed
- `1` - One or more checks failed

**Integration Example:**

```bash
#!/bin/bash
# upgrade-wrapper.sh

# Ensure environment is ready
./helpers/check-compatibility.sh || {
  echo "Environment check failed"
  exit 1
}

# Proceed with upgrade
cd clusters/dc1
terragrunt apply -var="enable_auto_upgrade=true"
```

---

### cleanup-logs.sh

**Purpose:** Remove old log files and state files to ensure accurate reporting

**Usage:**

```bash
./helpers/cleanup-logs.sh
```

**Files Removed:**

| Pattern | Location | Purpose |
|---------|----------|---------|
| `proxmox-upgrade-*.log` | `/tmp/` | Package upgrade logs |
| `proxmox-reboot-*.flag` | `/tmp/` | Reboot requirement flags |
| `proxmox-vm-migration-state-*.json` | `/tmp/` | VM migration state |

**Files Preserved:**

- `terraform.tfstate` (never touched)
- `/tmp/proxmox-upgrade-reports/` (reports kept by default)

**Example Output:**

```bash
$ ./helpers/cleanup-logs.sh

🧹 Cleaning up old upgrade logs and state files...
  ✅ Removed upgrade logs
  ✅ Removed reboot flags
  ✅ Removed VM migration state files

✅ Cleanup complete!
You can now run a fresh upgrade with accurate reporting.
```

**When to Use:**

1. **Before New Upgrade Cycle**
   ```bash
   ./helpers/cleanup-logs.sh
   cd clusters/dc1
   terragrunt apply -var="enable_auto_upgrade=true"
   ```

2. **After Troubleshooting**
   ```bash
   # Fix issues, clean slate
   ./helpers/cleanup-logs.sh
   # Retry upgrade
   ```

3. **Testing/Development**
   ```bash
   # Clean between test runs
   ./helpers/cleanup-logs.sh
   ```

**What Gets Preserved:**

- Terraform state files (`.tfstate`)
- Upgrade reports (`/tmp/proxmox-upgrade-reports/*.txt`)
- SSH keys
- Environment variables

**Customization:**

To also remove old reports, edit the script:

```bash
# Uncomment in cleanup-logs.sh:
rm -f /tmp/proxmox-upgrade-reports/upgrade-report-*.txt
echo "  ✅ Removed old reports"
```

---

## Usage Patterns

### Complete New Cluster Setup

```bash
# 1. Check environment
./helpers/check-compatibility.sh

# 2. Add new cluster
./helpers/add-cluster.sh
# Follow prompts...

# 3. Verify configuration
cat clusters/<new-cluster>/terragrunt.hcl

# 4. Initialize
cd clusters/<new-cluster>
terragrunt init

# 5. Test with plan
terragrunt plan -var="enable_auto_upgrade=true"

# 6. Apply
terragrunt apply -var="enable_auto_upgrade=true"
```

### Pre-Upgrade Routine

```bash
# 1. Environment check
./helpers/check-compatibility.sh || exit 1

# 2. Clean old logs
./helpers/cleanup-logs.sh

# 3. Verify SSH access
ssh root@hypersor001 "pveversion"

# 4. Load environment
source .env

# 5. Proceed with upgrade
cd clusters/dc1
terragrunt apply -var="enable_auto_upgrade=true"
```

### Troubleshooting Workflow

```bash
# 1. Check what's wrong
./helpers/check-compatibility.sh

# 2. Fix identified issues
# (start ssh-agent, load keys, etc.)

# 3. Clean corrupted state
./helpers/cleanup-logs.sh

# 4. Retry operation
cd clusters/dc1
terragrunt apply -var="enable_auto_upgrade=true"
```

---

## Script Development

### Creating New Helper Scripts

Follow these conventions when adding new helpers:

1. **Location**: `helpers/<script-name>.sh`
2. **Permissions**: `chmod +x helpers/<script-name>.sh`
3. **Shebang**: `#!/bin/bash`
4. **Error Handling**: `set -e` (exit on error)
5. **Usage Function**: Include `--help` option
6. **Comments**: Document purpose and usage

**Template:**

```bash
#!/bin/bash
# Script: new-helper.sh
# Purpose: Brief description
# Usage: ./helpers/new-helper.sh [options]

set -e

# Help function
show_help() {
  cat << EOF
Usage: $0 [OPTIONS]

Description of what this script does.

OPTIONS:
  -h, --help     Show this help message
  -v, --verbose  Enable verbose output

EXAMPLES:
  $0
  $0 --verbose

EOF
}

# Parse arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    -h|--help)
      show_help
      exit 0
      ;;
    -v|--verbose)
      VERBOSE=true
      shift
      ;;
    *)
      echo "Unknown option: $1"
      show_help
      exit 1
      ;;
  esac
done

# Main logic
main() {
  echo "Executing helper script..."
  # Your code here
}

main
```

### Testing Helper Scripts

```bash
# Test with ShellCheck (static analysis)
shellcheck helpers/*.sh

# Test in isolated environment
docker run --rm -v $(pwd):/workspace -w /workspace debian:bookworm bash -c "
  apt-get update && apt-get install -y jq curl
  ./helpers/check-compatibility.sh
"
```

---

## Integration with CI/CD

### GitLab CI Example

```yaml
# .gitlab-ci.yml

stages:
  - check
  - upgrade

environment-check:
  stage: check
  script:
    - ./helpers/check-compatibility.sh
  only:
    - schedules

upgrade-cluster:
  stage: upgrade
  script:
    - source .env
    - eval $(ssh-agent -s)
    - ssh-add <(echo "$SSH_PRIVATE_KEY")
    - ./helpers/cleanup-logs.sh
    - cd clusters/dc1
    - terragrunt apply -var="enable_auto_upgrade=true" -auto-approve
  artifacts:
    paths:
      - /tmp/proxmox-upgrade-reports/
    expire_in: 30 days
  only:
    - schedules
```

### GitHub Actions Example

```yaml
# .github/workflows/proxmox-upgrade.yml

name: Proxmox Cluster Upgrade

on:
  schedule:
    - cron: '0 2 * * 0'  # Every Sunday at 2 AM
  workflow_dispatch:  # Manual trigger

jobs:
  upgrade:
    runs-on: ubuntu-latest
    
    steps:
      - uses: actions/checkout@v3
      
      - name: Install dependencies
        run: |
          sudo apt-get update
          sudo apt-get install -y jq
          
      - name: Setup Terragrunt
        uses: autero1/action-terragrunt@v1.3.2
        with:
          terragrunt_version: 0.50.0
          
      - name: Check environment
        run: ./helpers/check-compatibility.sh
        env:
          PM_USER: ${{ secrets.PROXMOX_USER }}
          PM_PASSWORD: ${{ secrets.PROXMOX_PASSWORD }}
          PM_API_URL: ${{ secrets.PROXMOX_API_URL }}
          
      - name: Setup SSH
        run: |
          eval $(ssh-agent -s)
          ssh-add - <<< "${{ secrets.SSH_PRIVATE_KEY }}"
          
      - name: Clean logs
        run: ./helpers/cleanup-logs.sh
        
      - name: Upgrade cluster
        run: |
          cd clusters/dc1
          terragrunt apply -var="enable_auto_upgrade=true" -auto-approve
        env:
          PM_USER: ${{ secrets.PROXMOX_USER }}
          PM_PASSWORD: ${{ secrets.PROXMOX_PASSWORD }}
          PM_API_URL: ${{ secrets.PROXMOX_API_URL }}
          
      - name: Upload reports
        uses: actions/upload-artifact@v3
        with:
          name: upgrade-reports
          path: /tmp/proxmox-upgrade-reports/
```

---

## Advanced Usage

### Automated Pre-Upgrade Checks

Create a comprehensive pre-upgrade script:

```bash
#!/bin/bash
# helpers/pre-upgrade-check.sh

set -e

echo "=== Pre-Upgrade Checklist ==="

# 1. Environment
echo "1. Checking environment..."
./helpers/check-compatibility.sh || exit 1

# 2. Cluster health
echo "2. Checking cluster health..."
for cluster in clusters/*/; do
  cluster_name=$(basename "$cluster")
  echo "  Checking $cluster_name..."
  
  # Get first node from terragrunt.hcl
  first_node=$(grep -A 1 "nodes = \[" "$cluster/terragrunt.hcl" | grep "host_name" | head -1 | cut -d'"' -f2)
  
  # Check cluster status
  ssh "root@$first_node" "pvecm status" >/dev/null 2>&1 || {
    echo "  ❌ $cluster_name cluster not quorate"
    exit 1
  }
  
  echo "  ✅ $cluster_name is healthy"
done

# 3. Storage health
echo "3. Checking storage..."
for cluster in clusters/*/; do
  cluster_name=$(basename "$cluster")
  first_node=$(grep -A 1 "nodes = \[" "$cluster/terragrunt.hcl" | grep "host_name" | head -1 | cut -d'"' -f2)
  
  ssh "root@$first_node" "pvesm status" | grep -v "^Type" | while read -r line; do
    status=$(echo "$line" | awk '{print $5}')
    if [ "$status" != "active" ]; then
      echo "  ⚠️  Storage issue in $cluster_name"
    fi
  done
done

# 4. Backup verification
echo "4. Checking recent backups..."
# (Add your backup verification logic)

echo ""
echo "✅ All pre-upgrade checks passed!"
echo "Ready to proceed with upgrade."
```

### Custom Report Aggregation

Create a script to aggregate all cluster reports:

```bash
#!/bin/bash
# helpers/aggregate-reports.sh

REPORT_DIR="/tmp/proxmox-upgrade-reports"
OUTPUT="upgrade-summary-$(date +%Y%m%d-%H%M%S).txt"

{
  echo "================================================"
  echo "  PROXMOX CLUSTER UPGRADE SUMMARY"
  echo "  Generated: $(date)"
  echo "================================================"
  echo ""
  
  for report in "$REPORT_DIR"/upgrade-report-*.txt; do
    if [ -f "$report" ]; then
      echo "----------------------------------------"
      cat "$report"
      echo ""
    fi
  done
  
  echo "================================================"
  echo "  END OF SUMMARY"
  echo "================================================"
} > "$OUTPUT"

echo "📊 Aggregate report saved to: $OUTPUT"

# Optionally email the report
# mail -s "Proxmox Upgrade Summary" admin@example.com < "$OUTPUT"
```

---

## Troubleshooting

### Script Execution Errors

**Error:** `Permission denied`

```bash
# Fix permissions
chmod +x helpers/*.sh
```

**Error:** `line 2: $'\r': command not found`

```bash
# Fix line endings (Windows → Unix)
dos2unix helpers/*.sh
# Or
sed -i 's/\r$//' helpers/*.sh
```

### Helper Script Not Found

```bash
# Ensure you're in project root
pwd  # Should end with /proxmoxUpgrade

# List helpers
ls -la helpers/

# If missing, check Git
git status helpers/
```

### Check Fails But Environment is Correct

```bash
# Re-source environment
source .env

# Verify manually
echo $PM_USER
ssh-add -l

# Re-run check
./helpers/check-compatibility.sh
```

---

## Future Enhancements

Potential additions to the helpers directory:

1. **backup-verify.sh** - Verify recent backups before upgrades
2. **report-email.sh** - Email upgrade reports to administrators
3. **schedule-upgrade.sh** - Interactive maintenance window scheduler
4. **rollback.sh** - Automated rollback procedures
5. **health-check.sh** - Comprehensive cluster health validation
6. **migrate-all-vms.sh** - Utility to manually migrate all VMs from a node

---

## Contributing

When contributing helper scripts:

1. Follow the template structure
2. Include comprehensive error handling
3. Add `--help` documentation
4. Test on fresh environment
5. Update this README

---

## Summary

The helper scripts provide:

- ✅ **Environment Validation** - Pre-flight checks
- ✅ **Cluster Setup** - Interactive configuration
- ✅ **Maintenance** - Log cleanup and housekeeping
- ✅ **Troubleshooting** - Diagnostic tools
- ✅ **Automation** - CI/CD integration examples

Use these scripts to streamline operations and reduce manual overhead.

---

*For main documentation, see [README.md](../README.md)*
*For detailed usage, see [QUICKSTART.md](../QUICKSTART.md)*

