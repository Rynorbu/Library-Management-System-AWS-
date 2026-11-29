# S3 buckets:
#   covers     private book covers (presigned URLs)
#   logs       ALB access logs -> Glacier after 30 days
#   artifacts  Elastic Beanstalk source bundles (used by Terraform and GitHub Actions)

locals {
  buckets = {
    covers    = "${local.name}-covers-${local.account_id}"
    logs      = "${local.name}-logs-${local.account_id}"
    artifacts = "${local.name}-artifacts-${local.account_id}"
  }
}

resource "aws_s3_bucket" "this" {
  for_each      = local.buckets
  bucket        = each.value
  force_destroy = true # lets `terraform destroy` remove the bucket with its objects
}

resource "aws_s3_bucket_public_access_block" "this" {
  for_each                = aws_s3_bucket.this
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "this" {
  for_each = aws_s3_bucket.this
  bucket   = each.value.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# SSE-S3 (ALB access logs only support SSE-S3)
resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  for_each = aws_s3_bucket.this
  bucket   = each.value.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

# ---------------- ALB access logs ----------------
data "aws_elb_service_account" "main" {}

data "aws_iam_policy_document" "logs" {
  statement {
    sid       = "AllowAlbAccessLogs"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.this["logs"].arn}/alb/AWSLogs/${local.account_id}/*"]
    principals {
      type        = "AWS"
      identifiers = [data.aws_elb_service_account.main.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "logs" {
  bucket     = aws_s3_bucket.this["logs"].id
  policy     = data.aws_iam_policy_document.logs.json
  depends_on = [aws_s3_bucket_public_access_block.this]
}

resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.this["logs"].id
  rule {
    id     = "logs-to-glacier"
    status = "Enabled"
    filter {}
    transition {
      days          = 30
      storage_class = "GLACIER"
    }
    expiration {
      days = 365
    }
  }
}

# ---------------- First application bundle ----------------
resource "aws_s3_object" "app_bundle" {
  bucket = aws_s3_bucket.this["artifacts"].id
  key    = "cst-library/terraform-${filemd5(var.app_bundle_path)}.zip"
  source = var.app_bundle_path
  etag   = filemd5(var.app_bundle_path)
}
