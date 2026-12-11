# AgentCore Gateway: one MCP endpoint that exposes Lambda functions as tools.
# Which Lambdas and schemas: see var.tools (set in infra/main.tf).
#
# Inbound: only callers with a valid Cognito M2M token (CUSTOM_JWT).
# Outbound: the Gateway calls the Lambdas with its own IAM role.

data "aws_caller_identity" "current" {}

# --- Gateway IAM role (lets the Gateway invoke the two Lambdas) ------------

resource "aws_iam_role" "gateway" {
  name                 = "${var.name}-gateway-role"
  permissions_boundary = var.permissions_boundary

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "bedrock-agentcore.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
      }
    }]
  })
}

resource "aws_iam_role_policy" "gateway" {
  name = "invoke-tool-lambdas"
  role = aws_iam_role.gateway.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["lambda:InvokeFunction"]
      Resource = [for t in var.tools : t.lambda_arn]
    }]
  })
}

# --- The Gateway -----------------------------------------------------------------

resource "aws_bedrockagentcore_gateway" "this" {
  name          = "${var.name}-gateway"
  role_arn      = aws_iam_role.gateway.arn
  protocol_type = "MCP"

  authorizer_type = "CUSTOM_JWT"
  authorizer_configuration {
    custom_jwt_authorizer {
      discovery_url = var.discovery_url
      # Cognito M2M tokens have no "aud" claim, so we check the client ID.
      allowed_clients = var.allowed_client_ids
    }
  }

  depends_on = [aws_iam_role_policy.gateway]
}

# --- Tools (one Gateway target per Lambda) ------------------------------------

# Each tool's schema is read from the JSON file next to its Lambda code,
# so adding a parameter = edit the JSON, then terraform apply.
resource "aws_bedrockagentcore_gateway_target" "tools" {
  for_each = var.tools

  name               = each.key
  gateway_identifier = aws_bedrockagentcore_gateway.this.gateway_id

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = each.value.lambda_arn

        tool_schema {
          # Converts the JSON file (standard MCP tool format: name,
          # description, inputSchema.properties, inputSchema.required,
          # outputSchema) into Terraform blocks: one inline_payload per tool,
          # one "property" block per parameter.
          dynamic "inline_payload" {
            for_each = jsondecode(file(each.value.schema_file))
            content {
              name        = inline_payload.value.name
              description = inline_payload.value.description

              input_schema {
                type = inline_payload.value.inputSchema.type
                dynamic "property" {
                  for_each = inline_payload.value.inputSchema.properties
                  content {
                    name        = property.key
                    type        = property.value.type
                    description = try(property.value.description, null)
                    required    = contains(try(inline_payload.value.inputSchema.required, []), property.key)
                  }
                }
              }

              dynamic "output_schema" {
                for_each = can(inline_payload.value.outputSchema) ? [inline_payload.value.outputSchema] : []
                content {
                  type = output_schema.value.type
                  dynamic "property" {
                    for_each = output_schema.value.properties
                    content {
                      name        = property.key
                      type        = property.value.type
                      description = try(property.value.description, null)
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
