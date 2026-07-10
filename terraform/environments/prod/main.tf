# =============================================================================
# PROD ENVIRONMENT — Root Configuration
# =============================================================================
# PURPOSE: Production environment uses the same modules as dev but with
#          production-grade sizing, scaling, and monitoring.
#
# KEY DIFFERENCES FROM DEV:
#   - Larger instance types (t3.small vs t2.micro)
#   - Higher ASG capacity (min 2 vs min 1)
#   - Longer log retention (90 days vs 7 days)
#   - ALB deletion protection enabled (prevents accidental terraform destroy)
# =============================================================================

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

locals {
  ssh_public_key = file(var.ssh_public_key_path)
}

# --- Networking ---
module "networking" {
  source = "../../modules/networking"

  project_name         = var.project_name
  environment          = var.environment
  vpc_cidr             = var.vpc_cidr
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
  availability_zones   = var.availability_zones
}

# --- Security ---
module "security" {
  source = "../../modules/security"

  project_name   = var.project_name
  environment    = var.environment
  vpc_id         = module.networking.vpc_id
  admin_ssh_cidr = var.admin_ssh_cidr
}

# --- Compute ---
module "compute" {
  source = "../../modules/compute"

  project_name           = var.project_name
  environment            = var.environment
  vpc_id                 = module.networking.vpc_id
  public_subnet_ids      = module.networking.public_subnet_ids
  private_subnet_ids     = module.networking.private_subnet_ids
  alb_security_group_ids = [module.security.alb_security_group_id]
  ec2_security_group_ids = [module.security.ec2_security_group_id]
  instance_type          = var.instance_type
  ssh_public_key         = local.ssh_public_key
  root_volume_size       = var.root_volume_size
  desired_capacity       = var.desired_capacity
  min_size               = var.min_size
  max_size               = var.max_size
}

# --- Monitoring ---
module "monitoring" {
  source = "../../modules/monitoring"

  project_name            = var.project_name
  environment             = var.environment
  vpc_id                  = module.networking.vpc_id
  asg_name                = module.compute.asg_name
  alb_arn_suffix          = module.compute.alb_arn_suffix
  target_group_arn_suffix = module.compute.target_group_arn_suffix
  alert_email             = var.alert_email
  flow_log_retention_days = var.flow_log_retention_days
}
