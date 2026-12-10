variable "name" {
  description = "Name prefix, e.g. it-helpdesk-dev. May not contain aws, amazon or cognito."
  type        = string
}

variable "invoke_lambda_arn" {
  description = "The only Lambda signed-in employees are allowed to call."
  type        = string
}
