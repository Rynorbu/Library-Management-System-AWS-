# CloudFront gives users HTTPS on https://dxxxx.cloudfront.net (default certificate, no domain needed)
# and caches /assets/*. Origin = the Elastic Beanstalk ALB over HTTP 80; the ALB security group only
# accepts CloudFront's origin-facing IP ranges.
#
# The origin is the *predictable* EB name (<cname_prefix>.<region>.elasticbeanstalk.com), so CloudFront
# does not depend on the EB environment and the environment can receive APP_URL = the CloudFront URL.

locals {
  eb_origin_domain = "${var.eb_cname_prefix}.${var.region}.elasticbeanstalk.com"
}

data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_origin_request_policy" "all_viewer" {
  name = "Managed-AllViewer"
}

resource "aws_cloudfront_distribution" "main" {
  enabled         = true
  comment         = "CST Library"
  price_class     = "PriceClass_200" # includes India edge locations
  http_version    = "http2and3"
  is_ipv6_enabled = true
  web_acl_id      = var.enable_waf ? aws_wafv2_web_acl.cdn[0].arn : null

  origin {
    origin_id   = "eb-alb"
    domain_name = local.eb_origin_domain
    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "http-only"
      origin_ssl_protocols   = ["TLSv1.2"]
      origin_read_timeout    = 30
    }
  }

  # Pages and /api/*: no caching, forward everything (Authorization header, cookies, query strings)
  default_cache_behavior {
    target_origin_id         = "eb-alb"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods           = ["GET", "HEAD"]
    cache_policy_id          = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer.id
    compress                 = true
  }

  # Vite build assets have hashed names: cache at the edge
  ordered_cache_behavior {
    path_pattern           = "/assets/*"
    target_origin_id       = "eb-alb"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    cache_policy_id        = data.aws_cloudfront_cache_policy.optimized.id
    compress               = true
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

# ---------------- AWS WAF on CloudFront (must be in us-east-1) ----------------
resource "aws_wafv2_web_acl" "cdn" {
  count    = var.enable_waf ? 1 : 0
  provider = aws.us_east_1
  name     = "${local.name}-cdn"
  scope    = "CLOUDFRONT"

  default_action {
    allow {}
  }

  # 1. Block /api/internal/* requests that don't carry the shared token header (the Lambdas send it)
  rule {
    name     = "block-internal-without-token"
    priority = 0
    action {
      block {}
    }
    statement {
      and_statement {
        statement {
          byte_match_statement {
            search_string         = "/api/internal/"
            positional_constraint = "STARTS_WITH"
            field_to_match {
              uri_path {}
            }
            text_transformation {
              priority = 0
              type     = "NONE"
            }
          }
        }
        statement {
          not_statement {
            statement {
              size_constraint_statement {
                comparison_operator = "GT"
                size                = 0
                field_to_match {
                  single_header {
                    name = "x-internal-token"
                  }
                }
                text_transformation {
                  priority = 0
                  type     = "NONE"
                }
              }
            }
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "block-internal-without-token"
      sampled_requests_enabled   = true
    }
  }

  # 2. Rate limit per IP (generous: a whole campus can share one public IP)
  rule {
    name     = "rate-limit-per-ip"
    priority = 1
    action {
      block {}
    }
    statement {
      rate_based_statement {
        limit              = 3000
        aggregate_key_type = "IP"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-limit-per-ip"
      sampled_requests_enabled   = true
    }
  }

  # 3. AWS managed core rules (body size rule set to COUNT so book cover uploads > 8 KB still work)
  rule {
    name     = "aws-common"
    priority = 2
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesCommonRuleSet"
        rule_action_override {
          name = "SizeRestrictions_BODY"
          action_to_use {
            count {}
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "aws-common"
      sampled_requests_enabled   = true
    }
  }

  # 4. AWS managed SQL injection rules
  rule {
    name     = "aws-sqli"
    priority = 3
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesSQLiRuleSet"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "aws-sqli"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${local.name}-cdn"
    sampled_requests_enabled   = true
  }
}
