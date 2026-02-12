#!/bin/bash

# Script to generate upgrade summary report
# This script reads the state files created during upgrade and generates a summary

set -e

# Default values
NODE=""
HOST=""
USER="root"
CLUSTER=""
AUTO_REBOOT=""
SKIP_VM_MIGRATION=""

# Parse command line arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --node)
      NODE="$2"
      shift 2
      ;;
    --host)
      HOST="$2"
      shift 2
      ;;
    --user)
      USER="$2"
      shift 2
      ;;
    --cluster)
      CLUSTER="$2"
      shift 2
      ;;
    --auto-reboot)
      AUTO_REBOOT="$2"
      shift 2
      ;;
    --skip-vm-migration)
      SKIP_VM_MIGRATION="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1"
      exit 1
      ;;
  esac
done

# Validate required parameters
if [ -z "$NODE" ] || [ -z "$HOST" ]; then
  echo "Error: Missing required parameters"
  echo "Usage: $0 --node <node> --host <host> [--user <user>] [--cluster <cluster>]"
  exit 1
fi

SSH_CMD="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null $USER@$HOST"

# Report files
REPORT_DIR="/tmp/proxmox-upgrade-reports"
REPORT_FILE="$REPORT_DIR/upgrade-report-${NODE}.txt"
STATE_FILE="/tmp/proxmox-vm-migration-state-${NODE}.json"

mkdir -p "$REPORT_DIR"

echo "==========================================" > "$REPORT_FILE"
echo "  PROXMOX UPGRADE REPORT" >> "$REPORT_FILE"
echo "==========================================" >> "$REPORT_FILE"
echo "" >> "$REPORT_FILE"
echo "Node: $NODE" >> "$REPORT_FILE"
echo "Cluster: ${CLUSTER:-N/A}" >> "$REPORT_FILE"
echo "Date: $(date '+%Y-%m-%d %H:%M:%S')" >> "$REPORT_FILE"
echo "" >> "$REPORT_FILE"

# Get current PVE version
echo "==========================================" >> "$REPORT_FILE"
echo "CURRENT VERSION" >> "$REPORT_FILE"
echo "==========================================" >> "$REPORT_FILE"
PVE_VERSION=$($SSH_CMD "pveversion" 2>/dev/null || echo "Unable to retrieve")
echo "$PVE_VERSION" >> "$REPORT_FILE"
echo "" >> "$REPORT_FILE"

# Get kernel version
KERNEL_VERSION=$($SSH_CMD "uname -r" 2>/dev/null || echo "Unable to retrieve")
echo "Kernel: $KERNEL_VERSION" >> "$REPORT_FILE"
echo "" >> "$REPORT_FILE"

# Check if upgrade log exists
UPGRADE_LOG="/tmp/proxmox-upgrade-${NODE}.log"
if [ -f "$UPGRADE_LOG" ]; then
  echo "==========================================" >> "$REPORT_FILE"
  echo "PACKAGES UPGRADED" >> "$REPORT_FILE"
  echo "==========================================" >> "$REPORT_FILE"
  
  # Count upgraded packages (look for actual upgrade lines or "upgradable from:")
  UPGRADED_COUNT=$(grep -c "upgradable from:" "$UPGRADE_LOG" 2>/dev/null || echo "0")
  
  # Clean the count (remove any whitespace/newlines)
  UPGRADED_COUNT=$(echo "$UPGRADED_COUNT" | tr -d '\n\r' | tr -d ' ')
  
  # If no upgradable packages found, check for actual upgrade confirmation
  if [ "$UPGRADED_COUNT" -eq 0 ] 2>/dev/null; then
    UPGRADED_COUNT=$(grep -c "Upgraded:" "$UPGRADE_LOG" 2>/dev/null || echo "0")
    UPGRADED_COUNT=$(echo "$UPGRADED_COUNT" | tr -d '\n\r' | tr -d ' ')
  fi
  
  echo "Total packages upgraded: $UPGRADED_COUNT" >> "$REPORT_FILE"
  echo "" >> "$REPORT_FILE"
  
  # List packages that were available for upgrade
  if grep -q "upgradable from:" "$UPGRADE_LOG" 2>/dev/null; then
    echo "Packages that were upgraded:" >> "$REPORT_FILE"
    grep "upgradable from:" "$UPGRADE_LOG" | head -15 >> "$REPORT_FILE"
    echo "" >> "$REPORT_FILE"
  fi
else
  echo "==========================================" >> "$REPORT_FILE"
  echo "PACKAGES UPGRADED" >> "$REPORT_FILE"
  echo "==========================================" >> "$REPORT_FILE"
  echo "No upgrade log found (upgrade may have been skipped or no packages to update)" >> "$REPORT_FILE"
  echo "" >> "$REPORT_FILE"
fi

# Check for reboot status and VM migration
# Logic: 
#  1. VM migration state file exists = reboot was performed automatically
#  2. Check actual kernel vs installed kernel to detect manual reboots
REBOOT_REQUIRED_FLAG="/tmp/proxmox-reboot-${NODE}.flag"
REBOOT_PERFORMED=false
VM_MIGRATION_PERFORMED=false
REBOOT_REQUIRED=false

# Check if VMs were migrated (this indicates reboot was performed with auto_reboot=true)
if [ -f "$STATE_FILE" ]; then
  VM_MIGRATION_PERFORMED=true
  REBOOT_PERFORMED=true
fi

# Check current kernel vs installed kernel to detect if reboot was done (manually or automatically)
RUNNING_KERNEL=$($SSH_CMD "uname -r" 2>/dev/null | tr -d '\n\r')
INSTALLED_KERNEL=$($SSH_CMD "dpkg -l | grep 'ii.*proxmox-kernel-[0-9]' | awk '{print \$2}' | sed 's/proxmox-kernel-//' | sed 's/-signed//' | sort -V | tail -1" 2>/dev/null | tr -d '\n\r')

# If flag file exists, reboot was required
if [ -f "$REBOOT_REQUIRED_FLAG" ]; then
  REBOOT_REQUIRED=true
fi

# Check if running kernel matches latest installed kernel (use contains match for robustness)
if [ -n "$RUNNING_KERNEL" ] && [ -n "$INSTALLED_KERNEL" ]; then
  if [[ "$RUNNING_KERNEL" == *"$INSTALLED_KERNEL"* ]]; then
    # Node is running the latest kernel
    if [ "$REBOOT_REQUIRED" = true ] && [ "$VM_MIGRATION_PERFORMED" = false ]; then
      # Reboot was required and kernel is now current = manual reboot was performed
      REBOOT_PERFORMED=true
      # Clean up the flag file since reboot was done
      rm -f "$REBOOT_REQUIRED_FLAG" 2>/dev/null || true
      REBOOT_REQUIRED=false
    fi
  fi
fi

# Display reboot status
echo "==========================================" >> "$REPORT_FILE"
echo "REBOOT STATUS" >> "$REPORT_FILE"
echo "==========================================" >> "$REPORT_FILE"

if [ "$REBOOT_PERFORMED" = true ]; then
  if [ "$VM_MIGRATION_PERFORMED" = true ]; then
    echo "✅ YES - Node was rebooted automatically with VM migration" >> "$REPORT_FILE"
  else
    echo "✅ YES - Node was rebooted (manual reboot detected)" >> "$REPORT_FILE"
  fi
  echo "Running kernel: $RUNNING_KERNEL" >> "$REPORT_FILE"
elif [ "$REBOOT_REQUIRED" = true ]; then
  echo "⚠️  REBOOT REQUIRED BUT NOT PERFORMED" >> "$REPORT_FILE"
  REBOOT_REASON=$(cat "$REBOOT_REQUIRED_FLAG" 2>/dev/null || echo "Kernel or critical system libraries updated")
  echo "Reason: $REBOOT_REASON" >> "$REPORT_FILE"
  echo "Running kernel: $RUNNING_KERNEL" >> "$REPORT_FILE"
  echo "Installed kernel: $INSTALLED_KERNEL" >> "$REPORT_FILE"
  echo "" >> "$REPORT_FILE"
  echo "Note: Reboot was not performed (auto_reboot=false or manual intervention required)" >> "$REPORT_FILE"
else
  echo "✅ NO REBOOT REQUIRED - Upgrade completed without downtime" >> "$REPORT_FILE"
  echo "Running kernel: $RUNNING_KERNEL" >> "$REPORT_FILE"
fi
echo "" >> "$REPORT_FILE"

# Display VM migration status
echo "==========================================" >> "$REPORT_FILE"
echo "VM MIGRATION STATUS" >> "$REPORT_FILE"
echo "==========================================" >> "$REPORT_FILE"

if [ "$VM_MIGRATION_PERFORMED" = true ]; then
  echo "✅ YES - VMs were migrated for reboot" >> "$REPORT_FILE"
  echo "" >> "$REPORT_FILE"
  
  # Count VMs migrated
  VM_COUNT=$(jq '. | length' "$STATE_FILE" 2>/dev/null || echo "0")
  echo "Number of VMs migrated: $VM_COUNT" >> "$REPORT_FILE"
  echo "" >> "$REPORT_FILE"
  
  if [ "$VM_COUNT" -gt 0 ]; then
    echo "Migrated VMs:" >> "$REPORT_FILE"
    jq -r '.[] | "  - VM \(.vmid): \(.name) → migrated to \(.target_node) → restored to \(.original_node)"' "$STATE_FILE" 2>/dev/null >> "$REPORT_FILE" || echo "  Unable to parse VM details" >> "$REPORT_FILE"
    echo "" >> "$REPORT_FILE"
  fi
else
  echo "❌ NO - No VM migration performed" >> "$REPORT_FILE"
  if [ -f "$REBOOT_REQUIRED_FLAG" ]; then
    # Determine the actual reason based on variables
    if [ "$AUTO_REBOOT" = "false" ]; then
      echo "Reason: auto_reboot=false (manual reboot required)" >> "$REPORT_FILE"
    elif [ "$SKIP_VM_MIGRATION" = "true" ]; then
      echo "Reason: skip_vm_migration=true" >> "$REPORT_FILE"
    else
      echo "Reason: Unknown (check configuration)" >> "$REPORT_FILE"
    fi
  else
    echo "Reason: No reboot required" >> "$REPORT_FILE"
  fi
  echo "" >> "$REPORT_FILE"
fi

# Cluster status
echo "==========================================" >> "$REPORT_FILE"
echo "CLUSTER STATUS" >> "$REPORT_FILE"
echo "==========================================" >> "$REPORT_FILE"
CLUSTER_STATUS=$($SSH_CMD "pvecm status" 2>/dev/null || echo "Unable to retrieve cluster status")
echo "$CLUSTER_STATUS" >> "$REPORT_FILE"
echo "" >> "$REPORT_FILE"

# Summary
echo "==========================================" >> "$REPORT_FILE"
echo "SUMMARY" >> "$REPORT_FILE"
echo "==========================================" >> "$REPORT_FILE"

SUMMARY="Upgrade completed for $NODE"

if [ "$REBOOT_PERFORMED" = true ]; then
  SUMMARY="$SUMMARY with reboot"
  if [ "$VM_MIGRATION_PERFORMED" = true ]; then
    SUMMARY="$SUMMARY and VM migration"
  fi
elif [ -f "$REBOOT_REQUIRED_FLAG" ]; then
  SUMMARY="$SUMMARY - REBOOT REQUIRED but not performed (manual action needed)"
else
  SUMMARY="$SUMMARY without downtime (no reboot required)"
fi

echo "$SUMMARY" >> "$REPORT_FILE"
echo "" >> "$REPORT_FILE"
echo "Report generated: $(date '+%Y-%m-%d %H:%M:%S')" >> "$REPORT_FILE"
echo "==========================================" >> "$REPORT_FILE"

# Display report
cat "$REPORT_FILE"

# Save to a permanent location if cluster is specified
if [ -n "$CLUSTER" ]; then
  CLUSTER_REPORT="$REPORT_DIR/upgrade-report-${CLUSTER}-$(date +%Y%m%d-%H%M%S).txt"
  cp "$REPORT_FILE" "$CLUSTER_REPORT"
  echo ""
  echo "📄 Full report saved to: $CLUSTER_REPORT"
fi

exit 0

