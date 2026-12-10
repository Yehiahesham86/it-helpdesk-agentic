# SNS topic: the Jira Lambda publishes a message here for every new ticket.
# If alert_email is set, that address gets the message by email.
# AWS sends a confirmation email first - click the link in it once.

resource "aws_sns_topic" "tickets" {
  name = "${var.name}-new-tickets"
}

resource "aws_sns_topic_subscription" "email" {
  count = var.alert_email == "" ? 0 : 1

  topic_arn = aws_sns_topic.tickets.arn
  protocol  = "email"
  endpoint  = var.alert_email
}
