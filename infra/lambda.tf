# Two Lambdas, outside the VPC (they call SES and the app's public HTTPS URL).
# Terraform uploads the first zip. Later code updates come from GitHub Actions,
# so Terraform ignores code changes after creation.

resource "aws_cloudwatch_log_group" "notifier" {
  name              = "/aws/lambda/${local.name}-notifier"
  retention_in_days = 14
}

resource "aws_cloudwatch_log_group" "reminders" {
  name              = "/aws/lambda/${local.name}-daily-reminders"
  retention_in_days = 14
}

resource "aws_lambda_function" "notifier" {
  function_name    = "${local.name}-notifier"
  description      = "SQS -> SES email sender; reports delivery status to the app"
  role             = aws_iam_role.notifier.arn
  runtime          = "nodejs22.x"
  architectures    = ["arm64"]
  handler          = "index.handler"
  filename         = var.lambda_notifier_zip
  source_code_hash = filebase64sha256(var.lambda_notifier_zip)
  timeout          = 30
  memory_size      = 256

  environment {
    variables = {
      SES_FROM_EMAIL     = var.ses_sender_email
      APP_URL            = local.app_url
      INTERNAL_API_TOKEN = random_password.internal_token.result
    }
  }

  lifecycle {
    ignore_changes = [filename, source_code_hash]
  }

  depends_on = [aws_cloudwatch_log_group.notifier]
}

resource "aws_lambda_event_source_mapping" "notifier" {
  event_source_arn        = aws_sqs_queue.notifications.arn
  function_name           = aws_lambda_function.notifier.arn
  batch_size              = 10
  function_response_types = ["ReportBatchItemFailures"]
  depends_on              = [aws_iam_role_policy_attachment.notifier_sqs]
}

resource "aws_lambda_function" "reminders" {
  function_name    = "${local.name}-daily-reminders"
  description      = "Daily: expire holds, promote waitlist, queue reminders (calls the app)"
  role             = aws_iam_role.reminders.arn
  runtime          = "nodejs22.x"
  architectures    = ["arm64"]
  handler          = "index.handler"
  filename         = var.lambda_reminders_zip
  source_code_hash = filebase64sha256(var.lambda_reminders_zip)
  timeout          = 30
  memory_size      = 128

  environment {
    variables = {
      APP_URL            = local.app_url
      INTERNAL_API_TOKEN = random_password.internal_token.result
    }
  }

  lifecycle {
    ignore_changes = [filename, source_code_hash]
  }

  depends_on = [aws_cloudwatch_log_group.reminders]
}

# Every day at 08:00 Bhutan time
resource "aws_scheduler_schedule" "daily" {
  name                         = "${local.name}-daily"
  description                  = "Daily reminders: pickup, due, overdue; expire uncollected holds"
  schedule_expression          = "cron(0 8 * * ? *)"
  schedule_expression_timezone = "Asia/Thimphu"
  state                        = var.paused ? "DISABLED" : "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.reminders.arn
    role_arn = aws_iam_role.scheduler.arn
    input    = "{}"
    retry_policy {
      maximum_retry_attempts = 2
    }
  }
}
