# Four rules, which fits the CloudFront flat-rate Free plan's WAF allowance.
resource "aws_wafv2_web_acl" "site" {
  name  = "resume-site"
  scope = "CLOUDFRONT"

  default_action {
    allow {}
  }

  # One per-IP limit for the whole site, including the visitor counter API.
  # The Free flat-rate plan doesn't allow scoping a rate rule to a path (a
  # byte match), so this single limit is set low enough to stop anyone
  # pumping the counter while staying far above what a real visitor needs.
  rule {
    name     = "rate-limit-all"
    priority = 0
    action {
      block {}
    }
    statement {
      rate_based_statement {
        limit              = 300
        aggregate_key_type = "IP"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-limit-all"
      sampled_requests_enabled   = true
    }
  }

  dynamic "rule" {
    for_each = {
      "AWSManagedRulesAmazonIpReputationList" = 1
      "AWSManagedRulesCommonRuleSet"          = 2
      "AWSManagedRulesKnownBadInputsRuleSet"  = 3
    }
    content {
      name     = rule.key
      priority = rule.value
      override_action {
        none {}
      }
      statement {
        managed_rule_group_statement {
          vendor_name = "AWS"
          name        = rule.key
        }
      }
      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = rule.key
        sampled_requests_enabled   = true
      }
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "resume-site"
    sampled_requests_enabled   = true
  }
}
