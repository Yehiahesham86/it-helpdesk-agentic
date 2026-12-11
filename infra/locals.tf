# Values computed once and reused. Nothing here is typed in by hand:
# account ID and region are looked up from your AWS credentials.

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region
  partition  = data.aws_partition.current.partition

  # e.g. "it-helpdesk-dev". Used as the prefix of every resource name.
  name = "${var.project_name}-${var.environment}"

  # Where the application code and documents live.
  code_dir = "${path.module}/../AI_Harness_Code"

  # Boundary on every IAM role (null = none). See infra/github_oidc.
  permissions_boundary_arn = (
    var.permissions_boundary_name == null ? null
    : "arn:${local.partition}:iam::${local.account_id}:policy/${var.permissions_boundary_name}"
  )
}
