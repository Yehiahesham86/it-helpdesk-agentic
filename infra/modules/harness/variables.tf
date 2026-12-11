variable "name" {
  description = "Name prefix, e.g. it-helpdesk-dev."
  type        = string
}

# --- Model: Google Gemini ---

variable "gemini_model_id" {
  description = "Gemini model, e.g. gemini-2.5-flash."
  type        = string
}

variable "gemini_api_key" {
  description = "Gemini API key (write-only, never stored in state)."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "gemini_api_key_version" {
  description = "Increase by 1 to send a new key."
  type        = number
}

# --- Prompt and skill ---

variable "system_prompt" {
  description = "System prompt text."
  type        = string
}

variable "skills_bucket_arn" {
  description = "ARN of the bucket that holds the skill."
  type        = string
}

variable "skills_s3_uri" {
  description = "S3 folder of the skill, e.g. s3://bucket/skills/it-ticket/."
  type        = string
}

# --- Tools: Gateway + Cognito M2M login ---

variable "gateway_arn" {
  description = "AgentCore Gateway with the tools."
  type        = string
}

variable "gateway_scopes" {
  description = "OAuth scopes to request for the Gateway token."
  type        = list(string)
}

variable "discovery_url" {
  description = "Cognito OpenID discovery URL."
  type        = string
}

variable "m2m_client_id" {
  description = "Cognito M2M app client ID."
  type        = string
}

variable "m2m_client_secret" {
  description = "Cognito M2M app client secret."
  type        = string
  sensitive   = true
}

variable "m2m_credentials_version" {
  description = "Increase by 1 if the Cognito M2M client is re-created."
  type        = number
}

variable "permissions_boundary" {
  description = "ARN of the IAM permissions boundary for this module's role(s), or null for none."
  type        = string
  default     = null
}
