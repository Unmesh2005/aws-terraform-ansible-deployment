# =============================================================================
# DEV ENVIRONMENT — Root Configuration
# =============================================================================
# PURPOSE: Orchestrates all modules for the dev environment.
#
# INTERVIEW TALKING POINT:
#   "How do you manage multiple environments?"
#   → Same modules, different variables. Dev uses t2.micro with 1 instance,
#     prod uses t3.small with 2+ instances. The infrastructure code is
#     identical — only the configuration differs. This is the DRY principle.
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

  # Default tags applied to ALL resources created by this configuration
  # INTERVIEW POINT: Default tags ensure consistent tagging without
  # repeating tag blocks in every resource.
  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

# -----------------------------------------------------------------------------
# Read SSH public key from file
# -----------------------------------------------------------------------------
locals {
  ssh_public_key = file(var.ssh_public_key_path)
}

# -----------------------------------------------------------------------------
# Module: Networking (VPC, Subnets, IGW, NAT, Routes)
# -----------------------------------------------------------------------------
module "networking" {
  source = "../../modules/networking"

  project_name         = var.project_name
  environment          = var.environment
  vpc_cidr             = var.vpc_cidr
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
  availability_zones   = var.availability_zones
}

# -----------------------------------------------------------------------------
# Module: Security (Security Groups)
# -----------------------------------------------------------------------------
module "security" {
  source = "../../modules/security"

  project_name   = var.project_name
  environment    = var.environment
  vpc_id         = module.networking.vpc_id
  admin_ssh_cidr = var.admin_ssh_cidr
}

# -----------------------------------------------------------------------------
# Module: Compute (EC2, Launch Template, ASG, ALB)
# -----------------------------------------------------------------------------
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

# -----------------------------------------------------------------------------
# Module: Monitoring (CloudWatch, SNS, VPC Flow Logs)
# -----------------------------------------------------------------------------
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
