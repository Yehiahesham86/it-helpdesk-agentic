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
#
# Why the pipeline cannot make itself admin:
#   * The deploy role and the permissions boundary are named OUTSIDE the
#     project prefix (github-deploy-it-helpdesk, boundary-it-helpdesk), so the
#     pipeline's IAM rights on "it-helpdesk-*" never cover them.
#   * Every role the pipeline creates or changes must carry the boundary. Even
#     if a role got AdministratorAccess attached, the boundary caps it to the
#     few actions the app needs.
#   * Explicit deny on changing the deploy role, the boundary policy, or
#     removing a boundary.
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
data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  prefix     = var.project_name # e.g. it-helpdesk-dev-... roles, buckets, functions

  # Both deliberately outside "${local.prefix}-*" (see the header).
  deploy_role_name = "github-deploy-${var.project_name}"
  boundary_name    = "boundary-${var.project_name}"
  boundary_arn     = "arn:${local.partition}:iam::${local.account_id}:policy/${local.boundary_name}"

  arn_iam    = "arn:${local.partition}:iam::${local.account_id}"
  arn_region = "${local.partition}:%s:${var.aws_region}:${local.account_id}"
}

# GitHub's token issuer. One per AWS account.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# --- Permissions boundary ----------------------------------------------------------
# The most any role of the app may ever do, whatever policies it gets. Lists
# only what the Lambdas, harness, gateway, KB and UI roles actually use.
resource "aws_iam_policy" "boundary" {
  name        = local.boundary_name
  description = "Upper limit for every ${local.prefix}-* role created by the pipeline."

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "AppRuntimeOnly"
      Effect = "Allow"
      Action = [
        "lambda:InvokeFunction",
        "logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams",
        "xray:PutTraceSegments", "xray:PutTelemetryRecords",
        "s3:GetObject", "s3:ListBucket",
        "s3vectors:GetIndex", "s3vectors:PutVectors", "s3vectors:GetVectors", "s3vectors:DeleteVectors",
        "s3vectors:QueryVectors", "s3vectors:ListVectors",
        "bedrock:InvokeModel", "bedrock:Retrieve",
        "bedrock-agentcore:*",
        "secretsmanager:GetSecretValue",
        "sns:Publish",
        "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem",
      ]
      Resource = "*"
    }]
  })
}

# --- The role the workflow assumes ---------------------------------------------------
# Only jobs of YOUR repo that run in the GitHub environments "dev"
# (apply/destroy, with approval) or "plan-only" (plan) get it.
resource "aws_iam_role" "deploy" {
  name                 = local.deploy_role_name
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

# What the pipeline may do. Resources are limited to the project prefix
# wherever the service names them; services that only use generated IDs
# (Bedrock, AgentCore, Cognito) cannot be limited by name and are allowed
# account-wide.
resource "aws_iam_role_policy" "deploy" {
  name = "deploy-${local.prefix}"
  role = aws_iam_role.deploy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Resources named "${local.prefix}-*".
        Sid    = "ProjectNamedResources"
        Effect = "Allow"
        Action = ["lambda:*", "sns:*", "dynamodb:*", "s3vectors:*", "secretsmanager:*", "logs:*"]
        Resource = [
          "arn:${format(local.arn_region, "lambda")}:function:${local.prefix}-*",
          "arn:${format(local.arn_region, "sns")}:${local.prefix}-*",
          "arn:${format(local.arn_region, "dynamodb")}:table/${local.prefix}-*",
          "arn:${format(local.arn_region, "s3vectors")}:bucket/${local.prefix}-*",
          "arn:${format(local.arn_region, "secretsmanager")}:secret:${local.prefix}-*",
          # Secrets that AgentCore Identity creates for the credential providers.
          "arn:${format(local.arn_region, "secretsmanager")}:secret:bedrock-agentcore-identity!*",
          "arn:${format(local.arn_region, "logs")}:log-group:/aws/lambda/${local.prefix}-*",
          "arn:${format(local.arn_region, "logs")}:log-group:/aws/bedrock-agentcore/*",
        ]
      },
      {
        # List calls that AWS only allows on "*".
        Sid      = "ReadOnlyLists"
        Effect   = "Allow"
        Action   = ["logs:DescribeLogGroups", "lambda:ListFunctions", "secretsmanager:ListSecrets"]
        Resource = "*"
      },
      {
        # Services whose resources get generated IDs, not our names.
        Sid      = "IdBasedServices"
        Effect   = "Allow"
        Action   = ["bedrock:*", "bedrock-agentcore:*", "cognito-idp:*", "cognito-identity:*"]
        Resource = "*"
      },
      {
        # Artifacts bucket + Terraform state bucket (and the plan history in it).
        Sid      = "ProjectBuckets"
        Effect   = "Allow"
        Action   = ["s3:*"]
        Resource = ["arn:${local.partition}:s3:::${local.prefix}-*", "arn:${local.partition}:s3:::${local.prefix}-*/*"]
      },
      {
        # Creating a role or changing what it may do: only with the boundary on it.
        Sid    = "ProjectRolesWithBoundary"
        Effect = "Allow"
        Action = [
          "iam:CreateRole", "iam:PutRolePermissionsBoundary",
          "iam:AttachRolePolicy", "iam:DetachRolePolicy", "iam:PutRolePolicy", "iam:DeleteRolePolicy",
        ]
        Resource  = "${local.arn_iam}:role/${local.prefix}-*"
        Condition = { StringEquals = { "iam:PermissionsBoundary" = local.boundary_arn } }
      },
      {
        # Everything else on project roles (read, tag, trust policy, delete, pass to a service).
        Sid    = "ProjectRolesOther"
        Effect = "Allow"
        Action = [
          "iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies",
          "iam:ListInstanceProfilesForRole", "iam:ListRoleTags", "iam:TagRole", "iam:UntagRole",
          "iam:UpdateRole", "iam:UpdateRoleDescription", "iam:UpdateAssumeRolePolicy",
          "iam:DeleteRole", "iam:PassRole",
        ]
        Resource = "${local.arn_iam}:role/${local.prefix}-*"
      },
      {
        # Read AWS managed policies (e.g. AWSLambdaBasicExecutionRole).
        Sid      = "ReadPolicies"
        Effect   = "Allow"
        Action   = ["iam:GetPolicy", "iam:GetPolicyVersion", "iam:ListPolicyVersions"]
        Resource = "arn:${local.partition}:iam::aws:policy/*"
      },
      {
        # Some services create their own "service-linked" role on first use.
        Sid      = "ServiceLinkedRoles"
        Effect   = "Allow"
        Action   = ["iam:CreateServiceLinkedRole", "iam:GetRole"]
        Resource = "${local.arn_iam}:role/aws-service-role/*"
      },
      {
        # Never change the pipeline's own role or the boundary policy. (They are
        # outside the prefix anyway; this deny makes it explicit.)
        Sid    = "NoSelfEdit"
        Effect = "Deny"
        Action = [
          "iam:Create*", "iam:Delete*", "iam:Put*", "iam:Attach*", "iam:Detach*", "iam:Update*",
          "iam:SetDefaultPolicyVersion", "iam:Tag*", "iam:Untag*",
        ]
        Resource = [aws_iam_role.deploy.arn, local.boundary_arn]
      },
      {
        # Never remove a boundary from any role.
        Sid      = "KeepBoundaries"
        Effect   = "Deny"
        Action   = ["iam:DeleteRolePermissionsBoundary"]
        Resource = "*"
      },
    ]
  })
}

output "role_arn" {
  description = "Put this in the GitHub repository variable AWS_ROLE_ARN."
  value       = aws_iam_role.deploy.arn
}

output "permissions_boundary_name" {
  description = "Must match TF_VAR_permissions_boundary_name in the workflow."
  value       = aws_iam_policy.boundary.name
}
