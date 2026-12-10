# Jira connection details, stored in AWS Secrets Manager as one JSON secret:
#   { "base_url": ..., "email": ..., "api_token": ..., "project_key": ... }
#
# The Jira Lambda reads this secret at runtime, so no Jira value is in code.
# "secret_string_wo" is write-only: the value goes to AWS but is NOT saved in
# the Terraform state. To change a value: edit terraform.tfvars, increase
# jira_secret_version by 1, then apply.

resource "aws_secretsmanager_secret" "jira" {
  name        = "${var.name}/jira"
  description = "Jira site, account and API token used by the Jira tool Lambda."

  # 0 = delete immediately on destroy (easy to recreate in dev).
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "jira" {
  secret_id = aws_secretsmanager_secret.jira.id

  secret_string_wo = jsonencode({
    base_url    = var.base_url
    email       = var.email
    api_token   = var.api_token
    project_key = var.project_key
  })
  secret_string_wo_version = var.secret_version
}
