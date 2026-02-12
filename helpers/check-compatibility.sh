#!/bin/bash

# Script de vérification de compatibilité Proxmox VE 9
# Vérifie que toutes les versions requises sont installées

set -e

# Colors
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

ERRORS=0

echo ""
echo "=========================================="
echo "  Vérification Compatibilité Proxmox VE 9"
echo "=========================================="
echo ""

# Function to compare versions
version_ge() {
    # Returns 0 (true) if $1 >= $2
    printf '%s\n%s\n' "$2" "$1" | sort -V -C
}

# Check Terraform
echo -n "Terraform: "
if command -v terraform &> /dev/null; then
    TF_VERSION=$(terraform version -json 2>/dev/null | jq -r '.terraform_version' || terraform version | head -1 | grep -oP 'v\K[0-9.]+')
    
    if version_ge "$TF_VERSION" "1.12.2"; then
        echo -e "${GREEN}✅ v$TF_VERSION (OK)${NC}"
    else
        echo -e "${RED}❌ v$TF_VERSION (>= 1.12.2 requis)${NC}"
        ERRORS=$((ERRORS + 1))
    fi
else
    echo -e "${RED}❌ Non installé${NC}"
    echo "   Installation: brew install terraform (macOS) ou voir QUICKSTART.md"
    ERRORS=$((ERRORS + 1))
fi

# Check Terragrunt
echo -n "Terragrunt: "
if command -v terragrunt &> /dev/null; then
    TG_VERSION=$(terragrunt --version 2>/dev/null | grep -oP 'v\K[0-9.]+' | head -1)
    
    if version_ge "$TG_VERSION" "0.50.0"; then
        echo -e "${GREEN}✅ v$TG_VERSION (OK)${NC}"
    else
        echo -e "${RED}❌ v$TG_VERSION (>= 0.50.0 requis)${NC}"
        ERRORS=$((ERRORS + 1))
    fi
else
    echo -e "${RED}❌ Non installé${NC}"
    echo "   Installation: brew install terragrunt (macOS) ou voir QUICKSTART.md"
    ERRORS=$((ERRORS + 1))
fi

# Check jq
echo -n "jq: "
if command -v jq &> /dev/null; then
    JQ_VERSION=$(jq --version 2>/dev/null | grep -oP '\K[0-9.]+' || echo "installé")
    echo -e "${GREEN}✅ $JQ_VERSION (OK)${NC}"
else
    echo -e "${RED}❌ Non installé${NC}"
    echo "   Installation: brew install jq (macOS) ou apt-get install jq"
    ERRORS=$((ERRORS + 1))
fi

# Check SSH
echo -n "SSH: "
if command -v ssh &> /dev/null; then
    echo -e "${GREEN}✅ Installé${NC}"
else
    echo -e "${RED}❌ Non installé${NC}"
    ERRORS=$((ERRORS + 1))
fi

echo ""
echo "=========================================="
echo "  Configuration du Projet"
echo "=========================================="
echo ""

# Check terragrunt.hcl exists
echo -n "terragrunt.hcl: "
if [ -f "terragrunt.hcl" ]; then
    echo -e "${GREEN}✅ Présent${NC}"
    
    # Check Terraform version in config
    echo -n "  Version Terraform: "
    if grep -q "required_version.*1.12.2" terragrunt.hcl; then
        echo -e "${GREEN}✅ >= 1.12.2${NC}"
    else
        echo -e "${RED}❌ Version non conforme${NC}"
        ERRORS=$((ERRORS + 1))
    fi
    
    # Check Provider version in config
    echo -n "  Provider Proxmox: "
    if grep -q "version.*3.0.2-rc03" terragrunt.hcl; then
        echo -e "${GREEN}✅ >= 3.0.2-rc03${NC}"
    else
        echo -e "${RED}❌ Version non conforme${NC}"
        ERRORS=$((ERRORS + 1))
    fi
else
    echo -e "${RED}❌ Absent${NC}"
    echo "   Êtes-vous dans le bon répertoire ?"
    ERRORS=$((ERRORS + 1))
fi

# Check environment variables
echo ""
echo "=========================================="
echo "  Variables d'Environnement"
echo "=========================================="
echo ""

echo -n "PM_USER: "
if [ -n "$PM_USER" ]; then
    echo -e "${GREEN}✅ Défini${NC}"
else
    echo -e "${YELLOW}⚠️  Non défini${NC}"
    echo "   Créer .env depuis env.example et exécuter: source .env"
fi

echo -n "PM_PASSWORD: "
if [ -n "$PM_PASSWORD" ]; then
    echo -e "${GREEN}✅ Défini${NC}"
else
    echo -e "${YELLOW}⚠️  Non défini${NC}"
    echo "   Créer .env depuis env.example et exécuter: source .env"
fi

echo -n "PM_API_URL: "
if [ -n "$PM_API_URL" ]; then
    echo -e "${GREEN}✅ Défini${NC}"
else
    echo -e "${YELLOW}⚠️  Non défini${NC}"
    echo "   Créer .env depuis env.example et exécuter: source .env"
fi

# Check clusters configuration
echo ""
echo "=========================================="
echo "  Configuration des Clusters"
echo "=========================================="
echo ""

if [ -d "clusters" ]; then
    CLUSTER_COUNT=$(find clusters -maxdepth 1 -type d ! -path clusters | wc -l)
    echo -e "Clusters configurés: ${BLUE}$CLUSTER_COUNT${NC}"
    
    for cluster_dir in clusters/*/; do
        if [ -d "$cluster_dir" ]; then
            CLUSTER_NAME=$(basename "$cluster_dir")
            echo -n "  - $CLUSTER_NAME: "
            
            if [ -f "$cluster_dir/terragrunt.hcl" ]; then
                echo -e "${GREEN}✅${NC}"
            else
                echo -e "${RED}❌ terragrunt.hcl manquant${NC}"
                ERRORS=$((ERRORS + 1))
            fi
        fi
    done
else
    echo -e "${RED}❌ Répertoire clusters/ absent${NC}"
    ERRORS=$((ERRORS + 1))
fi

# Check scripts
echo ""
echo "=========================================="
echo "  Scripts d'Automatisation"
echo "=========================================="
echo ""

SCRIPTS=(
    "upgrade-cluster.sh"
    "add-cluster.sh"
    "pre-upgrade-check.sh"
    "modules/proxmox-upgrade/scripts/upgrade.sh"
    "modules/proxmox-upgrade/scripts/migrate-vms.sh"
    "modules/proxmox-upgrade/scripts/check-reboot-required.sh"
)

for script in "${SCRIPTS[@]}"; do
    SCRIPT_NAME=$(basename "$script")
    echo -n "$SCRIPT_NAME: "
    
    if [ -f "$script" ]; then
        if [ -x "$script" ]; then
            echo -e "${GREEN}✅ Présent et exécutable${NC}"
        else
            echo -e "${YELLOW}⚠️  Présent mais non exécutable${NC}"
            echo "   Exécuter: chmod +x $script"
        fi
    else
        echo -e "${RED}❌ Absent${NC}"
        ERRORS=$((ERRORS + 1))
    fi
done

# Summary
echo ""
echo "=========================================="
echo "  Résumé"
echo "=========================================="
echo ""

if [ $ERRORS -eq 0 ]; then
    echo -e "${GREEN}✅ Toutes les vérifications sont passées !${NC}"
    echo ""
    echo "Votre système est prêt pour gérer les mises à jour Proxmox VE 9."
    echo ""
    echo "Prochaines étapes:"
    echo "  1. Configurer les IPs dans clusters/*/terragrunt.hcl"
    echo "  2. Configurer l'accès SSH: ssh-copy-id root@node-ip"
    echo "  3. Valider: ./pre-upgrade-check.sh <cluster>"
    echo "  4. Planifier: make plan-<cluster>"
    echo ""
    exit 0
else
    echo -e "${RED}❌ $ERRORS erreur(s) détectée(s)${NC}"
    echo ""
    echo "Veuillez corriger les erreurs ci-dessus avant de continuer."
    echo ""
    echo "Ressources:"
    echo "  - Installation: GETTING_STARTED_FR.md ou QUICKSTART.md"
    echo "  - Compatibilité: PROXMOX_VE9_NOTES.md"
    echo "  - Documentation: INDEX.md"
    echo ""
    exit 1
fi

