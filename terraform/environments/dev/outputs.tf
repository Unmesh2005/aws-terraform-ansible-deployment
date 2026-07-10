# =============================================================================
# DEV ENVIRONMENT — Outputs
# =============================================================================
# These outputs are critical — they bridge Terraform and Ansible.
# The deploy script reads these to generate the Ansible inventory.

output "vpc_id" {
  description = "ID of the VPC"
  value       = module.networking.vpc_id
}

output "alb_dns_name" {
  description = "DNS name of the ALB — open this URL to see the website"
  value       = module.compute.alb_dns_name
}

output "asg_name" {
  description = "Name of the Auto Scaling Group"
  value       = module.compute.asg_name
}

output "nat_gateway_public_ip" {
  description = "Public IP of the NAT Gateway (outbound traffic from private instances)"
  value       = module.networking.nat_gateway_public_ip
}

output "sns_topic_arn" {
  description = "ARN of the SNS alerts topic"
  value       = module.monitoring.sns_topic_arn
}

output "private_subnet_ids" {
  description = "Private subnet IDs where EC2 instances run"
  value       = module.networking.private_subnet_ids
}

output "environment" {
  description = "Current environment name"
  value       = var.environment
}
