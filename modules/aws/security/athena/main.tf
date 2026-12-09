#--------------------------------------------------------------
# Module: aws/security/athena
# Purpose: Update Athena primary workgroup to enforce SSE_S3 result encryption via local-exec.
# Notes: Uses terraform_data with AWS CLI; future improvement: replace with native Terraform resource once available.
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

resource "terraform_data" "athena_primary_workgroup_encryptionoption" {
  count = var.is_enabled ? 1 : 0

  triggers_replace = {
    workgroup       = var.workgroup
    output_location = var.output_location
    region          = local.region
  }

  provisioner "local-exec" {
    # Values are passed through the provisioner environment (never interpolated into the shell string).
    command     = "aws athena update-work-group --region \"$ATHENA_REGION\" --work-group \"$ATHENA_WORKGROUP\" --configuration-updates \"$ATHENA_CONFIGURATION_UPDATES\""
    interpreter = ["/bin/bash", "-c"]
    environment = {
      ATHENA_CONFIGURATION_UPDATES = jsonencode({
        EnforceWorkGroupConfiguration   = true
        PublishCloudWatchMetricsEnabled = true
        ResultConfigurationUpdates = merge(
          {
            EncryptionConfiguration = {
              EncryptionOption = "SSE_S3"
            }
            RemoveEncryptionConfiguration = false
          },
          var.output_location != null ? { OutputLocation = var.output_location } : {}
        )
      })
      ATHENA_REGION    = local.region
      ATHENA_WORKGROUP = var.workgroup
    }
  }
}
