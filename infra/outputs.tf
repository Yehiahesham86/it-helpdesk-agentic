# Values printed after "terraform apply" (see them again with "terraform output").

# Settings the Streamlit app needs (no secrets: these IDs are public by design).
locals {
  ui_config = {
    environment          = var.environment
    region               = local.region
    user_pool_id         = module.cognito.user_pool_id
    user_pool_client_id  = module.cognito.ui_client_id
    identity_pool_id     = module.cognito.identity_pool_id
    invoke_function_name = module.invoke_lambda.function_name
  }
}

# Written next to the UI when you run terraform apply on your own machine.
resource "local_file" "ui_config" {
  filename = "${local.code_dir}/UI/ui_config.json"
  content  = jsonencode(local.ui_config)
}

# Also kept as an output, so AI_Harness_Code/UI/fetch_ui_config.py can rebuild
# ui_config.json when the deploy ran somewhere else (GitHub Actions).
output "ui_config" {
  value = local.ui_config
}

output "harness_arn" {
  value = module.harness.arn
}

output "gateway_url" {
  value = module.gateway.gateway_url
}

output "artifacts_bucket" {
  value = module.storage.bucket_name
}

output "knowledge_base_id" {
  value = module.knowledge_base.id
}

output "invoke_lambda_name" {
  value = module.invoke_lambda.function_name
}

output "jira_secret_name" {
  value = module.jira_secret.name
}

# Run this after the first apply and whenever you change a file in KBDocs/.
output "kb_sync_command" {
  value = "aws bedrock-agent start-ingestion-job --region ${local.region} --knowledge-base-id ${module.knowledge_base.id} --data-source-id ${module.knowledge_base.data_source_id}"
}

# Creates an employee who can sign in to the UI (replace the email/password).
output "create_user_commands" {
  value = <<-EOT
    aws cognito-idp admin-create-user --region ${local.region} --user-pool-id ${module.cognito.user_pool_id} --username EMPLOYEE_EMAIL --user-attributes Name=email,Value=EMPLOYEE_EMAIL Name=email_verified,Value=true --message-action SUPPRESS
    aws cognito-idp admin-set-user-password --region ${local.region} --user-pool-id ${module.cognito.user_pool_id} --username EMPLOYEE_EMAIL --password "CHOOSE_A_PASSWORD" --permanent
  EOT
}
