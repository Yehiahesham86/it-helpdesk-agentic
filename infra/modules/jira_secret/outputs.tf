output "arn" {
  value = aws_secretsmanager_secret.jira.arn
}

output "name" {
  value = aws_secretsmanager_secret.jira.name
}
