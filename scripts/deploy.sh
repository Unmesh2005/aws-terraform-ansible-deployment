#!/bin/bash
# =============================================================================
# DEPLOY SCRIPT — End-to-End Infrastructure Deployment
# =============================================================================
# PURPOSE: One-click deployment that chains:
#   1. Bootstrap remote state (if first run)
#   2. Terraform init → plan → apply
#   3. Generate Ansible inventory from Terraform outputs
#   4. Run Ansible playbook to configure servers
#
# USAGE:
#   ./scripts/deploy.sh dev      # Deploy to dev environment
#   ./scripts/deploy.sh prod     # Deploy to prod environment
#
# INTERVIEW TALKING POINT:
#   "How do you deploy?" → One script handles everything. It validates
#   prerequisites, provisions infrastructure, generates the inventory bridge
#   between Terraform and Ansible, and configures all servers. The entire
#   process is repeatable and idempotent.
# =============================================================================

set -euo pipefail  # Exit on error, undefined vars, pipe failures

# --- Configuration ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
ENVIRONMENT="${1:-dev}"
TERRAFORM_DIR="$PROJECT_ROOT/terraform/environments/$ENVIRONMENT"
ANSIBLE_DIR="$PROJECT_ROOT/ansible"

# --- Colors for output ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# --- Helper Functions ---
log_info()  { echo -e "${BLUE}[INFO]${NC} $1"; }
log_ok()    { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# =============================================================================
# Step 0: Validate Prerequisites
# =============================================================================
log_info "============================================"
log_info "  Terraform + Ansible Deploy Script"
log_info "  Environment: $ENVIRONMENT"
log_info "============================================"

echo ""
log_info "Checking prerequisites..."

# Check required tools
for tool in terraform ansible-playbook aws jq; do
    if ! command -v "$tool" &> /dev/null; then
        log_error "$tool is not installed. Please install it first."
        exit 1
    fi
    log_ok "$tool found: $(command -v "$tool")"
done

# Check AWS credentials
if ! aws sts get-caller-identity &> /dev/null; then
    log_error "AWS credentials not configured. Run 'aws configure' first."
    exit 1
fi
AWS_ACCOUNT=$(aws sts get-caller-identity --query "Account" --output text)
log_ok "AWS Account: $AWS_ACCOUNT"

# Validate environment directory exists
if [ ! -d "$TERRAFORM_DIR" ]; then
    log_error "Environment '$ENVIRONMENT' not found at $TERRAFORM_DIR"
    log_error "Available environments: dev, prod"
    exit 1
fi

# Check SSH key exists
SSH_KEY_PATH="${SSH_KEY_PATH:-$HOME/.ssh/id_rsa}"
if [ ! -f "$SSH_KEY_PATH" ]; then
    log_warn "SSH private key not found at $SSH_KEY_PATH"
    log_warn "Generate one with: ssh-keygen -t rsa -b 4096"
    exit 1
fi
log_ok "SSH key found: $SSH_KEY_PATH"

echo ""

# =============================================================================
# Step 1: Terraform Init & Apply
# =============================================================================
log_info "============================================"
log_info "  Step 1: Terraform — Provisioning Infrastructure"
log_info "============================================"

cd "$TERRAFORM_DIR"

log_info "Running terraform init..."
terraform init -input=false

log_info "Running terraform validate..."
terraform validate

log_info "Running terraform plan..."
terraform plan -out=tfplan -input=false

echo ""
log_warn "Review the plan above. Proceed with apply? (y/n)"
read -r CONFIRM
if [ "$CONFIRM" != "y" ] && [ "$CONFIRM" != "Y" ]; then
    log_info "Deployment cancelled."
    exit 0
fi

log_info "Running terraform apply..."
terraform apply -input=false tfplan

# Clean up plan file
rm -f tfplan

log_ok "Terraform apply completed successfully!"

echo ""

# =============================================================================
# Step 2: Generate Ansible Inventory
# =============================================================================
log_info "============================================"
log_info "  Step 2: Generating Ansible Inventory"
log_info "============================================"

"$SCRIPT_DIR/generate_inventory.sh" "$ENVIRONMENT"

log_ok "Ansible inventory generated!"

echo ""

# =============================================================================
# Step 3: Wait for Instances to be Ready
# =============================================================================
log_info "============================================"
log_info "  Step 3: Waiting for Instances to be Ready"
log_info "============================================"

ASG_NAME=$(terraform output -raw asg_name)
log_info "Waiting for ASG instances to pass health checks..."

# Wait for at least one healthy instance
RETRIES=30
DELAY=10
for i in $(seq 1 $RETRIES); do
    HEALTHY_COUNT=$(aws autoscaling describe-auto-scaling-groups \
        --auto-scaling-group-names "$ASG_NAME" \
        --query "AutoScalingGroups[0].Instances[?HealthStatus=='Healthy'] | length(@)" \
        --output text 2>/dev/null || echo "0")

    if [ "$HEALTHY_COUNT" -gt 0 ]; then
        log_ok "Found $HEALTHY_COUNT healthy instance(s)!"
        break
    fi

    log_info "Waiting for instances... ($i/$RETRIES)"
    sleep $DELAY
done

if [ "$HEALTHY_COUNT" -eq 0 ]; then
    log_error "No healthy instances found after $((RETRIES * DELAY)) seconds."
    log_error "Check the ASG and instance logs in the AWS Console."
    exit 1
fi

echo ""

# =============================================================================
# Step 4: Run Ansible Playbook
# =============================================================================
log_info "============================================"
log_info "  Step 4: Ansible — Configuring Servers"
log_info "============================================"

cd "$ANSIBLE_DIR"

log_info "Running Ansible playbook..."
ansible-playbook playbooks/site.yml \
    --private-key "$SSH_KEY_PATH" \
    -v

log_ok "Ansible playbook completed successfully!"

echo ""

# =============================================================================
# Step 5: Display Results
# =============================================================================
cd "$TERRAFORM_DIR"
ALB_DNS=$(terraform output -raw alb_dns_name)

log_info "============================================"
log_ok "  🎉 DEPLOYMENT COMPLETE!"
log_info "============================================"
log_info ""
log_info "  Environment: $ENVIRONMENT"
log_info "  ALB URL:     http://$ALB_DNS"
log_info "  Health:      http://$ALB_DNS/health"
log_info ""
log_info "  Next Steps:"
log_info "    - Open the ALB URL in your browser"
log_info "    - Check CloudWatch for metrics"
log_info "    - Run 'terraform output' for all details"
log_info ""
log_info "  To destroy: ./scripts/destroy.sh $ENVIRONMENT"
log_info "============================================"
