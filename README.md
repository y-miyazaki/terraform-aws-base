# AWS Base Terraform Infrastructure

![Terraform](https://img.shields.io/badge/terraform-%235835CC.svg?style=for-the-badge&logo=terraform&logoColor=white)

Production-ready Terraform stacks for AWS account baselines — security, IAM, cost management, logging, and monitoring, all deployable by toggling `terraform.tfvars`.

**[Documentation](https://y-miyazaki.github.io/terraform-aws-base/)** · **[Quick Start](https://y-miyazaki.github.io/terraform-aws-base/tutorials/baseline-quickstart/)** · **[Architecture](https://y-miyazaki.github.io/terraform-aws-base/explanation/architecture/)** · **[Module Catalog](https://y-miyazaki.github.io/terraform-aws-base/reference/module-catalog/)**

---

## Why AWS Base Terraform Infrastructure

Setting up a secure and observable AWS account from scratch requires configuring dozens of services (GuardDuty, Security Hub, Config, CloudTrail, budgets, alarms, etc.) — a process that is repetitive, error-prone, and hard to keep consistent across environments. This project solves that by packaging AWS best-practice configurations into reusable, toggle-driven Terraform stacks so you can achieve compliance and monitoring coverage in minutes, not weeks.

## Overview

Each feature is toggled on/off via `terraform.example.tfvars`. The directory is divided into four stacks:

| Stack                                            | Purpose                                | Configuration                                                                                             |
| ------------------------------------------------ | -------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| [base](./terraform/base)                         | Core security, IAM, cost controls      | [tfvars guide](https://y-miyazaki.github.io/terraform-aws-base/how-to/configure-base-tfvars/)             |
| [management/audit](./terraform/management/audit) | Organization-level security monitoring | [tfvars guide](https://y-miyazaki.github.io/terraform-aws-base/how-to/configure-management-audit-tfvars/) |
| [management/root](./terraform/management/root)   | Root account governance and OIDC       | [tfvars guide](https://y-miyazaki.github.io/terraform-aws-base/how-to/configure-management-root-tfvars/)  |
| [monitor](./terraform/monitor)                   | CloudWatch metrics, logs, events       | [tfvars guide](https://y-miyazaki.github.io/terraform-aws-base/how-to/configure-monitor-tfvars/)          |

## Quick Start

1. Clone the repository:

   ```bash
   git clone https://github.com/y-miyazaki/terraform-aws-base.git
   cd terraform-aws-base
   ```

2. Copy and edit tfvars and the backend file:

   ```bash
   cp terraform/base/terraform.example.tfvars terraform/base/terraform.tfvars
   cp terraform/base/terraform.example.tfbackend terraform/base/terraform.tfbackend
   ```

   Search for `CUSTOMIZE` comments to find environment-specific settings.

3. Configure features — see [Configuration Guide](https://y-miyazaki.github.io/terraform-aws-base/how-to/configure-base-tfvars/)
4. Prepare the secrets (Slack tokens) — see [Manage Secrets with SOPS](./docs/how-to/manage-secrets-with-sops.md)

5. Apply:

   ```bash
   terraform -chdir=terraform/base init -backend-config=terraform.tfbackend
   terraform -chdir=terraform/base plan
   terraform -chdir=terraform/base apply
   ```

## Requirements

- [Terraform](https://www.terraform.io/)
- [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) — configured with credentials (`aws configure` or environment variables)
- [Slack](https://slack.com/) — OAuthToken and ChannelID for notifications ([Creating a Slack App](https://api.slack.com/start/quickstart))

## Architecture

The architecture when all elements are enabled is shown below. Each resource can be included or removed depending on the infrastructure configuration.

![Architecture](image/architecture.png)

## Features

### Security

For detailed descriptions and Slack notification examples, see [Features: Base](https://y-miyazaki.github.io/terraform-aws-base/reference/features-base/#security).

| Feature                | Description                                         | Reference                                                                                              |
| ---------------------- | --------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| Access Analyzer        | Detects unintended external access to resources     | [Docs](https://docs.aws.amazon.com/IAM/latest/UserGuide/what-is-access-analyzer.html)                  |
| Athena (Security)      | Athena workgroup for security log queries           | —                                                                                                      |
| CloudTrail             | API activity logging and governance auditing        | [Docs](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/)                                    |
| Config                 | Configuration compliance monitoring and recording   | [Docs](https://docs.aws.amazon.com/config/latest/developerguide/)                                      |
| Default VPC            | Hardens default VPC by removing default rules       | [Docs](https://docs.aws.amazon.com/vpc/latest/userguide/default-vpc.html)                              |
| EBS                    | Encryption by default and public snapshot blocking  | [Docs](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-encryption.html)                           |
| EC2 Metadata (IMDSv2)  | Enforces IMDSv2 at account level                    | [Docs](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-service.html) |
| ECR                    | Sets native scanning for container images           | [Docs](https://docs.aws.amazon.com/AmazonECR/latest/userguide/image-scanning.html)                     |
| GuardDuty              | Continuous threat detection                         | [Docs](https://docs.aws.amazon.com/guardduty/latest/ug/)                                               |
| Inspector2             | Automated vulnerability scanning (EC2, ECR, Lambda) | [Docs](https://docs.aws.amazon.com/inspector/latest/user/)                                             |
| Macie                  | Sensitive data discovery in S3                      | [Docs](https://docs.aws.amazon.com/macie/latest/user/)                                                 |
| S3 Public Access Block | Account-level S3 Block Public Access settings       | [Docs](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)  |
| Security Hub           | Centralized security posture and compliance         | [Docs](https://docs.aws.amazon.com/securityhub/latest/userguide/)                                      |
| SSM Automation         | Automation log destination and public sharing block | [Docs](https://docs.aws.amazon.com/systems-manager/latest/userguide/systems-manager-automation.html)   |

Related: [Security Hub Controls Compliance Matrix](https://y-miyazaki.github.io/terraform-aws-base/reference/security-hub-controls/) · [Security Coverage](https://y-miyazaki.github.io/terraform-aws-base/reference/security-coverage/)

### Management

| Feature                      | Stack | Description                                    |
| ---------------------------- | ----- | ---------------------------------------------- |
| Chatbot (Slack)              | audit | Slack notifications for security findings      |
| GuardDuty Organization       | audit | Centralized threat detection across accounts   |
| Security Hub Organization    | audit | Centralized compliance monitoring              |
| Access Analyzer Organization | audit | Cross-account external access detection        |
| Inspector2 Organization      | audit | Organization-wide vulnerability scanning       |
| Macie Organization           | audit | Organization-wide sensitive data discovery     |
| Budgets                      | root  | Cost monitoring and alerting                   |
| CloudTrail (Organization)    | root  | Organization-level API audit trail             |
| OIDC GitHub                  | root  | CI/CD authentication via OIDC federation       |
| JIT Access                   | root  | Temporary privileged access via Slack approval |

For JIT Access details, see [JIT Access Specification](https://y-miyazaki.github.io/terraform-aws-base/reference/jit-access-specification/).

### Other

For detailed descriptions, see [Features: Base](https://y-miyazaki.github.io/terraform-aws-base/reference/features-base/#other).

| Feature              | Description                                                     |
| -------------------- | --------------------------------------------------------------- |
| AWS Support App      | IAM role for Support App Slack integration                      |
| Budgets              | Cost alerts via Slack (daily) and email (threshold exceeded)    |
| Compute Optimizer    | Resource optimization recommendations                           |
| Health Events        | AWS Health event notifications to Slack                         |
| IAM Group Policy     | Group policy assignment with MFA enforcement                    |
| IAM Password Expired | Password expiry notifications to Slack                          |
| IAM User and Group   | IAM user and group creation                                     |
| OIDC GitHub          | GitHub Actions OIDC provider for credential-free CI/CD          |
| Resource Groups      | TAG-based resource grouping                                     |
| Trusted Advisor      | Best practice notifications (requires Business/Enterprise plan) |

### Monitoring: Metrics

For detailed descriptions, see [Features: Monitor](https://y-miyazaki.github.io/terraform-aws-base/reference/features-monitor/). Alarms notify via SNS → Lambda → Slack when thresholds are exceeded.

| Service                | Metrics Monitored                            | Reference                                                                                                                |
| ---------------------- | -------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| API Gateway            | 4xx/5xx errors, latency                      | [Docs](https://docs.aws.amazon.com/apigateway/latest/developerguide/api-gateway-metrics-and-dimensions.html)             |
| CloudFront             | Error rate, cache hit rate, origin latency   | [Docs](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/monitoring-using-cloudwatch.html)              |
| EC2                    | CPU, status checks, disk                     | [Docs](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/viewing_metrics_with_cloudwatch.html)                         |
| ECS Container Insights | CPU, memory, network, storage                | [Docs](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/ContainerInsights.html)                            |
| ElastiCache            | CPU, memory, connections                     | [Docs](https://docs.aws.amazon.com/AmazonElastiCache/latest/red-ug/CacheMetrics.html)                                    |
| ELB (ALB)              | 5xx errors, latency, unhealthy targets       | [Docs](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-cloudwatch-metrics.html)        |
| EventBridge Scheduler  | Invocations, failures, throttles             | [Docs](https://docs.aws.amazon.com/scheduler/latest/UserGuide/monitoring-overview.html)                                  |
| Lambda                 | Errors, duration, throttles                  | [Docs](https://docs.aws.amazon.com/lambda/latest/dg/monitoring-metrics.html)                                             |
| NAT Gateway            | Bandwidth, packets, errors                   | [Docs](https://docs.aws.amazon.com/vpc/latest/userguide/metrics-dimensions-nat-gateway.html)                             |
| RDS                    | CPU, connections, free storage               | [Docs](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/monitoring-cloudwatch.html)                                |
| Redshift               | CPU, disk, connections                       | [Docs](https://docs.aws.amazon.com/redshift/latest/mgmt/metrics-listing.html)                                            |
| SES                    | Bounce rate, complaint rate                  | [Docs](https://docs.aws.amazon.com/ses/latest/dg/event-publishing-retrieving-cloudwatch.html)                            |
| SNS                    | Delivery failures, message counts            | [Docs](https://docs.aws.amazon.com/sns/latest/dg/sns-monitoring-using-cloudwatch.html)                                   |
| SQS                    | Queue depth, oldest message age, DLQ metrics | [Docs](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-available-cloudwatch-metrics.html) |
| Synthetics Canary      | Success rate, status codes                   | [Docs](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch_Synthetics_Canaries.html)               |

### Monitoring: Logs

CloudWatch Logs metric filters detect patterns and notify via Lambda → Slack.

| Log Source  | Filter Target                 | Daily Report          |
| ----------- | ----------------------------- | --------------------- |
| Application | Custom filter patterns        | ✅ Error summary      |
| MySQL       | Slow query patterns           | —                     |
| PostgreSQL  | Error and slow query patterns | ✅ Slow query summary |
| WAF         | Blocked request patterns      | —                     |

### Monitoring: Events

EventBridge rules monitor service state changes and notify via Lambda → Slack.

| Event Source       | Events Monitored                                                      |
| ------------------ | --------------------------------------------------------------------- |
| Batch              | Not monitored; scheduled disable/enable by EventBridge Scheduler only |
| EC2                | Spot interruption, rebalance recommendation                           |
| ECS Scheduled Task | Not monitored; scheduled disable/enable by EventBridge Scheduler only |
| ECS Service        | Not monitored; scheduled stop/start by EventBridge Scheduler only     |
| RDS Cluster        | Not monitored; scheduled stop/start by EventBridge Scheduler only     |
| Redshift           | Not monitored; scheduled pause/resume by EventBridge Scheduler only   |

### Monitoring: Athena

Named queries for ad-hoc log analysis in S3.

| Data Source | Description                          |
| ----------- | ------------------------------------ |
| CloudFront  | Standard access log analysis via SQL |
| SES         | Event log analysis via SQL           |

### Monitoring: AWS DevOps Agent

AWS DevOps Agent investigates alarms (started from the alarm Lambda through a generic webhook). With the GitHub or Linear Model Context Protocol (MCP) server and the bundled skills, it records the root cause as a GitHub or Linear Issue and proposes a fix as a Draft pull request to `develop` (or the default branch when `develop` does not exist) from a `feature/*` branch. A human reviews and merges. See [Features: Monitor](https://y-miyazaki.github.io/terraform-aws-base/reference/features-monitor/#issue-and-draft-pr-from-alarms-github-linear) for the setup.

| Item                 | Location                                                         | Description                                            |
| -------------------- | ---------------------------------------------------------------- | ------------------------------------------------------ |
| Skills               | `terraform/monitor/devops_agent/skills/`                         | GitHub Issue + Draft PR, Linear Issue + Draft PR       |
| Custom agents        | `terraform/monitor/devops_agent/agents/`                         | Prompts for health check and Issue / Draft PR agents   |
| MCP server allowlist | `devops_agent.primary.agent_spaces.<name>.mcp_servers` in tfvars | Tools the agent can use; merge and delete are excluded |

## Directory Structure

| Directory/File        | Description                                                            |
| --------------------- | ---------------------------------------------------------------------- |
| .github/              | GitHub Actions workflows and related configurations                    |
| docs/                 | Architecture, design decisions, and module catalog documentation       |
| env/                  | Environment-specific configurations and devcontainer settings          |
| lambda/               | Lambda function outputs and related files                              |
| modules/              | Reusable Terraform modules for AWS services                            |
| nodejs/               | Node.js function outputs and related files                             |
| scripts/              | Automation scripts for validation, deployment, and resource management |
| terraform/            | Environment-specific Terraform configurations                          |
| terraform/base/       | Base infrastructure configurations for core AWS resources              |
| terraform/management/ | Management-level configurations (audit and root)                       |
| terraform/monitor/    | Monitoring, metrics, and DevOps Agent configurations                   |

## Documentation

Full documentation is available at **<https://y-miyazaki.github.io/terraform-aws-base/>**.

## Author Information

Author: Yoshiaki Miyazaki
Contact: https://github.com/y-miyazaki
