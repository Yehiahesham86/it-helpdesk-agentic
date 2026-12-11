# =============================================================================
# The whole architecture, wired together from the modules in ./modules.
# Each module is one building block; the values passed between them show how
# the pieces connect. Read top to bottom:
#
#   storage         S3 bucket + upload of KBDocs/ and skills/
#   knowledge_base  Bedrock KB (S3 Vectors) over s3://.../kb/
#   jira_secret     Jira settings + token in Secrets Manager
#   notifications   SNS topic for new tickets
#   ticket_dedup    DynamoDB idempotency table (no duplicate tickets)
#   *_lambda        the three Lambda functions (module lambda_function)
#   cognito         employee sign-in + M2M login for the agent
#   gateway         AgentCore Gateway exposing the two tool Lambdas
#   harness         the agent (Gemini + prompt + skill + Gateway tools)
# =============================================================================

# --- Data: files and documents ------------------------------------------------

module "storage" {
  source        = "./modules/storage"
  name          = local.name
  code_dir      = local.code_dir
  force_destroy = var.force_destroy
}

module "knowledge_base" {
  source               = "./modules/knowledge_base"
  name                 = local.name
  bucket_arn           = module.storage.bucket_arn
  embedding_model_id   = var.embedding_model_id
  embedding_dimensions = var.embedding_dimensions
  force_destroy        = var.force_destroy

  permissions_boundary = local.permissions_boundary_arn
}

# --- Jira + alerts --------------------------------------------------------------

module "jira_secret" {
  source         = "./modules/jira_secret"
  name           = local.name
  base_url       = var.jira_base_url
  email          = var.jira_email
  project_key    = var.jira_project_key
  api_token      = var.jira_api_token
  secret_version = var.jira_secret_version
}

module "notifications" {
  source      = "./modules/notifications"
  name        = local.name
  alert_email = var.alert_email
}

module "ticket_dedup" {
  source = "./modules/ticket_dedup"
  name   = local.name
}

# --- Lambda functions -------------------------------------------------------------
# Each gets ONLY the permissions it needs, and receives ARNs/IDs through
# environment variables (nothing hardcoded in the code).

# Gateway tool "create_jira_ticket" -> Jira + SNS
module "jira_lambda" {
  source      = "./modules/lambda_function"
  name        = "${local.name}-jira-tool"
  description = "Gateway tool: creates a Jira issue and sends an SNS alert."
  source_file = "${local.code_dir}/Jira_Tool_Lambda_code/lambda_function.py"

  environment = {
    JIRA_SECRET_ARN = module.jira_secret.arn
    SNS_TOPIC_ARN   = module.notifications.topic_arn
    DEDUP_TABLE     = module.ticket_dedup.table_name
  }

  policy_json = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = module.jira_secret.arn
      },
      {
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = module.notifications.topic_arn
      },
      {
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem", "dynamodb:GetItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem"]
        Resource = module.ticket_dedup.table_arn
      },
    ]
  })

  permissions_boundary = local.permissions_boundary_arn
}

# Gateway tool "search_knowledge_base" -> Bedrock Knowledge Base
module "kb_search_lambda" {
  source      = "./modules/lambda_function"
  name        = "${local.name}-kb-search"
  description = "Gateway tool: searches the IT troubleshooting knowledge base."
  source_file = "${local.code_dir}/KB_Search_Lambda/lambda_function.py"

  environment = {
    KNOWLEDGE_BASE_ID = module.knowledge_base.id
  }

  policy_json = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["bedrock:Retrieve"]
      Resource = module.knowledge_base.arn
    }]
  })

  permissions_boundary = local.permissions_boundary_arn
}

# Called by the Streamlit UI -> starts the agent (harness)
module "invoke_lambda" {
  source      = "./modules/lambda_function"
  name        = "${local.name}-invoke-harness"
  description = "Receives a chat message from the UI and runs the AgentCore harness."
  source_file = "${local.code_dir}/InvokeHarness_lambda/lambda_function.py"
  timeout     = 300 # the agent can take a while (KB search + ticket)

  environment = {
    HARNESS_ARN = module.harness.arn
  }

  # AWS requires BOTH actions to call InvokeHarness. The harness runs on an
  # AgentCore runtime that AWS creates for it, hence the runtime/* resource.
  policy_json = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["bedrock-agentcore:InvokeHarness", "bedrock-agentcore:InvokeAgentRuntime"]
      Resource = [
        module.harness.arn,
        "${module.harness.arn}/*",
        "arn:${local.partition}:bedrock-agentcore:${local.region}:${local.account_id}:runtime/*",
      ]
    }]
  })

  permissions_boundary = local.permissions_boundary_arn
}

# --- Login (Cognito) ----------------------------------------------------------------

module "cognito" {
  source            = "./modules/cognito"
  name              = local.name
  invoke_lambda_arn = module.invoke_lambda.arn # the only thing employees may call

  permissions_boundary = local.permissions_boundary_arn
}

# --- Agent: Gateway (tools) + Harness ------------------------------------------------

module "gateway" {
  source             = "./modules/gateway"
  name               = local.name
  discovery_url      = module.cognito.discovery_url
  allowed_client_ids = [module.cognito.m2m_client_id]

  # One target per tool Lambda; the schema JSON sits next to the Lambda code.
  tools = {
    jira = {
      lambda_arn  = module.jira_lambda.arn
      schema_file = "${local.code_dir}/Jira_Tool_Lambda_code/inline_schema.json"
    }
    kb = {
      lambda_arn  = module.kb_search_lambda.arn
      schema_file = "${local.code_dir}/KB_Search_Lambda/tool_schema.json"
    }
  }

  permissions_boundary = local.permissions_boundary_arn
}

module "harness" {
  source = "./modules/harness"
  name   = local.name

  gemini_model_id        = var.gemini_model_id
  gemini_api_key         = var.gemini_api_key
  gemini_api_key_version = var.gemini_api_key_version

  system_prompt     = file("${local.code_dir}/System_Prompt/System_Prompt.md")
  skills_bucket_arn = module.storage.bucket_arn
  skills_s3_uri     = module.storage.skills_s3_uri

  gateway_arn             = module.gateway.gateway_arn
  gateway_scopes          = module.cognito.gateway_scopes
  discovery_url           = module.cognito.discovery_url
  m2m_client_id           = module.cognito.m2m_client_id
  m2m_client_secret       = module.cognito.m2m_client_secret
  m2m_credentials_version = var.cognito_m2m_credentials_version

  permissions_boundary = local.permissions_boundary_arn
}
