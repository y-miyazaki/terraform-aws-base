mock_provider "aws" {}

override_data {
  target = data.aws_vpcs.default[0]
  values = {
    ids = ["vpc-00000000"]
  }
}

override_data {
  target = data.aws_availability_zones.this
  values = {
    names = ["ap-northeast-1a", "ap-northeast-1c", "ap-northeast-1d"]
  }
}

variables {
  is_enabled_flow_logs = false
  region               = "ap-northeast-1"
}

run "subnets_keyed_by_availability_zone" {
  command = plan

  assert {
    condition     = toset(keys(aws_default_subnet.this)) == toset(["ap-northeast-1a", "ap-northeast-1c", "ap-northeast-1d"])
    error_message = "aws_default_subnet must be keyed by availability zone name"
  }

  assert {
    condition     = alltrue([for az, s in aws_default_subnet.this : s.availability_zone == az && s.map_public_ip_on_launch == false])
    error_message = "Each subnet must target its key AZ and keep map_public_ip_on_launch disabled"
  }
}

run "disabled_creates_nothing" {
  command = plan

  variables {
    is_enabled = false
  }

  assert {
    condition     = length(aws_default_subnet.this) == 0
    error_message = "No subnets must be managed when is_enabled is false"
  }
}

run "flow_logs_role_can_use_log_group_kms_key" {
  command = plan

  variables {
    aws_cloudwatch_log_group = {
      kms_key_id        = "arn:aws:kms:ap-northeast-1:123456789012:key/00000000-0000-0000-0000-000000000000"
      name              = "vpc-flow-logs"
      retention_in_days = 30
    }
    is_enabled_flow_logs = true
  }

  assert {
    condition = anytrue([
      for s in data.aws_iam_policy_document.this[0].statement :
      toset(s.actions) == toset(["kms:Decrypt", "kms:GenerateDataKey"]) && toset(s.resources) == toset(["arn:aws:kms:ap-northeast-1:123456789012:key/00000000-0000-0000-0000-000000000000"])
    ])
    error_message = "The flow logs role must be allowed kms:Decrypt and kms:GenerateDataKey on the log group key only"
  }
}

run "flow_logs_role_has_no_kms_statement_without_key" {
  command = plan

  variables {
    is_enabled_flow_logs = true
  }

  assert {
    condition     = length(data.aws_iam_policy_document.this[0].statement) == 2 && alltrue([for s in data.aws_iam_policy_document.this[0].statement : !contains(s.actions, "kms:GenerateDataKey")])
    error_message = "No KMS statement must be added when the log group has no customer managed key"
  }
}
