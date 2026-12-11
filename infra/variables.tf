# All the inputs. Set them in terraform.tfvars (see terraform.tfvars.example
# and SETUP.md in the project root).

# --- General -----------------------------------------------------------------

variable "aws_region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Short name used as a prefix for every resource (lowercase letters, digits, hyphens)."
  type        = string
  default     = "it-helpdesk"

  # Also used in the Cognito domain, which may not contain "aws", "amazon" or "cognito".
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.project_name)) && !can(regex("aws|amazon|cognito", var.project_name))
    error_message = "Use 2-21 lowercase letters, digits or hyphens, starting with a letter, without 'aws', 'amazon' or 'cognito'."
  }
}

variable "environment" {
  description = "Environment name, e.g. dev or prod. Part of every resource name."
  type        = string
  default     = "dev"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{0,9}$", var.environment))
    error_message = "Use 1-10 lowercase letters or digits, starting with a letter (e.g. dev, prod)."
  }
}

# --- AI model ----------------------------------------------------------------

# The agent's brain is Google Gemini, called directly with your Gemini API key.
# (The knowledge base still uses a Bedrock embedding model, below.)

variable "gemini_model_id" {
  description = "Gemini model the agent uses, e.g. gemini-2.5-flash. See the model list in Google AI Studio."
  type        = string
  default     = "gemini-2.5-flash"
}

variable "gemini_api_key" {
  description = "Gemini API key (Google AI Studio). Write-only: stored in AgentCore Identity, never in Terraform state."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "gemini_api_key_version" {
  description = "Increase by 1 whenever you change gemini_api_key, so Terraform sends the new key."
  type        = number
  default     = 1
}

variable "embedding_model_id" {
  description = "Bedrock embedding model for the knowledge base."
  type        = string
  default     = "amazon.titan-embed-text-v2:0"
}

variable "embedding_dimensions" {
  description = "Vector size produced by the embedding model (Titan v2 supports 256, 512 or 1024)."
  type        = number
  default     = 1024
}

# --- Notifications -----------------------------------------------------------

variable "alert_email" {
  description = "Email that receives a message for every new ticket. Leave empty to skip."
  type        = string
  default     = ""
}

# --- Jira (stored in Secrets Manager, never in code) ---------------------------

variable "jira_base_url" {
  description = "Your Jira site, e.g. https://your-site.atlassian.net (no trailing slash)."
  type        = string
}

variable "jira_email" {
  description = "Email of the Jira account that creates the tickets."
  type        = string
}

variable "jira_project_key" {
  description = "Jira project key where tickets are created, e.g. SCRUM."
  type        = string
}

variable "jira_api_token" {
  description = "Jira API token. Write-only: sent to Secrets Manager, never saved in Terraform state."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "jira_secret_version" {
  description = "Increase by 1 whenever you change any Jira value above, so Terraform re-writes the secret."
  type        = number
  default     = 1
}

variable "cognito_m2m_credentials_version" {
  description = "Increase by 1 if the Cognito M2M app client is ever re-created, so the harness gets the new client ID/secret."
  type        = number
  default     = 1
}

# --- Misc ----------------------------------------------------------------------

variable "force_destroy" {
  description = "If true, 'terraform destroy' also deletes buckets that still contain files. Handy for dev."
  type        = bool
  default     = true
}

variable "permissions_boundary_name" {
  description = <<-EOT
    Name of the IAM permissions boundary every role must carry (created by
    infra/github_oidc). Set by CI, where it is required: the deploy role may
    only create roles that have it. Leave null for a laptop deploy without it.
  EOT
  type        = string
  default     = null
}
