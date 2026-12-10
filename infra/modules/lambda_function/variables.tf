variable "name" {
  description = "Function name (also used for the role and log group)."
  type        = string
}

variable "description" {
  description = "Short description shown in the Lambda console."
  type        = string
  default     = ""
}

variable "source_file" {
  description = "Path to the lambda_function.py file to deploy."
  type        = string
}

variable "environment" {
  description = "Environment variables for the function."
  type        = map(string)
  default     = {}
}

variable "policy_json" {
  description = "IAM policy (JSON) with the extra permissions this function needs."
  type        = string
}

variable "timeout" {
  description = "Timeout in seconds."
  type        = number
  default     = 30
}
