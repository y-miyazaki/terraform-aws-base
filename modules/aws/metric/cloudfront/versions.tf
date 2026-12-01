#--------------------------------------------------------------
# Terraform Provider
#--------------------------------------------------------------
terraform {
  # Terraform CLI constraint: EOL not published for open-source releases; check before upgrading: https://github.com/hashicorp/terraform/releases
  required_version = ">= 1.5.7"
  required_providers {
    aws = {
      # hashicorp/aws provider constraint: EOL not published; check before upgrading: https://registry.terraform.io/providers/hashicorp/aws/latest
      source  = "hashicorp/aws"
      version = ">= 6.0.0, < 7.0.0"
    }
    external = {
      # hashicorp/external provider constraint: EOL not published; check before upgrading: https://registry.terraform.io/providers/hashicorp/external/latest
      source  = "hashicorp/external"
      version = ">= 2.4.0, < 2.5.0"
    }
    null = {
      # hashicorp/null provider constraint: EOL not published; check before upgrading: https://registry.terraform.io/providers/hashicorp/null/latest
      source  = "hashicorp/null"
      version = ">= 3.3.0, < 3.4.0"
    }
  }
}
