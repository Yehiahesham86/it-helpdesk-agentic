# Waits for the tool targets, so the harness is created only when the tools exist.
output "gateway_arn" {
  value      = aws_bedrockagentcore_gateway.this.gateway_arn
  depends_on = [aws_bedrockagentcore_gateway_target.tools]
}

output "gateway_url" {
  value = aws_bedrockagentcore_gateway.this.gateway_url
}
