#!/bin/bash

# Proxmox VE Upgrade Script
# This script performs system updates on a Proxmox node

set -e

# Default values
HOST=""
USER="root"
NODE=""
TIMEOUT=3600

# Parse command line arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --host)
      HOST="$2"
      shift 2
      ;;
    --user)
      USER="$2"
      shift 2
      ;;
    --node)
      NODE="$2"
      shift 2
      ;;
    --timeout)
      TIMEOUT="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1"
      exit 1
      ;;
  esac
done

# Validate required parameters
if [ -z "$HOST" ] || [ -z "$NODE" ]; then
  echo "Error: Missing required parameters"
  echo "Usage: $0 --host <host> --node <node> [--user <user>] [--timeout <timeout>]"
  exit 1
fi

# Use SSH agent authentication (no explicit key)
SSH_CMD="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null $USER@$HOST"

# Log file for reporting
LOG_FILE="/tmp/proxmox-upgrade-${NODE}.log"
echo "=== Upgrade Log for $NODE ===" > "$LOG_FILE"
echo "Started: $(date)" >> "$LOG_FILE"
echo "" >> "$LOG_FILE"

echo "[$(date)] Starting upgrade process for node: $NODE"

# Update package lists
echo "[$(date)] Updating package lists..."
$SSH_CMD "apt-get update" || {
  echo "Error: Failed to update package lists"
  exit 1
}

# Check for available upgrades
echo "[$(date)] Checking for available upgrades..."
UPGRADES=$($SSH_CMD "apt list --upgradable 2>/dev/null | grep -v 'Listing...' | wc -l")
echo "[$(date)] Found $UPGRADES package(s) to upgrade"

if [ "$UPGRADES" -eq 0 ]; then
  echo "[$(date)] No upgrades available for $NODE"
  exit 0
fi

# Show what will be upgraded
echo "[$(date)] Packages to be upgraded:"
echo "" >> "$LOG_FILE"
echo "Packages to be upgraded:" >> "$LOG_FILE"
$SSH_CMD "apt list --upgradable 2>/dev/null | grep -v 'Listing...'" | tee -a "$LOG_FILE" || true

# Perform upgrade with timeout (if available)
echo "[$(date)] Performing system upgrade (this may take a while)..."

# Check if timeout command is available
if command -v timeout >/dev/null 2>&1; then
  echo "[$(date)] Using timeout of $TIMEOUT seconds"
  timeout $TIMEOUT $SSH_CMD "DEBIAN_FRONTEND=noninteractive apt-get dist-upgrade -y -o Dpkg::Options::='--force-confdef' -o Dpkg::Options::='--force-confold'" || {
    EXIT_CODE=$?
    if [ $EXIT_CODE -eq 124 ]; then
      echo "Error: Upgrade timed out after $TIMEOUT seconds"
    else
      echo "Error: Upgrade failed with exit code $EXIT_CODE"
    fi
    exit 1
  }
else
  echo "[$(date)] Warning: 'timeout' command not found, running without timeout"
  $SSH_CMD "DEBIAN_FRONTEND=noninteractive apt-get dist-upgrade -y -o Dpkg::Options::='--force-confdef' -o Dpkg::Options::='--force-confold'" || {
    EXIT_CODE=$?
    echo "Error: Upgrade failed with exit code $EXIT_CODE"
    exit 1
  }
fi

# Clean up
echo "[$(date)] Cleaning up..."
$SSH_CMD "apt-get autoremove -y && apt-get autoclean" || {
  echo "Warning: Cleanup failed, but upgrade was successful"
}

echo "[$(date)] Upgrade completed successfully for node: $NODE"
echo "" >> "$LOG_FILE"
echo "Completed: $(date)" >> "$LOG_FILE"
echo "Status: SUCCESS" >> "$LOG_FILE"
echo "" >> "$LOG_FILE"
echo "Upgraded $UPGRADES package(s)" >> "$LOG_FILE"

exit 0

