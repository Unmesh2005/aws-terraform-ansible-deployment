# =============================================================================
# MONITORING MODULE — CloudWatch Alarms, SNS, VPC Flow Logs
# =============================================================================
# PURPOSE: Sets up proactive monitoring so the team knows BEFORE users
#          report issues. Monitors infrastructure health, application errors,
#          and network activity.
#
# INTERVIEW TALKING POINTS:
#   1. "Why monitoring from Day 1?" → Monitoring isn't an afterthought. You
#      can't fix what you can't see. These alarms catch issues before they
#      escalate to outages.
#   2. "VPC Flow Logs" → Provides a network audit trail. Essential for
#      security forensics and compliance (SOC2, HIPAA, PCI-DSS).
#   3. "SNS notifications" → Alarms trigger SNS → email/Slack/PagerDuty.
#      In production, you'd integrate with an incident management tool.
# =============================================================================

# -----------------------------------------------------------------------------
# SNS Topic for Alert Notifications
# -----------------------------------------------------------------------------
resource "aws_sns_topic" "alerts" {
  name = "${var.project_name}-${var.environment}-alerts"

  tags = {
    Name        = "${var.project_name}-${var.environment}-alerts"
    Environment = var.environment
  }
}

# Subscribe an email address to receive alerts
resource "aws_sns_topic_subscription" "email" {
  count = var.alert_email != "" ? 1 : 0

  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# -----------------------------------------------------------------------------
# CloudWatch Alarm: High CPU on ASG Instances
# -----------------------------------------------------------------------------
# INTERVIEW POINT: CPU > 80% for 5+ minutes usually means either:
#   - A traffic spike (ASG should scale out)
#   - A runaway process (investigate the instance)
#   - Under-provisioned instance type (upgrade instance type)
resource "aws_cloudwatch_metric_alarm" "high_cpu" {
  alarm_name          = "${var.project_name}-${var.environment}-high-cpu"
  alarm_description   = "CPU utilization is above 80% for 5 minutes"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300 # 5 minutes
  statistic           = "Average"
  threshold           = 80
  treat_missing_data  = "missing"

  dimensions = {
    AutoScalingGroupName = var.asg_name
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn] # Notify when alarm clears too

  tags = {
    Name        = "${var.project_name}-${var.environment}-high-cpu-alarm"
    Environment = var.environment
  }
}

# -----------------------------------------------------------------------------
# CloudWatch Alarm: Unhealthy Hosts on ALB
# -----------------------------------------------------------------------------
# INTERVIEW POINT: If ANY instance is unhealthy, something is wrong.
# This could mean: instance crashed, Nginx is down, disk is full, etc.
resource "aws_cloudwatch_metric_alarm" "unhealthy_hosts" {
  alarm_name          = "${var.project_name}-${var.environment}-unhealthy-hosts"
  alarm_description   = "One or more instances are failing ALB health checks"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "UnHealthyHostCount"
  namespace           = "AWS/ApplicationELB"
  period              = 60
  statistic           = "Maximum"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = var.alb_arn_suffix
    TargetGroup  = var.target_group_arn_suffix
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]

  tags = {
    Name        = "${var.project_name}-${var.environment}-unhealthy-hosts-alarm"
    Environment = var.environment
  }
}

# -----------------------------------------------------------------------------
# CloudWatch Alarm: ALB 5xx Errors (Server Errors)
# -----------------------------------------------------------------------------
# INTERVIEW POINT: 5xx errors mean the application is breaking. Even a small
# spike (>10 in 5 minutes) warrants investigation.
resource "aws_cloudwatch_metric_alarm" "alb_5xx_errors" {
  alarm_name          = "${var.project_name}-${var.environment}-5xx-errors"
  alarm_description   = "ALB is returning 5xx server errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "HTTPCode_ELB_5XX_Count"
  namespace           = "AWS/ApplicationELB"
  period              = 300
  statistic           = "Sum"
  threshold           = 10
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = var.alb_arn_suffix
  }

  alarm_actions = [aws_sns_topic.alerts.arn]

  tags = {
    Name        = "${var.project_name}-${var.environment}-5xx-alarm"
    Environment = var.environment
  }
}

# -----------------------------------------------------------------------------
# VPC Flow Logs — Network Audit Trail
# -----------------------------------------------------------------------------
# INTERVIEW POINT: Flow logs record ALL network traffic metadata (source IP,
# destination IP, port, protocol, action). Essential for:
#   - Security forensics (who connected to what?)
#   - Compliance auditing (SOC2, PCI-DSS requirement)
#   - Troubleshooting connectivity issues

resource "aws_cloudwatch_log_group" "flow_logs" {
  name              = "/vpc/${var.project_name}-${var.environment}/flow-logs"
  retention_in_days = var.flow_log_retention_days

  tags = {
    Name        = "${var.project_name}-${var.environment}-flow-logs"
    Environment = var.environment
  }
}

resource "aws_flow_log" "vpc" {
  vpc_id               = var.vpc_id
  traffic_type         = "ALL" # Log both ACCEPT and REJECT traffic
  log_destination_type = "cloud-watch-logs"
  log_destination      = aws_cloudwatch_log_group.flow_logs.arn
  iam_role_arn         = aws_iam_role.flow_logs.arn

  tags = {
    Name        = "${var.project_name}-${var.environment}-vpc-flow-logs"
    Environment = var.environment
  }
}

# IAM Role for VPC Flow Logs to write to CloudWatch
resource "aws_iam_role" "flow_logs" {
  name = "${var.project_name}-${var.environment}-flow-logs-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "vpc-flow-logs.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Name        = "${var.project_name}-${var.environment}-flow-logs-role"
    Environment = var.environment
  }
}

resource "aws_iam_role_policy" "flow_logs" {
  name = "${var.project_name}-${var.environment}-flow-logs-policy"
  role = aws_iam_role.flow_logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "logs:DescribeLogGroups",
          "logs:DescribeLogStreams"
        ]
        Effect   = "Allow"
        Resource = "*"
      }
    ]
  })
}
