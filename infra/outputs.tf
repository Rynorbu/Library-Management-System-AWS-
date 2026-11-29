output "app_url" {
  description = "Open this in the browser (HTTPS via CloudFront)"
  value       = local.app_url
}

output "eb_url" {
  description = "Elastic Beanstalk URL (only reachable through CloudFront, by design)"
  value       = "http://${aws_elastic_beanstalk_environment.prod.cname}"
}

output "github_actions_variables" {
  description = "Paste these into GitHub -> Settings -> Secrets and variables -> Actions -> Variables"
  value = {
    AWS_REGION          = var.region
    AWS_DEPLOY_ROLE_ARN = aws_iam_role.github_deploy.arn
    EB_APPLICATION      = aws_elastic_beanstalk_application.app.name
    EB_ENVIRONMENT      = aws_elastic_beanstalk_environment.prod.name
    EB_BUCKET           = aws_s3_bucket.this["artifacts"].id
    APP_URL             = local.app_url
  }
}

output "rds_endpoint" {
  value = aws_db_instance.primary.address
}

output "rds_replica_endpoint" {
  value = var.enable_read_replica ? aws_db_instance.replica[0].address : null
}

output "db_secret_arn" {
  value = aws_secretsmanager_secret.db.arn
}

output "sqs_queue_url" {
  value = aws_sqs_queue.notifications.url
}

output "buckets" {
  value = { for k, b in aws_s3_bucket.this : k => b.id }
}

output "redis_endpoint" {
  value = var.enable_elasticache ? aws_elasticache_replication_group.cache[0].primary_endpoint_address : null
}

output "internal_api_token" {
  description = "Shared token between the app and the Lambdas (terraform output -raw internal_api_token)"
  value       = random_password.internal_token.result
  sensitive   = true
}
