# =============================================================================
# GitHub Actions -> AWS login with OIDC (no AWS keys stored in GitHub).
#
# Apply ONCE from your laptop with an admin AWS login (PowerShell):
#
#   cd infra/github_oidc
#   $acct = aws sts get-caller-identity --query Account --output text
#   terraform init -backend-config="bucket=it-helpdesk-tfstate-$acct"
#   terraform apply -var github_repo="YOUR-USER/YOUR-REPO"
#
# Then put the output role_arn in the GitHub variable AWS_ROLE_ARN and delete
# the old AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY secrets (and the IAM
# user's access key).
#
# The state bucket must exist: the first workflow run creates it, or run
# infra/bootstrap/bootstrap_state.sh.
# =============================================================================

terraform {
  required_version = ">= 1.11"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.75" }
  }

  # Same state bucket as the main stack, separate key. The bucket name contains
  # your account ID, so it is passed to "terraform init" (see above).
  backend "s3" {
    key          = "it-helpdesk/github-oidc/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.aws_region
}

variable "aws_region" {
  description = "Region of the main stack."
  type        = string
  default     = "us-east-1"
}

variable "github_repo" {
  description = "GitHub repository allowed to deploy, as owner/name."
  type        = string
}

variable "project_name" {
  description = "Prefix of every resource the pipeline manages (must match the main stack)."
  type        = string
  default     = "it-helpdesk"
}

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  prefix     = var.project_name # e.g. it-helpdesk-dev-... roles, buckets, functions
}

# GitHub's token issuer. One per AWS account.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# The role the workflow assumes. Only jobs of YOUR repo that run in the GitHub
# environments "dev" (apply/destroy, with approval) or "plan-only" (plan) get it.
resource "aws_iam_role" "deploy" {
  name                 = "${local.prefix}-github-deploy"
  max_session_duration = 3600

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = [
            "repo:${var.github_repo}:environment:dev",
            "repo:${var.github_repo}:environment:plan-only",
          ]
        }
      }
    }]
  })
}

# What the pipeline may do: only the services this project uses. IAM - the
# risky part - is limited to roles/policies whose names start with the project
# prefix, so the pipeline cannot touch any other identity in the account.
resource "aws_iam_role_policy" "deploy" {
  name = "deploy-it-helpdesk"
  role = aws_iam_role.deploy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ProjectServices"
        Effect = "Allow"
        Action = [
          "bedrock:*",
          "bedrock-agentcore:*",
          "s3vectors:*",
          "cognito-idp:*",
          "cognito-identity:*",
          "logs:*",
          "lambda:*",
          "dynamodb:*",
          "sns:*",
          "secretsmanager:*",
        ]
        Resource = "*"
      },
      {
        # Artifacts bucket + Terraform state bucket (and the plan history in it).
        Sid      = "ProjectBuckets"
        Effect   = "Allow"
        Action   = ["s3:*"]
        Resource = ["arn:aws:s3:::${local.prefix}-*", "arn:aws:s3:::${local.prefix}-*/*"]
      },
      {
        Sid    = "ProjectIam"
        Effect = "Allow"
        Action = ["iam:*"]
        Resource = [
          "arn:aws:iam::${local.account_id}:role/${local.prefix}-*",
          "arn:aws:iam::${local.account_id}:policy/${local.prefix}-*",
        ]
      },
      {
        # Some services create their own "service-linked" role on first use.
        Sid      = "ServiceLinkedRoles"
        Effect   = "Allow"
        Action   = ["iam:CreateServiceLinkedRole", "iam:GetRole"]
        Resource = "arn:aws:iam::${local.account_id}:role/aws-service-role/*"
      },
    ]
  })
}

output "role_arn" {
  description = "Put this in the GitHub repository variable AWS_ROLE_ARN."
  value       = aws_iam_role.deploy.arn
}
