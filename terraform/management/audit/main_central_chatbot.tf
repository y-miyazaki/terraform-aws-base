#--------------------------------------------------------------
# For Chatbot
#--------------------------------------------------------------
module "aws_chatbot_create" {
  source = "../../../modules/aws/chatbot/create"

  region = var.region.primary

  # Current effective guardrail (the service default when unset); passed explicitly to keep behavior unchanged.
  guardrail_policy_arns = ["arn:aws:iam::aws:policy/AdministratorAccess"]
  logging_level         = "ERROR"
  name                  = "${var.name_prefix}security"
  slack_channel_id      = var.security_notification.slack_channel_id
  slack_team_id         = var.security_notification.slack_team_id
  sns_topic_arns = concat(
    var.security_notification.securityhub.is_enabled ? [module.aws_chatbot_security_securityhub.sns_topic_arn] : [],
    var.security_notification.guardduty.is_enabled ? concat([module.aws_chatbot_security_guardduty.sns_topic_arn], [for m in module.aws_chatbot_security_guardduty_secondary : m.sns_topic_arn]) : [],
    local.is_access_analyzer_notification_enabled ? [for m in module.aws_chatbot_security_access_analyzer : m.sns_topic_arn] : []
  )

  tags = var.tags
}
