#!/bin/bash
# =============================================================================
# DESTROY SCRIPT — Clean Infrastructure Teardown
# =============================================================================
# PURPOSE: Safely destroys all infrastructure created by Terraform.
#          Includes confirmation prompts to prevent accidental destruction.
#
# USAGE:
#   ./scripts/destroy.sh dev
#   ./scripts/destroy.sh prod
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
ENVIRONMENT="${1:-dev}"
TERRAFORM_DIR="$PROJECT_ROOT/terraform/environments/$ENVIRONMENT"

# --- Colors ---
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
GREEN='\033[0;32m'
NC='\033[0m'

log_info()  { echo -e "${BLUE}[INFO]${NC} $1"; }
log_ok()    { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

echo ""
log_warn "============================================"
log_warn "  ⚠️  INFRASTRUCTURE DESTRUCTION WARNING"
log_warn "============================================"
log_warn ""
log_warn "  Environment: $ENVIRONMENT"
log_warn "  This will DESTROY all resources including:"
log_warn "    - VPC and all subnets"
log_warn "    - EC2 instances (ASG)"
log_warn "    - Application Load Balancer"
log_warn "    - NAT Gateway"
log_warn "    - CloudWatch alarms and logs"
log_warn "    - Security groups"
log_warn ""
log_warn "  This action is IRREVERSIBLE!"
log_warn "============================================"
echo ""

# Double confirmation for production
if [ "$ENVIRONMENT" == "prod" ]; then
    log_error "🚨 YOU ARE ABOUT TO DESTROY PRODUCTION! 🚨"
    echo ""
    echo -n "Type 'destroy-prod' to confirm: "
    read -r CONFIRM
    if [ "$CONFIRM" != "destroy-prod" ]; then
        log_info "Destruction cancelled. Production is safe."
        exit 0
    fi
else
    echo -n "Are you sure you want to destroy $ENVIRONMENT? (y/n): "
    read -r CONFIRM
    if [ "$CONFIRM" != "y" ] && [ "$CONFIRM" != "Y" ]; then
        log_info "Destruction cancelled."
        exit 0
    fi
fi

# Validate environment directory
if [ ! -d "$TERRAFORM_DIR" ]; then
    log_error "Environment '$ENVIRONMENT' not found at $TERRAFORM_DIR"
    exit 1
fi

cd "$TERRAFORM_DIR"

log_info "Running terraform init..."
terraform init -input=false

log_info "Running terraform destroy..."
terraform destroy -auto-approve

log_ok "============================================"
log_ok "  ✅ All $ENVIRONMENT resources destroyed!"
log_ok "============================================"
log_info ""
log_info "  Note: The remote state backend (S3 + DynamoDB)"
log_info "  was NOT destroyed. To remove it, run:"
log_info "    cd terraform/bootstrap && terraform destroy"
log_info ""
