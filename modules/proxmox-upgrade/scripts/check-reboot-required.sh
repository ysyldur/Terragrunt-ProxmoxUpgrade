#!/bin/bash

# Script to check if a Proxmox node requires a reboot after updates

set -e

# Default values
HOST=""
USER="root"
NODE=""
PRE_CHECK=false
POST_CHECK=false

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
    --pre-check)
      PRE_CHECK=true
      shift
      ;;
    --post-check)
      POST_CHECK=true
      shift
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
  echo "Usage: $0 --host <host> --node <node> [--user <user>] [--pre-check|--post-check]"
  exit 1
fi

# Use SSH agent authentication (no explicit key)
SSH_CMD="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null $USER@$HOST"

if [ "$PRE_CHECK" = true ]; then
  echo "[$(date)] Pre-upgrade check for node: $NODE"
  
  # Get current kernel version
  CURRENT_KERNEL=$($SSH_CMD "uname -r")
  echo "[$(date)] Current kernel: $CURRENT_KERNEL"
  
  # Get current PVE version
  PVE_VERSION=$($SSH_CMD "pveversion")
  echo "[$(date)] Current PVE version: $PVE_VERSION"
  
  # Check if reboot is already required
  if $SSH_CMD "[ -f /var/run/reboot-required ]"; then
    echo "[$(date)] WARNING: Node $NODE already requires a reboot before upgrade"
  else
    echo "[$(date)] No reboot required before upgrade"
  fi
  
  exit 0
fi

if [ "$POST_CHECK" = true ]; then
  echo "[$(date)] Post-upgrade check for node: $NODE"
  
  REBOOT_REQUIRED=false
  
  # Check if kernel was updated (Proxmox uses proxmox-kernel-*)
  RUNNING_KERNEL=$($SSH_CMD "uname -r" | tr -d '\n\r')
  
  # Get the latest installed Proxmox kernel
  INSTALLED_KERNEL=$($SSH_CMD "dpkg -l | grep 'ii.*proxmox-kernel-[0-9]' | awk '{print \$2}' | sed 's/proxmox-kernel-//' | sed 's/-signed//' | sort -V | tail -1" | tr -d '\n\r')
  
  echo "[$(date)] Running kernel: $RUNNING_KERNEL"
  echo "[$(date)] Latest installed kernel: $INSTALLED_KERNEL"
  
  # If running kernel matches the latest installed kernel, system is up-to-date
  if [ -n "$INSTALLED_KERNEL" ] && [[ "$RUNNING_KERNEL" == *"$INSTALLED_KERNEL"* ]]; then
    echo "[$(date)] Kernel is up to date (running latest version)"
    # Clear any stale reboot-required flag since kernel is current
    $SSH_CMD "rm -f /var/run/reboot-required" 2>/dev/null || true
  elif [ -n "$INSTALLED_KERNEL" ]; then
    echo "[$(date)] Reboot required: Kernel updated (running: $RUNNING_KERNEL, installed: $INSTALLED_KERNEL)"
    REBOOT_REQUIRED=true
  fi
  
  # Check for reboot-required file (only if kernel check didn't already require reboot)
  if [ "$REBOOT_REQUIRED" = false ] && $SSH_CMD "[ -f /var/run/reboot-required ]"; then
    echo "[$(date)] Reboot required: /var/run/reboot-required file exists"
    REBOOT_REQUIRED=true
  fi
  
  # Check for processes using deleted libraries (indication of needed restart/reboot)
  DELETED_LIBS=$($SSH_CMD "lsof +c 0 2>/dev/null | grep -E '(DEL|deleted)' | grep -E '\.so' | wc -l" || echo "0")
  if [ "$DELETED_LIBS" -gt 10 ]; then
    echo "[$(date)] Warning: $DELETED_LIBS processes using deleted libraries (consider reboot)"
  fi
  
  # Check if proxmox services need restart
  SERVICES_NEED_RESTART=$($SSH_CMD "needrestart -b 2>/dev/null | grep 'NEEDRESTART-SVC' | wc -l" || echo "0")
  if [ "$SERVICES_NEED_RESTART" -gt 0 ]; then
    echo "[$(date)] $SERVICES_NEED_RESTART service(s) need restart"
    # For critical system updates, reboot is preferred
    if $SSH_CMD "needrestart -b 2>/dev/null | grep -qE 'NEEDRESTART-KSTA: (2|3)'"; then
      echo "[$(date)] Reboot required: Critical kernel/system libraries updated"
      REBOOT_REQUIRED=true
    fi
  fi
  
  # Output result for parsing
  if [ "$REBOOT_REQUIRED" = true ]; then
    # Create flag file for reporting
    REBOOT_FLAG="/tmp/proxmox-reboot-${NODE}.flag"
    echo "Kernel or critical system libraries updated" > "$REBOOT_FLAG"
    echo "true"
    exit 0
  else
    echo "[$(date)] No reboot required after upgrade"
    # Remove flag file if it exists
    rm -f "/tmp/proxmox-reboot-${NODE}.flag" 2>/dev/null || true
    echo "false"
    exit 0
  fi
fi

echo "Error: Must specify --pre-check or --post-check"
exit 1

