# =============================================================================
# SECURITY MODULE — Security Groups
# =============================================================================
# PURPOSE: Defines all network access control via Security Groups.
#
# SECURITY MODEL (Defense in Depth):
#   Internet → ALB SG (ports 80/443) → EC2 SG (port 80 from ALB only)
#                                       EC2 SG (port 22 from admin CIDR only)
#
# INTERVIEW TALKING POINTS:
#   1. "SG-to-SG references" → The EC2 SG allows HTTP traffic ONLY from the
#      ALB SG, not from 0.0.0.0/0. This means even if someone knows the
#      instance's private IP, they can't reach it directly.
#   2. "Principle of Least Privilege" → Each SG only opens the minimum ports
#      required. SSH is restricted to a specific admin CIDR block.
#   3. "Stateful firewalls" → SGs are stateful; if inbound is allowed,
#      the response traffic is automatically allowed outbound.
# =============================================================================

# -----------------------------------------------------------------------------
# ALB Security Group — accepts public HTTP/HTTPS traffic
# -----------------------------------------------------------------------------
resource "aws_security_group" "alb" {
  name        = "${var.project_name}-${var.environment}-alb-sg"
  description = "Security group for Application Load Balancer - allows HTTP/HTTPS from internet"
  vpc_id      = var.vpc_id

  # Allow HTTP from anywhere (redirected to HTTPS in ALB listener)
  ingress {
    description = "HTTP from internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Allow HTTPS from anywhere
  ingress {
    description = "HTTPS from internet"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Allow all outbound traffic (for health checks to instances)
  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "${var.project_name}-${var.environment}-alb-sg"
    Environment = var.environment
    Role        = "load-balancer"
  }
}

# -----------------------------------------------------------------------------
# EC2 Security Group — only accepts traffic FROM the ALB
# -----------------------------------------------------------------------------
# INTERVIEW POINT: Note the 'security_groups' reference instead of 'cidr_blocks'.
# This creates a dynamic link — if the ALB's IP changes, the rule still works.
resource "aws_security_group" "ec2" {
  name        = "${var.project_name}-${var.environment}-ec2-sg"
  description = "Security group for EC2 instances - allows traffic only from ALB and SSH from admin"
  vpc_id      = var.vpc_id

  # Allow HTTP ONLY from ALB (SG-to-SG reference)
  ingress {
    description     = "HTTP from ALB only"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  # Allow SSH from admin CIDR only
  # INTERVIEW POINT: In production, this should be your office/VPN IP range.
  # Never use 0.0.0.0/0 for SSH in production!
  ingress {
    description = "SSH from admin network"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.admin_ssh_cidr]
  }

  # Allow all outbound (for package installs, updates, CloudWatch agent)
  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "${var.project_name}-${var.environment}-ec2-sg"
    Environment = var.environment
    Role        = "webserver"
  }
}
