# S3 "artifacts" bucket: holds the knowledge-base documents (kb/) and the
# agent skill (skills/). Files are uploaded from AI_Harness_Code/ and
# re-uploaded automatically whenever you change one (etag = md5).

data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "artifacts" {
  bucket        = "${var.name}-artifacts-${data.aws_caller_identity.current.account_id}"
  force_destroy = var.force_destroy
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Every file in AI_Harness_Code/KBDocs  ->  s3://<bucket>/kb/<file>
resource "aws_s3_object" "kb_docs" {
  for_each = fileset("${var.code_dir}/KBDocs", "**")

  bucket = aws_s3_bucket.artifacts.id
  key    = "kb/${each.value}"
  source = "${var.code_dir}/KBDocs/${each.value}"
  etag   = filemd5("${var.code_dir}/KBDocs/${each.value}")
}

# Every file in AI_Harness_Code/skills  ->  s3://<bucket>/skills/<skill_name>/<file>
# The harness loads that whole folder (SKILL.md inside).
resource "aws_s3_object" "skill_files" {
  for_each = fileset("${var.code_dir}/skills", "**")

  bucket = aws_s3_bucket.artifacts.id
  key    = "skills/${var.skill_name}/${each.value}"
  source = "${var.code_dir}/skills/${each.value}"
  etag   = filemd5("${var.code_dir}/skills/${each.value}")
}
