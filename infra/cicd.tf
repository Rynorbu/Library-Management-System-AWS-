# GitHub Actions -> AWS with OIDC: no AWS keys stored in GitHub.
# The deploy role can only: deploy Elastic Beanstalk versions, write bundles to the artifacts bucket,
# and update the two Lambda functions' code.

resource "aws_iam_openid_connect_provider" "github" {
  count           = var.create_github_oidc_provider ? 1 : 0
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"] # not validated by AWS for GitHub, still accepted
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 0 : 1
  url   = "https://token.actions.githubusercontent.com"
}

locals {
  github_oidc_arn = var.create_github_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
  repo_owner      = split("/", var.github_repo)[0]
  repo_name       = split("/", var.github_repo)[1]
  # GitHub's "sub" claim: classic format, or the newer one with immutable numeric IDs
  repo_subjects = [
    "repo:${var.github_repo}",
    "repo:${local.repo_owner}@${var.github_owner_id}/${local.repo_name}@${var.github_repo_id}",
  ]
  # The deploy job runs in the "production" environment; main is allowed for manual runs
  github_subjects = flatten([for r in local.repo_subjects : [
    "${r}:environment:production",
    "${r}:ref:refs/heads/main",
  ]])
}

resource "aws_iam_role" "github_deploy" {
  name = "github-actions-library-deploy"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = local.github_oidc_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com" }
        StringLike   = { "token.actions.githubusercontent.com:sub" = local.github_subjects }
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "github_eb" {
  role       = aws_iam_role.github_deploy.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess-AWSElasticBeanstalk"
}

resource "aws_iam_role_policy" "github_deploy" {
  name = "library-deploy"
  role = aws_iam_role.github_deploy.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "Bundles"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject", "s3:ListBucket"]
        Resource = [aws_s3_bucket.this["artifacts"].arn, "${aws_s3_bucket.this["artifacts"].arn}/*"]
      },
      {
        Sid      = "LambdaCode"
        Effect   = "Allow"
        Action   = ["lambda:UpdateFunctionCode", "lambda:GetFunction"]
        Resource = [aws_lambda_function.notifier.arn, aws_lambda_function.reminders.arn]
      },
    ]
  })
}
