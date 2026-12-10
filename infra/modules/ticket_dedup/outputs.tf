output "table_name" {
  value = aws_dynamodb_table.dedup.name
}

output "table_arn" {
  value = aws_dynamodb_table.dedup.arn
}
