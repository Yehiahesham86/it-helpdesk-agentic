variable "name" {
  description = "Name prefix, e.g. it-helpdesk-dev."
  type        = string
}

variable "discovery_url" {
  description = "OpenID discovery URL of the Cognito user pool that issues the M2M tokens."
  type        = string
}

variable "allowed_client_ids" {
  description = "Cognito app client IDs whose tokens the Gateway accepts."
  type        = list(string)
}

variable "tools" {
  description = "One entry per Gateway target: the Lambda ARN and the JSON file with its MCP tool schema."
  type = map(object({
    lambda_arn  = string
    schema_file = string
  }))
}

variable "permissions_boundary" {
  description = "ARN of the IAM permissions boundary for this module's role(s), or null for none."
  type        = string
  default     = null
}
