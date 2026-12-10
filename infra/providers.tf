# Terraform and provider versions, plus where the state is stored.

terraform {
  # 1.11+ is needed for "write-only" arguments (used to keep the Jira token
  # and the Cognito client secret out of the Terraform state).
  required_version = ">= 1.11"

  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 6.75" }
    archive = { source = "hashicorp/archive", version = "~> 2.7" }
    local   = { source = "hashicorp/local", version = "~> 2.5" }
  }

  # State lives in the S3 bucket made by infra/bootstrap.
  # The bucket name, key and region come from backend.hcl:
  #   terraform init -backend-config=backend.hcl
  backend "s3" {}
}

provider "aws" {
  region = var.aws_region

  # Every resource gets these tags automatically.
  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
