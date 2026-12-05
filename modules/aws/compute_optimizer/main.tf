#--------------------------------------------------------------
# Module: aws/compute_optimizer
# Purpose: Enable or disable AWS Compute Optimizer enrollment using local-exec provisioners.
# Notes: Uses local-exec to call AWS CLI; future improvement could replace imperative actions with native resources if exposed.
#--------------------------------------------------------------
data "aws_region" "current" {}

locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

resource "terraform_data" "this" {
  count = var.is_enabled ? 1 : 0

  provisioner "local-exec" {
    # https://docs.aws.amazon.com/compute-optimizer/latest/ug/getting-started.html
    command     = "aws compute-optimizer update-enrollment-status --status Active --region \"$COMPUTE_OPTIMIZER_REGION\""
    interpreter = ["/bin/bash", "-c"]
    environment = {
      COMPUTE_OPTIMIZER_REGION = local.region
    }
  }
  # The destroy provisioner cannot reference variables or locals, and adding `triggers_replace` to carry the region
  # would force replacement (Inactive -> Active) of existing state, so it relies on the AWS CLI default region.
  provisioner "local-exec" {
    when = destroy
    # https://docs.aws.amazon.com/compute-optimizer/latest/ug/getting-started.html
    command = "aws compute-optimizer update-enrollment-status --status Inactive"
  }
}
