output "id" {
  value = aws_bedrockagent_knowledge_base.this.id
}

output "arn" {
  value = aws_bedrockagent_knowledge_base.this.arn
}

output "data_source_id" {
  value = aws_bedrockagent_data_source.kb_docs.data_source_id
}
