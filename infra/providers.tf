terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Remote state in the bucket created by infra/bootstrap.
  # The bucket name and region come from backend.hcl:
  #   terraform init -backend-config=backend.hcl
  backend "s3" {
    key          = "cst-library/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = local.tags
  }
}

# CloudFront-scoped WAF must be created in us-east-1.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
  default_tags {
    tags = local.tags
  }
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  name       = "library"
  db_name    = "librarydb" # "library" is a reserved word for RDS PostgreSQL
  account_id = data.aws_caller_identity.current.account_id
  tags = {
    Project   = "cst-library"
    ManagedBy = "terraform"
  }
}
