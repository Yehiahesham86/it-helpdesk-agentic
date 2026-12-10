output "bucket_name" {
  value = aws_s3_bucket.artifacts.bucket
}

output "bucket_arn" {
  value = aws_s3_bucket.artifacts.arn
}

# Waits for the upload, so the harness is created only after SKILL.md is in S3.
output "skills_s3_uri" {
  value      = "s3://${aws_s3_bucket.artifacts.bucket}/skills/${var.skill_name}/"
  depends_on = [aws_s3_object.skill_files]
}
