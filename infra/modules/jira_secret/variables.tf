variable "name" {
  description = "Name prefix, e.g. it-helpdesk-dev."
  type        = string
}

variable "base_url" {
  description = "Jira site URL."
  type        = string
}

variable "email" {
  description = "Jira account email."
  type        = string
}

variable "project_key" {
  description = "Jira project key."
  type        = string
}

variable "api_token" {
  description = "Jira API token (write-only, never stored in state)."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "secret_version" {
  description = "Increase by 1 to re-write the secret."
  type        = number
}
