# Architecture Documentation

## System Architecture

```mermaid
graph TB
    subgraph Internet
        User["🌐 User"]
    end

    subgraph AWS["AWS Region (us-east-1)"]
        subgraph VPC["VPC 10.0.0.0/16"]
            subgraph Public["Public Subnets"]
                IGW["Internet Gateway"]
                ALB["Application Load Balancer"]
                NAT["NAT Gateway"]
            end

            subgraph Private["Private Subnets"]
                subgraph ASG["Auto Scaling Group"]
                    EC2a["EC2 (AZ-1)\nNginx"]
                    EC2b["EC2 (AZ-2)\nNginx"]
                end
            end
        end

        subgraph Services["AWS Services"]
            S3["S3\nTF State"]
            DDB["DynamoDB\nState Lock"]
            CW["CloudWatch\nAlarms & Logs"]
            SNS["SNS\nNotifications"]
        end
    end

    User -->|HTTPS| IGW
    IGW --> ALB
    ALB -->|HTTP:80| EC2a
    ALB -->|HTTP:80| EC2b
    EC2a -.->|Outbound| NAT
    EC2b -.->|Outbound| NAT
    NAT -.-> IGW
    ASG -.->|Metrics| CW
    CW -.->|Alerts| SNS
```

## Data Flow

### User Request Flow
1. **User** sends HTTPS request to the ALB DNS name
2. **Internet Gateway** routes traffic into the VPC
3. **ALB** (in public subnet) receives the request
4. ALB performs **health check** — only forwards to healthy targets
5. ALB forwards to **EC2 instance** (in private subnet)
6. **Nginx** serves the static website
7. Response travels back through ALB → IGW → User

### Outbound Traffic Flow (Package Updates)
1. EC2 instance in **private subnet** needs to download packages
2. Traffic routes to **NAT Gateway** (in public subnet) via private route table
3. NAT Gateway forwards to **Internet Gateway**
4. NAT Gateway provides the public IP for outbound traffic
5. Response returns via NAT Gateway to the private instance

## Design Decisions

### Why Private Subnets?
**Decision:** Place EC2 instances in private subnets with no public IP.
**Trade-off:** Adds NAT Gateway cost (~$32/month) and complexity.
**Reasoning:** Defense in depth. Even if security groups are misconfigured, instances can't be directly reached from the internet. This is AWS Well-Architected Framework best practice.

### Why ALB over NLB?
**Decision:** Use Application Load Balancer (Layer 7) instead of Network Load Balancer (Layer 4).
**Trade-off:** ALB has slightly higher latency than NLB.
**Reasoning:** ALB provides HTTP health checks, path-based routing, SSL termination, and sticky sessions. For a web application, these features are more valuable than NLB's raw throughput.

### Why ASG over Standalone EC2?
**Decision:** Use Auto Scaling Group instead of fixed EC2 instances.
**Trade-off:** More complex to set up; instances are ephemeral (no persistent local state).
**Reasoning:** Auto-healing (unhealthy instances auto-replaced), horizontal scaling (handle traffic spikes), and rolling updates (zero-downtime deployments).

### Why Ansible Roles over Raw Tasks?
**Decision:** Organize Ansible tasks into reusable roles.
**Trade-off:** More files and directories to manage.
**Reasoning:** Roles are reusable, testable, and shareable. The `nginx` role can be used in any project. Raw tasks in a single playbook become unmaintainable at scale.

### Why Ansible Vault over AWS Secrets Manager?
**Decision:** Use Ansible Vault for secret management.
**Trade-off:** Less feature-rich than AWS Secrets Manager (no rotation, no audit trail).
**Reasoning:** For this project scope, Vault is simpler and has zero AWS cost. In a production enterprise environment, AWS Secrets Manager would be the better choice for automatic rotation and centralized management.

## Security Model

```
Layer 1: VPC & Subnets
  └── Private subnets isolate instances from direct internet access

Layer 2: Security Groups
  └── ALB SG: Allows 80/443 from 0.0.0.0/0
  └── EC2 SG: Allows 80 ONLY from ALB SG (SG-to-SG reference)
  └── EC2 SG: Allows 22 from admin CIDR only

Layer 3: OS Hardening
  └── SSH: Key-only auth, no root login, max 3 attempts
  └── fail2ban: Bans IPs after 5 failed SSH attempts
  └── firewalld: Only SSH/HTTP/HTTPS services allowed
  └── Kernel: Sysctl network hardening parameters

Layer 4: Application
  └── Nginx: Server tokens off, security headers set
  └── IMDSv2: Enforced to prevent SSRF attacks
```

## Monitoring Strategy

| Metric | Threshold | Action |
|--------|-----------|--------|
| CPU Utilization | > 80% for 5 min | SNS alert + ASG scales out |
| Unhealthy Hosts | > 0 | SNS alert + ASG replaces instance |
| ALB 5xx Errors | > 10 in 5 min | SNS alert |
| Disk Usage | > 85% | SNS alert (via CW Agent) |
| Memory Usage | > 90% | SNS alert (via CW Agent) |
| VPC Flow Logs | Rejected traffic | Security review |
