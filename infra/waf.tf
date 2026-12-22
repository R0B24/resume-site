# Five rules, which fits the CloudFront flat-rate Free plan's WAF allowance.
resource "aws_wafv2_web_acl" "site" {
  name  = "resume-site"
  scope = "CLOUDFRONT"

  default_action {
    allow {}
  }

  # Tight limit on the API so nobody can pump the visitor counter.
  rule {
    name     = "rate-limit-api"
    priority = 0
    action {
      block {}
    }
    statement {
      rate_based_statement {
        limit              = 60
        aggregate_key_type = "IP"
        scope_down_statement {
          byte_match_statement {
            search_string         = "/api/"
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
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-limit-api"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "rate-limit-all"
    priority = 1
    action {
      block {}
    }
    statement {
      rate_based_statement {
        limit              = 1000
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
      "AWSManagedRulesAmazonIpReputationList" = 2
      "AWSManagedRulesCommonRuleSet"          = 3
      "AWSManagedRulesKnownBadInputsRuleSet"  = 4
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
