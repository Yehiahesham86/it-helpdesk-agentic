# Amazon Cognito does two jobs:
#
#  A) Employee sign-in for the Streamlit UI
#     user pool  -> email + password login (users are created by an admin)
#     identity pool -> swaps the login token for temporary AWS credentials
#                      that can ONLY invoke the Invoke Lambda.
#     So employees do not need "aws configure" on their laptop.
#
#  B) Machine-to-machine (M2M) login for the agent
#     The harness gets an access token (OAuth "client credentials") from
#     Cognito and sends it to the AgentCore Gateway, which checks it.

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  name_underscore = replace(var.name, "-", "_") # identity pool names allow no hyphens
}

# --- User pool ---------------------------------------------------------------

resource "aws_cognito_user_pool" "this" {
  name = "${var.name}-users"

  username_attributes      = ["email"] # people sign in with their email
  auto_verified_attributes = ["email"]

  # No public sign-up: an admin creates each employee (see README).
  admin_create_user_config {
    allow_admin_create_user_only = true
  }

  password_policy {
    minimum_length    = 12
    require_lowercase = true
    require_uppercase = true
    require_numbers   = true
    require_symbols   = false
  }
}

# Hosted domain: needed for the M2M token endpoint (https://<domain>/oauth2/token).
# Account ID makes the prefix unique; it may not contain "aws" or "cognito".
resource "aws_cognito_user_pool_domain" "this" {
  domain       = "${var.name}-${data.aws_caller_identity.current.account_id}"
  user_pool_id = aws_cognito_user_pool.this.id
}

# --- A) UI sign-in -------------------------------------------------------------

# Public app client used by the Streamlit app (no secret, email+password flow).
resource "aws_cognito_user_pool_client" "ui" {
  name         = "${var.name}-ui"
  user_pool_id = aws_cognito_user_pool.this.id

  generate_secret               = false
  explicit_auth_flows           = ["ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  prevent_user_existence_errors = "ENABLED"
}

resource "aws_cognito_identity_pool" "ui" {
  identity_pool_name               = "${local.name_underscore}_ui"
  allow_unauthenticated_identities = false # only signed-in users

  cognito_identity_providers {
    client_id     = aws_cognito_user_pool_client.ui.id
    provider_name = aws_cognito_user_pool.this.endpoint
  }
}

# Role that signed-in employees get. It can do exactly one thing.
resource "aws_iam_role" "ui_user" {
  name                 = "${var.name}-ui-user-role"
  permissions_boundary = var.permissions_boundary

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = "cognito-identity.amazonaws.com" }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals             = { "cognito-identity.amazonaws.com:aud" = aws_cognito_identity_pool.ui.id }
        "ForAnyValue:StringLike" = { "cognito-identity.amazonaws.com:amr" = "authenticated" }
      }
    }]
  })
}

resource "aws_iam_role_policy" "ui_user" {
  name = "invoke-helpdesk-only"
  role = aws_iam_role.ui_user.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["lambda:InvokeFunction"]
      Resource = var.invoke_lambda_arn
    }]
  })
}

resource "aws_cognito_identity_pool_roles_attachment" "ui" {
  identity_pool_id = aws_cognito_identity_pool.ui.id
  roles = {
    authenticated = aws_iam_role.ui_user.arn
  }
}

# --- B) M2M token for the Gateway ---------------------------------------------

# Defines the permission ("scope") the harness asks for: helpdesk-gateway/tools.invoke
resource "aws_cognito_resource_server" "gateway" {
  identifier   = "helpdesk-gateway"
  name         = "${var.name}-gateway"
  user_pool_id = aws_cognito_user_pool.this.id

  scope {
    scope_name        = "tools.invoke"
    scope_description = "Call the help-desk tools on the AgentCore Gateway"
  }
}

# Confidential client for the harness (has a secret, client-credentials flow).
resource "aws_cognito_user_pool_client" "gateway_m2m" {
  name         = "${var.name}-gateway-m2m"
  user_pool_id = aws_cognito_user_pool.this.id

  generate_secret                      = true
  allowed_oauth_flows                  = ["client_credentials"]
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_scopes                 = aws_cognito_resource_server.gateway.scope_identifiers
  supported_identity_providers         = ["COGNITO"]
}
