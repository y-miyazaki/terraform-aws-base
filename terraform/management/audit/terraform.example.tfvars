#--------------------------------------------------------------
# Basically, it is already set so that the setting is completed only by changing tfvars.
# All parameters that need to be changed for each environment are described in CUSTOMIZE comments.
#
# ENVIRONMENT-SPECIFIC CONFIGURATION GUIDE:
# - Audit Environment: Security monitoring including Security Hub, GuardDuty, CloudTrail
#
# IMPORTANT: Always review and adjust these settings based on your organization's
# security requirements, compliance needs, and cost constraints.
#--------------------------------------------------------------

#--------------------------------------------------------------
# Default Tags for Resources
# A tag that is set globally for the resources used.
# These tags are automatically applied to all resources created by this Terraform configuration.
# Common tags help with cost allocation, resource organization, and compliance tracking.
#--------------------------------------------------------------
# CUSTOMIZE: need to change tags.
tags = {
  # CUSTOMIZE: need to change env.
  # Environment name for resource identification and cost allocation
  # Examples: "dev", "stg", "prd", "audit", "root"
  env = "example"
  # CUSTOMIZE: need to change service.
  # Service/project name for resource grouping and identification
  # This should match your project name, job name, or product name
  service = "base"
  # Map Program (optional)
  # Uncomment and set if you have a Migration Acceleration Program (MAP) assessment ID
  # This helps track resources for AWS migration programs
  # map-migrated = "xxxxxxxxxxxxx"
}

#--------------------------------------------------------------
# Name prefix
# It is used as a prefix attached to various resource names.
# This prefix helps identify resources belonging to this project and environment.
# Example: If name_prefix="myproject-", resources will be named "myproject-vpc", "myproject-lambda", etc.
#--------------------------------------------------------------
name_prefix = "base-"

#--------------------------------------------------------------
# Default Region for Resources
# Region Configuration
# - account_allowlist: Optional per-region account ID allowlist (omit a region to allow all accounts)
# - primary: Development and operations base region (fallback for provider)
# - targets: All regions where organization security services are deployed
#--------------------------------------------------------------
region = {
  # CUSTOMIZE: Allowlist of account IDs per region (key = region listed in targets).
  # Regions without a key apply to all accounts. Use for regions that some OU SCPs deny.
  # Example: "ap-northeast-3" = ["123456789012"]
  account_allowlist = {}
  # CUSTOMIZE: Development and operations base region (fallback for provider)
  primary = "ap-northeast-1"
  # CUSTOMIZE: All regions where organization security services are deployed
  targets = ["ap-northeast-1", "us-east-1"]
}

#--------------------------------------------------------------
# CloudWatch Log Group Configuration
# Common CloudWatch Log Group settings for all services.
# This configuration is applied globally but can be overridden per service.
#
# Priority order (higher priority overrides lower):
# 1. cloudwatch_log_group.override.<service_name>.retention_in_days (highest priority)
# 2. cloudwatch_log_group.retention_in_days (lowest priority - common default)
#
# retention_in_days: How long logs are kept before automatic deletion
# Common values: 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653
# COST CONSIDERATION: Longer retention = higher CloudWatch Logs storage costs
#
# Use cloudwatch_log_group.override for centralized management.
#--------------------------------------------------------------
# CUSTOMIZE: need to change cloudwatch_log_group settings.
cloudwatch_log_group = {
  # Default retention period for all services (in days)
  retention_in_days = 14

  # Optional: Override settings for specific services
  # Uncomment and configure as needed
  override = {
    # security_cloudtrail = {
    #   retention_in_days = 90
    # }
    # security_securityhub = {
    #   retention_in_days = 90
    # }
  }
}

#--------------------------------------------------------------
# KMS
# AWS Key Management Service (KMS) keys for encrypting sensitive data.
# These keys are used to encrypt many services.
# Enable key rotation for enhanced security (rotates keys annually).
#--------------------------------------------------------------
kms = {
  audit = {
    description             = "This key used for audit default."
    deletion_window_in_days = 7
    is_enabled              = true
  }
}

#--------------------------------------------------------------
# OpenID Connect for AWS and GitHub Actions
# Terraform module to configure GitHub Actions as an IAM OIDC identity provider in AWS.
# Allows GitHub Actions workflows to authenticate with AWS without storing long-lived credentials.
# The IAM role ARN to set in GitHub Actions is exposed as the output oidc_github_iam_role_arn.
# ex) oidc_github_iam_role_arn = "arn:aws:iam::{aws_account_id}:role/{iam_role_name}"
#
# SECURITY NOTE: dangerously_attach_admin_policy attaches AdministratorAccess.
# This OIDC role is used for Terraform deployment (apply). Restricting its permissions requires adding
# permissions for every newly managed resource type, which is not sustainable to maintain,
# so full access is accepted intentionally. Mitigate by restricting the trust policy subject and by
# protecting the target repository (branch protection, required reviews, environment approvals).
#--------------------------------------------------------------
oidc_github = {
  # CUSTOMIZE: need to set is_enabled for settings of IAM OIDC for GitHub Actions.
  is_enabled = true
  # CUSTOMIZE: Flag to enable/disable the attachment of the AdministratorAccess policy.
  dangerously_attach_admin_policy = true
  # CUSTOMIZE: Flag to enable/disable the attachment of the ReadOnly policy.
  iam_role_policy_names = []
  # CUSTOMIZE: Flag to enable/disable the creation of the GitHub OIDC provider.
  create_oidc_provider = true
  # CUSTOMIZE: Set the org/repo of the GitHub repository to github_subjects.
  github_subjects = [
    # "your-repository/repository-name",
  ]
  iam_role_name = "oidc-github-role"
  iam_role_path = "/"
}

#--------------------------------------------------------------
# Security Notification
# Security-related configurations including Security Hub and GuardDuty.
#
# AWS SECURITY HUB:
# - Provides centralized security findings from AWS services and partner products
# - Continuously monitors your environment for security best practices
# - Generates security scores and compliance reports
#
# AWS GUARDDUTY:
# - Intelligent threat detection for AWS accounts and workloads
# - Monitors for malicious activity and unauthorized behavior
# - Analyzes CloudTrail events, VPC Flow Logs, and DNS logs
#
# IMPORTANT: Before using AWS Chatbot for Slack notifications:
# 1. Create a Slack app in your workspace
# 2. Obtain OAuth access token (starts with xoxb-)
# 3. Get your Slack channel ID (format: C0XXXXXXXXX)
# 4. Configure AWS Chatbot with your Slack workspace
# For detailed setup instructions: https://docs.aws.amazon.com/chatbot/latest/adminguide/slack-setup.html
#
# COST CONSIDERATIONS:
# - Security Hub: $0.0010 per security check per region per month
# - GuardDuty: ~$1.00 per GB of logs analyzed (VPC Flow Logs, DNS logs, CloudTrail events)
#
# NOTICE: The notifications below do not depend on Control Tower; only their is_enabled flags control them.
#--------------------------------------------------------------
security_notification = {
  # CUSTOMIZE: need to set slack_channel_id for settings of AWS SecurityHub Notification(Slack).
  slack_channel_id = "C0XXXXXXXXX"
  # CUSTOMIZE: need to set slack_team_id for settings of AWS SecurityHub Notification(Slack).
  slack_team_id = "xxxxxxxxxxx"
  #--------------------------------------------------------------
  # IAM Access Analyzer
  # Forwards external access findings (e.g., an S3 bucket or IAM role shared outside the organization) to Slack.
  # Only ACTIVE external access findings are notified; internal access and unused access findings are not.
  # Findings of the organization analyzers are notified in every region in region.targets.
  # This notification is independent of securityhub, which forwards only CRITICAL/HIGH findings whose compliance status is not PASSED.
  # Findings are evaluated by IAM Access Analyzer and reach EventBridge within about an hour.
  #--------------------------------------------------------------
  access_analyzer = {
    # CUSTOMIZE: need to set is_enabled for settings of IAM Access Analyzer Notification(Slack).
    is_enabled = true
  }
  #--------------------------------------------------------------
  # GuardDuty
  # Amazon GuardDuty is a threat detection service that continuously monitors your AWS accounts and workloads for malicious activity and
  # delivers detailed security findings for visibility and remediation.
  # Notice: This option does not depend on Control Tower; the rule and topic are created whenever is_enabled is true.
  # The rule and topic are created in every region in region.targets (the topics outside region.primary are not encrypted).
  # COST CONSIDERATION: ~$1.00 per GB of logs analyzed
  #--------------------------------------------------------------
  guardduty = {
    # CUSTOMIZE: need to set is_enabled for settings of AWS GuardDuty.
    is_enabled = true
  }
  #--------------------------------------------------------------
  # Security:SecurityHub
  # NOTE: Before using Chatbot functionality for Slack notifications, you must create a Slack client.
  # This involves setting up a Slack app and obtaining the necessary OAuth tokens and permissions.
  # For detailed setup instructions, refer to AWS Chatbot documentation:
  # https://docs.aws.amazon.com/chatbot/latest/adminguide/slack-setup.html
  #--------------------------------------------------------------
  securityhub = {
    # CUSTOMIZE: need to set is_enabled for settings of AWS SecurityHub.
    is_enabled = true
  }
}

#--------------------------------------------------------------
# Access Analyzer Organization
# AWS IAM Access Analyzer central configuration for organization-wide access analysis.
# Enables organization-wide settings for identifying resources shared with external entities.
#--------------------------------------------------------------
access_analyzer_organization = {
  # CUSTOMIZE: need to set is_enabled for settings of AWS Access Analyzer Organization.
  is_enabled    = true
  analyzer_name = "aws-access-analyzer"
  # Findings matching a rule are archived automatically. Filters in a rule are ANDed; the key is an IAM Access Analyzer filter key.
  # IAM Identity Center permission sets create AWSReservedSSO_* roles that trust the Identity Center SAML provider.
  # Access Analyzer reports them as external access on every assignment, so they are archived here.
  # GitHub OIDC roles are deliberately not archived; review them one by one.
  archive_rules = {
    identity_center_sso_role = {
      filters = {
        "principal.Federated" = { contains = ["saml-provider/AWSSSO_"] }
        "resource"            = { contains = [":role/aws-reserved/sso.amazonaws.com/"] }
        "resourceType"        = { eq = ["AWS::IAM::Role"] }
      }
    }
  }
}

#--------------------------------------------------------------
# GuardDuty Organization
# AWS GuardDuty central configuration for organization-wide threat detection.
# Enables organization-wide settings for automated threat detection and response.
#--------------------------------------------------------------
guardduty_organization = {
  # CUSTOMIZE: need to set is_enabled for settings of AWS GuardDuty Organization.
  is_enabled = true
  # Set to true to create a new GuardDuty detector if no detector exists in this region.
  create_detector = false
  # CUSTOMIZE: need to set auto_enable_organization_members for settings of AWS GuardDuty Organization.
  auto_enable_organization_members = "ALL"
  features = {
    # https://docs.aws.amazon.com/guardduty/latest/APIReference/API_DetectorFeatureConfiguration.html
    # AI_PROTECTION detects threats to Amazon Bedrock and SageMaker AI workloads (anomalous invocations, cost harvesting, prompt injection).
    # https://docs.aws.amazon.com/guardduty/latest/ug/ai-protection.html
    AI_PROTECTION = {
      auto_enable = "ALL"
    }
    EBS_MALWARE_PROTECTION = {
      auto_enable = "ALL"
    }
    EKS_AUDIT_LOGS = {
      auto_enable = "ALL"
    }
    LAMBDA_NETWORK_LOGS = {
      auto_enable = "ALL"
    }
    RDS_LOGIN_EVENTS = {
      auto_enable = "ALL"
    }
    RUNTIME_MONITORING = {
      auto_enable = "ALL"
      additional_configurations = [
        {
          name        = "ECS_FARGATE_AGENT_MANAGEMENT"
          auto_enable = "ALL"
        },
        {
          name        = "EC2_AGENT_MANAGEMENT"
          auto_enable = "ALL"
        },
        {
          name        = "EKS_ADDON_MANAGEMENT"
          auto_enable = "ALL"
        }
      ]
    }
    S3_DATA_EVENTS = {
      auto_enable = "ALL"
    }
  }
}

#--------------------------------------------------------------
# Inspector2 Organization
# AWS Inspector2 configurations for vulnerability management and security assessment.
# Enables organization-wide settings for automated security assessments.
#--------------------------------------------------------------
inspector2_organization = {
  # CUSTOMIZE: need to set is_enabled for settings of AWS Inspector2.
  is_enabled = true

  enabler = {
    default = {
      account_ids = [
        "123456789012",
        "123456789012"
      ]
      resource_types = [
        "EC2",
        "ECR",
        "LAMBDA",
        "LAMBDA_CODE",
        "CODE_REPOSITORY"
      ]
    }
    other = {
      account_ids = [
        "123456789012",
      ]
      resource_types = [
        "EC2",
        "ECR"
      ]
    }
  }
  # CUSTOMIZE: Resource types to skip per region (key = region listed in region.targets).
  # Use for scan types Inspector does not support in that region (e.g. LAMBDA_CODE, CODE_REPOSITORY).
  region_excluded_resource_types = {
    "ap-northeast-3" = ["CODE_REPOSITORY", "LAMBDA_CODE"]
  }
  # CUSTOMIZE: need to set is_enabled_configuration for settings of AWS Inspector2.
  is_enabled_configuration = true
  configuration = {
    auto_enable_ec2             = false
    auto_enable_ecr             = false
    auto_enable_lambda          = false
    auto_enable_lambda_code     = false
    auto_enable_code_repository = false
  }
}

#--------------------------------------------------------------
# Macie Organization
# Amazon Macie central configuration for organization-wide sensitive data discovery.
#--------------------------------------------------------------
macie_organization = {
  # CUSTOMIZE: need to set is_enabled for settings of AWS Macie Organization.
  is_enabled = true
  # CUSTOMIZE: need to set auto_enable for settings of AWS Macie Organization.
  auto_enable = true
  # CUSTOMIZE: need to set status for settings of AWS Macie account.
  status = "ENABLED"
  # CUSTOMIZE: need to set finding_publishing_frequency for settings of AWS Macie account.
  finding_publishing_frequency = "FIFTEEN_MINUTES"
  classification_jobs          = []
  findings_filters             = []
}

#--------------------------------------------------------------
# SecurityHub Organization
# AWS Security Hub central configuration for organization-wide settings.
#--------------------------------------------------------------
securityhub_organization = {
  # CUSTOMIZE: need to set is_enabled for settings of AWS SecurityHub Organization.
  is_enabled = true
  # CUSTOMIZE: need to set is_enabled_finding_aggregator for settings of Security Hub finding aggregator.
  is_enabled_finding_aggregator = true
  configuration_policy = {
    service_enabled = true
    name            = "securityhub-configuration-policy"
    # CUSTOMIZE: need to set enabled_standard_arns for settings of AWS SecurityHub Organization.
    # https://docs.aws.amazon.com/securityhub/latest/userguide/cis-aws-foundations-benchmark.html
    enabled_standard_arns = [
      "arn:aws:securityhub:{any region}::standards/aws-foundational-security-best-practices/v/1.0.0",
      "arn:aws:securityhub:{any region}::standards/cis-aws-foundations-benchmark/v/5.0.0"
    ]
    # CUSTOMIZE: need to set disabled_control_identifiers for settings of AWS SecurityHub Organization.
    # https://docs.aws.amazon.com/securityhub/latest/userguide/securityhub-controls-reference.html
    security_controls_configuration = {
      disabled_control_identifiers = [
        # "RDS.13", # for Automatic updates cause operational problems.
        # "IAM.28", # for IAM Access Analyzer external access analyzer should be enabled
      ]
    }
  }
  configuration_policy_name = "securityhub-configuration-policy"
  target_id                 = "r-xxxxxx"
}
