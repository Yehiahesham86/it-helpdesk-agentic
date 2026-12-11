# The AgentCore Harness = the agent itself.
#   model         : Google Gemini, called directly with your Gemini API key
#                   (stored in AgentCore Identity)
#   system prompt : text passed in (System_Prompt.md)
#   skill         : SKILL.md folder in S3
#   tools         : everything on the Gateway, reached with a Cognito M2M
#                   token held by AgentCore Identity.

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

# --- AgentCore Identity: the Gemini API key ----------------------------------
# Write-only: the key goes to AgentCore Identity (which keeps it in Secrets
# Manager) and is NOT saved in Terraform state. To change the key, update
# gemini_api_key in terraform.tfvars and increase gemini_api_key_version.

resource "aws_bedrockagentcore_api_key_credential_provider" "gemini" {
  name               = "${var.name}-gemini"
  api_key_wo         = var.gemini_api_key
  api_key_wo_version = var.gemini_api_key_version
}

# --- AgentCore Identity: the Cognito M2M client ------------------------------
# Lets the harness fetch Gateway tokens. The ID/secret are passed write-only
# here. (Cognito itself still keeps the client secret in Terraform state,
# because it is a normal attribute of aws_cognito_user_pool_client.)

resource "aws_bedrockagentcore_oauth2_credential_provider" "cognito" {
  name                       = "${var.name}-cognito-m2m"
  credential_provider_vendor = "CustomOauth2"

  oauth2_provider_config {
    custom_oauth2_provider_config {
      client_id_wo                  = var.m2m_client_id
      client_secret_wo              = var.m2m_client_secret
      client_credentials_wo_version = var.m2m_credentials_version
      oauth_discovery {
        discovery_url = var.discovery_url
      }
    }
  }
}

# --- Execution role of the harness ---------------------------------------------

resource "aws_iam_role" "harness" {
  name                 = "${var.name}-harness-role"
  permissions_boundary = var.permissions_boundary

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "bedrock-agentcore.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = local.account_id }
      }
    }]
  })
}

locals {
  account_id           = data.aws_caller_identity.current.account_id
  region               = data.aws_region.current.region
  partition            = data.aws_partition.current.partition
  agentcore_arn_prefix = "arn:${local.partition}:bedrock-agentcore:${local.region}:${local.account_id}"

  # e.g. it_helpdesk_dev_agent (harness names allow no hyphens)
  harness_name = "${replace(var.name, "-", "_")}_agent"
}

resource "aws_iam_role_policy" "harness" {
  name = "harness-access"
  role = aws_iam_role.harness.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Conversation memory. The harness creates an AgentCore Memory
        # named <harness_name>-<random> by itself and reads/writes the chat
        # history there, so access is limited to memories with that prefix.
        Sid    = "ConversationMemory"
        Effect = "Allow"
        Action = [
          "bedrock-agentcore:GetMemory",
          "bedrock-agentcore:CreateEvent",
          "bedrock-agentcore:GetEvent",
          "bedrock-agentcore:ListEvents",
          "bedrock-agentcore:DeleteEvent",
          "bedrock-agentcore:ListSessions",
          "bedrock-agentcore:ListActors",
          "bedrock-agentcore:RetrieveMemoryRecords",
          "bedrock-agentcore:ListMemoryRecords",
          "bedrock-agentcore:GetMemoryRecord",
        ]
        Resource = "${local.agentcore_arn_prefix}:memory/${local.harness_name}-*"
      },
      {
        Sid      = "ReadSkill"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${var.skills_bucket_arn}/skills/*"
      },
      {
        Sid       = "ListSkill"
        Effect    = "Allow"
        Action    = ["s3:ListBucket"]
        Resource  = var.skills_bucket_arn
        Condition = { StringLike = { "s3:prefix" = ["skills/*"] } }
      },
      {
        # Read the Gemini API key and fetch the Cognito M2M token from
        # AgentCore Identity (the "token vault").
        Sid    = "AgentCoreIdentity"
        Effect = "Allow"
        Action = [
          "bedrock-agentcore:GetResourceApiKey",
          "bedrock-agentcore:GetResourceOauth2Token",
          "bedrock-agentcore:GetWorkloadAccessToken",
          "bedrock-agentcore:GetWorkloadAccessTokenForJWT",
          "bedrock-agentcore:GetWorkloadAccessTokenForUserId",
        ]
        Resource = [
          "${local.agentcore_arn_prefix}:token-vault/default",
          "${local.agentcore_arn_prefix}:token-vault/default/*",
          "${local.agentcore_arn_prefix}:workload-identity-directory/default",
          "${local.agentcore_arn_prefix}:workload-identity-directory/default/*",
        ]
      },
      {
        # The secrets AgentCore Identity created for the two providers above.
        Sid    = "ReadProviderSecrets"
        Effect = "Allow"
        Action = ["secretsmanager:GetSecretValue"]
        Resource = [
          aws_bedrockagentcore_api_key_credential_provider.gemini.api_key_secret_arn[0].secret_arn,
          aws_bedrockagentcore_oauth2_credential_provider.cognito.client_secret_arn[0].secret_arn,
        ]
      },
      {
        Sid    = "Logs"
        Effect = "Allow"
        Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
        Resource = [
          "arn:${local.partition}:logs:${local.region}:${local.account_id}:log-group:/aws/bedrock-agentcore/*",
          "arn:${local.partition}:logs:${local.region}:${local.account_id}:log-group:/aws/bedrock-agentcore/*:log-stream:*",
        ]
      },
      {
        Sid      = "Traces"
        Effect   = "Allow"
        Action   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
        Resource = "*"
      },
    ]
  })
}

# --- The harness -------------------------------------------------------------------

resource "aws_bedrockagentcore_harness" "this" {
  harness_name       = local.harness_name
  execution_role_arn = aws_iam_role.harness.arn

  model {
    gemini_model_config {
      model_id    = var.gemini_model_id
      api_key_arn = aws_bedrockagentcore_api_key_credential_provider.gemini.credential_provider_arn
    }
  }

  system_prompt {
    text = var.system_prompt
  }

  skill {
    s3 {
      uri = var.skills_s3_uri
    }
  }

  # All Gateway tools (create_jira_ticket, search_knowledge_base).
  tool {
    type = "agentcore_gateway"
    name = "helpdesk_tools"
    config {
      agentcore_gateway {
        gateway_arn = var.gateway_arn
        outbound_auth {
          oauth {
            provider_arn = aws_bedrockagentcore_oauth2_credential_provider.cognito.credential_provider_arn
            scopes       = var.gateway_scopes
            grant_type   = "CLIENT_CREDENTIALS"
          }
        }
      }
    }
  }

  allowed_tools = ["*"]

  depends_on = [aws_iam_role_policy.harness]
}
