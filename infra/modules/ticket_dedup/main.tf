# Idempotency table for the Jira tool: one row per ticket being created
# (key = hash of the ticket content). The Jira Lambda writes the row with a
# "only if new" condition before calling Jira, so the same ticket cannot be
# created twice. Rows delete themselves after a while (TTL on expires_at).

resource "aws_dynamodb_table" "dedup" {
  name         = "${var.name}-ticket-dedup"
  billing_mode = "PAY_PER_REQUEST" # pay per request, no capacity to manage
  hash_key     = "pk"

  attribute {
    name = "pk"
    type = "S"
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }
}
