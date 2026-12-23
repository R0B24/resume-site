resource "aws_acm_certificate" "site" {
  domain_name               = var.domain_name
  subject_alternative_names = ["www.${var.domain_name}"]
  validation_method         = "DNS"
  key_algorithm             = "EC_prime256v1"

  lifecycle {
    create_before_destroy = true
  }
}

# The record names come from ACM after the certificate exists, so key the
# records by the domain names we already know. That way Terraform can plan
# (and import) before the certificate is created.
locals {
  cert_domains = [var.domain_name, "www.${var.domain_name}"]
  cert_dvo = {
    for o in aws_acm_certificate.site.domain_validation_options : o.domain_name => o
  }
}

resource "aws_route53_record" "cert_validation" {
  for_each        = toset(local.cert_domains)
  zone_id         = aws_route53_zone.main.zone_id
  name            = local.cert_dvo[each.key].resource_record_name
  type            = local.cert_dvo[each.key].resource_record_type
  ttl             = 300
  records         = [local.cert_dvo[each.key].resource_record_value]
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "site" {
  certificate_arn         = aws_acm_certificate.site.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}
