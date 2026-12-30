# Module Catalog

This document catalogs all reusable Terraform modules under `modules/aws/`, including their purpose, location, and usage context within the repository.

## Security Modules

| Module                   | Path                              | Used by                | Purpose                                                |
| ------------------------ | --------------------------------- | ---------------------- | ------------------------------------------------------ |
| access_analyzer          | security/access_analyzer          | base, management/audit | IAM Access Analyzer (ORGANIZATION/ACCOUNT type)        |
| guardduty                | security/guardduty                | base                   | GuardDuty detector per-account                         |
| guardduty_organization   | security/guardduty_organization   | management/audit       | GuardDuty organization configuration                   |
| macie                    | security/macie                    | base                   | Macie account-level enablement                         |
| macie_organization       | security/macie_organization       | management/audit       | Macie organization configuration                       |
| securityhub              | security/securityhub              | base                   | Security Hub per-account                               |
| securityhub_organization | security/securityhub_organization | management/audit       | Security Hub organization config + policy              |
| inspector2_organization  | security/inspector2_organization  | management/audit       | Inspector2 organization enablement                     |
| inspector2               | security/inspector2               | base                   | Inspector2 per-account enablement                      |
| config/create            | security/config/create            | base                   | AWS Config recorder and delivery                       |
| config/rule              | security/config/rule              | base                   | AWS Config rules (for example S3)                      |
| config/ssm_automation    | security/config/ssm_automation    | —                      | IAM role for AWS Config remediation via SSM Automation |
| cloudtrail/cloudtrail    | security/cloudtrail/cloudtrail    | base                   | Account CloudTrail (without Control Tower)             |
| cloudtrail/controltower  | security/cloudtrail/controltower  | management/root        | Alarms on the Control Tower organization trail         |
| iam                      | security/iam                      | base                   | IAM password policy, AWS Support role                  |
| default_vpc              | security/default_vpc              | base                   | Default VPC hardening                                  |
| ebs                      | security/ebs                      | base                   | EBS default encryption, snapshot public access block   |
| ec2_metadata             | security/ec2_metadata             | base                   | IMDSv2 enforcement (account-level default)             |
| ecr                      | security/ecr                      | base                   | ECR basic scan type (AWS native)                       |
| ssm_automation           | security/ssm_automation           | base                   | SSM Automation log destination, public sharing block   |
| athena                   | security/athena                   | base                   | Athena workgroup for security queries                  |

## Monitoring Modules

### Metric Modules (modules/aws/metric/)

Each metric module creates CloudWatch alarms + SNS notification for a specific AWS service.

| Module                 | Monitored Service                                       |
| ---------------------- | ------------------------------------------------------- |
| ec2                    | EC2 instances (CPU, status checks, disk)                |
| rds_cluster            | RDS Aurora clusters                                     |
| elb                    | ALB (5xx, latency, unhealthy targets)                   |
| lambda                 | Lambda (errors, duration, throttles)                    |
| nat_gateway            | NAT Gateway (bandwidth, packets, errors)                |
| elasticache            | ElastiCache (CPU, memory, connections)                  |
| cloudfront             | CloudFront (error rate, cache hit rate, origin latency) |
| api_gateway            | API Gateway (4xx, 5xx, latency)                         |
| ses                    | SES (bounce, complaint rates)                           |
| synthetics_canary      | Synthetics Canary (success rate)                        |
| sqs                    | SQS (queue depth, age of oldest message)                |
| sns                    | SNS (delivery failures)                                 |
| redshift               | Redshift (CPU, disk, connections)                       |
| ecs_container_insights | ECS Container Insights (CPU, memory, network, storage)  |
| eventbridge_scheduler  | EventBridge Scheduler (invocations, failures)           |

### EventBridge Modules (modules/aws/eventbridge/)

| Module             | Purpose                                      |
| ------------------ | -------------------------------------------- |
| ec2                | Scheduled EC2 instance stop/start            |
| ecs_scheduled_task | Scheduled ECS scheduled task disable/enable  |
| ecs_service        | Scheduled ECS service stop/start             |
| batch              | Scheduled AWS Batch job queue disable/enable |
| redshift           | Scheduled Redshift cluster pause/resume      |
| rds_cluster        | Scheduled RDS cluster stop/start             |

### CloudWatch Modules (modules/aws/cloudwatch/)

| Module       | Purpose                                                                                |
| ------------ | -------------------------------------------------------------------------------------- |
| alarm/log    | Log metric filter alarms                                                               |
| alarm/metric | CloudWatch metric alarms                                                               |
| event        | CloudWatch event rules                                                                 |
| events       | Event rules for EC2, GuardDuty, Health, IAM password expiry, schedule, Trusted Advisor |
| subscription | Log subscription filters                                                               |
| delivery     | CloudWatch log delivery to S3                                                          |

## Infrastructure Modules

| Module                           | Path                                                     | Purpose                                                                                                                                                                             |
| -------------------------------- | -------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| vpc/subnet                       | vpc/subnet                                               | Subnet creation                                                                                                                                                                     |
| vpc/endpoint/dynamodb            | vpc/endpoint/dynamodb                                    | VPC endpoint (DynamoDB)                                                                                                                                                             |
| iam/user_group                   | iam/user_group                                           | IAM user and group management                                                                                                                                                       |
| iam/group/policy_attachment      | iam/group/policy_attachment                              | IAM group policy attachment                                                                                                                                                         |
| iam/role/*                       | iam/role/*                                               | IAM roles (aws_support_app, chatbot, cloudtrail, cloudwatch, config, ec2, eks_alb_ingress_controller, eventbridge, flow_log, kinesis_firehose, lambda, monitoring_rds, s3)          |
| iam/policy/create                | iam/policy/create                                        | IAM policy creation                                                                                                                                                                 |
| iam/switch_role/*                | iam/switch_role/*                                        | Cross-account switch role (from, to)                                                                                                                                                |
| budgets/create                   | budgets/create                                           | AWS Budgets cost or usage budget with notifications                                                                                                                                 |
| lambda/vpc                       | lambda/vpc                                               | Lambda in VPC with ENI management                                                                                                                                                   |
| chatbot/create                   | chatbot/create                                           | AWS Chatbot Slack integration                                                                                                                                                       |
| chatbot/security/*               | chatbot/security/{access_analyzer,guardduty,securityhub} | Security event to Chatbot routing                                                                                                                                                   |
| organizations/delegated_services | organizations/delegated_services                         | Check delegated admin status                                                                                                                                                        |
| sns/subscription                 | sns/subscription                                         | SNS subscription management                                                                                                                                                         |
| s3/bucket_policy/*               | s3/bucket_policy/*                                       | S3 bucket policies (access_log, cloudtrail, config, lb, redshift, security, vpce)                                                                                                   |
| kinesis/firehose/s3              | kinesis/firehose/s3                                      | Kinesis Firehose delivery stream to S3                                                                                                                                              |
| synthetics_canary                | synthetics_canary                                        | CloudWatch Synthetics canary                                                                                                                                                        |
| compute_optimizer                | compute_optimizer                                        | Compute Optimizer enrollment                                                                                                                                                        |
| resource_groups                  | resource_groups                                          | Resource group by tags                                                                                                                                                              |
| athena                           | athena                                                   | Athena named queries (CloudFront, SES logs)                                                                                                                                         |
| api_gateway_account              | api_gateway_account                                      | API Gateway account-level settings (CloudWatch Logs role)                                                                                                                           |
| waf                              | waf                                                      | AWS WAF web ACL                                                                                                                                                                     |
| jit_access                       | jit_access                                               | Just-In-Time privileged access via Slack approval                                                                                                                                   |
| api_gateway/create               | api_gateway/create                                       | API Gateway creation                                                                                                                                                                |
| api_gateway/report_csp           | api_gateway/report_csp                                   | CSP violation report endpoint                                                                                                                                                       |
| devops_agent                     | devops_agent                                             | AWS DevOps Agent Space, secondary account associations, GitHub / MCP server associations (tool allowlist), assets, triggers, and generic webhook (secret stored in Secrets Manager) |
| devops_agent_secondary           | devops_agent_secondary                                   | Read-only cross-account IAM role in a secondary account, trusted by the AWS DevOps Agent Space in the primary account                                                               |

## Internal Modules (modules/aws/_internal/)

Shared helpers not intended for direct use:

| Module                         | Purpose                                  |
| ------------------------------ | ---------------------------------------- |
| metric_helper                  | Common metric alarm creation logic       |
| eventbridge_scheduler_helper   | EventBridge Scheduler common patterns    |
| auto_discovery_filter          | Auto-discovery filter for metric targets |
| cloudtrail_filter_pattern      | CloudTrail metric filter patterns        |
| security_service_disable_alarm | Alarm for disabled security services     |
