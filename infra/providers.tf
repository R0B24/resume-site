terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Filled in at `terraform init` with -backend-config (see README), so the
  # account ID never has to be committed.
  backend "s3" {
    key          = "resume-site/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

# Everything lives in us-east-1: CloudFront certificates, CloudFront-scoped WAF
# and the DNSSEC signing key all have to be there anyway, and it's close to Boston.
provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = {
      Project   = "resume-site"
      ManagedBy = "terraform"
    }
  }
}

data "aws_caller_identity" "me" {}
