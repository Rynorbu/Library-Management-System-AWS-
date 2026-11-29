# Event-driven email pipeline:
#   app (after COMMIT) -> SQS library-notifications -> Lambda notifier -> SES -> inbox
#   failures: 3 receives -> library-notifications-dlq (alarm)

resource "aws_sqs_queue" "dlq" {
  name                      = "${local.name}-notifications-dlq"
  message_retention_seconds = 1209600 # 14 days
  sqs_managed_sse_enabled   = true
}

resource "aws_sqs_queue" "notifications" {
  name                       = "${local.name}-notifications"
  visibility_timeout_seconds = 180 # 6 x the Lambda timeout
  sqs_managed_sse_enabled    = true
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 3
  })
}

# SES identities: AWS emails each address a verification link. Click it.
# While the account is in the SES sandbox, every recipient must be verified too.
resource "aws_sesv2_email_identity" "sender" {
  email_identity = var.ses_sender_email
}

resource "aws_sesv2_email_identity" "recipients" {
  for_each       = toset([for e in var.ses_recipient_emails : e if e != var.ses_sender_email])
  email_identity = each.value
}
