#!/bin/bash
# Script to migrate VMs from/to a Proxmox node using pvenode migrateall
# Uses SSH agent for authentication

set -e

# Default values
HOST=""
USER="root"
NODE=""
CLUSTER=""
TIMEOUT=1800
ACTION=""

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
    --cluster)
      CLUSTER="$2"
      shift 2
      ;;
    --timeout)
      TIMEOUT="$2"
      shift 2
      ;;
    --action)
      ACTION="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1"
      exit 1
      ;;
  esac
done

# State file must be set after NODE is parsed
STATE_FILE="/tmp/proxmox-vm-migration-state-${NODE}.json"

# Validate required parameters
if [ -z "$HOST" ] || [ -z "$NODE" ] || [ -z "$ACTION" ]; then
  echo "Error: Missing required parameters"
  echo "Usage: $0 --host <host> --node <node> --action <migrate-out|migrate-back> [--user <user>] [--cluster <cluster>]"
  exit 1
fi

# Check if jq is installed
if ! command -v jq &> /dev/null; then
  echo "Error: jq is not installed. Please install jq first."
  echo "  macOS: brew install jq"
  echo "  Debian/Ubuntu: sudo apt-get install jq"
  exit 1
fi

# Use SSH agent authentication (no explicit key)
SSH_CMD="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null $USER@$HOST"

# Function to get list of ALL VMs on a node with their details
get_vms_on_node() {
  local node=$1
  $SSH_CMD "pvesh get /cluster/resources --type vm --output-format json" | \
    jq -r ".[] | select(.node == \"$node\" and .status == \"running\") | {vmid: .vmid, name: .name, node: .node}"
}

# Function to get available target nodes
get_available_nodes() {
  local exclude_node=$1
  $SSH_CMD "pvesh get /nodes --output-format json" | \
    jq -r ".[] | select(.node != \"$exclude_node\" and .status == \"online\") | .node"
}

# Main logic
if [ "$ACTION" = "migrate-out" ]; then
  echo "[$(date)] Starting VM migration away from node: $NODE"
  
  # Get list of VMs on this node
  VMS_JSON=$(get_vms_on_node "$NODE")
  
  if [ -z "$VMS_JSON" ] || [ "$VMS_JSON" = "null" ]; then
    echo "[$(date)] No running VMs found on node $NODE"
    echo "[]" > "$STATE_FILE"
    exit 0
  fi
  
  # Count VMs
  VM_COUNT=$(echo "$VMS_JSON" | jq -s 'length')
  echo "[$(date)] Found $VM_COUNT running VM(s) on node $NODE"
  
  # Save VM list to state file for restoration
  echo "$VMS_JSON" | jq -s '.' > "$STATE_FILE"
  echo "[$(date)] VM list saved to: $STATE_FILE"
  
  # Get available target nodes
  TARGET_NODES=$(get_available_nodes "$NODE")
  
  if [ -z "$TARGET_NODES" ]; then
    echo "Error: No available target nodes found for migration"
    exit 1
  fi
  
  # Convert to array and select first target (round-robin will be handled by Proxmox)
  TARGET_ARRAY=($TARGET_NODES)
  PRIMARY_TARGET="${TARGET_ARRAY[0]}"
  
  echo "[$(date)] Available target nodes: $TARGET_NODES"
  echo "[$(date)] Primary target node: $PRIMARY_TARGET"
  echo "[$(date)] Migrating ALL VMs from $NODE to cluster (starting with $PRIMARY_TARGET)..."
  
  # Use pvenode migrateall to migrate ALL VMs at once
  # --maxworkers 10 allows 10 parallel migrations
  if $SSH_CMD "pvenode migrateall $PRIMARY_TARGET --maxworkers 10"; then
    echo "[$(date)] ✅ Successfully migrated all VMs from $NODE"
  else
    echo "[$(date)] ⚠️  Warning: Some VMs may have failed to migrate"
    # Don't exit here - continue with reboot as partial migration is still useful
  fi
  
  # Verify all VMs are migrated
  REMAINING_VMS=$($SSH_CMD "qm list | grep running | wc -l" | tr -d ' ')
  echo "[$(date)] Verification: $REMAINING_VMS VM(s) still running on $NODE"
  
  if [ "$REMAINING_VMS" -gt 0 ]; then
    echo "[$(date)] ⚠️  WARNING: Not all VMs were migrated!"
    $SSH_CMD "qm list | grep running"
  else
    echo "[$(date)] ✅ Node $NODE is fully drained (no VMs running)"
  fi
  
  echo "[$(date)] VM migration away from $NODE completed"
  
elif [ "$ACTION" = "migrate-back" ]; then
  echo "[$(date)] Starting VM migration back to node: $NODE"
  
  # Check if state file exists
  if [ ! -f "$STATE_FILE" ]; then
    echo "[$(date)] No state file found, no VMs to migrate back"
    exit 0
  fi
  
  echo "[$(date)] Reading migration state from: $STATE_FILE"
  
  # Read original VM locations
  VMS_TO_RESTORE=$(cat "$STATE_FILE")
  
  if [ -z "$VMS_TO_RESTORE" ] || [ "$VMS_TO_RESTORE" = "[]" ]; then
    echo "[$(date)] No VMs to migrate back to node $NODE"
    rm -f "$STATE_FILE"
    exit 0
  fi
  
  # Extract VM IDs
  VM_IDS=$(echo "$VMS_TO_RESTORE" | jq -r '.[].vmid' | tr '\n' ',' | sed 's/,$//')
  VM_COUNT=$(echo "$VMS_TO_RESTORE" | jq 'length')
  
  echo "[$(date)] Will restore $VM_COUNT VM(s) back to $NODE: $VM_IDS"
  
  # Check current locations and build list of VMs that need migration
  echo "[$(date)] Checking current VM locations..."
  
  # Get all current VM locations in ONE API call
  ALL_VMS_JSON=$($SSH_CMD "pvesh get /cluster/resources --type vm --output-format json")
  
  VMS_TO_MIGRATE=""
  SOURCE_NODE=""
  FIRST_VM=true
  
  # Parse state file and check each VM
  for vm_data in $(echo "$VMS_TO_RESTORE" | jq -c '.[]'); do
    VMID=$(echo "$vm_data" | jq -r '.vmid')
    VM_NAME=$(echo "$vm_data" | jq -r '.name')
    ORIGINAL_NODE=$(echo "$vm_data" | jq -r '.node')
    
    # Get current node from the JSON we already fetched
    CURRENT_NODE=$(echo "$ALL_VMS_JSON" | jq -r ".[] | select(.vmid == $VMID) | .node")
    
    if [ -z "$CURRENT_NODE" ]; then
      echo "[$(date)] ⚠️  VM $VMID ($VM_NAME) not found in cluster"
      continue
    fi
    
    if [ "$CURRENT_NODE" = "$ORIGINAL_NODE" ]; then
      echo "[$(date)] ✅ VM $VMID ($VM_NAME) already on $ORIGINAL_NODE"
    else
      echo "[$(date)] 🔄 VM $VMID ($VM_NAME) is on $CURRENT_NODE, needs to return to $ORIGINAL_NODE"
      
      # Build comma-separated list
      if [ "$FIRST_VM" = true ]; then
        VMS_TO_MIGRATE="$VMID"
        FIRST_VM=false
      else
        VMS_TO_MIGRATE="$VMS_TO_MIGRATE,$VMID"
      fi
      
      # Remember source node (should be same for all VMs after migrateall)
      if [ -z "$SOURCE_NODE" ]; then
        SOURCE_NODE="$CURRENT_NODE"
      fi
    fi
  done
  
  if [ -z "$VMS_TO_MIGRATE" ]; then
    echo "[$(date)] ✅ All VMs are already on their original node $NODE"
    rm -f "$STATE_FILE"
    exit 0
  fi
  
  # Check if we have any VMs to migrate
  if [ -z "$SOURCE_NODE" ]; then
    echo "[$(date)] ❌ Error: Cannot determine source node for VM migration"
    exit 1
  fi
  
  echo "[$(date)] Migrating VMs back to $NODE: $VMS_TO_MIGRATE"
  echo "[$(date)] Using pvenode migrateall with --maxworkers 10..."
  echo "[$(date)] Source node: $SOURCE_NODE, Target node: $NODE"
  
  # Use pvenode migrateall from the SOURCE node to migrate VMs back to original node
  SOURCE_SSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null $USER@$SOURCE_NODE"
  
  if $SOURCE_SSH "pvenode migrateall $NODE --maxworkers 10 --vms $VMS_TO_MIGRATE"; then
    echo "[$(date)] ✅ Successfully migrated all VMs back to $NODE"
  else
    echo "[$(date)] ⚠️  Warning: Some VMs may have failed to migrate back"
  fi
  
  # Verify all VMs are back
  echo "[$(date)] Verifying VM locations..."
  ALL_RESTORED=true
  
  # Get all current VM locations in ONE API call for verification
  ALL_VMS_JSON_VERIFY=$($SSH_CMD "pvesh get /cluster/resources --type vm --output-format json")
  
  for vm_data in $(echo "$VMS_TO_RESTORE" | jq -c '.[]'); do
    VMID=$(echo "$vm_data" | jq -r '.vmid')
    VM_NAME=$(echo "$vm_data" | jq -r '.name')
    ORIGINAL_NODE=$(echo "$vm_data" | jq -r '.node')
    
    # Get current node from the JSON we already fetched
    CURRENT_NODE=$(echo "$ALL_VMS_JSON_VERIFY" | jq -r ".[] | select(.vmid == $VMID) | .node")
    
    if [ "$CURRENT_NODE" = "$ORIGINAL_NODE" ]; then
      echo "[$(date)] ✅ VM $VMID ($VM_NAME) confirmed on $ORIGINAL_NODE"
    else
      echo "[$(date)] ❌ VM $VMID ($VM_NAME) is on $CURRENT_NODE instead of $ORIGINAL_NODE"
      ALL_RESTORED=false
    fi
  done
  
  # Clean up state file
  rm -f "$STATE_FILE"
  
  if [ "$ALL_RESTORED" = true ]; then
    echo "[$(date)] ✅ VM migration back to $NODE completed successfully"
  else
    echo "[$(date)] ⚠️  VM migration back to $NODE completed with some failures"
  fi
  
else
  echo "Error: Invalid action: $ACTION"
  echo "Valid actions: migrate-out, migrate-back"
  exit 1
fi

exit 0
