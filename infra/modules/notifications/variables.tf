variable "name" {
  description = "Name prefix, e.g. it-helpdesk-dev."
  type        = string
}

variable "alert_email" {
  description = "Email that gets every new-ticket alert. Empty = none."
  type        = string
}
