#!/bin/bash

# Script to easily add a new Proxmox cluster configuration

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Colors
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Function to prompt for input with default value
prompt() {
    local prompt_text=$1
    local default_value=$2
    local var_name=$3
    
    if [ -n "$default_value" ]; then
        read -p "$prompt_text [$default_value]: " input
        eval "$var_name=\${input:-$default_value}"
    else
        read -p "$prompt_text: " input
        eval "$var_name=\$input"
    fi
}

# Function to validate cluster name
validate_cluster_name() {
    local name=$1
    
    if [[ ! $name =~ ^[a-zA-Z0-9_-]+$ ]]; then
        print_error "Cluster name can only contain letters, numbers, hyphens, and underscores"
        return 1
    fi
    
    if [ -d "clusters/$name" ]; then
        print_error "Cluster '$name' already exists"
        return 1
    fi
    
    return 0
}

# Function to validate IP address
validate_ip() {
    local ip=$1
    if [[ $ip =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
        return 0
    fi
    return 1
}

echo "=========================================="
echo "  Proxmox Cluster Configuration Builder"
echo "=========================================="
echo ""

# Get cluster name
while true; do
    prompt "Enter cluster name" "" CLUSTER_NAME
    if validate_cluster_name "$CLUSTER_NAME"; then
        break
    fi
done

# Get number of nodes
while true; do
    prompt "Number of nodes in cluster" "3" NUM_NODES
    if [[ $NUM_NODES =~ ^[0-9]+$ ]] && [ $NUM_NODES -ge 1 ]; then
        break
    else
        print_error "Please enter a valid number (minimum 1)"
    fi
done

# Collect node information
declare -a NODES
for i in $(seq 1 $NUM_NODES); do
    echo ""
    print_info "Node $i configuration:"
    
    prompt "  Node name" "${CLUSTER_NAME}-pve-0${i}" NODE_NAME
    
    while true; do
        prompt "  Node IP/hostname" "192.168.1.$((100 + i))" NODE_HOST
        # Accept both IP and hostname
        break
    done
    
    prompt "  SSH port" "22" NODE_PORT
    prompt "  SSH user" "root" NODE_USER
    
    NODES+=("$NODE_NAME|$NODE_HOST|$NODE_PORT|$NODE_USER")
done

# Get API configuration
echo ""
print_info "Proxmox API configuration:"
prompt "  API URL" "https://${NODES[0]#*|}:8006/api2/json" API_URL

# Get SSH key path
echo ""
print_info "SSH configuration:"
prompt "  SSH private key path" "~/.ssh/id_rsa" SSH_KEY

# Get timeout settings
echo ""
print_info "Timeout settings (press Enter for defaults):"
prompt "  Upgrade timeout (seconds)" "3600" UPGRADE_TIMEOUT
prompt "  Migration timeout (seconds)" "1800" MIGRATION_TIMEOUT
prompt "  Max reboot wait (seconds)" "600" MAX_REBOOT_WAIT

# Get parallel upgrades
echo ""
print_warning "Parallel upgrades:"
print_info "  1 = Sequential (safest, recommended for production)"
print_info "  2+ = Parallel (requires sufficient cluster capacity)"
prompt "  Parallel upgrades" "1" PARALLEL_UPGRADES

# Summary
echo ""
echo "=========================================="
echo "  Configuration Summary"
echo "=========================================="
echo "Cluster Name: $CLUSTER_NAME"
echo "Number of Nodes: $NUM_NODES"
echo ""
echo "Nodes:"
for node in "${NODES[@]}"; do
    IFS='|' read -r name host port user <<< "$node"
    echo "  - $name @ $host:$port (user: $user)"
done
echo ""
echo "API URL: $API_URL"
echo "SSH Key: $SSH_KEY"
echo "Parallel Upgrades: $PARALLEL_UPGRADES"
echo "=========================================="
echo ""

# Confirm
read -p "Create this cluster configuration? (yes/no): " CONFIRM
if [ "$CONFIRM" != "yes" ]; then
    print_info "Configuration cancelled"
    exit 0
fi

# Create cluster directory
CLUSTER_DIR="clusters/$CLUSTER_NAME"
mkdir -p "$CLUSTER_DIR"

# Generate terragrunt.hcl
print_info "Generating configuration file..."

cat > "$CLUSTER_DIR/terragrunt.hcl" <<EOF
# Terragrunt configuration for $CLUSTER_NAME cluster
# Generated on $(date)

# Include root configuration
include "root" {
  path = find_in_parent_folders()
}

# Use the proxmox-upgrade module
terraform {
  source = "../../modules/proxmox-upgrade"
}

# Cluster-specific inputs
inputs = {
  cluster_name = "$CLUSTER_NAME"
  
  # Define nodes in the $CLUSTER_NAME cluster
  nodes = [
EOF

# Add nodes
for node in "${NODES[@]}"; do
    IFS='|' read -r name host port user <<< "$node"
    cat >> "$CLUSTER_DIR/terragrunt.hcl" <<EOF
    {
      name     = "$name"
      host     = "$host"
      port     = $port
      ssh_user = "$user"
    },
EOF
done

# Close nodes array and add rest of configuration
cat >> "$CLUSTER_DIR/terragrunt.hcl" <<EOF
  ]
  
  # Proxmox API configuration
  pm_api_url = "$API_URL"
  
  # SSH key for accessing nodes
  ssh_private_key_path = "$SSH_KEY"
  
  # Upgrade settings
  enable_auto_upgrade = false  # Set to true to enable automatic upgrade
  skip_vm_migration   = false  # Set to true to skip VM migration (NOT RECOMMENDED)
  parallel_upgrades   = $PARALLEL_UPGRADES
  
  # Timeouts
  upgrade_timeout       = $UPGRADE_TIMEOUT
  migration_timeout     = $MIGRATION_TIMEOUT
  reboot_check_interval = 30
  max_reboot_wait       = $MAX_REBOOT_WAIT
}
EOF

print_success "Configuration created at: $CLUSTER_DIR/terragrunt.hcl"

# Create README for this cluster
cat > "$CLUSTER_DIR/README.md" <<EOF
# $CLUSTER_NAME Cluster Configuration

## Cluster Information

- **Cluster Name**: $CLUSTER_NAME
- **Number of Nodes**: $NUM_NODES
- **Created**: $(date)

## Nodes

EOF

for node in "${NODES[@]}"; do
    IFS='|' read -r name host port user <<< "$node"
    cat >> "$CLUSTER_DIR/README.md" <<EOF
- **$name**
  - Host: $host
  - Port: $port
  - SSH User: $user

EOF
done

cat >> "$CLUSTER_DIR/README.md" <<EOF

## Quick Start

### 1. Verify SSH Access

\`\`\`bash
EOF

for node in "${NODES[@]}"; do
    IFS='|' read -r name host port user <<< "$node"
    echo "ssh -p $port $user@$host \"pveversion\"" >> "$CLUSTER_DIR/README.md"
done

cat >> "$CLUSTER_DIR/README.md" <<EOF
\`\`\`

### 2. Initialize Terraform

\`\`\`bash
cd clusters/$CLUSTER_NAME
terragrunt init
\`\`\`

### 3. Plan Upgrade

\`\`\`bash
terragrunt plan
\`\`\`

### 4. Enable Auto-Upgrade

Edit \`terragrunt.hcl\` and set:
\`\`\`hcl
enable_auto_upgrade = true
\`\`\`

### 5. Apply Upgrade

\`\`\`bash
terragrunt apply
\`\`\`

### 6. Verify

\`\`\`bash
terragrunt output
EOF

for node in "${NODES[@]}"; do
    IFS='|' read -r name host port user <<< "$node"
    echo "ssh -p $port $user@$host \"pveversion\"" >> "$CLUSTER_DIR/README.md"
done

cat >> "$CLUSTER_DIR/README.md" <<EOF
\`\`\`

## Using Helper Scripts

\`\`\`bash
# From project root
./upgrade-cluster.sh plan $CLUSTER_NAME
./upgrade-cluster.sh apply $CLUSTER_NAME
./upgrade-cluster.sh status $CLUSTER_NAME
\`\`\`

## Makefile Targets

You can add custom Makefile targets for this cluster in the main Makefile:

\`\`\`make
plan-$CLUSTER_NAME: check-env
	cd clusters/$CLUSTER_NAME && terragrunt plan

apply-$CLUSTER_NAME: check-env
	cd clusters/$CLUSTER_NAME && terragrunt apply
\`\`\`

## Notes

- Always run \`terragrunt plan\` before \`apply\`
- Ensure SSH key-based authentication is configured for all nodes
- Verify backups before upgrading production clusters
- Monitor the upgrade process actively

For more information, see the main [README.md](../../README.md).
EOF

print_success "Cluster README created at: $CLUSTER_DIR/README.md"

# Add Makefile targets
echo ""
print_info "Suggested Makefile additions:"
echo ""
echo "Add these targets to your Makefile:"
echo ""
echo "# $CLUSTER_NAME cluster"
echo "plan-$CLUSTER_NAME: check-env"
echo "	@./upgrade-cluster.sh plan $CLUSTER_NAME"
echo ""
echo "apply-$CLUSTER_NAME: check-env"
echo "	@./upgrade-cluster.sh apply $CLUSTER_NAME"
echo ""

# Test connectivity
echo ""
print_info "Next steps:"
echo "1. Verify SSH access to all nodes"
echo "2. Load environment: source .env"
echo "3. Initialize: cd clusters/$CLUSTER_NAME && terragrunt init"
echo "4. Plan: cd clusters/$CLUSTER_NAME && terragrunt plan"
echo ""

read -p "Would you like to test SSH connectivity now? (yes/no): " TEST_SSH
if [ "$TEST_SSH" = "yes" ]; then
    echo ""
    print_info "Testing SSH connectivity..."
    ALL_OK=true
    
    for node in "${NODES[@]}"; do
        IFS='|' read -r name host port user <<< "$node"
        echo -n "  Testing $name ($host:$port)... "
        
        if ssh -i "$SSH_KEY" -p "$port" -o StrictHostKeyChecking=no -o ConnectTimeout=5 "$user@$host" "exit" 2>/dev/null; then
            print_success "OK"
        else
            print_error "FAILED"
            ALL_OK=false
        fi
    done
    
    echo ""
    if [ "$ALL_OK" = true ]; then
        print_success "All nodes are accessible via SSH"
    else
        print_warning "Some nodes are not accessible. Please check SSH configuration."
        echo "To fix:"
        echo "  ssh-copy-id -i $SSH_KEY <user>@<host>"
    fi
fi

echo ""
print_success "Cluster $CLUSTER_NAME configured successfully!"
echo ""
echo "Configuration file: $CLUSTER_DIR/terragrunt.hcl"
echo "Documentation: $CLUSTER_DIR/README.md"
echo ""

