variable "name" {
  description = "Name prefix, e.g. it-helpdesk-dev."
  type        = string
}

variable "bucket_arn" {
  description = "ARN of the artifacts bucket that holds the documents under kb/."
  type        = string
}

variable "embedding_model_id" {
  description = "Bedrock embedding model, e.g. amazon.titan-embed-text-v2:0."
  type        = string
}

variable "embedding_dimensions" {
  description = "Vector size of the embedding model."
  type        = number
}

variable "force_destroy" {
  description = "Delete the vector bucket on destroy even if it has vectors."
  type        = bool
}

variable "permissions_boundary" {
  description = "ARN of the IAM permissions boundary for this module's role(s), or null for none."
  type        = string
  default     = null
}
