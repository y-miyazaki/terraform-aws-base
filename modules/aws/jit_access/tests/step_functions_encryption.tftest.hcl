mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  mock_data "aws_ssoadmin_instances" {
    defaults = {
      arns               = ["arn:aws:sso:::instance/ssoins-0000000000000000"]
      identity_store_ids = ["d-0000000000"]
    }
  }
}

variables {
  lambda_zip_base_path = "./tests"
  name_prefix          = "test-"
  profiles             = {}
  region               = "ap-northeast-1"
  slack = {
    approver_channel_id = "C0000000000"
    secret_arn          = "arn:aws:secretsmanager:ap-northeast-1:123456789012:secret:dummy-AbCdEf" # pragma: allowlist secret (dummy ARN)
    user_mappings       = {}
  }
}

run "api_gateway_uses_tls13_and_tls12_security_policy" {
  command = plan

  assert {
    condition     = aws_api_gateway_rest_api.slack.security_policy == "SecurityPolicy_TLS13_1_2_PFS_PQ_2025_09"
    error_message = "Slack webhook REST API must use the TLS 1.3 + TLS 1.2 security policy"
  }

  assert {
    condition     = aws_api_gateway_rest_api.slack.endpoint_access_mode == "BASIC"
    error_message = "Enhanced security policies require endpoint_access_mode (BASIC)"
  }
}

run "execution_role_has_no_kms_statement_without_key" {
  command = plan

  assert {
    condition     = length([for s in data.aws_iam_policy_document.sfn.statement : s if s.sid != null && startswith(s.sid, "StateMachine")]) == 0
    error_message = "No KMS statement expected when kms_key_arn is null"
  }
}

run "execution_role_is_scoped_to_state_machine_when_key_is_set" {
  command = plan

  variables {
    kms_key_arn = "arn:aws:kms:ap-northeast-1:111111111111:key/00000000-0000-0000-0000-000000000000"
  }

  assert {
    condition = length([
      for s in data.aws_iam_policy_document.sfn.statement : s
      if s.sid == "StateMachineEncryption"
      && contains(s.actions, "kms:Decrypt")
      && contains(s.actions, "kms:GenerateDataKey")
      && length([for c in s.condition : c if c.variable == "kms:EncryptionContext:aws:states:stateMachineArn" && contains(c.values, "arn:aws:states:ap-northeast-1:111111111111:stateMachine:test-jit-access-sfn")]) == 1
    ]) == 1
    error_message = "Execution role must be allowed to use the key only for the JIT access state machine"
  }

  assert {
    condition = length([
      for s in data.aws_iam_policy_document.sfn.statement : s
      if s.sid == "StateMachineLogsEncryption" && s.actions == toset(["kms:GenerateDataKey"])
    ]) == 1
    error_message = "Execution role must be allowed to generate data keys for CloudWatch Logs delivery"
  }
}

run "dlq_uses_sqs_managed_sse_without_key" {
  command = plan

  assert {
    condition     = aws_sqs_queue.dlq.sqs_managed_sse_enabled == true
    error_message = "DLQ must use SQS-managed SSE when no customer managed key is given"
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.dlq_messages.alarm_actions) == 0 && length(aws_cloudwatch_metric_alarm.dlq_messages.ok_actions) == 0
    error_message = "DLQ alarm has no actions by default"
  }
}

run "dlq_alarm_actions_are_passed_through" {
  command = plan

  variables {
    dlq_alarm_actions = ["arn:aws:sns:ap-northeast-1:111111111111:alerts"]
    dlq_ok_actions    = ["arn:aws:sns:ap-northeast-1:111111111111:alerts"]
  }

  assert {
    condition     = contains(aws_cloudwatch_metric_alarm.dlq_messages.alarm_actions, "arn:aws:sns:ap-northeast-1:111111111111:alerts") && contains(aws_cloudwatch_metric_alarm.dlq_messages.ok_actions, "arn:aws:sns:ap-northeast-1:111111111111:alerts")
    error_message = "DLQ alarm must notify the given alarm and ok actions"
  }
}

run "lambda_logs_scoped_to_function_log_group" {
  command = plan

  assert {
    condition = length([
      for s in data.aws_iam_policy_document.lambda.statement : s
      if s.sid == "CloudWatchLogs" && !contains(s.resources, "arn:aws:logs:*:*:*")
    ]) == 1
    error_message = "Lambda role must not use a wildcard log resource"
  }
}

run "workflow_endpoint_is_disabled_by_default" {
  command = plan

  assert {
    condition     = length(aws_api_gateway_resource.workflow) == 0
    error_message = "/workflow resources must not be created unless slack.workflow_enabled is true."
  }
}

run "workflow_endpoint_is_created_when_enabled" {
  command = plan

  variables {
    slack = {
      approver_channel_id = "C0000000000"
      secret_arn          = "arn:aws:secretsmanager:ap-northeast-1:123456789012:secret:dummy-AbCdEf" # pragma: allowlist secret (dummy ARN)
      workflow_enabled    = true
    }
  }

  assert {
    condition     = length(aws_api_gateway_resource.workflow) == 1 && length(aws_api_gateway_method.workflow_request) == 1
    error_message = "/workflow/request must be created when slack.workflow_enabled is true."
  }
}
