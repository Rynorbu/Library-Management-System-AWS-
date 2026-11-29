# CloudWatch alarms -> SNS email, a dashboard, and an AWS Budget.

resource "aws_sns_topic" "alerts" {
  name = "${local.name}-alerts"
}

# AWS emails a confirmation link: click it, or no alarm email will arrive.
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ---------------- Look up the ALB, target group and ASG that Elastic Beanstalk created ----------------
locals {
  eb_lb_ref = tolist(aws_elastic_beanstalk_environment.prod.load_balancers)[0]
}

data "aws_lb" "eb" {
  arn  = startswith(local.eb_lb_ref, "arn:") ? local.eb_lb_ref : null
  name = startswith(local.eb_lb_ref, "arn:") ? null : local.eb_lb_ref
}

data "aws_lb_listener" "http" {
  load_balancer_arn = data.aws_lb.eb.arn
  port              = 80
}

data "aws_lb_target_group" "eb" {
  arn = data.aws_lb_listener.http.default_action[0].target_group_arn
}

locals {
  alb_dim = data.aws_lb.eb.arn_suffix
  tg_dim  = data.aws_lb_target_group.eb.arn_suffix
  asg     = tolist(aws_elastic_beanstalk_environment.prod.autoscaling_groups)[0]
}

# ---------------- Alarms ----------------
locals {
  alarms = {
    "unhealthy-hosts" = {
      namespace = "AWS/ApplicationELB", metric = "UnHealthyHostCount", stat = "Maximum"
      dims      = { LoadBalancer = local.alb_dim, TargetGroup = local.tg_dim }
      op        = "GreaterThanOrEqualToThreshold", threshold = 1, period = 60, periods = 2
      desc      = "At least one app instance failed the /api/health check"
    }
    "alb-5xx" = {
      namespace = "AWS/ApplicationELB", metric = "HTTPCode_Target_5XX_Count", stat = "Sum"
      dims      = { LoadBalancer = local.alb_dim }
      op        = "GreaterThanThreshold", threshold = 10, period = 300, periods = 1
      desc      = "More than 10 server errors in 5 minutes"
    }
    "ec2-cpu" = {
      namespace = "AWS/EC2", metric = "CPUUtilization", stat = "Average"
      dims      = { AutoScalingGroupName = local.asg }
      op        = "GreaterThanThreshold", threshold = 80, period = 300, periods = 2
      desc      = "App instances above 80 % CPU for 10 minutes"
    }
    "rds-cpu" = {
      namespace = "AWS/RDS", metric = "CPUUtilization", stat = "Average"
      dims      = { DBInstanceIdentifier = aws_db_instance.primary.identifier }
      op        = "GreaterThanThreshold", threshold = 80, period = 300, periods = 2
      desc      = "Database above 80 % CPU for 10 minutes"
    }
    "rds-storage" = {
      namespace = "AWS/RDS", metric = "FreeStorageSpace", stat = "Minimum"
      dims      = { DBInstanceIdentifier = aws_db_instance.primary.identifier }
      op        = "LessThanThreshold", threshold = 2147483648, period = 300, periods = 1
      desc      = "Database free storage below 2 GB"
    }
    "email-dlq" = {
      namespace = "AWS/SQS", metric = "ApproximateNumberOfMessagesVisible", stat = "Maximum"
      dims      = { QueueName = aws_sqs_queue.dlq.name }
      op        = "GreaterThanOrEqualToThreshold", threshold = 1, period = 60, periods = 1
      desc      = "Emails failed 3 times and are in the dead-letter queue"
    }
    "lambda-errors" = {
      namespace = "AWS/Lambda", metric = "Errors", stat = "Sum"
      dims      = { FunctionName = aws_lambda_function.notifier.function_name }
      op        = "GreaterThanOrEqualToThreshold", threshold = 1, period = 300, periods = 1
      desc      = "The notifier Lambda failed"
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each            = local.alarms
  alarm_name          = "${local.name}-${each.key}"
  alarm_description   = each.value.desc
  namespace           = each.value.namespace
  metric_name         = each.value.metric
  statistic           = each.value.stat
  dimensions          = each.value.dims
  comparison_operator = each.value.op
  threshold           = each.value.threshold
  period              = each.value.period
  evaluation_periods  = each.value.periods
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

# ---------------- Dashboard ----------------
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "cst-library"
  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6
        properties = {
          title = "ALB requests and 5xx", region = var.region, stat = "Sum", period = 60
          metrics = [
            ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", local.alb_dim],
            [".", "HTTPCode_Target_5XX_Count", ".", "."],
          ]
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6
        properties = {
          title   = "ALB response time (p90)", region = var.region, stat = "p90", period = 60
          metrics = [["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", local.alb_dim]]
        }
      },
      {
        type = "metric", x = 0, y = 6, width = 12, height = 6
        properties = {
          title = "CPU: app instances and database", region = var.region, stat = "Average", period = 60
          metrics = [
            ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", local.asg],
            ["AWS/RDS", "CPUUtilization", "DBInstanceIdentifier", aws_db_instance.primary.identifier],
          ]
        }
      },
      {
        type = "metric", x = 12, y = 6, width = 12, height = 6
        properties = {
          title   = "Database connections", region = var.region, stat = "Average", period = 60
          metrics = [["AWS/RDS", "DatabaseConnections", "DBInstanceIdentifier", aws_db_instance.primary.identifier]]
        }
      },
      {
        type = "metric", x = 0, y = 12, width = 12, height = 6
        properties = {
          title = "Email queue and dead-letter queue", region = var.region, stat = "Sum", period = 60
          metrics = [
            ["AWS/SQS", "NumberOfMessagesSent", "QueueName", aws_sqs_queue.notifications.name],
            [".", "NumberOfMessagesDeleted", ".", "."],
            [".", "ApproximateNumberOfMessagesVisible", ".", aws_sqs_queue.dlq.name, { stat = "Maximum" }],
          ]
        }
      },
      {
        type = "metric", x = 12, y = 12, width = 12, height = 6
        properties = {
          title = "Notifier Lambda", region = var.region, stat = "Sum", period = 60
          metrics = [
            ["AWS/Lambda", "Invocations", "FunctionName", aws_lambda_function.notifier.function_name],
            [".", "Errors", ".", "."],
          ]
        }
      },
    ]
  })
}

# ---------------- Budget (needs billing access for IAM users) ----------------
resource "aws_budgets_budget" "monthly" {
  count        = var.enable_budget ? 1 : 0
  name         = "cst-library-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.budget_limit_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  # Only counts resources tagged Project = cst-library once the account owner activates
  # the "Project" cost allocation tag (Billing -> Cost allocation tags).
  cost_filter {
    name   = "TagKeyValue"
    values = ["user:Project$cst-library"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.alert_email]
  }
}
