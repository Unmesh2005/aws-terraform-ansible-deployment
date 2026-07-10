# 🏗 Production-Ready AWS Infrastructure: Terraform + Ansible

> **"Terraform lays the bricks; Ansible brings in the furniture."**

A production-grade AWS infrastructure project that demonstrates the separation of concerns between **infrastructure provisioning** (Terraform) and **configuration management** (Ansible). Built as a portfolio showpiece for Cloud Engineering roles.

---

## 🏛 Architecture

```
                          ┌─────────────────────────────────────────────────┐
                          │              AWS Region (us-east-1)             │
                          │                                                 │
   Internet ──────────►   │   ┌───────────────────────────────────┐         │
                          │   │        VPC (10.0.0.0/16)          │         │
                          │   │                                   │         │
                          │   │  ┌──── Public Subnets ────┐       │         │
                          │   │  │  ALB ◄── Internet GW   │       │         │
                          │   │  │  NAT Gateway            │       │         │
                          │   │  └─────────────────────────┘       │         │
                          │   │           │                        │         │
                          │   │  ┌──── Private Subnets ───┐       │         │
                          │   │  │  EC2 (Nginx) ── ASG    │       │         │
                          │   │  │  EC2 (Nginx) ── ASG    │       │         │
                          │   │  └─────────────────────────┘       │         │
                          │   └───────────────────────────────────┘         │
                          │                                                 │
                          │   S3 (TF State) │ DynamoDB (Lock) │ CloudWatch  │
                          └─────────────────────────────────────────────────┘
```

**Data Flow:** `User → ALB (public) → EC2 in private subnet → Nginx → Response`

---

## 📋 Prerequisites

| Tool | Version | Purpose |
|------|---------|---------|
| [Terraform](https://www.terraform.io/downloads) | ≥ 1.5.0 | Infrastructure provisioning |
| [Ansible](https://docs.ansible.com/ansible/latest/installation_guide/) | ≥ 2.15 | Configuration management |
| [AWS CLI](https://aws.amazon.com/cli/) | ≥ 2.0 | AWS API access |
| [jq](https://stedolan.github.io/jq/) | ≥ 1.6 | JSON parsing in scripts |
| SSH Key Pair | - | EC2 instance access |

### AWS Account Setup

```bash
# Configure AWS credentials
aws configure

# Verify access
aws sts get-caller-identity

# Generate SSH key (if you don't have one)
ssh-keygen -t rsa -b 4096 -f ~/.ssh/id_rsa -N ""
```

---

## 🚀 Quick Start

### Option 1: One-Click Deploy

```bash
# Deploy to dev environment
chmod +x scripts/*.sh
./scripts/deploy.sh dev
```

### Option 2: Step-by-Step

```bash
# Step 1: Bootstrap remote state (first time only)
cd terraform/bootstrap
terraform init
terraform apply

# Step 2: Update backend.tf with the S3 bucket name from Step 1
# Edit: terraform/environments/dev/backend.tf

# Step 3: Provision infrastructure
cd terraform/environments/dev
terraform init
terraform plan
terraform apply

# Step 4: Generate Ansible inventory
./scripts/generate_inventory.sh dev

# Step 5: Configure servers
cd ansible
ansible-playbook playbooks/site.yml

# Step 6: Verify
terraform output alb_dns_name
# Open the URL in your browser!
```

### Destroy Everything

```bash
./scripts/destroy.sh dev
```

---

## 📁 Project Structure

```
├── terraform/
│   ├── bootstrap/          # S3 + DynamoDB for remote state (one-time setup)
│   ├── modules/
│   │   ├── networking/     # VPC, subnets, IGW, NAT, route tables
│   │   ├── security/       # Security groups (ALB, EC2, SSH)
│   │   ├── compute/        # Launch Template, ASG, ALB, scaling policies
│   │   └── monitoring/     # CloudWatch alarms, SNS, VPC flow logs
│   └── environments/
│       ├── dev/            # Dev config (t2.micro, 1 instance)
│       └── prod/           # Prod config (t3.small, 2-4 instances)
│
├── ansible/
│   ├── roles/
│   │   ├── common/         # System packages, deploy user, NTP
│   │   ├── nginx/          # Nginx install & Jinja2 templated config
│   │   ├── deploy_site/    # Website file deployment
│   │   ├── hardening/      # SSH lockdown, fail2ban, firewalld
│   │   └── monitoring/     # CloudWatch Agent
│   ├── playbooks/
│   │   ├── site.yml        # Master playbook (runs all roles)
│   │   ├── webserver.yml   # Nginx + site only
│   │   └── hardening.yml   # Security only
│   └── group_vars/         # Variables + Ansible Vault (encrypted secrets)
│
├── scripts/
│   ├── deploy.sh           # End-to-end deploy automation
│   ├── generate_inventory.sh  # TF output → Ansible inventory
│   └── destroy.sh          # Clean teardown with safety prompts
│
├── website/                # Sample website deployed by Ansible
├── .github/workflows/      # CI/CD pipeline (GitHub Actions)
└── docs/                   # Architecture documentation
```

---

## 🔒 Security Features

| Layer | Feature | Implementation |
|-------|---------|---------------|
| **Network** | Private subnets | EC2 instances have no public IP |
| **Network** | SG-to-SG references | EC2 accepts traffic only from ALB SG |
| **Network** | VPC Flow Logs | All network traffic logged to CloudWatch |
| **Compute** | IMDSv2 enforced | Prevents SSRF attacks on metadata service |
| **SSH** | Key-only authentication | Password auth disabled |
| **SSH** | Root login disabled | No direct root access |
| **SSH** | fail2ban | Bans IPs after 5 failed attempts |
| **OS** | firewalld | Host-level firewall (SSH/HTTP/HTTPS only) |
| **OS** | Kernel hardening | Sysctl security parameters |
| **Secrets** | Ansible Vault | AES-256 encrypted secrets |
| **State** | S3 encryption | Terraform state encrypted at rest |
| **CI/CD** | OIDC auth | No long-lived AWS credentials |

---

## 🎤 Interview Q&A Guide

### Infrastructure as Code

**Q: Why use Terraform instead of the AWS Console?**
> A: Infrastructure as Code provides version control, repeatability, and peer review. I can see the full history of infrastructure changes in Git, replicate environments exactly, and require code review before any change goes to production. The AWS Console doesn't offer any of these.

**Q: How do you manage Terraform state in a team?**
> A: I use an S3 backend with DynamoDB state locking. S3 stores the state file with versioning (for rollback) and encryption (for security). DynamoDB provides atomic locking — if two engineers run `terraform apply` simultaneously, only one proceeds while the other waits. This prevents state corruption.

**Q: What's the difference between `terraform plan` and `terraform apply`?**
> A: `plan` is a dry run — it shows what Terraform WOULD do without making any changes. `apply` actually executes those changes. In our CI/CD pipeline, `plan` runs on every PR so reviewers can see the impact before approving. `apply` only runs after merge.

### Configuration Management

**Q: Why use Ansible on top of Terraform?**
> A: Terraform provisions infrastructure (VPC, EC2, ALB) but doesn't configure what runs INSIDE the servers. Ansible handles OS-level configuration: installing packages, configuring Nginx, deploying websites, hardening SSH. They have complementary roles — Terraform manages the "what" (infrastructure), Ansible manages the "how" (configuration).

**Q: What makes Ansible idempotent?**
> A: Ansible modules check the current state before making changes. If Nginx is already installed, `dnf: name=nginx state=present` does nothing. If the config file hasn't changed, the template task reports "ok" instead of "changed." Running the playbook twice produces the same result — no errors, no duplicate work.

**Q: How do you manage secrets in Ansible?**
> A: I use Ansible Vault, which encrypts sensitive files with AES-256. Secrets like database passwords and API keys are stored encrypted in `vault.yml`. The vault password is provided at runtime (via file or environment variable), never committed to Git. In CI/CD, it's injected via a GitHub secret.

### Architecture

**Q: Why private subnets for EC2?**
> A: Defense in depth. EC2 instances in private subnets have no public IP and can't be reached from the internet directly. Only the ALB in public subnets accepts external traffic and forwards it to instances. Even if a security group is misconfigured, the private subnet provides a safety net.

**Q: How do you handle AZ failures?**
> A: The architecture uses two Availability Zones. The ALB, ASG, and subnets span both AZs. If AZ-1 goes down, the ALB automatically routes traffic to healthy instances in AZ-2. The ASG detects the capacity drop and launches replacement instances.

**Q: What's IMDSv2 and why enforce it?**
> A: IMDS (Instance Metadata Service) provides instance metadata at 169.254.169.254. IMDSv1 uses simple GET requests, which SSRF attacks can exploit (this was the Capital One breach technique). IMDSv2 requires a PUT request with a session token first, which SSRF can't easily replicate.

### Monitoring

**Q: What do you monitor?**
> A: Three levels: (1) Infrastructure — CPU, memory, disk via CloudWatch Agent; (2) Application — ALB 5xx errors, unhealthy hosts; (3) Network — VPC flow logs for security auditing. All alarms notify via SNS (email/Slack). The key philosophy is: monitor proactively, not reactively.

### CI/CD

**Q: How do you prevent untested infrastructure changes?**
> A: Our GitHub Actions pipeline enforces: format check → validate → plan on every PR. The plan output is posted as a PR comment so reviewers see exactly what will change. Only after PR approval and merge does `terraform apply` run. No one runs apply locally — all changes go through the pipeline.

---

## 💰 Cost Estimation

| Resource | Monthly Cost (approx.) |
|----------|----------------------|
| NAT Gateway | ~$32 |
| ALB | ~$16 |
| EC2 t2.micro x1 (dev) | Free tier / ~$8 |
| EC2 t3.small x2 (prod) | ~$30 |
| EBS volumes | ~$2 |
| CloudWatch | ~$3 |
| S3 + DynamoDB (state) | < $1 |
| **Dev Total** | **~$60/month** |
| **Prod Total** | **~$84/month** |

> ⚠️ **Tip:** Deploy for demo/interview, then run `./scripts/destroy.sh` immediately to minimize costs.

---

## 📝 License

This project is for educational and portfolio purposes. MIT License.
