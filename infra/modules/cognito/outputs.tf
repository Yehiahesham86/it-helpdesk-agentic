# --- For the Streamlit UI ---

output "user_pool_id" {
  value = aws_cognito_user_pool.this.id
}

output "ui_client_id" {
  value = aws_cognito_user_pool_client.ui.id
}

output "identity_pool_id" {
  value = aws_cognito_identity_pool.ui.id
}

# --- For the Gateway and the harness (M2M) ---

# OpenID discovery document of the user pool. Waits for the hosted domain,
# because the token endpoint only exists once the domain is created.
output "discovery_url" {
  value      = "https://cognito-idp.${data.aws_region.current.region}.amazonaws.com/${aws_cognito_user_pool.this.id}/.well-known/openid-configuration"
  depends_on = [aws_cognito_user_pool_domain.this]
}

output "m2m_client_id" {
  value = aws_cognito_user_pool_client.gateway_m2m.id
}

output "m2m_client_secret" {
  value     = aws_cognito_user_pool_client.gateway_m2m.client_secret
  sensitive = true
}

output "gateway_scopes" {
  value = tolist(aws_cognito_resource_server.gateway.scope_identifiers)
}
