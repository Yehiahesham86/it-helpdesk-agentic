variable "name" {
  description = "Name prefix, e.g. it-helpdesk-dev."
  type        = string
}

variable "code_dir" {
  description = "Path to AI_Harness_Code (contains KBDocs/ and skills/)."
  type        = string
}

variable "skill_name" {
  description = "Folder name of the skill in S3. Must match 'name:' in SKILL.md."
  type        = string
  default     = "it-ticket"
}

variable "force_destroy" {
  description = "Delete the bucket on destroy even if it still has files."
  type        = bool
}
