#--------------------------------------------------------------
# Terraform Provider Configuration
# All resources MUST explicitly set region; this provider is a safety fallback only.
#--------------------------------------------------------------

terraform {
  # Terraform CLI constraint: EOL not published for open-source releases; check before upgrading: https://github.com/hashicorp/terraform/releases
  required_version = ">= 1.12"
  required_providers {
    aws = {
      # hashicorp/aws provider constraint: EOL not published; check before upgrading: https://registry.terraform.io/providers/hashicorp/aws/latest
      source  = "hashicorp/aws"
      version = ">= 6.0.0, < 7.0.0"
    }
    sops = {
      # carlpett/sops provider constraint: EOL not published; check before upgrading: https://registry.terraform.io/providers/carlpett/sops/latest
      source  = "carlpett/sops"
      version = ">= 1.3.0, < 2.0.0"
    }
  }
  backend "s3" {
    # Configuration provided via backend config file or CLI flags
  }
}

# Default provider — fallback to primary region.
# All resources should explicitly set region via local.region_global or var.region.targets.
provider "aws" {
  region = var.region.primary
  default_tags {
    tags = var.tags
  }
}
