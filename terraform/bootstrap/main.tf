# =============================================================================
# TERRAFORM REMOTE STATE BOOTSTRAP
# =============================================================================
# PURPOSE: Creates the S3 bucket and DynamoDB table that store Terraform's
#          remote state. This is a ONE-TIME setup that must run before any
#          other Terraform code.
#
# INTERVIEW TALKING POINT:
#   "Why remote state?" → Local state files are a single point of failure.
#   Remote state in S3 with DynamoDB locking enables:
#     1. Team collaboration (shared state)
#     2. State locking (prevents concurrent applies from corrupting state)
#     3. Versioning (roll back to previous state if something goes wrong)
#     4. Encryption at rest (security compliance)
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
      Project   = "terraform-ansible-infra"
      ManagedBy = "terraform-bootstrap"
    }
  }
}

# -----------------------------------------------------------------------------
# Variables
# -----------------------------------------------------------------------------
variable "aws_region" {
  description = "AWS region for the state resources"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Project name used in resource naming"
  type        = string
  default     = "terraform-ansible-infra"
}

# Use a random suffix to ensure globally unique S3 bucket name
resource "random_id" "suffix" {
  byte_length = 4
}

# -----------------------------------------------------------------------------
# S3 Bucket for Terraform State
# -----------------------------------------------------------------------------
# INTERVIEW POINT: S3 versioning lets us recover previous state files if
# a terraform apply goes wrong. This is our "undo button" for infrastructure.
resource "aws_s3_bucket" "terraform_state" {
  bucket = "${var.project_name}-tfstate-${random_id.suffix.hex}"

  # Prevent accidental deletion of this S3 bucket
  lifecycle {
    prevent_destroy = true
  }

  tags = {
    Name        = "Terraform State Bucket"
    Description = "Stores Terraform remote state files"
  }
}

# Enable versioning so we can see the full revision history of state files
resource "aws_s3_bucket_versioning" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Enable server-side encryption by default
# INTERVIEW POINT: State files may contain sensitive data (IPs, resource ARNs).
# Encrypting at rest is a security best practice and compliance requirement.
resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "aws:kms"
    }
  }
}

# Block all public access to the state bucket
# INTERVIEW POINT: State files should NEVER be publicly accessible.
resource "aws_s3_bucket_public_access_block" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# -----------------------------------------------------------------------------
# DynamoDB Table for State Locking
# -----------------------------------------------------------------------------
# INTERVIEW POINT: Without state locking, two engineers running 'terraform apply'
# simultaneously could corrupt the state file. DynamoDB provides an atomic lock
# mechanism — only one apply can run at a time.
resource "aws_dynamodb_table" "terraform_locks" {
  name         = "${var.project_name}-tfstate-locks"
  billing_mode = "PAY_PER_REQUEST" # No need to provision capacity for a lock table
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }

  tags = {
    Name        = "Terraform State Lock Table"
    Description = "DynamoDB table for Terraform state locking"
  }
}

# -----------------------------------------------------------------------------
# Outputs — needed to configure backend.tf in environment directories
# -----------------------------------------------------------------------------
output "state_bucket_name" {
  description = "Name of the S3 bucket storing Terraform state"
  value       = aws_s3_bucket.terraform_state.id
}

output "state_bucket_arn" {
  description = "ARN of the S3 bucket storing Terraform state"
  value       = aws_s3_bucket.terraform_state.arn
}

output "dynamodb_table_name" {
  description = "Name of the DynamoDB table for state locking"
  value       = aws_dynamodb_table.terraform_locks.name
}

output "aws_region" {
  description = "AWS region where state resources are created"
  value       = var.aws_region
}
