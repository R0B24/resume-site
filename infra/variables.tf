variable "domain_name" {
  description = "Apex domain for the site, e.g. robertburuca.com"
  type        = string
}

variable "domain_registered_in_route53" {
  description = "True if the domain was bought through Route 53 Domains, so Terraform can publish the DNSSEC DS record at the registrar. If you bought it elsewhere, leave false and add the DS record there by hand (see the dnssec_ds_record output)."
  type        = bool
  default     = true
}

variable "google_site_verification" {
  description = "Optional Google Search Console TXT token (the part after google-site-verification=)."
  type        = string
  default     = ""
}

variable "lambda_reserved_concurrency" {
  description = "Caps how many visitor-counter Lambdas can run at once. -1 means no cap. New AWS accounts often can't reserve concurrency until their limit is raised, so start at -1."
  type        = number
  default     = -1
}
