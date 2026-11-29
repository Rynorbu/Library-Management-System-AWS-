# ---------------------------------------------------------------------------
# Required: set these in terraform.tfvars (copy terraform.tfvars.example)
# ---------------------------------------------------------------------------

variable "eb_cname_prefix" {
  description = "Unique Elastic Beanstalk sub-domain, e.g. cst-library-tshering -> cst-library-tshering.ap-south-1.elasticbeanstalk.com"
  type        = string
}

variable "ses_sender_email" {
  description = "Email address the library sends from (SES verifies it: click the link AWS emails you)"
  type        = string
}

variable "ses_recipient_emails" {
  description = "Demo recipient addresses to verify while SES is in the sandbox (e.g. you+studenta@gmail.com)"
  type        = list(string)
  default     = []
}

variable "alert_email" {
  description = "Email address for CloudWatch alarm and budget notifications (confirm the SNS email)"
  type        = string
}

variable "github_repo" {
  description = "GitHub repository allowed to deploy, as owner/name"
  type        = string
  default     = "Rynorbu/Library-Management-System-AWS-"
}

# ---------------------------------------------------------------------------
# General
# ---------------------------------------------------------------------------

variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "azs" {
  description = "Two Availability Zones (AZ-A, AZ-B)"
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b"]
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  type    = list(string)
  default = ["10.0.0.0/19", "10.0.32.0/19"]
}

variable "app_subnet_cidrs" {
  type    = list(string)
  default = ["10.0.64.0/19", "10.0.96.0/19"]
}

variable "db_subnet_cidrs" {
  type    = list(string)
  default = ["10.0.128.0/19", "10.0.160.0/19"]
}

# ---------------------------------------------------------------------------
# Application
# ---------------------------------------------------------------------------

variable "app_bundle_path" {
  description = "Elastic Beanstalk source bundle built by `npm run package`"
  type        = string
  default     = "../build/library-app.zip"
}

variable "lambda_notifier_zip" {
  type    = string
  default = "../build/lambda-notifier.zip"
}

variable "lambda_reminders_zip" {
  type    = string
  default = "../build/lambda-reminders.zip"
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "asg_min" {
  type    = number
  default = 2
}

variable "asg_max" {
  type    = number
  default = 4
}

variable "seed_on_start" {
  description = "Load demo books/users when the database is empty (safe to leave on: it only seeds an empty DB)"
  type        = bool
  default     = true
}

variable "auth_rate_limit" {
  description = "Logins per 15 min per IP (a campus shares one public IP)"
  type        = number
  default     = 1000
}

# ---------------------------------------------------------------------------
# Database
# ---------------------------------------------------------------------------

variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "db_engine_version" {
  type    = string
  default = "16"
}

variable "db_backup_retention_days" {
  description = "Automated backup retention. AWS Free plan accounts allow only a small value (1); paid accounts can use 7."
  type        = number
  default     = 1
}

variable "db_multi_az" {
  description = "Demo week: synchronous standby in AZ-B with automatic failover"
  type        = bool
  default     = false
}

variable "enable_read_replica" {
  description = "Demo week: async read replica in AZ-B for catalogue browsing"
  type        = bool
  default     = false
}

variable "paused" {
  description = "Overnight pause (pause.ps1 / resume.ps1): removes the NAT Gateway and disables the 8 AM schedule"
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------
# Demo-week / optional features (see demo.tfvars)
# ---------------------------------------------------------------------------

variable "enable_elasticache" {
  type    = bool
  default = false
}

variable "enable_interface_endpoints" {
  description = "Interface endpoints for secretsmanager, sqs, logs, monitoring in both app subnets (~$2/day)"
  type        = bool
  default     = false
}

variable "enable_second_nat" {
  description = "NAT Gateway in AZ-B too, so each AZ has its own exit (~$1.3/day)"
  type        = bool
  default     = false
}

variable "enable_waf" {
  description = "AWS WAF web ACL on CloudFront (~$9/month)"
  type        = bool
  default     = true
}

variable "enable_budget" {
  description = "Create an AWS Budget (your IAM user needs billing access; set false if access is denied)"
  type        = bool
  default     = true
}

variable "budget_limit_usd" {
  type    = number
  default = 50
}

# ---------------------------------------------------------------------------
# CI/CD
# ---------------------------------------------------------------------------

variable "create_github_oidc_provider" {
  description = "An account has ONE GitHub OIDC provider. Set false if it already exists in the account."
  type        = bool
  default     = true
}

variable "github_owner_id" {
  description = "Numeric GitHub account ID of the repo owner (newer OIDC tokens use immutable IDs). '*' accepts any."
  type        = string
  default     = "*"
}

variable "github_repo_id" {
  description = "Numeric GitHub repository ID. '*' accepts any."
  type        = string
  default     = "*"
}
