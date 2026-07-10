# =============================================================================
# COMPUTE MODULE — EC2, Launch Template, ASG, ALB
# =============================================================================
# PURPOSE: Creates the compute layer with production-grade patterns:
#   - Launch Template: Defines HOW instances are created
#   - Auto Scaling Group: Manages instance count and health
#   - Application Load Balancer: Distributes traffic and terminates SSL
#
# INTERVIEW TALKING POINTS:
#   1. "Why ASG instead of standalone EC2?" → Auto-healing (unhealthy instances
#      get replaced automatically), horizontal scaling (handle traffic spikes),
#      and rolling updates (zero-downtime deploys).
#   2. "Why Launch Template over Launch Config?" → Launch Templates support
#      versioning, are the newer API, and can be updated without replacing.
#   3. "IMDSv2" → Blocks SSRF attacks that exploit the metadata service.
#      This was the technique used in the 2019 Capital One breach.
# =============================================================================

# -----------------------------------------------------------------------------
# Data Source: Latest Amazon Linux 2023 AMI
# -----------------------------------------------------------------------------
# INTERVIEW POINT: Instead of hardcoding an AMI ID (which is region-specific
# and becomes outdated), we dynamically fetch the latest official AMI.
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

# -----------------------------------------------------------------------------
# SSH Key Pair
# -----------------------------------------------------------------------------
resource "aws_key_pair" "deployer" {
  key_name   = "${var.project_name}-${var.environment}-deployer"
  public_key = var.ssh_public_key

  tags = {
    Name        = "${var.project_name}-${var.environment}-deployer-key"
    Environment = var.environment
  }
}

# -----------------------------------------------------------------------------
# IAM Role for SSM (Allows SSH into private instances)
# -----------------------------------------------------------------------------
resource "aws_iam_role" "ssm_role" {
  name = "${var.project_name}-${var.environment}-ssm-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ssm_policy" {
  role       = aws_iam_role.ssm_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm_profile" {
  name = "${var.project_name}-${var.environment}-ssm-profile"
  role = aws_iam_role.ssm_role.name
}

# -----------------------------------------------------------------------------
# Launch Template — defines how each EC2 instance is configured
# -----------------------------------------------------------------------------
resource "aws_launch_template" "webserver" {
  name_prefix   = "${var.project_name}-${var.environment}-lt-"
  description   = "Launch template for ${var.environment} webserver instances"
  image_id      = data.aws_ami.amazon_linux.id
  instance_type = var.instance_type
  key_name      = aws_key_pair.deployer.key_name

  # Attach IAM Role for SSM access
  iam_instance_profile {
    name = aws_iam_instance_profile.ssm_profile.name
  }

  # Network configuration
  vpc_security_group_ids = var.ec2_security_group_ids

  # INTERVIEW POINT: IMDSv2 is enforced to prevent SSRF attacks.
  # IMDSv1 uses a simple GET request to 169.254.169.254 — easy to exploit.
  # IMDSv2 requires a PUT request first to get a session token — blocks SSRF.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # Forces IMDSv2
    http_put_response_hop_limit = 1
  }

  # Root volume configuration
  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = var.root_volume_size
      volume_type           = "gp3"      # Latest generation, better performance
      encrypted             = true        # Encrypt at rest
      delete_on_termination = true
    }
  }

  # User data script — runs on first boot to prepare instance for Ansible
  user_data = base64encode(<<-EOF
    #!/bin/bash
    # =================================================================
    # BOOTSTRAP SCRIPT — Runs once when the instance first launches
    # Prepares the instance for Ansible configuration management
    # =================================================================
    set -euo pipefail

    # Update system packages (exclude ssm-agent to prevent SSH disconnects during Ansible)
    dnf update --exclude=amazon-ssm-agent -y

    # Install Python3 (required for Ansible)
    dnf install -y python3 python3-pip

    # Install SSM Agent (for AWS Systems Manager access — alternative to SSH)
    dnf install -y amazon-ssm-agent
    systemctl enable amazon-ssm-agent
    systemctl start amazon-ssm-agent

    # Signal that the instance is ready for Ansible
    mkdir -p /var/lib/cloud/instance
    touch /var/lib/cloud/instance/boot-finished
    echo "Bootstrap complete at $(date)" >> /var/log/bootstrap.log
  EOF
  )

  # Instance tags (applied to instances launched from this template)
  tag_specifications {
    resource_type = "instance"

    tags = {
      Name        = "${var.project_name}-${var.environment}-webserver"
      Environment = var.environment
      Role        = "webserver"
      ManagedBy   = "terraform"
    }
  }

  tag_specifications {
    resource_type = "volume"

    tags = {
      Name        = "${var.project_name}-${var.environment}-webserver-volume"
      Environment = var.environment
    }
  }

  tags = {
    Name        = "${var.project_name}-${var.environment}-lt"
    Environment = var.environment
  }

  # Create new version before destroying old one (zero-downtime updates)
  lifecycle {
    create_before_destroy = true
  }
}

# -----------------------------------------------------------------------------
# Application Load Balancer
# -----------------------------------------------------------------------------
# INTERVIEW POINT: ALB operates at Layer 7 (HTTP/HTTPS). It can:
# - Route based on URL path (/api/* → API servers, /* → web servers)
# - Terminate SSL (HTTPS) and forward HTTP to instances
# - Perform health checks and remove unhealthy instances
resource "aws_lb" "main" {
  name               = "${var.project_name}-${var.environment}-alb"
  internal           = false # Public-facing ALB
  load_balancer_type = "application"
  security_groups    = var.alb_security_group_ids
  subnets            = var.public_subnet_ids

  # Enable deletion protection in production
  enable_deletion_protection = var.environment == "prod" ? true : false

  # Access logs (optional — uncomment and configure S3 bucket)
  # access_logs {
  #   bucket  = var.alb_access_logs_bucket
  #   prefix  = "${var.project_name}-${var.environment}"
  #   enabled = true
  # }

  tags = {
    Name        = "${var.project_name}-${var.environment}-alb"
    Environment = var.environment
  }
}

# -----------------------------------------------------------------------------
# Target Group — instances that the ALB forwards traffic to
# -----------------------------------------------------------------------------
resource "aws_lb_target_group" "webserver" {
  name     = "${var.project_name}-${var.environment}-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  # Health check configuration
  # INTERVIEW POINT: ALB checks instance health every 30 seconds.
  # If an instance fails 3 consecutive checks, it's marked unhealthy
  # and removed from the pool. The ASG then replaces it.
  health_check {
    enabled             = true
    path                = "/health"
    port                = "traffic-port"
    protocol            = "HTTP"
    healthy_threshold   = 2  # 2 consecutive successes → healthy
    unhealthy_threshold = 3  # 3 consecutive failures → unhealthy
    timeout             = 5
    interval            = 30
    matcher             = "200"
  }

  # Deregistration delay — time to drain connections before removing instance
  deregistration_delay = 30

  tags = {
    Name        = "${var.project_name}-${var.environment}-tg"
    Environment = var.environment
  }
}

# -----------------------------------------------------------------------------
# ALB Listener — HTTP (port 80)
# -----------------------------------------------------------------------------
# INTERVIEW POINT: In production with HTTPS, this listener would redirect
# HTTP → HTTPS. Without a domain/certificate, it forwards to the target group.
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.webserver.arn
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-http-listener"
  }
}

# -----------------------------------------------------------------------------
# HTTPS Listener (Optional — requires ACM certificate and domain)
# Uncomment when you have a domain name and ACM certificate
# -----------------------------------------------------------------------------
# resource "aws_lb_listener" "https" {
#   load_balancer_arn = aws_lb.main.arn
#   port              = 443
#   protocol          = "HTTPS"
#   ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
#   certificate_arn   = var.acm_certificate_arn
#
#   default_action {
#     type             = "forward"
#     target_group_arn = aws_lb_target_group.webserver.arn
#   }
# }
#
# # Redirect HTTP to HTTPS when HTTPS is enabled
# resource "aws_lb_listener" "http_redirect" {
#   load_balancer_arn = aws_lb.main.arn
#   port              = 80
#   protocol          = "HTTP"
#
#   default_action {
#     type = "redirect"
#     redirect {
#       port        = "443"
#       protocol    = "HTTPS"
#       status_code = "HTTP_301"
#     }
#   }
# }

# -----------------------------------------------------------------------------
# Auto Scaling Group
# -----------------------------------------------------------------------------
# INTERVIEW POINT: The ASG provides three critical capabilities:
#   1. AUTO-HEALING: If an instance fails health checks, ASG terminates it
#      and launches a replacement automatically.
#   2. SCALING: Can scale out (add instances) during peak traffic and scale
#      in (remove instances) during low traffic to save costs.
#   3. ROLLING UPDATES: instance_refresh performs rolling deployments —
#      replacing instances one at a time to avoid downtime.
resource "aws_autoscaling_group" "webserver" {
  name                = "${var.project_name}-${var.environment}-asg"
  desired_capacity    = var.desired_capacity
  min_size            = var.min_size
  max_size            = var.max_size
  vpc_zone_identifier = var.private_subnet_ids # Launch in PRIVATE subnets
  target_group_arns   = [aws_lb_target_group.webserver.arn]

  # Use ELB health check — not just EC2 status checks
  # INTERVIEW POINT: EC2 health checks only verify the VM is running.
  # ELB health checks verify the application is responding correctly.
  health_check_type         = "ELB"
  health_check_grace_period = 1200 # 20 min grace period for Ansible to configure Nginx

  launch_template {
    id      = aws_launch_template.webserver.id
    version = "$Latest"
  }

  # Rolling update strategy
  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50  # Keep at least 50% of instances healthy during update
      instance_warmup        = 120 # Wait 2 min for new instances before checking health
    }
  }

  # Tags propagated to launched instances
  tag {
    key                 = "Name"
    value               = "${var.project_name}-${var.environment}-webserver"
    propagate_at_launch = true
  }

  tag {
    key                 = "Environment"
    value               = var.environment
    propagate_at_launch = true
  }

  tag {
    key                 = "ManagedBy"
    value               = "terraform"
    propagate_at_launch = true
  }

  # Ensure new instances are created before old ones are destroyed
  lifecycle {
    create_before_destroy = true
  }
}

# -----------------------------------------------------------------------------
# Auto Scaling Policies
# -----------------------------------------------------------------------------
# INTERVIEW POINT: Target tracking is the simplest and most effective scaling
# policy. You set a target metric value (e.g., 70% CPU) and AWS automatically
# adds/removes instances to maintain that target.
resource "aws_autoscaling_policy" "cpu_target_tracking" {
  name                   = "${var.project_name}-${var.environment}-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.webserver.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = 70.0 # Scale out when average CPU > 70%
  }
}

# Scale based on ALB request count per target
resource "aws_autoscaling_policy" "request_count_target" {
  name                   = "${var.project_name}-${var.environment}-request-target"
  autoscaling_group_name = aws_autoscaling_group.webserver.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ALBRequestCountPerTarget"
      resource_label         = "${aws_lb.main.arn_suffix}/${aws_lb_target_group.webserver.arn_suffix}"
    }
    target_value = 1000.0 # Scale when requests per target > 1000/min
  }
}
