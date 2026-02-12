#!/bin/bash

# Script to clean up old upgrade logs and state files
# Use this before running a new upgrade to get accurate reports

echo "🧹 Cleaning up old upgrade logs and state files..."

# Remove all upgrade logs
rm -f /tmp/proxmox-upgrade-*.log
echo "  ✅ Removed upgrade logs"

# Remove all reboot flag files
rm -f /tmp/proxmox-reboot-*.flag
echo "  ✅ Removed reboot flags"

# Remove all VM migration state files
rm -f /tmp/proxmox-vm-migration-state-*.json
echo "  ✅ Removed VM migration state files"

# Optionally clean up old reports (uncomment if desired)
# rm -f /tmp/proxmox-upgrade-reports/upgrade-report-*.txt
# echo "  ✅ Removed old reports"

echo ""
echo "✅ Cleanup complete!"
echo "You can now run a fresh upgrade with accurate reporting."
