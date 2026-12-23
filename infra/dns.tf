# If you buy the domain through Route 53, AWS creates a hosted zone for it.
# Import that one instead of making a second:
#   terraform import aws_route53_zone.main <ZONE_ID>
resource "aws_route53_zone" "main" {
  name    = var.domain_name
  comment = "resume site"

  # The registrar points the domain at this zone's name servers. Replacing it
  # would take the site and DNSSEC offline, so Terraform must never destroy it.
  lifecycle {
    prevent_destroy = true
  }
}

# ---------- Site records ----------

resource "aws_route53_record" "site" {
  for_each = toset(["A", "AAAA"])
  zone_id  = aws_route53_zone.main.zone_id
  name     = var.domain_name
  type     = each.value
  alias {
    name                   = aws_cloudfront_distribution.site.domain_name
    zone_id                = aws_cloudfront_distribution.site.hosted_zone_id
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "www" {
  for_each = toset(["A", "AAAA"])
  zone_id  = aws_route53_zone.main.zone_id
  name     = "www.${var.domain_name}"
  type     = each.value
  alias {
    name                   = aws_cloudfront_distribution.site.domain_name
    zone_id                = aws_cloudfront_distribution.site.hosted_zone_id
    evaluate_target_health = false
  }
}

# ---------- Anti-spoofing ----------

# Only Amazon's CA may issue certificates for this domain, and nobody may
# issue a wildcard. A look-alike can't get a valid cert for your exact name.
resource "aws_route53_record" "caa" {
  zone_id = aws_route53_zone.main.zone_id
  name    = var.domain_name
  type    = "CAA"
  ttl     = 3600
  records = [
    "0 issue \"amazon.com\"",
    "0 issue \"amazontrust.com\"",
    "0 issuewild \";\"",
  ]
}

# The domain sends no mail, and says so. Receivers should reject anything
# claiming to be from @yourdomain.
resource "aws_route53_record" "null_mx" {
  zone_id = aws_route53_zone.main.zone_id
  name    = var.domain_name
  type    = "MX"
  ttl     = 3600
  records = ["0 ."]
}

resource "aws_route53_record" "apex_txt" {
  zone_id = aws_route53_zone.main.zone_id
  name    = var.domain_name
  type    = "TXT"
  ttl     = 3600
  records = compact([
    "v=spf1 -all",
    var.google_site_verification == "" ? "" : "google-site-verification=${var.google_site_verification}",
  ])
}

resource "aws_route53_record" "dmarc" {
  zone_id = aws_route53_zone.main.zone_id
  name    = "_dmarc.${var.domain_name}"
  type    = "TXT"
  ttl     = 3600
  records = ["v=DMARC1; p=reject; sp=reject; adkim=s; aspf=s"]
}

resource "aws_route53_record" "dkim_null" {
  zone_id = aws_route53_zone.main.zone_id
  name    = "*._domainkey.${var.domain_name}"
  type    = "TXT"
  ttl     = 3600
  records = ["v=DKIM1; p="]
}

# ---------- DNSSEC ----------
# Signs every answer so nobody can forge DNS replies that point visitors
# at a fake copy of the site.

resource "aws_kms_key" "dnssec" {
  description              = "Route 53 DNSSEC key-signing key for ${var.domain_name}"
  customer_master_key_spec = "ECC_NIST_P256"
  key_usage                = "SIGN_VERIFY"
  deletion_window_in_days  = 30
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowRoute53DnssecService"
        Effect    = "Allow"
        Principal = { Service = "dnssec-route53.amazonaws.com" }
        Action    = ["kms:DescribeKey", "kms:GetPublicKey", "kms:Sign", "kms:Verify"]
        Resource  = "*"
        Condition = {
          StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.me.account_id }
          ArnLike      = { "aws:SourceArn" = "arn:aws:route53:::hostedzone/*" }
        }
      },
      {
        Sid       = "AllowRoute53DnssecToCreateGrant"
        Effect    = "Allow"
        Principal = { Service = "dnssec-route53.amazonaws.com" }
        Action    = "kms:CreateGrant"
        Resource  = "*"
        Condition = { Bool = { "kms:GrantIsForAWSResource" = "true" } }
      },
      {
        Sid       = "EnableAccountAdministration"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.me.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      }
    ]
  })
}

resource "aws_route53_key_signing_key" "main" {
  hosted_zone_id             = aws_route53_zone.main.zone_id
  key_management_service_arn = aws_kms_key.dnssec.arn
  name                       = "resume_site_ksk"
}

resource "aws_route53_hosted_zone_dnssec" "main" {
  hosted_zone_id = aws_route53_key_signing_key.main.hosted_zone_id
  depends_on     = [aws_route53_key_signing_key.main]
}

# Publishes the DS record at the registrar, which completes the chain of trust.
resource "aws_route53domains_delegation_signer_record" "main" {
  count       = var.domain_registered_in_route53 ? 1 : 0
  domain_name = var.domain_name
  signing_attributes {
    algorithm  = aws_route53_key_signing_key.main.signing_algorithm_type
    flags      = aws_route53_key_signing_key.main.flag
    public_key = aws_route53_key_signing_key.main.public_key
  }
  depends_on = [aws_route53_hosted_zone_dnssec.main]
}
