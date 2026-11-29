# Elastic Beanstalk: Node.js 22 on Amazon Linux 2023, load balanced (ALB), 2-4 instances in the
# private app subnets of both AZs, rolling deployments, managed platform updates.
#
# Terraform creates the environment with the first bundle. After that, GitHub Actions deploys
# new versions, so Terraform ignores version_label changes.

data "aws_elastic_beanstalk_solution_stack" "node22" {
  most_recent = true
  name_regex  = "^64bit Amazon Linux 2023 (.*) running Node.js 22$"
}

resource "random_password" "jwt" {
  length  = 48
  special = false
}

resource "random_password" "internal_token" {
  length  = 48
  special = false
}

resource "aws_elastic_beanstalk_application" "app" {
  name        = "cst-library"
  description = "CST Library Reservation System"
}

resource "aws_elastic_beanstalk_application_version" "initial" {
  name        = "terraform-${substr(filemd5(var.app_bundle_path), 0, 10)}"
  application = aws_elastic_beanstalk_application.app.name
  bucket      = aws_s3_bucket.this["artifacts"].id
  key         = aws_s3_object.app_bundle.key
  description = "Initial bundle uploaded by Terraform"
}

locals {
  app_url = "https://${aws_cloudfront_distribution.main.domain_name}"

  app_env = merge(
    {
      NODE_ENV             = "production"
      PORT                 = "8080"
      APP_URL              = local.app_url
      AWS_REGION           = var.region
      JWT_SECRET           = random_password.jwt.result
      INTERNAL_API_TOKEN   = random_password.internal_token.result
      DB_SECRET_ARN        = aws_secretsmanager_secret.db.arn
      DB_HOST              = aws_db_instance.primary.address
      DB_NAME              = local.db_name
      DB_SSL               = "true"
      SQS_QUEUE_URL        = aws_sqs_queue.notifications.url
      S3_BUCKET            = aws_s3_bucket.this["covers"].id
      AUTH_RATE_LIMIT      = tostring(var.auth_rate_limit)
      IN_PROCESS_REMINDERS = "false"
      SEED_ON_START        = tostring(var.seed_on_start)
    },
    var.enable_read_replica ? {
      DATABASE_READ_URL = "postgres://library_admin:${random_password.db.result}@${aws_db_instance.replica[0].address}:5432/${local.db_name}"
    } : {},
    var.enable_elasticache ? {
      REDIS_URL = "rediss://${aws_elasticache_replication_group.cache[0].primary_endpoint_address}:6379"
    } : {},
  )

  eb_settings = [
    # ---- Network: instances private, ALB public ----
    { ns = "aws:ec2:vpc", name = "VPCId", value = aws_vpc.main.id },
    { ns = "aws:ec2:vpc", name = "Subnets", value = join(",", aws_subnet.app[*].id) },
    { ns = "aws:ec2:vpc", name = "ELBSubnets", value = join(",", aws_subnet.public[*].id) },
    { ns = "aws:ec2:vpc", name = "ELBScheme", value = "public" },
    { ns = "aws:ec2:vpc", name = "AssociatePublicIpAddress", value = "false" },

    # ---- Instances ----
    { ns = "aws:ec2:instances", name = "InstanceTypes", value = var.instance_type },
    { ns = "aws:autoscaling:launchconfiguration", name = "IamInstanceProfile", value = aws_iam_instance_profile.ec2.name },
    { ns = "aws:autoscaling:launchconfiguration", name = "SecurityGroups", value = aws_security_group.app.id },
    { ns = "aws:autoscaling:launchconfiguration", name = "DisableIMDSv1", value = "true" },
    { ns = "aws:autoscaling:launchconfiguration", name = "RootVolumeType", value = "gp3" },

    # ---- Auto Scaling 2-4, CPU target ----
    { ns = "aws:autoscaling:asg", name = "MinSize", value = tostring(var.asg_min) },
    { ns = "aws:autoscaling:asg", name = "MaxSize", value = tostring(var.asg_max) },
    { ns = "aws:autoscaling:trigger", name = "MeasureName", value = "CPUUtilization" },
    { ns = "aws:autoscaling:trigger", name = "Statistic", value = "Average" },
    { ns = "aws:autoscaling:trigger", name = "Unit", value = "Percent" },
    { ns = "aws:autoscaling:trigger", name = "UpperThreshold", value = "70" },
    { ns = "aws:autoscaling:trigger", name = "LowerThreshold", value = "25" },

    # ---- Load balancer: ALB with our own security group (CloudFront only) ----
    { ns = "aws:elasticbeanstalk:environment", name = "EnvironmentType", value = "LoadBalanced" },
    { ns = "aws:elasticbeanstalk:environment", name = "LoadBalancerType", value = "application" },
    { ns = "aws:elasticbeanstalk:environment", name = "ServiceRole", value = aws_iam_role.eb_service.arn },
    { ns = "aws:elbv2:loadbalancer", name = "SecurityGroups", value = aws_security_group.alb.id },
    { ns = "aws:elbv2:loadbalancer", name = "ManagedSecurityGroup", value = aws_security_group.alb.id },
    { ns = "aws:elbv2:loadbalancer", name = "AccessLogsS3Enabled", value = "true" },
    { ns = "aws:elbv2:loadbalancer", name = "AccessLogsS3Bucket", value = aws_s3_bucket.this["logs"].id },
    { ns = "aws:elbv2:loadbalancer", name = "AccessLogsS3Prefix", value = "alb" },
    { ns = "aws:elasticbeanstalk:environment:process:default", name = "Port", value = "8080" },
    { ns = "aws:elasticbeanstalk:environment:process:default", name = "Protocol", value = "HTTP" },
    { ns = "aws:elasticbeanstalk:environment:process:default", name = "HealthCheckPath", value = "/api/health" },
    { ns = "aws:elasticbeanstalk:environment:process:default", name = "MatcherHTTPCode", value = "200" },

    # ---- Health, deployments, updates, logs ----
    { ns = "aws:elasticbeanstalk:healthreporting:system", name = "SystemType", value = "enhanced" },
    { ns = "aws:elasticbeanstalk:command", name = "DeploymentPolicy", value = "RollingWithAdditionalBatch" },
    { ns = "aws:elasticbeanstalk:command", name = "BatchSizeType", value = "Fixed" },
    { ns = "aws:elasticbeanstalk:command", name = "BatchSize", value = "1" },
    { ns = "aws:elasticbeanstalk:managedactions", name = "ManagedActionsEnabled", value = "true" },
    { ns = "aws:elasticbeanstalk:managedactions", name = "PreferredStartTime", value = "Sun:20:00" },
    { ns = "aws:elasticbeanstalk:managedactions:platformupdate", name = "UpdateLevel", value = "minor" },
    { ns = "aws:elasticbeanstalk:cloudwatch:logs", name = "StreamLogs", value = "true" },
    { ns = "aws:elasticbeanstalk:cloudwatch:logs", name = "RetentionInDays", value = "14" },
    { ns = "aws:elasticbeanstalk:cloudwatch:logs", name = "DeleteOnTerminate", value = "true" },
  ]
}

resource "aws_elastic_beanstalk_environment" "prod" {
  name                   = "cst-library-prod"
  application            = aws_elastic_beanstalk_application.app.name
  cname_prefix           = var.eb_cname_prefix
  solution_stack_name    = data.aws_elastic_beanstalk_solution_stack.node22.name
  version_label          = aws_elastic_beanstalk_application_version.initial.name
  tier                   = "WebServer"
  wait_for_ready_timeout = "40m"

  dynamic "setting" {
    for_each = local.eb_settings
    content {
      namespace = setting.value.ns
      name      = setting.value.name
      value     = setting.value.value
    }
  }

  dynamic "setting" {
    for_each = local.app_env
    content {
      namespace = "aws:elasticbeanstalk:application:environment"
      name      = setting.key
      value     = setting.value
    }
  }

  lifecycle {
    # GitHub Actions deploys new versions after the first apply
    ignore_changes = [version_label]
  }

  # Instances download npm packages on boot: the NAT routes must exist first.
  depends_on = [
    aws_route.app_nat,
    aws_iam_role_policy.app_access,
    aws_iam_role_policy_attachment.ec2_webtier,
    aws_iam_role_policy_attachment.eb_service,
    aws_secretsmanager_secret_version.db,
    aws_s3_bucket_policy.logs,
  ]
}
