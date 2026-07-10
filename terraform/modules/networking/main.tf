# =============================================================================
# NETWORKING MODULE — VPC, Subnets, Internet Gateway, NAT Gateway, Routes
# =============================================================================
# PURPOSE: Creates the complete network foundation for the infrastructure.
#
# ARCHITECTURE:
#   VPC (10.0.0.0/16)
#   ├── Public Subnet AZ-1  (10.0.1.0/24)  → Hosts ALB, NAT Gateway
#   ├── Public Subnet AZ-2  (10.0.2.0/24)  → Hosts ALB
#   ├── Private Subnet AZ-1 (10.0.10.0/24) → Hosts EC2 instances
#   └── Private Subnet AZ-2 (10.0.20.0/24) → Hosts EC2 instances
#
# INTERVIEW TALKING POINTS:
#   1. "Why private subnets?" → EC2 instances should never be directly
#      accessible from the internet. Only the ALB sits in public subnets.
#   2. "Why NAT Gateway?" → Private instances still need outbound internet
#      access to download packages (dnf update, pip install, etc.)
#   3. "Why multi-AZ?" → If AZ-1 has an outage, AZ-2 keeps serving traffic.
#      AWS SLA requires multi-AZ for high availability.
# =============================================================================

# -----------------------------------------------------------------------------
# VPC
# -----------------------------------------------------------------------------
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true  # Required for internal DNS resolution
  enable_dns_hostnames = true  # Required for public DNS hostnames on instances

  tags = {
    Name        = "${var.project_name}-${var.environment}-vpc"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# -----------------------------------------------------------------------------
# Internet Gateway — allows public subnets to reach the internet
# -----------------------------------------------------------------------------
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name        = "${var.project_name}-${var.environment}-igw"
    Environment = var.environment
  }
}

# -----------------------------------------------------------------------------
# Public Subnets — for ALB and NAT Gateway (NOT for EC2 instances)
# -----------------------------------------------------------------------------
resource "aws_subnet" "public" {
  count = length(var.public_subnet_cidrs)

  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = true # Public subnets auto-assign public IPs

  tags = {
    Name        = "${var.project_name}-${var.environment}-public-${var.availability_zones[count.index]}"
    Environment = var.environment
    Tier        = "public"
  }
}

# -----------------------------------------------------------------------------
# Private Subnets — for EC2 instances (no direct internet access)
# -----------------------------------------------------------------------------
# INTERVIEW POINT: Instances here have NO public IP. They can only be reached
# through the ALB (for HTTP) or via a bastion host / SSM (for SSH/admin).
resource "aws_subnet" "private" {
  count = length(var.private_subnet_cidrs)

  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.private_subnet_cidrs[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = false # Private subnets NEVER auto-assign public IPs

  tags = {
    Name        = "${var.project_name}-${var.environment}-private-${var.availability_zones[count.index]}"
    Environment = var.environment
    Tier        = "private"
  }
}

# -----------------------------------------------------------------------------
# Elastic IP for NAT Gateway
# -----------------------------------------------------------------------------
resource "aws_eip" "nat" {
  domain = "vpc"

  tags = {
    Name        = "${var.project_name}-${var.environment}-nat-eip"
    Environment = var.environment
  }

  # EIP may require IGW to exist
  depends_on = [aws_internet_gateway.main]
}

# -----------------------------------------------------------------------------
# NAT Gateway — allows private subnet instances to access the internet
# -----------------------------------------------------------------------------
# INTERVIEW POINT: "Why not just put instances in public subnets?"
# → Defense in depth. Even if a security group is misconfigured, instances
#   in private subnets have no public IP and can't be directly reached.
#   NAT Gateway provides ONE-WAY outbound access only.
resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id # NAT GW must be in a public subnet

  tags = {
    Name        = "${var.project_name}-${var.environment}-nat"
    Environment = var.environment
  }

  depends_on = [aws_internet_gateway.main]
}

# -----------------------------------------------------------------------------
# Public Route Table — routes traffic to Internet Gateway
# -----------------------------------------------------------------------------
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  # Default route: all internet-bound traffic goes through IGW
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name        = "${var.project_name}-${var.environment}-public-rt"
    Environment = var.environment
  }
}

# Associate public subnets with public route table
resource "aws_route_table_association" "public" {
  count = length(aws_subnet.public)

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# -----------------------------------------------------------------------------
# Private Route Table — routes traffic to NAT Gateway
# -----------------------------------------------------------------------------
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  # Default route: all internet-bound traffic goes through NAT Gateway
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }

  tags = {
    Name        = "${var.project_name}-${var.environment}-private-rt"
    Environment = var.environment
  }
}

# Associate private subnets with private route table
resource "aws_route_table_association" "private" {
  count = length(aws_subnet.private)

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}
