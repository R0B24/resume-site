# One-time account setup. Run this once from your own machine with an admin
# SSO session (`aws sso login`), then never again from CI.
#
# It creates the things CI must NOT be able to change about itself:
#   - the encrypted, versioned Terraform state bucket
#   - the GitHub OIDC identity provider and the two CI roles (plan / deploy)
#   - account guardrails: S3 public access block, IAM Access Analyzer, a budget alarm
#
# Keeping these out of the main stack means a compromised pipeline can't widen
# its own permissions.

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project   = "resume-site"
      ManagedBy = "terraform-bootstrap"
    }
  }
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "github_repo" {
  description = "owner/name of the GitHub repo that deploys the site, e.g. rburuca/resume-site"
  type        = string
}

variable "github_owner_id" {
  description = "Numeric GitHub ID of the repo owner. Repos created after July 15, 2026 put it in the OIDC subject claim (repo:OWNER@OWNER_ID/REPO@REPO_ID). Leave 0 for older repos."
  type        = number
  default     = 0
}

variable "github_repo_id" {
  description = "Numeric GitHub ID of the repo, used with github_owner_id. Leave 0 for older repos."
  type        = number
  default     = 0
}

variable "budget_alert_email" {
  description = "Where AWS Budgets sends the spend alert. Kept in terraform.tfvars, never committed."
  type        = string
}

variable "monthly_budget_usd" {
  type    = number
  default = 5
}

data "aws_caller_identity" "me" {}

locals {
  account_id   = data.aws_caller_identity.me.account_id
  state_bucket = "resume-site-tfstate-${local.account_id}"
}

# ---------- Account guardrails ----------

resource "aws_s3_account_public_access_block" "this" {
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_accessanalyzer_analyzer" "account" {
  analyzer_name = "account-external-access"
  type          = "ACCOUNT"
}

resource "aws_budgets_budget" "monthly" {
  name         = "resume-site-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_alert_email]
  }
}

# ---------- Terraform state bucket ----------

resource "aws_s3_bucket" "state" {
  bucket = local.state_bucket
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.state.arn, "${aws_s3_bucket.state.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

# ---------- GitHub Actions OIDC (no long-lived AWS keys anywhere) ----------

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

locals {
  oidc_aud = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com" }

  # GitHub's OIDC subject: "repo:OWNER/REPO" on older repos, and
  # "repo:OWNER@OWNER_ID/REPO@REPO_ID" on repos created after July 15, 2026.
  repo_parts      = split("/", var.github_repo)
  oidc_sub_new    = "repo:${local.repo_parts[0]}@${var.github_owner_id}/${local.repo_parts[1]}@${var.github_repo_id}"
  oidc_sub_prefix = var.github_owner_id > 0 && var.github_repo_id > 0 ? local.oidc_sub_new : "repo:${var.github_repo}"
}

# Plan role: read-only, usable from pull requests.
resource "aws_iam_role" "plan" {
  name = "resume-site-ci-plan"
  path = "/resume-site/"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = merge(local.oidc_aud, {
          "token.actions.githubusercontent.com:sub" = "${local.oidc_sub_prefix}:pull_request"
        })
      }
    }]
  })
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# Deploy role: only the main branch, only through the "production" GitHub environment.
resource "aws_iam_role" "deploy" {
  name = "resume-site-ci-deploy"
  path = "/resume-site/"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = merge(local.oidc_aud, {
          "token.actions.githubusercontent.com:sub" = "${local.oidc_sub_prefix}:environment:production"
        })
      }
    }]
  })
  max_session_duration = 3600
}

resource "aws_iam_role_policy" "deploy" {
  name = "resume-site-deploy"
  role = aws_iam_role.deploy.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ManageSiteServices"
        Effect = "Allow"
        Action = [
          "s3:*", "cloudfront:*", "route53:*", "route53domains:*", "acm:*", "wafv2:*",
          "lambda:*", "apigateway:*", "dynamodb:*", "logs:*", "kms:*", "cloudwatch:*"
        ]
        Resource = "*"
      },
      {
        Sid    = "ManageOnlyTheSitesOwnRoles"
        Effect = "Allow"
        Action = [
          "iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:UpdateRole", "iam:TagRole", "iam:UntagRole",
          "iam:PutRolePolicy", "iam:GetRolePolicy", "iam:DeleteRolePolicy", "iam:ListRolePolicies",
          "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole", "iam:PassRole",
          "iam:UpdateAssumeRolePolicy"
        ]
        Resource = "arn:aws:iam::${local.account_id}:role/resume-site/app/*"
      },
      {
        Sid      = "NeverTouchCiRolesOrStateBucketPolicy"
        Effect   = "Deny"
        Action   = ["iam:*", "s3:PutBucketPolicy", "s3:DeleteBucket*", "s3:PutBucketPublicAccessBlock"]
        Resource = [aws_iam_role.deploy.arn, aws_iam_role.plan.arn, aws_iam_openid_connect_provider.github.arn, aws_s3_bucket.state.arn]
      },
      {
        Sid      = "NoAccountWideIamChanges"
        Effect   = "Deny"
        Action   = ["iam:CreateUser", "iam:CreateAccessKey", "iam:CreateLoginProfile", "iam:AttachUserPolicy", "iam:PutUserPolicy", "organizations:*", "account:*"]
        Resource = "*"
      }
    ]
  })
}

# Both roles need the state bucket (plan reads, deploy reads + writes + lock file).
resource "aws_iam_role_policy" "state_access" {
  for_each = { plan = aws_iam_role.plan.id, deploy = aws_iam_role.deploy.id }
  name     = "terraform-state"
  role     = each.value
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["s3:ListBucket"], Resource = aws_s3_bucket.state.arn },
      { Effect = "Allow", Action = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"], Resource = "${aws_s3_bucket.state.arn}/*" }
    ]
  })
}

output "state_bucket" { value = aws_s3_bucket.state.bucket }
output "plan_role_arn" { value = aws_iam_role.plan.arn }
output "deploy_role_arn" { value = aws_iam_role.deploy.arn }
output "oidc_subject_prefix" { value = local.oidc_sub_prefix }
