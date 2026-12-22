output "site_bucket" {
  value = aws_s3_bucket.site.bucket
}

output "distribution_id" {
  value = aws_cloudfront_distribution.site.id
}

output "name_servers" {
  description = "If the domain is registered outside Route 53, set these as its name servers at the registrar."
  value       = aws_route53_zone.main.name_servers
}

output "dnssec_ds_record" {
  description = "Only needed if the domain is registered outside Route 53: add this DS record at the registrar."
  value       = aws_route53_key_signing_key.main.ds_record
}
