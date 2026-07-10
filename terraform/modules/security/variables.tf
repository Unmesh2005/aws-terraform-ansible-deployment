# =============================================================================
# SECURITY MODULE — Input Variables
# =============================================================================

variable "project_name" {
  description = "Project name used for resource naming"
  type        = string
}

variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
}

variable "vpc_id" {
  description = "ID of the VPC where security groups will be created"
  type        = string
}

variable "admin_ssh_cidr" {
  description = "CIDR block allowed to SSH into EC2 instances (e.g., your office/VPN IP)"
  type        = string
  default     = "0.0.0.0/0" # WARNING: Override this in production with a specific IP range!

  validation {
    condition     = can(cidrhost(var.admin_ssh_cidr, 0))
    error_message = "admin_ssh_cidr must be a valid CIDR block (e.g., 203.0.113.0/24)."
  }
}
